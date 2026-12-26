//! Two readings: the places where the old copies and translations of the
//! Bible differ, as the Berean Standard Bible's own footnotes give them.
//!
//! The footnotes are read from the BSB's USFM edition (public domain). They
//! are short and regular: the texts the BSB follows, then the texts that
//! differ and their wording ("LXX; Hebrew *your*"), or words that some texts
//! add or leave out ("BYZ and TR include *without cause*"). This module reads
//! only footnotes made wholly of such parts. A footnote with any part it does
//! not know is never guessed at: it is given whole, as printed, with a key to
//! its short names. "Hebrew *sons*" on its own is a literal translation, not a
//! difference, and is left out.
//!
//! The short names stand for the works the BSB lists under "Greek, Hebrew, and
//! Aramaic Sources and Abbreviations" at the front of its printed text; this
//! module writes them out in plain words.
//!
//! Outputs, under web/public/data:
//! - `extras/readings.json`: what the line under a verse needs, and no more.
//! - `extras/readings/notes.json`: each footnote read into its parts, with the
//!   footnote itself, loaded when a panel opens. One given as printed has no
//!   `others`, and its short names in `names`.

use crate::extra_quotes::{read_usfm, same_text, utf16_at};
use crate::loaded::Loaded;
use crate::sources::Inputs;
use atlas_core::canon::BOOKS;
use atlas_core::{refs, Versification};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::fs;

const OUT: &str = "extras/readings.json";
const NOTES: &str = "extras/readings/notes.json";
const SOURCE: &str = "bsb-usfm";
/// The longest wording the line under a verse shows, in chars.
const MAX_LINE: usize = 34;

/// Footnotes that give a wording with a semicolon in it, which would read as
/// the end of the wording. Each was checked against the BSB's published USFM,
/// which marks where every wording ends.
const RUNS_ON: &[&str] = &[
    "1Sam 13:15",
    "2Sam 18:3",
    "Isa 6:9",
    "Isa 6:10",
    "Isa 11:10",
    "Isa 29:13",
    "Jer 31:32",
    "Amos 7:1",
    "Rom 11:6",
    "1John 5:7",
];

/// Footnotes that give two or three wordings with "or" between them, checked
/// the same way. Elsewhere an "or" is part of a wording.
const EITHER: &[&str] = &[
    "Gen 4:15",
    "Deut 11:30",
    "Judg 6:14",
    "Judg 20:33",
    "1Sam 2:33",
    "2Sam 8:3",
    "1Chr 15:18",
    "2Chr 20:1",
    "Job 30:18",
    "Ps 2:9",
    "Eccl 2:25",
    "Jer 43:13",
    "Ezek 40:37",
    "Joel 2:30",
    "Zech 5:6",
    "Matt 6:1",
];

/// Footnotes that name other texts but say nothing of other wording: a word
/// the Hebrew leaves unsaid, a translation of a name, where a verse begins.
const LEFT_OUT: &[&str] = &["1Sam 13:21", "Luke 23:33", "Eph 5:13"];

/// Footnotes that tell of other wording in a form of their own (where a book
/// ends, which verses some copies lack), or with a remark run into the
/// wording, by their place and first words. Each was checked by hand against
/// the BSB's published USFM. They are given as printed.
const AS_PRINTED: &[(&str, &str)] = &[
    ("Gen 4:24", "Hebrew; LXX can be"),
    ("Gen 10:24", "Hebrew; LXX (see also Luke"),
    ("Gen 30:11", "Alternate MT reading"),
    ("Gen 46:27", "Hebrew; LXX the nine sons"),
    ("Gen 46:27", "Hebrew (see also"),
    ("Exod 22:28", "LXX or speak evil"),
    ("Num 32:3", "Hebrew; see verse 38"),
    ("Judg 18:30", "Some Hebrew and LXX"),
    ("1Sam 13:1", "Or over Israel"),
    ("1Sam 17:4", "Goliath was"),
    ("1Sam 23:11", "Some manuscripts omit"),
    ("2Sam 7:23", "See LXX and 1 Chronicles"),
    ("1Kgs 7:26", "2,000 baths"),
    ("1Kgs 9:18", "Alternate MT reading"),
    ("2Kgs 19:31", "LXX, many Hebrew"),
    ("2Kgs 20:4", "LXX and an alternate"),
    ("1Chr 4:7", "Alternate MT reading"),
    ("1Chr 6:57", "As in the parallel text"),
    ("1Chr 6:67", "As in the parallel text"),
    ("2Chr 3:4", "Some LXX and Syriac"),
    ("Ezra 2:46", "Alternate MT reading"),
    ("Ezra 8:14", "LXX, Syriac, and an alternate"),
    ("Ps 22:15", "MT; or My mouth"),
    ("Ps 145:13", "The final two lines"),
    ("Isa 8:12", "LXX do not be shaken"),
    ("Isa 36:5", "Literally You speak"),
    ("Isa 49:12", "That is, a region"),
    ("Jer 31:38", "Literally Behold"),
    ("Ezek 26:20", "LXX or take"),
    ("Ezek 30:17", "That is, Heliopolis"),
    ("Ezek 42:4", "LXX. The walkway"),
    ("Hos 4:7", "Or they exchanged"),
    ("Matt 27:24", "Literally this blood"),
    ("Mark 3:16", "SBL, NE, and WH"),
    ("Mark 16:8", "Some early manuscripts end"),
    ("Luke 22:20", "Some manuscripts end verse 19"),
    ("Luke 22:44", "Some manuscripts do not include verses 43"),
    ("John 4:9", "Tischendorf does not"),
    ("Rom 14:23", "Some manuscripts place"),
    ("Rom 15:33", "Some manuscripts do not include Amen"),
    ("Rom 16:27", "Some manuscripts place"),
    ("1Cor 14:35", "Some manuscripts place"),
    ("2Cor 6:15", "Scrivener’s TR"),
    ("2Cor 13:14", "Texts vary"),
    ("Phil 1:16", "BYZ and TR reverse"),
    ("1Pet 3:15", "BYZ and TR But sanctify"),
];

