//! The nouns of the Bible, for the sky page: every Hebrew, Aramaic and Greek
//! word that is a noun, gathered under its English name ("bread", "covenant",
//! "Philistine").
//!
//! Which words are nouns is read, not judged: a root is one when more than
//! half of its uses carry a noun tag in STEPBible's grammar (CC BY 4.0,
//! already a source). Its English name is STEPBible's own gloss for it. Roots
//! glossed alike share one name, so "bread" holds the Hebrew and the Greek
//! word, and a gloss with two readings ("servant/slave") stands under both.
//!
//! People and places are left out, since the sky has them already from data
//! that tells one Zechariah from another. `config/nouns.json` settles the
//! glosses a rule cannot: those with a second sense ("house: temple"), and
//! the few that are no noun in English ("underneath"). The build refuses a
//! gloss with a second sense that the file does not settle, so none is
//! guessed at.
//!
//! Output `extras/nouns.json`: {"format":1, "nouns":[[name, [root...]]...]},
//! roots numbered as in `lemmas.json`. The verses are the roots' own
//! postings in `atlas.bin`.

use crate::parse::{Lang, Word, WordsByVerse};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::Path;

pub const OUT: &str = "extras/nouns.json";
const CONFIG: &str = "config/nouns.json";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Config {
    format: u32,
    #[allow(dead_code)]
    about: String,
    keep: HashSet<String>,
    leave: HashSet<String>,
    same: HashMap<String, String>,
    senses: HashMap<String, Vec<String>>,
}

/// What a word's grammar tag says of it.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Tag {
    /// A thing, a people or a title.
    Noun,
    /// The name of one person or place.
    Name,
    Other,
}

/// Read a tag: "HTd/Ncmpa" (Hebrew and Aramaic: a language letter, then the
/// word's parts) or "N-NSM-P" (Greek).
fn tag(w: &Word) -> Tag {
    if w.lang == Lang::Greek {
        let mut parts = w.morph.split('-');
        if parts.next() != Some("N") {
            return Tag::Other;
        }
        return match parts.nth(1) {
            Some("P" | "L") => Tag::Name,
            _ => Tag::Noun,
        };
    }
    let rest = w.morph.get(1..).unwrap_or("");
    for part in rest.split('/') {
        match part.as_bytes() {
            [b'N', b'c' | b'g' | b't', ..] => return Tag::Noun,
            [b'N', b'p', ..] => return Tag::Name,
            _ => {}
        }
    }
    Tag::Other
}

/// The English names a gloss goes under. `None` if it needs settling.
fn names(gloss: &str, c: &Config) -> Option<Vec<String>> {
    if let Some(n) = c.senses.get(gloss) {
        return Some(n.clone());
    }
    let capital = |s: &str| s.starts_with(|ch: char| ch.is_uppercase());
    let bracketed = gloss.contains(['(', '[', '`']);
    // "Fish (Gate)", "(Iphtahel) Valley": a piece of a place's name.
    if bracketed && gloss.split(|ch: char| !ch.is_alphabetic()).any(capital) || gloss.starts_with(['`', '-']) {
        return Some(vec![]);
    }
    if gloss.contains(':') || bracketed {
        return None;
    }
    let mut out = Vec::new();
    for part in gloss.split(['/', ',', '|', ';']) {
        let mut s = part.trim();
        for article in ["a ", "an ", "the "] {
            s = s.strip_prefix(article).unwrap_or(s);
        }
        if !s.is_empty() && !c.leave.contains(s) {
            out.push(s.to_string());
        }
    }
    Some(out)
}

/// `roots`: each root's key and gloss, in the order of `lemmas.json`.
pub fn build(root: &Path, roots: &[(&str, &str)], words: &WordsByVerse) -> Result<Vec<(String, Vec<u8>)>, String> {
    let path = root.join(CONFIG);
    let s = std::fs::read_to_string(&path).map_err(|e| format!("reading {}: {e}", path.display()))?;
    let c: Config = serde_json::from_str(&s).map_err(|e| format!("{CONFIG}: {e}"))?;
    if c.format != 1 {
        return Err(format!("{CONFIG}: format {} is not 1", c.format));
    }

    let index: HashMap<&str, usize> = roots.iter().enumerate().map(|(i, r)| (r.0, i)).collect();
    // (uses, as a noun, as a person's or place's name, as a people or title)
    let mut uses = vec![(0u32, 0u32, 0u32, 0u32); roots.len()];
    for w in words.iter().flatten().filter(|w| w.main) {
        let Some(&i) = w.lemma.as_deref().and_then(|k| index.get(k)) else { continue };
        uses[i].0 += 1;
        match tag(w) {
            Tag::Noun => {
                uses[i].1 += 1;
                uses[i].3 += u32::from(peoples(w));
            }
            Tag::Name => uses[i].2 += 1,
            Tag::Other => {}
        }
    }

    let mut by_name: BTreeMap<String, BTreeSet<usize>> = BTreeMap::new();
    let mut unsettled = Vec::new();
    let (mut found, mut left) = (0usize, 0usize);
    let mut settled = HashSet::new();
    for (i, &(_, gloss)) in roots.iter().enumerate() {
        let (all, noun, name, people) = uses[i];
        // A name counts only where the list names it: the LORD, Israel.
        let named = name * 2 > all;
        if !(noun * 2 > all || named && c.senses.contains_key(gloss)) {
            continue;
        }
        found += 1;
        let Some(mut under) = names(gloss, &c) else {
            unsettled.push(gloss);
            continue;
        };
        if c.senses.contains_key(gloss) {
            settled.insert(gloss);
        } else if people * 2 <= all {
            under.retain(|n| !n.starts_with(|ch: char| ch.is_uppercase()) || c.keep.contains(n));
        }
        left += usize::from(under.is_empty());
        for n in under {
            by_name.entry(c.same.get(&n).cloned().unwrap_or(n)).or_default().insert(i);
        }
    }
    if !unsettled.is_empty() {
        unsettled.sort_unstable();
        unsettled.dedup();
        return Err(format!("{CONFIG}: settle these glosses under \"senses\": {}", unsettled.join(" | ")));
    }
    let mut idle: Vec<&str> = c.senses.keys().map(String::as_str).filter(|g| !settled.contains(g)).collect();
    idle.sort_unstable();
    if !idle.is_empty() {
        return Err(format!("{CONFIG}: no noun has these glosses: {}", idle.join(" | ")));
    }

    // "ruler" and "rulers" are one name.
    let plural: Vec<String> = by_name.keys().filter(|n| n.strip_suffix('s').is_some_and(|one| by_name.contains_key(one))).cloned().collect();
    for n in plural {
        let set = by_name.remove(&n).unwrap_or_default();
        by_name.entry(n[..n.len() - 1].to_string()).or_default().extend(set);
    }
    eprintln!("nouns: {} English names for {found} Hebrew, Aramaic and Greek nouns; {left} left out (pieces of place names, and words that are no noun in English)", by_name.len());
    let doc = json!({ "format": 1, "nouns": by_name.iter().map(|(n, r)| json!([n, r])).collect::<Vec<_>>() });
    Ok(vec![(OUT.to_string(), serde_json::to_vec(&doc).map_err(|e| e.to_string())?)])
}

