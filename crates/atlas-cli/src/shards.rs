//! The built files again, cut small, so that a page downloads what a reader
//! opened and not the whole book around it: one chapter's text, one chapter's
//! notes, one passage's layers. The whole files stay as they are, for `atlas
//! verify`, the scripts and anything else that reads a book at once. Made
//! last, from the files already written; `verify` checks that nothing was
//! lost or changed on the way.
//!
//! - `text/<Book>/<chapter>.json`
//! - `layers/<Book>.<chapter>.json`: the passages that begin in the chapter
//! - `extras/figures/ch/`, `extras/figures-seen/ch/`, `extras/customs/ch/`
//!   `<Book>.<chapter>.json`: every note that touches the chapter
//! - `extras/peshitta/ch/<Book>.<chapter>.json`
//! - `extras/notes/<Book>/<k>.json`: the book's notes `NOTES * k` onward
//! - `dict/<id>/<two letters>.json`: a dictionary's entries by how they begin
//! - `start.bin`, `roots.bin`, `english.bin` (see `packed.rs`)

use crate::loaded::Loaded;
use crate::packed;
use atlas_core::{Versification, BOOKS};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

/// Study notes to a file. `web/src/ui/extras/notes/Panel.tsx` has the same number.
const NOTES: usize = 32;
const DICTIONARIES: [&str; 2] = ["easton", "smith"];

fn read(out: &Path, rel: &str) -> Result<Value, String> {
    let s = fs::read_to_string(out.join(rel)).map_err(|e| format!("reading {rel}: {e}"))?;
    serde_json::from_str(&s).map_err(|e| format!("parsing {rel}: {e}"))
}

fn exists(out: &Path, rel: &str) -> bool {
    out.join(rel).is_file()
}

fn list<'a>(v: &'a Value, key: &str) -> &'a [Value] {
    v[key].as_array().map_or(&[], Vec::as_slice)
}

fn num(v: &Value) -> u32 {
    v.as_u64().unwrap_or(0) as u32
}

/// The figure files, each a book or a part of one, in the Bible's order.
fn figure_files(out: &Path) -> Vec<String> {
    let mut files = Vec::new();
    for b in BOOKS.iter() {
        files.extend((0..).map(|k| format!("extras/figures/{}.{k}.json", b.osis)).take_while(|f| exists(out, f)));
    }
    files
}

fn book_files(out: &Path, dir: &str) -> Vec<String> {
    BOOKS.iter().map(|b| format!("{dir}/{}.json", b.osis)).filter(|f| exists(out, f)).collect()
}

/// The verses a note covers: `at` (ranges), or `v` with `end` (or just `v`).
fn spans(note: &Value) -> Vec<(u32, u32)> {
    match note["at"].as_array() {
        Some(at) => at.iter().map(|r| (num(&r[0]), num(&r[1]))).collect(),
        None => vec![(num(&note["v"]), num(&note["end"]).max(num(&note["v"])))],
    }
}

/// Notes by the chapters they touch, in the order they were in, once each.
fn by_chapter(vz: &Versification, notes: Vec<Value>) -> BTreeMap<(u8, u16), Vec<Value>> {
    let mut chapters: BTreeMap<(u8, u16), Vec<Value>> = BTreeMap::new();
    for note in notes {
        let mut touched: Vec<(u8, u16)> = spans(&note).iter().flat_map(|&(from, to)| (from..=to).filter_map(|v| vz.locate(v))).map(|(b, c, _)| (b, c)).collect();
        touched.sort_unstable();
        touched.dedup();
        for c in touched {
            chapters.entry(c).or_default().push(note.clone());
        }
    }
    chapters
}

/// The sets of notes cut by chapter: where the files go, the list's name, the files read.
fn noted(out: &Path) -> [(&'static str, &'static str, Vec<String>); 3] {
    [
        ("extras/figures/ch", "notes", figure_files(out)),
        ("extras/figures-seen/ch", "notes", book_files(out, "extras/figures-seen")),
        ("extras/customs/ch", "entries", book_files(out, "extras/customs")),
    ]
}