/// Footnotes about more verses than the one they are on: the first and last.
const REACHES: &[(&str, u16, u16)] = &[
    ("Mark 16:8", 8, 20),
    ("Luke 22:20", 19, 20),
    ("Luke 22:44", 43, 44),
    ("Rom 16:27", 25, 27),
    ("1Cor 14:35", 34, 35),
    ("Phil 1:16", 16, 17),
];

/// The kind the line has for a footnote given as printed.
const PRINTED: u8 = 3;

/// What the other texts do.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Kind {
    /// They have other words.
    Reads = 0,
    /// They have more words.
    Adds = 1,
    /// They do not have these words.
    Lacks = 2,
}

/// The short names in the footnotes, in plain words, and whether each is an
/// old translation rather than a copy or edition in the Bible's own language.
const WORKS: &[(&str, &str, bool)] = &[
    ("SBL", "the SBL Greek New Testament", false),
    ("NE", "Eberhard Nestle’s Greek New Testament", false),
    ("WH", "Westcott and Hort’s Greek New Testament", false),
    ("NA", "the Nestle-Aland Greek New Testament", false),
    (
        "ECM",
        "the Editio Critica Maior of the Greek New Testament",
        false,
    ),
    ("GOC", "the Greek Orthodox Church’s New Testament", false),
    ("Tischendorf", "Tischendorf’s Greek New Testament", false),
    ("BYZ", "the Byzantine Greek text", false),
    ("TR", "the Greek text behind the KJV", false),
    ("MT", "the standard Hebrew text", false),
    ("Hebrew", "the Hebrew text", false),
    ("DSS", "the Dead Sea Scrolls", false),
    ("SP", "the Samaritan copy of the Law", false),
    ("LXX", "the old Greek translation", true),
    ("Syriac", "the old Syriac translation", true),
    ("Vulgate", "the old Latin translation", true),
    ("Arabic", "the old Arabic translation", true),
    ("Targum Yonaton", "the old Aramaic translation", true),
    ("Aramaic Targum", "the old Aramaic translation", true),
    ("Targum", "the old Aramaic translation", true),
];

/// The short names in a footnote given as printed, each with what it stands
/// for, in the order they come.
fn key(foot: &str) -> Vec<(&'static str, &'static str)> {
    let plain = ["Hebrew", "Syriac", "Arabic", "Tischendorf"];
    let mut at: Vec<(usize, &str, &str)> = Vec::new();
    for (name, says, _) in WORKS.iter().filter(|w| !plain.contains(&w.0)) {
        let whole = |&(i, _): &(usize, &str)| {
            !foot[..i].ends_with(char::is_alphanumeric) && after(&foot[i..], name).is_some()
        };
        let Some((i, _)) = foot.match_indices(name).find(whole) else {
            continue;
        };
        // "Targum Yonaton" is listed before "Targum".
        if !at.iter().any(|w| w.0 == i) {
            at.push((i, name, says));
        }
    }
    at.sort_unstable();
    at.into_iter().map(|(_, n, s)| (n, s)).collect()
}

const HOW_MANY: &[&str] = &[
    "a few late",
    "a few",
    "some early",
    "some",
    "many other",
    "many",
    "most",
    "several",
    "other",
    "one",
    "two",
];

/// One text a footnote names.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Witness {
    /// "some copies of the old Greek translation"
    says: String,
    /// An old translation.
    version: bool,
    /// "Hebrew" or "MT", with no number of copies.
    plain_hebrew: bool,
}

/// `s` without the word `w` at its start, if it starts with that whole word.
fn after<'a>(s: &'a str, w: &str) -> Option<&'a str> {
    let rest = s.strip_prefix(w)?;
    if rest.starts_with(|c: char| c.is_alphanumeric() || c == '-' || c == '’') {
        return None;
    }
    Some(rest.trim_start_matches(' '))
}

