//! Journeys to follow on the Places map, from `config/journeys.json`: each
//! stop is a verse and a place, by the name the verse uses.
//!
//! The build refuses a stop whose verse does not name the place (by the
//! Places index, `extras/real-map.json`, which is written first), and a
//! journey whose stops are out of the order the Bible tells them. Where each
//! place was, and how sure that is, stays with the Places data.
//!
//! Output `extras/journeys.json`:
//! {"format":1, "journeys":[{"id", "title", "stops":[[verse, place, name], ...]}]}.

use crate::extra_real_map::osis_verse;
use atlas_core::Versification;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::path::Path;

pub const OUT: &str = "extras/journeys.json";
const CONFIG: &str = "config/journeys.json";
const INDEX: &str = "extras/real-map.json";
/// Fewest and most stops a journey may have.
const STOPS: (usize, usize) = (3, 20);

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct File {
    format: u32,
    #[allow(dead_code)]
    about: String,
    journeys: Vec<Journey>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Journey {
    id: String,
    title: String,
    stops: Vec<(String, String)>,
}

/// The places each verse names, each with the name the verse uses.
type Named = HashMap<u32, Vec<(u32, String)>>;

/// Decode the Places index: per verse a step, a count and that many places,
/// where -(k + 1) is the k-th other name.
fn decode(index: &Value) -> Option<Named> {
    let names = index["names"].as_array()?;
    let alts = index["alts"].as_array()?;
    let at: Vec<i64> = index["at"]
        .as_array()?
        .iter()
        .map(Value::as_i64)
        .collect::<Option<_>>()?;
    let mut out = Named::new();
    let (mut i, mut verse) = (0, 0i64);
    while i < at.len() {
        verse += at[i];
        let n = usize::try_from(*at.get(i + 1)?).ok()?;
        for &t in at.get(i + 2..i + 2 + n)? {
            let (place, name) = match usize::try_from(t) {
                Ok(p) => (p as u64, names.get(p)?.as_str()?),
                Err(_) => {
                    let a = alts.get(usize::try_from(-t - 1).ok()?)?;
                    (a[0].as_u64()?, a[1].as_str()?)
                }
            };
            out.entry(u32::try_from(verse).ok()?)
                .or_default()
                .push((u32::try_from(place).ok()?, name.to_string()));
        }
        i += 2 + n;
    }
    Some(out)
}

fn read(path: &Path) -> Result<Value, String> {
    let text =
        std::fs::read_to_string(path).map_err(|e| format!("reading {}: {e}", path.display()))?;
    serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))
}

fn named(dir: &Path) -> Result<Named, String> {
    decode(&read(&dir.join(INDEX))?)
        .ok_or_else(|| format!("{INDEX}: not the shape this build writes"))
}

/// One journey's stops as [verse, place, name], or what is wrong with them.
fn stops(
    j: &Journey,
    vz: &Versification,
    named: &Named,
) -> Result<Vec<(u32, u32, String)>, Vec<String>> {
    let mut errors = Vec::new();
    let mut out: Vec<(u32, u32, String)> = Vec::new();
    if j.stops.len() < STOPS.0 || j.stops.len() > STOPS.1 {
        errors.push(format!(
            "{} stops; a journey has {} to {}",
            j.stops.len(),
            STOPS.0,
            STOPS.1
        ));
    }
    for (osis, name) in &j.stops {
        let Some(v) = osis_verse(osis, vz) else {
            errors.push(format!("{osis} is not a verse"));
            continue;
        };
        let here = named.get(&v).map(Vec::as_slice).unwrap_or_default();
        let Some((place, _)) = here.iter().find(|(_, n)| n == name) else {
            let has: Vec<&str> = here.iter().map(|(_, n)| n.as_str()).collect();
            errors.push(format!(
                "{osis} does not name {name:?}; the places it names are [{}]",
                has.join(", ")
            ));
            continue;
        };
        if let Some((before, last, _)) = out.last() {
            if *before > v {
                errors.push(format!("{osis} comes before the stop ahead of it"));
            }
            if last == place {
                errors.push(format!("{osis}: {name} is the stop just before too"));
            }
        }
        out.push((v, *place, name.clone()));
    }
    if errors.is_empty() {
        Ok(out)
    } else {
        Err(errors)
    }
}