/// A people ("Philistine") or a title ("Pharaoh"): capitals are its own.
fn peoples(w: &Word) -> bool {
    if w.lang == Lang::Greek {
        return matches!(w.morph.split('-').nth(2), Some("PG" | "LG" | "T"));
    }
    w.morph.get(1..).unwrap_or("").split('/').any(|p| p.starts_with("Ng") || p.starts_with("Nt"))
}

/// Checks: a sound file, and a few nouns in verses that use them.
pub fn verify(d: &crate::loaded::Loaded) -> Result<Vec<(bool, String)>, String> {
    let path = d.dir.join(OUT);
    let s = std::fs::read_to_string(&path).map_err(|e| format!("reading {}: {e}", path.display()))?;
    let doc: Value = serde_json::from_str(&s).map_err(|e| format!("{}: {e}", path.display()))?;
    let nouns = doc["nouns"].as_array().cloned().unwrap_or_default();
    let roots = d.lemmas["key"].as_array().map_or(0, Vec::len) as u64;
    let c = d.container();
    let e = |e| format!("atlas.bin: {e:?}");
    let off = c.u32s("l_off").map_err(e)?;
    let verse = c.u32s("l_verse").map_err(e)?;
    let mut sound = doc["format"] == 1 && nouns.len() > 2000;
    let mut at: HashMap<&str, Vec<usize>> = HashMap::new();
    for n in &nouns {
        let name = n[0].as_str().unwrap_or("");
        let list: Vec<u64> = n[1].as_array().map(Vec::as_slice).unwrap_or_default().iter().map(|r| r.as_u64().unwrap_or(u64::MAX)).collect();
        sound &= !name.is_empty() && !list.is_empty() && list.iter().all(|&r| r < roots) && list.windows(2).all(|w| w[0] < w[1]);
        sound &= at.insert(name, list.iter().map(|&r| r as usize).collect()).is_none();
    }
    let used = |noun: &str, osis: &str| -> bool {
        let Some(v) = crate::extra_real_map::osis_verse(osis, &d.vz) else { return false };
        at.get(noun).is_some_and(|rs| rs.iter().any(|&r| r + 1 < off.len() && verse[off[r] as usize..off[r + 1] as usize].contains(&v)))
    };
    Ok(vec![
        (sound, format!("{OUT} lists {} nouns, each once, with its words", nouns.len())),
        (used("heaven", "Gen.1.1") && used("earth", "Gen.1.1") && used("beginning", "Gen.1.1"), "Genesis 1:1 uses beginning, heaven and earth".to_string()),
        (used("bread", "Exod.16.4") && used("bread", "John.6.35"), "bread is in both Exodus 16:4 and John 6:35".to_string()),
        (used("Philistine", "1Sam.17.8") && !at.contains_key("Zechariah"), "a people is a noun here, a person is not".to_string()),
        (!at.contains_key("underneath") && !at.contains_key("face: before"), "words that are no noun in English are left out".to_string()),
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn config() -> Config {
        serde_json::from_str(
            r#"{"format":1,"about":"","keep":["God"],"leave":["all"],"same":{},"senses":{"house: temple":["temple"],"face: before":[]}}"#,
        )
        .unwrap()
    }

    #[test]
    fn names_a_gloss() {
        let c = config();
        let n = |g: &str| names(g, &c);
        assert_eq!(n("servant/slave"), Some(vec!["servant".into(), "slave".into()]));
        assert_eq!(n("a human"), Some(vec!["human".into()]));
        assert_eq!(n("house: temple"), Some(vec!["temple".into()]));
        assert_eq!(n("face: before"), Some(vec![]));
        assert_eq!(n("all"), Some(vec![]));
        assert_eq!(n("Fish (Gate)"), Some(vec![]));
        assert_eq!(n("(Gibeath)-elohim"), Some(vec![]));
        assert_eq!(n("house: palace"), None);
        assert_eq!(n("seed(s)"), None);
    }
}