/// The text named at the start of `s`, and what follows it.
fn witness(s: &str) -> Option<(Witness, &str)> {
    let mut lower = s.to_string();
    if let Some(c) = lower.get_mut(..1) {
        c.make_ascii_lowercase();
    }
    let many = HOW_MANY.iter().find(|q| after(&lower, q).is_some());
    let rest = many.map_or(s, |q| s[q.len()..].trim_start());
    let work = WORKS.iter().find(|w| after(rest, w.0).is_some());
    let rest = work.map_or(rest, |w| after(rest, w.0).unwrap_or(rest));
    let copies = after(rest, "manuscripts")
        .map(|r| (r, "copies"))
        .or_else(|| after(rest, "manuscript").map(|r| (r, "copy")));
    let (says, rest) = match (many, work, copies) {
        (None, Some(w), None) => (w.1.to_string(), rest),
        (Some(q), Some(w), Some((r, noun))) => (format!("{q} {noun} of {}", w.1), r),
        // "most MT"
        (Some(q), Some(w), None) if w.0 == "MT" => (format!("{q} copies of {}", w.1), rest),
        (Some(q), None, Some((r, noun))) => (format!("{q} {noun}"), r),
        _ => return None,
    };
    let w = Witness {
        says,
        version: work.is_some_and(|w| w.2),
        plain_hebrew: many.is_none() && work.is_some_and(|w| matches!(w.0, "Hebrew" | "MT")),
    };
    Some((w, rest))
}

/// "LXX, Syriac, and Vulgate" at the start of `s`, and what follows it.
fn witnesses(s: &str) -> Option<(Vec<Witness>, &str)> {
    let (first, mut rest) = witness(s)?;
    let mut out = vec![first];
    loop {
        // A name's trailing space is gone, so "NE and" is left as "and".
        let next = [", and ", ", ", "and "]
            .iter()
            .find_map(|j| witness(rest.strip_prefix(j)?));
        let Some((w, r)) = next else {
            return Some((out, rest));
        };
        out.push(w);
        rest = r;
    }
}

fn tidy(s: &str) -> String {
    s.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .replace('ʼ', "’")
}

/// A footnote's words as printed, without its place ("\fr 3:3") and markers.
fn printed(raw: &str) -> String {
    let mut out = String::new();
    for part in raw.split('\\').skip(1) {
        let end = part
            .find(|c: char| !(c.is_ascii_alphanumeric() || c == '+'))
            .unwrap_or(part.len());
        if &part[..end] == "fr" {
            continue;
        }
        let words = &part[end..];
        out.push_str(words.strip_prefix(['*', ' ']).unwrap_or(words));
    }
    tidy(&out)
}

/// Texts that differ from the BSB, and how.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Other {
    kind: Kind,
    who: Vec<Witness>,
    /// The wording, or "" for the whole verse.
    words: String,
}

#[derive(Debug, PartialEq, Eq)]
struct Reading {
    /// The texts the BSB follows here, when the footnote names them.
    follows: Vec<Witness>,
    /// The footnote says "See": the BSB is close to them, not the same.
    near: bool,
    /// The footnote calls the BSB's wording a probable reading.
    likely: bool,
    others: Vec<Other>,
}

/// Why a footnote is not shown.
#[derive(Debug, PartialEq, Eq)]
enum Skip {
    /// It is about something else.
    NotOne,
    /// It names texts that differ, but not in a way this module reads.
    Unread,
}

/// Without the brackets that send the reader elsewhere: "LXX (see also DSS)"
/// is "LXX". Other brackets are part of a wording and stay.
fn without_pointers(s: &str) -> String {
    let mut out = String::new();
    let mut rest = s;
    while let Some(a) = rest.find('(') {
        let Some(z) = rest[a..].find(')').map(|z| a + z + 1) else {
            break;
        };
        let inside = rest[a + 1..z].to_lowercase();
        out.push_str(&rest[..a]);
        if !(inside.starts_with("see") || inside.starts_with("also ")) {
            out.push_str(&rest[a..z]);
        }
        rest = &rest[z..];
    }
    out.push_str(rest);
    tidy(&out)
        .replace(" ;", ";")
        .replace(" .", ".")
        .replace(" ,", ",")
}

/// A part that says nothing about which texts differ.
fn aside(p: &str) -> bool {
    let l = p.to_lowercase();
    let opens = [
        "see also",
        "see verse",
        "cited in",
        "also in",
        "also twice",
        "or ",
        "literally ",
        "that is",
        "similarly",
        "here and",
        "twice in",
        "note that",
    ];
    if opens.iter().any(|o| l.starts_with(o)) {
        return true;
    }
    // "see 1 Chronicles 11:35", "Isaiah 40:3 and Isaiah 61:1".
    let r = if l.starts_with("see ") { &p[4..] } else { p };
    let r = r.split(',').next().unwrap_or(r);
    let r = r.split(" and ").next().unwrap_or(r).trim();
    let Some(at) = r.rfind(' ') else { return false };
    refs::parse_book(&r[..at]).is_some() && r[at..].contains(':') && refs::parse(r).is_some()
}