pub fn build(out: &Path, vz: &Versification) -> Result<Vec<(String, Vec<u8>)>, String> {
    let mut files: Vec<(String, Vec<u8>)> = Vec::new();
    let mut put = |rel: String, v: &Value| files.push((rel, v.to_string().into_bytes()));

    for book in BOOKS.iter() {
        let doc = read(out, &format!("text/{}.json", book.osis))?;
        for (i, verses) in list(&doc, "chapters").iter().enumerate() {
            let mut one = json!({ "book": book.osis, "chapter": i + 1, "verses": verses });
            let prefix = format!("{}.", i + 1);
            let lines: Map<String, Value> = doc["lines"].as_object().into_iter().flatten().filter_map(|(k, v)| Some((k.strip_prefix(&prefix)?.to_string(), v.clone()))).collect();
            if !lines.is_empty() {
                one["lines"] = Value::Object(lines);
            }
            put(format!("text/{}/{}.json", book.osis, i + 1), &one);
        }
    }

    let layers = read(out, "layers.json")?;
    let mut passages: BTreeMap<(u8, u16), Vec<&Value>> = BTreeMap::new();
    for p in layers.as_array().ok_or("layers.json is not a list")? {
        let (b, c, _) = vz.locate(num(&p["v"])).ok_or("layers.json: a passage outside the Bible")?;
        passages.entry((b, c)).or_default().push(p);
    }
    for ((b, c), ps) in passages {
        put(format!("layers/{}.{c}.json", BOOKS[b as usize].osis), &json!(ps));
    }

    for (dir, key, sources) in noted(out) {
        let mut notes = Vec::new();
        for f in &sources {
            notes.extend(list(&read(out, f)?, key).iter().cloned());
        }
        for ((b, c), ns) in by_chapter(vz, notes) {
            put(format!("{dir}/{}.{c}.json", BOOKS[b as usize].osis), &json!({ "format": 1, key: ns }));
        }
    }

    for (b, book) in BOOKS.iter().enumerate() {
        let rel = format!("extras/peshitta/{}.json", book.osis);
        if exists(out, &rel) {
            let doc = read(out, &rel)?;
            let base = num(&doc["first"]);
            for c in 1..=vz.chapters_in(b as u8) {
                let first = vz.index(b as u8, c, 1).ok_or("a chapter with no verses")?;
                let end = first + u32::from(vz.verses_in(b as u8, c).unwrap_or(0));
                let cut = |key: &str| -> Vec<Value> { list(&doc, key).iter().skip((first - base) as usize).take((end - first) as usize).cloned().collect() };
                let inside = |v: u32| (first..end).contains(&v);
                let mut one = doc.clone();
                one["first"] = json!(first);
                one["syc"] = json!(cut("syc"));
                one["rom"] = json!(cut("rom"));
                one["omitted"] = json!(list(&doc, "omitted").iter().filter(|v| inside(num(v))).collect::<Vec<_>>());
                one["notes"] = Value::Object(doc["notes"].as_object().into_iter().flatten().filter(|(k, _)| k.parse().is_ok_and(inside)).map(|(k, v)| (k.clone(), v.clone())).collect());
                put(format!("extras/peshitta/ch/{}.{c}.json", book.osis), &one);
            }
        }
        let rel = format!("extras/notes/{}.json", book.osis);
        if exists(out, &rel) {
            for (k, chunk) in list(&read(out, &rel)?, "notes").chunks(NOTES).enumerate() {
                put(format!("extras/notes/{}/{k}.json", book.osis), &json!(chunk));
            }
        }
    }

    for id in DICTIONARIES {
        for ((_, two), entries) in dictionary(out, id)? {
            put(format!("dict/{id}/{two}.json"), &Value::Object(entries));
        }
    }

    let bin = fs::read(out.join("atlas.bin")).map_err(|e| format!("reading atlas.bin: {e}"))?;
    for (name, prefixes) in packed::PARTS {
        files.push((name.to_string(), packed::pack(&bin, prefixes)?));
    }
    Ok(files)
}

type Entries = Map<String, Value>;

/// A dictionary's entries by letter and by the first two characters of their names.
fn dictionary(out: &Path, id: &str) -> Result<BTreeMap<(char, String), Entries>, String> {
    let mut cut: BTreeMap<(char, String), Entries> = BTreeMap::new();
    for letter in ('a'..='z').filter(|l| exists(out, &format!("dict/{id}/{l}.json"))) {
        for (slug, entry) in read(out, &format!("dict/{id}/{letter}.json"))?.as_object().ok_or("a dictionary file is not an object")? {
            cut.entry((letter, two(slug))).or_default().insert(slug.clone(), entry.clone());
        }
    }
    Ok(cut)
}

/// A name's first two characters, with "_" for one it does not have
/// (`web/src/data/shelf.ts` does the same).
fn two(slug: &str) -> String {
    slug.chars().chain("__".chars()).take(2).collect()
}

