//! Guided tours: a few verses to step through in order, from
//! `config/tours.json`. A tour shows only Scripture and its title.
//!
//! The build refuses a tour unless its steps are all joined into one by the
//! cross-references among them: two steps are joined when either is
//! cross-referenced with the other (any verse of the referenced passage,
//! with at least one net vote), and the steps of one chapter count together,
//! as a reader reads on. So no step stands apart from the rest.
//!
//! Output `tours.json`: {"format":1, "tours":[{"id", "title", "steps":[verse...]}]}.
//!
//! The side page (/sky/) has more stories, from `config/stories.json`:
//! themes, held to the same rule, and lives, which follow one person. Each
//! step of a life stands in a chapter that names the person (by
//! `extras/people.json`, which is written first), or in one the config lists
//! with why the person is meant there.
//!
//! Output `extras/stories.json`: {"format":1, "themes":[as tours],
//! "lives":[{"id", "title", "person", "steps":[verse...]}]}.

use crate::extra_real_map::osis_verse;
use atlas_core::{Versification, XrefGraph};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashSet};
use std::path::Path;

pub const OUT: &str = "tours.json";
const CONFIG: &str = "config/tours.json";
pub const STORIES: &str = "extras/stories.json";
const STORIES_CONFIG: &str = "config/stories.json";
/// Fewest and most steps a tour may have.
const STEPS: (usize, usize) = (4, 36);

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct File {
    format: u32,
    #[allow(dead_code)]
    about: String,
    tours: Vec<Tour>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Tour {
    id: String,
    title: String,
    steps: Vec<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StoriesFile {
    format: u32,
    #[allow(dead_code)]
    about: String,
    themes: Vec<Tour>,
    lives: Vec<Life>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Life {
    id: String,
    title: String,
    /// The name in `extras/people.json`.
    person: String,
    steps: Vec<String>,
    /// Chapters that tell of the person without the name, each with why.
    #[serde(default)]
    unnamed: BTreeMap<String, String>,
}

/// Is there a cross-reference with at least one net vote, either way, between verses `a` and `b`?
fn linked(g: &XrefGraph, a: u32, b: u32) -> bool {
    let reaches = |from: u32, to: u32| g.out(from).any(|e| g.votes[e] > 0 && g.dst[e] <= to && g.dst[e] + u32::from(g.span[e].max(1)) > to);
    reaches(a, b) || reaches(b, a)
}

/// The groups of steps that are not joined to each other (one group when the tour holds together).
fn groups(g: &XrefGraph, vz: &Versification, steps: &[u32]) -> Vec<Vec<usize>> {
    let n = steps.len();
    let mut root: Vec<usize> = (0..n).collect();
    fn find(r: &mut [usize], mut i: usize) -> usize {
        while r[i] != i {
            r[i] = r[r[i]];
            i = r[i];
        }
        i
    }
    for i in 0..n {
        for j in i + 1..n {
            if vz.chapter_of(steps[i]) == vz.chapter_of(steps[j]) || linked(g, steps[i], steps[j]) {
                let (x, y) = (find(&mut root, i), find(&mut root, j));
                root[x] = y;
            }
        }
    }
    let mut out: Vec<Vec<usize>> = Vec::new();
    let mut seen: Vec<usize> = Vec::new();
    for i in 0..n {
        let r = find(&mut root, i);
        match seen.iter().position(|&s| s == r) {
            Some(k) => out[k].push(i),
            None => {
                seen.push(r);
                out.push(vec![i]);
            }
        }
    }
    out
}

/// The shared rules of a story: an id of its own, a title, and real verses, none of them twice.
fn checked(at: &str, id: &str, title: &str, steps: &[String], ids: &mut HashSet<String>, vz: &Versification, errors: &mut Vec<String>) -> Option<Vec<u32>> {
    let before = errors.len();
    if id.is_empty() || !id.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-') || !ids.insert(id.to_string()) {
        errors.push(format!("{at}: an id is lowercase letters, digits and hyphens, and unique"));
    }
    if title.trim().is_empty() || title.contains('\u{2014}') {
        errors.push(format!("{at}: a title is needed, with no em dash"));
    }
    if steps.len() < STEPS.0 || steps.len() > STEPS.1 {
        errors.push(format!("{at}: {} steps; a tour has {} to {}", steps.len(), STEPS.0, STEPS.1));
    }
    let mut out = Vec::new();
    for s in steps {
        match osis_verse(s, vz) {
            Some(v) if out.contains(&v) => errors.push(format!("{at}: {s} is a step twice")),
            Some(v) => out.push(v),
            None => errors.push(format!("{at}: {s} is not a verse")),
        }
    }
    (errors.len() == before).then_some(out)
}

/// Tours (and the side page's themes), each joined into one by cross-references.
fn joined(config: &str, tours: &[Tour], ids: &mut HashSet<String>, vz: &Versification, g: &XrefGraph, errors: &mut Vec<String>) -> Vec<Value> {
    let mut out = Vec::new();
    for t in tours {
        let at = format!("{config}: tour {:?}", t.id);
        let Some(steps) = checked(&at, &t.id, &t.title, &t.steps, ids, vz, errors) else { continue };
        let gs = groups(g, vz, &steps);
        if gs.len() > 1 {
            let apart: Vec<String> = gs.iter().map(|grp| grp.iter().map(|&i| t.steps[i].as_str()).collect::<Vec<_>>().join(", ")).collect();
            errors.push(format!("{at}: its steps are not joined into one by cross-references; the parts are [{}]", apart.join("] and [")));
        }
        out.push(json!({ "id": t.id, "title": t.title, "steps": steps }));
    }
    out
}

/// The chapters that name each person: of people who share a name, the one named most.
fn chapters_of(people: &Value, name: &str, vz: &Versification) -> Option<HashSet<usize>> {
    let gaps = people["people"].as_array()?.iter().filter(|p| p[0] == name).filter_map(|p| p[1].as_array()).max_by_key(|g| g.len())?;
    let mut v = 0u32;
    Some(
        gaps.iter()
            .filter_map(Value::as_u64)
            .map(|x| {
                v += x as u32;
                vz.chapter_of(v)
            })
            .collect(),
    )
}

fn lives(lives: &[Life], people: &Value, ids: &mut HashSet<String>, vz: &Versification, errors: &mut Vec<String>) -> Vec<Value> {
    let mut out = Vec::new();
    for l in lives {
        let at = format!("{STORIES_CONFIG}: life {:?}", l.id);
        let Some(steps) = checked(&at, &l.id, &l.title, &l.steps, ids, vz, errors) else { continue };
        let Some(named) = chapters_of(people, &l.person, vz) else {
            errors.push(format!("{at}: {:?} is not a person in the People data", l.person));
            continue;
        };
        let mut unused: HashSet<&str> = l.unnamed.keys().map(String::as_str).collect();
        for (s, &v) in l.steps.iter().zip(&steps) {
            if named.contains(&vz.chapter_of(v)) {
                continue;
            }
            let chapter = s.rsplit_once('.').map_or("", |(c, _)| c);
            unused.remove(chapter);
            if l.unnamed.get(chapter).is_none_or(|why| why.trim().is_empty()) {
                errors.push(format!("{at}: {s} stands in a chapter that does not name {}", l.person));
            }
        }
        for c in unused {
            errors.push(format!("{at}: \"unnamed\" lists {c}, which needs no reason"));
        }
        out.push(json!({ "id": l.id, "title": l.title, "person": l.person, "steps": steps }));
    }
    out
}

fn read<T: serde::de::DeserializeOwned>(p: &Path) -> Result<T, String> {
    let text = std::fs::read_to_string(p).map_err(|e| format!("reading {}: {e}", p.display()))?;
    serde_json::from_str(&text).map_err(|e| format!("{}: {e}", p.display()))
}

pub fn build(root: &Path, data: &Path, vz: &Versification, g: &XrefGraph) -> Result<Vec<(String, Vec<u8>)>, String> {
    let f: File = read(&root.join(CONFIG))?;
    let s: StoriesFile = read(&root.join(STORIES_CONFIG))?;
    let people: Value = read(&data.join(crate::extra_people::OUT))?;
    let mut errors = Vec::new();
    for (config, format) in [(CONFIG, f.format), (STORIES_CONFIG, s.format)] {
        if format != 1 {
            errors.push(format!("{config}: format must be 1"));
        }
    }
    let mut ids = HashSet::new();
    let tours = joined(CONFIG, &f.tours, &mut ids, vz, g, &mut errors);
    let themes = joined(STORIES_CONFIG, &s.themes, &mut ids, vz, g, &mut errors);
    let lives = lives(&s.lives, &people, &mut ids, vz, &mut errors);
    if !errors.is_empty() {
        return Err(errors.join("\n"));
    }
    let steps = |l: &[Value]| l.iter().filter_map(|t| t["steps"].as_array()).map(Vec::len).sum::<usize>();
    eprintln!(
        "tours: {} tours, {} steps; for the side page {} themes, {} steps, and {} lives, {} steps",
        tours.len(),
        steps(&tours),
        themes.len(),
        steps(&themes),
        lives.len(),
        steps(&lives)
    );
    let write = |doc: Value| serde_json::to_vec(&doc).map_err(|e| e.to_string());
    Ok(vec![
        (OUT.to_string(), write(json!({ "format": 1, "tours": tours }))?),
        (STORIES.to_string(), write(json!({ "format": 1, "themes": themes, "lives": lives }))?),
    ])
}

/// The verses of a built story.
fn steps_of(t: &Value) -> Vec<u32> {
    t["steps"].as_array().map(Vec::as_slice).unwrap_or_default().iter().filter_map(|v| v.as_u64()).map(|v| v as u32).collect()
}

/// Checks: the built tours and themes hold together on the built graph, the
/// Lamb tour opens at Genesis 4:4, and every life follows a person in the
/// People data.
pub fn verify(d: &crate::loaded::Loaded) -> Result<Vec<(bool, String)>, String> {
    let doc: Value = read(&d.dir.join(OUT))?;
    let stories: Value = read(&d.dir.join(STORIES))?;
    let people: Value = read(&d.dir.join(crate::extra_people::OUT))?;
    let list = |v: &Value| v.as_array().cloned().unwrap_or_default();
    let (tours, themes, lives) = (list(&doc["tours"]), list(&stories["themes"]), list(&stories["lives"]));
    let n = d.vz.verse_count();
    let whole = |t: &Value| {
        let steps = steps_of(t);
        t["title"].as_str().is_some_and(|s| !s.is_empty()) && steps.len() >= STEPS.0 && steps.iter().all(|&v| v < n)
    };
    let holds = |ts: &[Value]| !ts.is_empty() && ts.iter().all(|t| whole(t) && groups(&d.graph, &d.vz, &steps_of(t)).len() == 1);
    let lamb = tours.iter().find(|t| t["id"] == "lamb").and_then(|t| t["steps"][0].as_u64());
    let abel = osis_verse("Gen.4.4", &d.vz).map(u64::from);
    let names = |t: &Value| {
        let Some(named) = t["person"].as_str().and_then(|p| chapters_of(&people, p, &d.vz)) else { return false };
        steps_of(t).iter().any(|&v| named.contains(&d.vz.chapter_of(v)))
    };
    Ok(vec![
        (doc["format"] == 1 && holds(&tours), format!("{OUT} lists {} tours, each joined into one by cross-references", tours.len())),
        (stories["format"] == 1 && holds(&themes), format!("{STORIES} lists {} themes, each joined into one by cross-references", themes.len())),
        (!lives.is_empty() && lives.iter().all(|t| whole(t) && names(t)), format!("{STORIES} lists {} lives, each of a person the People data names there", lives.len())),
        (lamb.is_some() && lamb == abel, "the Lamb tour opens at Genesis 4:4".to_string()),
    ])
}

#[cfg(test)]
mod tests {
    use super::*;
    use atlas_core::graph::RawEdge;

    #[test]
    fn joins_by_links_and_chapters() {
        // One book of two chapters of three verses: 0 to 2 and 3 to 5. One link, 1 to 4.
        let vz = Versification::from_arrays(vec![0, 2], vec![0, 3, 6]).expect("versification");
        let g = XrefGraph::build(6, vec![RawEdge { src: 1, dst: 4, span: 1, votes: 3 }]);
        assert_eq!(groups(&g, &vz, &[1, 4]).len(), 1, "a link joins");
        assert_eq!(groups(&g, &vz, &[4, 1]).len(), 1, "either way");
        assert_eq!(groups(&g, &vz, &[0, 1, 4]).len(), 1, "0 reads on to 1 in its chapter");
        assert_eq!(groups(&g, &vz, &[0, 4]).len(), 2, "0 and 4 are not linked");
        let down = XrefGraph::build(6, vec![RawEdge { src: 1, dst: 4, span: 1, votes: -2 }]);
        assert_eq!(groups(&down, &vz, &[1, 4]).len(), 2, "a voted-down link does not join");
        let span = XrefGraph::build(6, vec![RawEdge { src: 0, dst: 3, span: 2, votes: 1 }]);
        assert_eq!(groups(&span, &vz, &[0, 4]).len(), 1, "a link reaches every verse of its passage");
    }

    #[test]
    fn a_life_stands_where_its_person_is_named() {
        // Chapters 0 to 2 (verses 0 to 2, 3 to 5, 6 to 8); two people share a name, and the one named more counts.
        let vz = Versification::from_arrays(vec![0, 3], vec![0, 3, 6, 9]).expect("versification");
        let people = json!({ "people": [["Mary", [6], []], ["Mary", [1, 1], []], ["Ruth", [4], []]] });
        assert_eq!(chapters_of(&people, "Mary", &vz), Some(HashSet::from([0usize])));
        assert_eq!(chapters_of(&people, "Ruth", &vz), Some(HashSet::from([1usize])));
        assert_eq!(chapters_of(&people, "Orpah", &vz), None);
    }
}