/// The footnote's parts: split at ";" and at a full stop before a part that
/// names a text or sends the reader elsewhere.
fn parts(s: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for p in s.split("; ") {
        let mut from = 0;
        for (i, _) in p.match_indices(' ') {
            let next = &p[i + 1..];
            let stop = p[..i].ends_with('.') && (witness(next).is_some() || aside(next));
            // A wording's own mark may stand in for the full stop: "yesterday? Cited in".
            let mark = p[..i].ends_with(['?', '!', '’', '”'])
                && (next.starts_with("Cited in ") || next.starts_with("See "));
            if stop || mark {
                out.push(p[from..i].to_string());
                from = i + 1;
            }
        }
        out.push(p[from..].to_string());
    }
    out.iter()
        .map(|p| {
            let p = p.trim();
            if p.ends_with("..") {
                p
            } else {
                p.trim_end_matches(['.', ',', ';'])
            }
            .trim()
            .to_string()
        })
        .filter(|p| !p.is_empty())
        .collect()
}

fn read(printed: &str, verse: u16, runs_on: bool) -> Result<Reading, Skip> {
    let mut out = Reading {
        follows: Vec::new(),
        near: false,
        likely: false,
        others: Vec::new(),
    };
    let mut unread = false;
    let mut named = false;
    for (i, p) in parts(&without_pointers(printed)).iter().enumerate() {
        if i == 0
            && matches!(
                p.as_str(),
                "Probable reading" | "Likely reading of the original Hebrew text"
            )
        {
            out.likely = true;
            continue;
        }
        // "See LXX; Hebrew …": the BSB's wording is near the first.
        let near = p
            .strip_prefix("See ")
            .filter(|_| i == 0)
            .and_then(witnesses)
            .filter(|w| w.1.is_empty());
        if near.is_none() && aside(p) {
            continue;
        }
        let Some((who, rest)) = near.or_else(|| witnesses(p)) else {
            match out.others.last_mut().filter(|_| runs_on) {
                Some(o) => o.words.push_str(&format!("; {p}")),
                None => unread = true,
            }
            continue;
        };
        named = true;
        out.near |= i == 0 && p.starts_with("See ");
        let (mut kind, mut words) = (Kind::Reads, rest);
        for (verb, k) in [
            ("do not include", Kind::Lacks),
            ("does not include", Kind::Lacks),
            ("omit", Kind::Lacks),
            ("omits", Kind::Lacks),
            ("lack", Kind::Lacks),
            ("lacks", Kind::Lacks),
            ("include", Kind::Adds),
            ("includes", Kind::Adds),
            ("read", Kind::Reads),
            ("reads", Kind::Reads),
        ] {
            if let Some(w) = after(rest, verb) {
                (kind, words) = (k, w);
                break;
            }
        }
        if words.is_empty() {
            // A list of texts with no wording: the ones the BSB follows.
            if rest.is_empty() && out.others.is_empty() {
                out.follows.extend(who);
            } else {
                unread = true;
            }
            continue;
        }
        // Words about the footnote's own point, not a wording.
        let about = |w: &str| {
            let opens = [
                "this ",
                "verse ",
                "verses ",
                "do not ",
                "does not ",
                "contain",
                "end ",
                "ends ",
                "place ",
                "places ",
                "move ",
                "reverse ",
                "is ",
                "are ",
                "for Psalm ",
                "addition",
                "texts",
                "or ",
                "and an alternate",
                "and some ",
                "and the parallel",
                "and parallel",
                "and 1 ",
            ];
            w.starts_with([',', '.', ':']) || opens.iter().any(|o| w.starts_with(o))
        };
        if kind == Kind::Lacks && (words == "this verse" || words == format!("verse {verse}")) {
            words = "";
        } else if about(words)
            && (kind == Kind::Reads || words.starts_with(['t', 'v', ',', '.', ':']))
        {
            unread = true;
            continue;
        }
        // What a wording is called or where it stands is not part of it.
        let words = words.trim_start_matches('—');
        let end = [", a variant of ", ", i.e., ", " from verses "]
            .iter()
            .filter_map(|e| words.find(e))
            .min();
        let words = words[..end.unwrap_or(words.len())].to_string();
        out.others.push(Other { kind, who, words });
    }
    // "Hebrew *sons*", with no text set against it, is a literal translation.
    if out.follows.is_empty() && !out.likely {
        out.others
            .retain(|o| !(o.kind == Kind::Reads && o.who.len() == 1 && o.who[0].plain_hebrew));
    }
    if unread && (named || out.likely) && !(out.others.is_empty() && out.follows.is_empty()) {
        return Err(Skip::Unread);
    }
    if unread || out.others.is_empty() {
        return Err(Skip::NotOne);
    }
    Ok(out)
}