/// Nothing is lost in the cutting: every verse, passage, note and entry of the
/// whole files is in the small file a page asks for, the same to the letter.
pub fn verify(d: &Loaded) -> Result<Vec<(bool, String)>, String> {
    let out = d.dir.as_path();
    let mut r = Vec::new();
    let osis = |b: u8| BOOKS[b as usize].osis;

    let (mut verses, mut lines) = (0, 0i64);
    let mut same = true;
    for (b, book) in BOOKS.iter().enumerate() {
        let whole = read(out, &format!("text/{}.json", book.osis))?;
        let chapters = list(&whole, "chapters");
        same &= chapters.len() == d.vz.chapters_in(b as u8) as usize;
        for (i, want) in chapters.iter().enumerate() {
            let one = read(out, &format!("text/{}/{}.json", book.osis, i + 1))?;
            same &= one["verses"] == *want;
            verses += want.as_array().map_or(0, Vec::len);
            for (v, l) in one["lines"].as_object().into_iter().flatten() {
                same &= whole["lines"][format!("{}.{v}", i + 1)] == *l;
                lines += 1;
            }
        }
        lines -= whole["lines"].as_object().map_or(0, Map::len) as i64;
    }
    r.push((same && lines == 0 && verses == d.vz.verse_count() as usize, "the chapter files hold every verse and poetry line of the book files".to_string()));

    let layers = read(out, "layers.json")?;
    let mut bad = 0;
    for p in layers.as_array().ok_or("layers.json is not a list")? {
        let (b, c, _) = d.vz.locate(num(&p["v"])).ok_or("a passage outside the Bible")?;
        bad += !read(out, &format!("layers/{}.{c}.json", osis(b)))?.as_array().is_some_and(|ps| ps.contains(p)) as usize;
    }
    r.push((bad == 0, format!("{bad} layered passages are missing from their chapter's file")));

    for (dir, key, sources) in noted(out) {
        let mut files: BTreeMap<(u8, u16), Value> = BTreeMap::new();
        let (mut bad, mut n) = (0, 0);
        for f in &sources {
            for note in list(&read(out, f)?, key) {
                n += 1;
                for v in spans(note).iter().flat_map(|&(from, to)| from..=to) {
                    let Some((b, c, _)) = d.vz.locate(v) else { continue };
                    let at = (b, c);
                    if let std::collections::btree_map::Entry::Vacant(e) = files.entry(at) {
                        e.insert(read(out, &format!("{dir}/{}.{c}.json", osis(b)))?);
                    }
                    bad += !list(&files[&at], key).contains(note) as usize;
                }
            }
        }
        r.push((bad == 0, format!("{dir}: {bad} verses of {n} notes have no copy in their chapter's file")));
    }

    let mut same = true;
    for (b, book) in BOOKS.iter().enumerate() {
        if let Ok(whole) = read(out, &format!("extras/peshitta/{}.json", book.osis)) {
            let (mut syc, mut rom, mut notes, mut omitted) = (vec![], vec![], Map::new(), vec![]);
            for c in 1..=d.vz.chapters_in(b as u8) {
                let one = read(out, &format!("extras/peshitta/ch/{}.{c}.json", book.osis))?;
                same &= num(&one["first"]) as usize == num(&whole["first"]) as usize + syc.len() && one["status"] == whole["status"] && one["date"] == whole["date"];
                syc.extend(list(&one, "syc").to_vec());
                rom.extend(list(&one, "rom").to_vec());
                omitted.extend(list(&one, "omitted").to_vec());
                notes.extend(one["notes"].as_object().cloned().unwrap_or_default());
            }
            same &= whole["syc"] == json!(syc) && whole["rom"] == json!(rom) && whole["omitted"] == json!(omitted) && whole["notes"] == Value::Object(notes);
        }
        if let Ok(whole) = read(out, &format!("extras/notes/{}.json", book.osis)) {
            for (i, note) in list(&whole, "notes").iter().enumerate().step_by(NOTES) {
                let one = read(out, &format!("extras/notes/{}/{}.json", book.osis, i / NOTES))?;
                same &= one[0] == *note && one.as_array().map(Vec::as_slice) == list(&whole, "notes").chunks(NOTES).nth(i / NOTES);
            }
        }
    }
    r.push((same, "the cut Syriac and study notes files hold what the book files hold".to_string()));

    let mut same = true;
    for id in DICTIONARIES {
        for ((_, two), entries) in dictionary(out, id)? {
            same &= read(out, &format!("dict/{id}/{two}.json"))? == Value::Object(entries);
        }
    }
    r.push((same, "the cut dictionary files hold what the letter files hold".to_string()));

    let c = d.container();
    let mut left = c.sections.len();
    let mut same = true;
    for (name, _) in packed::PARTS {
        let part = packed::unpack(&fs::read(out.join(name)).map_err(|e| format!("reading {name}: {e}"))?)?;
        let p = atlas_core::Container::parse(&part).map_err(|e| format!("{name}: {e:?}"))?;
        for s in &p.sections {
            let w = c.section(&s.name).ok_or("a packed section atlas.bin does not have")?;
            let len = s.count * s.dtype.size();
            same &= s.dtype == w.dtype && s.count == w.count && part[s.offset..s.offset + len] == d.bin[w.offset..w.offset + len];
            left -= 1;
        }
    }
    r.push((same && left == 0, "start.bin, roots.bin and english.bin unpack to every section of atlas.bin".to_string()));
    Ok(r)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_by_their_first_two_characters() {
        assert_eq!([two("aaron"), two("a"), two("o-x")], ["aa", "a_", "o-"]);
    }
}