pub fn build(
    root: &Path,
    dir: &Path,
    vz: &Versification,
) -> Result<Vec<(String, Vec<u8>)>, String> {
    let text =
        std::fs::read_to_string(root.join(CONFIG)).map_err(|e| format!("reading {CONFIG}: {e}"))?;
    let f: File = serde_json::from_str(&text).map_err(|e| format!("{CONFIG}: {e}"))?;
    let named = named(dir)?;
    let mut errors = Vec::new();
    if f.format != 1 {
        errors.push(format!("{CONFIG}: format must be 1"));
    }
    let mut ids = HashSet::new();
    let mut out = Vec::new();
    let mut total = 0;
    for j in &f.journeys {
        let at = format!("{CONFIG}: journey {:?}", j.id);
        let plain = |c: char| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-';
        if j.id.is_empty() || !j.id.chars().all(plain) || !ids.insert(j.id.as_str()) {
            errors.push(format!(
                "{at}: an id is lowercase letters, digits and hyphens, and unique"
            ));
        }
        if j.title.trim().is_empty() || j.title.contains('\u{2014}') {
            errors.push(format!("{at}: a title is needed, with no em dash"));
        }
        match stops(j, vz, &named) {
            Ok(s) => {
                total += s.len();
                out.push(json!({ "id": j.id, "title": j.title, "stops": s }));
            }
            Err(e) => errors.extend(e.into_iter().map(|e| format!("{at}: {e}"))),
        }
    }
    if !errors.is_empty() {
        return Err(errors.join("\n"));
    }
    eprintln!("journeys: {} journeys, {total} stops", out.len());
    let doc = json!({ "format": 1, "journeys": out });
    Ok(vec![(
        OUT.to_string(),
        serde_json::to_vec(&doc).map_err(|e| e.to_string())?,
    )])
}

/// Checks: every built stop's verse names its place, in order, and the Exodus
/// sets out from Rameses at Exodus 12:37.
pub fn verify(d: &crate::loaded::Loaded) -> Result<Vec<(bool, String)>, String> {
    let doc = read(&d.dir.join(OUT))?;
    let named = named(&d.dir)?;
    let journeys = doc["journeys"].as_array().cloned().unwrap_or_default();
    let mut sound = doc["format"] == 1 && !journeys.is_empty();
    let mut total = 0;
    for j in &journeys {
        let list: Vec<(u32, u32, String)> =
            serde_json::from_value(j["stops"].clone()).unwrap_or_default();
        total += list.len();
        sound &= list.len() >= STOPS.0
            && list.windows(2).all(|w| w[0].0 <= w[1].0)
            && list.iter().all(|(v, p, n)| {
                named
                    .get(v)
                    .is_some_and(|here| here.iter().any(|(q, m)| q == p && m == n))
            });
    }
    let exodus = journeys
        .iter()
        .find(|j| j["id"] == "exodus")
        .map(|j| &j["stops"][0]);
    let opens = exodus.is_some_and(|s| {
        s[0].as_u64() == osis_verse("Exod.12.37", &d.vz).map(u64::from) && s[2] == "Rameses"
    });
    Ok(vec![
        (sound, format!("{OUT}: {} journeys, and each of their {total} stops is a place its verse names, in order", journeys.len())),
        (opens, "the Exodus journey sets out from Rameses at Exodus 12:37".to_string()),
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_places_index_is_read_with_its_other_names() {
        let index = json!({ "names": ["Jerusalem", "Aram"], "alts": [[1, "Syria"]], "at": [3, 2, 0, -1, 4, 1, 1] });
        let got = decode(&index).unwrap();
        assert_eq!(
            got[&3],
            vec![(0, "Jerusalem".to_string()), (1, "Syria".to_string())]
        );
        assert_eq!(got[&7], vec![(1, "Aram".to_string())]);
        assert!(decode(&json!({ "names": [], "alts": [], "at": [0, 2, 0] })).is_none());
    }
}