/// Where `words` stand in a verse: the last place at or before `at` (where the
/// footnote is), or the only place there is. "Then Jesus said... are doing" is
/// the words from its first part to its last.
fn find(text: &[char], words: &str, at: Option<usize>) -> Option<(usize, usize)> {
    let whole: Vec<&str> = words
        .split("...")
        .map(|w| w.trim().trim_end_matches(['.', ',', ';', ':']))
        .filter(|w| !w.is_empty())
        .collect();
    let places = |w: &str| -> Vec<(usize, usize)> {
        let w: Vec<char> = w.chars().collect();
        (0..=text.len().saturating_sub(w.len()))
            .filter(|&i| {
                let edge = |c: Option<&char>| !c.is_some_and(|c| c.is_alphanumeric());
                text[i..].starts_with(&w)
                    && edge(i.checked_sub(1).and_then(|j| text.get(j)))
                    && edge(text.get(i + w.len()))
            })
            .map(|i| (i, i + w.len()))
            .collect()
    };
    let first = places(whole.first()?);
    let last = places(whole.last()?);
    let one = |ps: &[(usize, usize)]| match at {
        Some(at) => ps.iter().rev().find(|p| p.1 <= at + 1).copied(),
        None if ps.len() == 1 => Some(ps[0]),
        None => None,
    };
    let (a, z) = (one(&first)?, one(&last)?);
    (a.0 < z.1).then_some((a.0, z.1))
}

/// "21 But this kind …", in a footnote on verse 20, as the number of a verse
/// the BSB leaves to the footnote and its words.
fn numbered(words: &str, verse: u16) -> (Option<u16>, &str) {
    match words
        .split_once(' ')
        .map(|(n, rest)| (n.parse::<u16>(), rest))
    {
        Some((Ok(n), rest)) if n == verse + 1 => (Some(n), rest),
        _ => (None, words),
    }
}

/// Verse numbers inside a wording, set apart: "waters. 4 For" in a footnote
/// on verse 3 is "waters. [4] For".
fn set_apart(words: &str, verse: u16) -> String {
    let near = |w: &str| {
        w.parse::<u16>()
            .is_ok_and(|n| n + 1 >= verse && n <= verse + 2)
    };
    let ws: Vec<&str> = words.split(' ').collect();
    let after_stop = |i: usize| i == 0 || ws[i - 1].ends_with(['.', ',', ';', '?', '!', '”']);
    let out: Vec<String> = ws
        .iter()
        .enumerate()
        .map(|(i, w)| {
            if near(w) && after_stop(i) && i + 1 < ws.len() {
                format!("[{w}]")
            } else {
                (*w).to_string()
            }
        })
        .collect();
    out.join(" ")
}

/// The wordings of a footnote that gives more than one.
fn either(words: &str) -> Vec<String> {
    words
        .split(" or ")
        .map(|w| {
            w.trim_start_matches("(literally) ")
                .trim_start_matches("an alternate reading ")
                .trim_end_matches(',')
                .to_string()
        })
        .collect()
}

/// "John 7:53 through John 8:11", the passage some copies do not have.
fn passage(words: &str, vz: &Versification) -> Option<(u32, u32)> {
    let (a, z) = words.split_once(" through ")?;
    let one = |s: &str| refs::resolve(refs::parse(s)?, vz).map(|r| r.0);
    Some((one(a)?, one(z)?))
}

/// The files to write under web/public/data, as (path, bytes).
pub fn build(
    inputs: &Inputs,
    vz: &Versification,
    bsb: &[String],
) -> Result<Vec<(String, Vec<u8>)>, String> {
    let mut notes: BTreeMap<u32, Vec<Value>> = BTreeMap::new();
    let mut lines: BTreeMap<u32, (Value, usize)> = BTreeMap::new();
    let (mut shown, mut whole, mut placed) = (0usize, 0usize, 0usize);
    let mut listed = std::collections::BTreeSet::new();
    for (b, book) in BOOKS.iter().enumerate() {
        let path = inputs.path(SOURCE, book.osis);
        let usfm =
            fs::read_to_string(&path).map_err(|e| format!("reading {}: {e}", path.display()))?;
        for uv in read_usfm(&usfm) {
            let Some(v) = vz.index(b as u8, uv.chapter, uv.verse) else {
                continue;
            };
            let text: Vec<char> = bsb[v as usize].chars().collect();
            for (at, raw) in &uv.notes {
                let foot = printed(raw);
                let place = format!("{} {}:{}", book.osis, uv.chapter, uv.verse);
                if LEFT_OUT.contains(&place.as_str()) {
                    continue;
                }
                let by_hand = AS_PRINTED
                    .iter()
                    .position(|(p, opens)| *p == place && foot.starts_with(opens));
                let r = match by_hand {
                    Some(k) => {
                        listed.insert(k);
                        None
                    }
                    None => match read(&foot, uv.verse, RUNS_ON.contains(&place.as_str())) {
                        Ok(r) => Some(r),
                        Err(Skip::NotOne) => continue,
                        Err(Skip::Unread) => None,
                    },
                };
                let at = same_text(&uv.text, &text).then_some((*at).min(text.len()));
                placed += usize::from(at.is_some());
                shown += 1;
                let Some(r) = r else {
                    whole += 1;
                    let (from, to) = REACHES
                        .iter()
                        .find(|r| r.0 == place)
                        .map_or((uv.verse, uv.verse), |r| (r.1, r.2));
                    for n in from..=to {
                        let w = vz
                            .index(b as u8, uv.chapter, n)
                            .ok_or_else(|| format!("readings: no verse {n} for {place}"))?;
                        lines
                            .entry(w)
                            .or_insert_with(|| (json!([w, PRINTED, 0, ""]), 0))
                            .1 += 1;
                        notes.entry(w).or_default().push(json!({
                            "on": v,
                            "at": at.map(|i| utf16_at(&text, i)),
                            "follows": [],
                            "near": false,
                            "likely": false,
                            "others": [],
                            "foot": foot,
                            "names": key(&foot),
                        }));
                    }
                    continue;
                };
                let mut on = vec![v];
                let mut others = Vec::new();
                for o in &r.others {
                    let (n, words) = numbered(&o.words, uv.verse);
                    // A verse the BSB leaves to this footnote (Matthew 17:21).
                    let own = n.and_then(|n| vz.index(b as u8, uv.chapter, n));
                    if let Some(own) = own.filter(|&w| w != v && bsb[w as usize].is_empty()) {
                        on.push(own);
                    }
                    let mark = (o.kind == Kind::Lacks)
                        .then(|| find(&text, words, at))
                        .flatten()
                        .map(|(a, z)| [utf16_at(&text, a), utf16_at(&text, z)]);
                    let gone = passage(words, vz);
                    if let Some((a, z)) = gone {
                        on.extend(a..=z);
                    }
                    let q = if EITHER.contains(&place.as_str()) {
                        either(words)
                    } else if words.is_empty() || gone.is_some() {
                        Vec::new()
                    } else {
                        vec![set_apart(words, uv.verse)]
                    };
                    let who: Vec<&str> = o.who.iter().map(|w| w.says.as_str()).collect();
                    others.push(json!({ "k": o.kind as u8, "who": who, "q": q, "n": n, "m": mark, "p": gone }));
                }
                let first = &r.others[0];
                let words = numbered(&first.words, uv.verse).1;
                let whole = passage(words, vz).is_some() || EITHER.contains(&place.as_str());
                let short = if words.chars().count() <= MAX_LINE && !whole {
                    words
                } else {
                    ""
                };
                // Who the line names: 0 some copies, 1 an old translation, 2 the
                // Hebrew text, 3 most copies.
                let whom = if first.who.iter().all(|w| w.version) {
                    1
                } else if first.who.iter().any(|w| w.plain_hebrew) {
                    2
                } else {
                    3 * u8::from(first.who.iter().any(|w| w.says.starts_with("most ")))
                };
                let follows: Vec<&str> = r.follows.iter().map(|w| w.says.as_str()).collect();
                on.dedup();
                for &w in &on {
                    lines
                        .entry(w)
                        .or_insert_with(|| {
                            (
                                json!([
                                    w,
                                    first.kind as u8,
                                    whom,
                                    if w == v { json!(short) } else { Value::Null }
                                ]),
                                0,
                            )
                        })
                        .1 += 1;
                    notes.entry(w).or_default().push(json!({
                        "on": v,
                        "at": at.map(|i| utf16_at(&text, i)),
                        "follows": follows,
                        "near": r.near,
                        "likely": r.likely,
                        "others": others,
                        "foot": foot,
                    }));
                }
            }
        }
    }
    if let Some(k) = (0..AS_PRINTED.len()).find(|k| !listed.contains(k)) {
        return Err(format!("readings: no footnote on {} opens {:?}", AS_PRINTED[k].0, AS_PRINTED[k].1));
    }
    eprintln!(
        "readings: {shown} footnotes on {} verses, {placed} with their place in the verse; {whole} given as printed because a part of them is not one this build reads",
        notes.len()
    );
    let rows: Vec<Value> = lines
        .into_values()
        .map(|(mut row, n)| {
            row.as_array_mut().expect("a row").push(json!(n));
            row
        })
        .collect();
    let bytes = |v: &Value| serde_json::to_vec(v).map_err(|e| e.to_string());
    Ok(vec![
        (
            OUT.to_string(),
            bytes(&json!({ "format": 1, "lines": rows }))?,
        ),
        (
            NOTES.to_string(),
            bytes(&json!({ "format": 1, "notes": notes }))?,
        ),
    ])
}

/// Checks for `atlas verify`, as (passed, what was checked).
pub fn verify(d: &Loaded) -> Result<Vec<(bool, String)>, String> {
    let load = |rel: &str| -> Result<Value, String> {
        let path = d.dir.join(rel);
        let text =
            fs::read_to_string(&path).map_err(|e| format!("reading {}: {e}", path.display()))?;
        serde_json::from_str(&text).map_err(|e| format!("parsing {}: {e}", path.display()))
    };
    let (lines, notes) = (load(OUT)?, load(NOTES)?);
    let lines = lines["lines"]
        .as_array()
        .ok_or("readings.json has no lines")?;
    let notes = notes["notes"]
        .as_object()
        .ok_or("readings/notes.json has no notes")?;
    // Every wording shown is in its footnote, and every line has its notes.
    // A footnote given as printed has no wording taken from it, only its key.
    let sound = notes
        .values()
        .flat_map(|n| n.as_array().into_iter().flatten())
        .all(|n| {
            let foot = n["foot"].as_str().unwrap_or("");
            let named = n["names"].as_array().is_some_and(|ks| {
                !foot.is_empty() && ks.iter().all(|k| k[0].as_str().is_some_and(|k| foot.contains(k)))
            });
            n["others"].as_array().is_some_and(|os| {
                os.is_empty() == named
                    && os.iter().all(|o| {
                        let qs = o["q"].as_array().map_or(&[][..], Vec::as_slice);
                        qs.iter().all(|q| {
                            foot.contains(&q.as_str().unwrap_or("?").replace(['[', ']'], ""))
                        }) && o["who"].as_array().is_some_and(|w| !w.is_empty())
                    })
            })
        });
    let matched = lines.len() == notes.len()
        && lines.iter().all(|l| {
            let v = l[0].as_u64().unwrap_or(u64::MAX);
            v < u64::from(d.vz.verse_count())
                && notes
                    .get(&v.to_string())
                    .and_then(Value::as_array)
                    .map(Vec::len)
                    == l[4].as_u64().map(|n| n as usize)
        });
    let has = |r: &str, kind: u64, who: &str, words: &str| -> Result<bool, String> {
        let (v, _) = d.resolve(r)?;
        Ok(notes
            .get(&v.to_string())
            .and_then(Value::as_array)
            .is_some_and(|ns| {
                ns.iter()
                    .flat_map(|n| n["others"].as_array().into_iter().flatten())
                    .any(|o| {
                        o["k"].as_u64() == Some(kind)
                            && o["who"]
                                .as_array()
                                .is_some_and(|w| w.iter().any(|w| w.as_str() == Some(who)))
                            && o["q"].as_array().is_some_and(|q| {
                                q.iter()
                                    .any(|q| q.as_str().is_some_and(|q| q.contains(words)))
                            })
                    })
            }))
    };
    let printed = |r: &str, opens: &str| -> Result<bool, String> {
        let (v, _) = d.resolve(r)?;
        Ok(notes.get(&v.to_string()).and_then(Value::as_array).is_some_and(|ns| {
            ns.iter().any(|n| {
                n["others"].as_array().is_some_and(Vec::is_empty)
                    && n["foot"].as_str().is_some_and(|f| f.starts_with(opens))
            })
        }))
    };
    let kjv = "the Greek text behind the KJV";
    let hebrew = "the Hebrew text";
    Ok(vec![
        (
            (700..1100).contains(&lines.len()),
            format!("readings on {} verses", lines.len()),
        ),
        (
            sound,
            "every other wording is in the BSB footnote it comes from".to_string(),
        ),
        (
            matched,
            "every line about two readings has its notes".to_string(),
        ),
        (
            has("Matt 5:22", 1, kjv, "without cause")?,
            "Matthew 5:22: the KJV's Greek adds “without cause”".to_string(),
        ),
        (
            has(
                "Acts 8:37",
                1,
                kjv,
                "I believe that Jesus Christ is the Son of God",
            )?,
            "Acts 8:37 is shown from the footnote on 8:36".to_string(),
        ),
        (
            has("Rev 13:18", 0, "some copies", "616")?,
            "Revelation 13:18: some copies read 616".to_string(),
        ),
        (
            has("Isa 19:13", 0, hebrew, "Noph")?,
            "Isaiah 19:13: the Hebrew reads Noph".to_string(),
        ),
        (
            !has("1Chr 1:41", 0, hebrew, "sons")?,
            "a literal translation is not called another reading".to_string(),
        ),
        (
            printed("Mark 16:8", "Some early manuscripts end")?
                && printed("Mark 16:20", "Some early manuscripts end")?,
            "Mark 16:8 to 20 give the footnote on the end of Mark as printed".to_string(),
        ),
        (
            printed("Luke 22:43", "Some manuscripts do not include verses 43")?,
            "Luke 22:43 gives the footnote on verses 43 and 44 as printed".to_string(),
        ),
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn note(raw: &str) -> Result<Reading, Skip> {
        read(&printed(raw), 47, false)
    }

    fn says(w: &[Witness]) -> Vec<&str> {
        w.iter().map(|w| w.says.as_str()).collect()
    }

    #[test]
    fn a_text_it_follows_and_one_that_differs() {
        let r =
            note(r"+ \fr 22:16 \ft DSS, LXX, Vulgate, and Syriac; most MT manuscripts like a lion")
                .unwrap();
        assert_eq!(
            says(&r.follows),
            [
                "the Dead Sea Scrolls",
                "the old Greek translation",
                "the old Latin translation",
                "the old Syriac translation"
            ]
        );
        assert_eq!(
            says(&r.others[0].who),
            ["most copies of the standard Hebrew text"]
        );
        assert_eq!(
            (r.others[0].kind, r.others[0].words.as_str()),
            (Kind::Reads, "like a lion")
        );
    }

    #[test]
    fn words_added_and_left_out() {
        let r = note(r"+ \fr 5:22 \ft BYZ and TR include without cause\ft .").unwrap();
        assert_eq!(
            (r.others[0].kind, r.others[0].words.as_str()),
            (Kind::Adds, "without cause")
        );
        let r = note(r"+ \fr 5:2 \ft NE and WH do not include watching over them\ft .").unwrap();
        assert_eq!(r.others[0].kind, Kind::Lacks);
        let r = note(r"+ \fr 12:47 \ft WH does not include verse 47.").unwrap();
        assert_eq!(
            (r.others[0].kind, r.others[0].words.as_str()),
            (Kind::Lacks, "")
        );
    }

    #[test]
    fn a_literal_translation_is_not_a_reading() {
        assert_eq!(note(r"+ \fr 1:41 \ft Hebrew sons"), Err(Skip::NotOne));
        assert_eq!(
            note(r"+ \fr 3:3 \ft \+xt Isaiah 40:3\+xt* (see also LXX)"),
            Err(Skip::NotOne)
        );
        let r = note(r"+ \fr 1:1 \ft Hebrew sons\ft ; LXX children").unwrap();
        assert_eq!(r.others.len(), 1);
        assert_eq!(r.others[0].words, "children");
    }

    #[test]
    fn a_part_it_does_not_know_leaves_the_footnote_out() {
        assert_eq!(
            note(r"+ \fr 1:1 \ft TR him; an old bookmark her"),
            Err(Skip::Unread)
        );
        let runs = r"+ \fr 11:6 \ft TR include If it is by works; it is not by grace.";
        assert_eq!(note(runs), Err(Skip::Unread));
        assert_eq!(
            read(&printed(runs), 6, true).unwrap().others[0].words,
            "If it is by works; it is not by grace"
        );
        assert_eq!(
            note(r"+ \fr 1:16 \ft BYZ and TR reverse the order of verses 16 and 17."),
            Err(Skip::NotOne)
        );
        assert_eq!(
            note(r"+ \fr 8:36 \ft A satrap was a Persian official."),
            Err(Skip::NotOne)
        );
    }

    #[test]
    fn the_footnote_as_printed() {
        let p = printed(
            r"+ \fr 17:20 \ft BYZ and TR include 21 But this kind; see \+xt Mark 9:29\+xt*.",
        );
        assert_eq!(p, "BYZ and TR include 21 But this kind; see Mark 9:29.");
        assert_eq!(
            read(&p, 20, false).unwrap().others[0].words,
            "21 But this kind"
        );
        assert_eq!(
            numbered("21 But this kind", 20),
            (Some(21), "But this kind")
        );
        assert_eq!(numbered("21 But this kind", 30), (None, "21 But this kind"));
    }

    #[test]
    fn a_key_to_the_short_names() {
        assert_eq!(
            key("Some TRUE copies; TR and LXX, see Targum Yonaton; LXX"),
            [
                ("TR", "the Greek text behind the KJV"),
                ("LXX", "the old Greek translation"),
                ("Targum Yonaton", "the old Aramaic translation"),
            ]
        );
    }

    #[test]
    fn verse_numbers_in_a_wording_are_set_apart() {
        assert_eq!(
            set_apart("the waters. 4 For from time to time", 3),
            "the waters. [4] For from time to time"
        );
        assert_eq!(
            set_apart("When he was 13 years old", 12),
            "When he was 13 years old"
        );
        assert_eq!(
            either("apart from me or more than I"),
            ["apart from me", "more than I"]
        );
    }

    #[test]
    fn finds_words_before_the_footnote() {
        let t: Vec<char> = "the king and the king went".chars().collect();
        assert_eq!(find(&t, "the king", Some(8)), Some((0, 8)));
        assert_eq!(find(&t, "the king", None), None);
        assert_eq!(find(&t, "the... went.", Some(26)), Some((13, 26)));
    }
}
