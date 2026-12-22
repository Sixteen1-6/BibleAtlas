//! `atlas verify`: check the built data against its own manifest and
//! against facts that are known independently of this project.

use crate::loaded::Loaded;
use crate::sources::sha256_bytes;
use atlas_core::{Adjacency, BOOKS};
use std::fs;
use std::path::Path;

struct Report {
    passed: usize,
    failed: Vec<String>,
}

impl Report {
    fn check(&mut self, ok: bool, what: impl Into<String>) {
        if ok {
            self.passed += 1;
        } else {
            self.failed.push(what.into());
        }
    }
}

/// Keep only Hebrew consonants (drops vowel points and cantillation marks).
fn consonants(s: &str) -> String {
    s.chars().filter(|c| ('\u{05D0}'..='\u{05EA}').contains(c)).collect()
}

/// Lowercase Greek with accents and breathings removed.
fn bare_greek(s: &str) -> String {
    s.chars()
        .filter_map(|c| {
            let base = match c {
                'ά' | 'ὰ' | 'ἀ' | 'ἁ' | 'ἄ' | 'ἅ' | 'ἂ' | 'ἃ' | 'ᾶ' | 'ἆ' | 'ἇ' | 'Ἀ' | 'Ἁ' | 'Α' => 'α',
                'έ' | 'ὲ' | 'ἐ' | 'ἑ' | 'ἔ' | 'ἕ' | 'Ἐ' | 'Ἑ' | 'Ε' => 'ε',
                'ή' | 'ὴ' | 'ἠ' | 'ἡ' | 'ἤ' | 'ἥ' | 'ῆ' | 'ἦ' | 'ἧ' | 'Ἠ' | 'Ἡ' | 'Η' => 'η',
                'ί' | 'ὶ' | 'ἰ' | 'ἱ' | 'ἴ' | 'ἵ' | 'ῖ' | 'ἶ' | 'ἷ' | 'ϊ' | 'Ἰ' | 'Ἱ' | 'Ι' => 'ι',
                'ό' | 'ὸ' | 'ὀ' | 'ὁ' | 'ὄ' | 'ὅ' | 'Ὀ' | 'Ὁ' | 'Ο' => 'ο',
                'ύ' | 'ὺ' | 'ὐ' | 'ὑ' | 'ὔ' | 'ὕ' | 'ῦ' | 'ὖ' | 'ὗ' | 'ϋ' | 'Ὑ' | 'Υ' => 'υ',
                'ώ' | 'ὼ' | 'ὠ' | 'ὡ' | 'ὤ' | 'ὥ' | 'ῶ' | 'ὦ' | 'ὧ' | 'Ὠ' | 'Ὡ' | 'Ω' => 'ω',
                c if ('α'..='ω').contains(&c) => c,
                c if ('Α'..='Ω').contains(&c) => char::from_u32(c as u32 + 32).unwrap_or(c),
                _ => return None,
            };
            Some(base)
        })
        .collect()
}

/// `root` is the repository, for the config files some checks read.
pub fn run(root: &Path, out: &Path) -> Result<(), String> {
    let d = Loaded::open(out)?;
    let mut r = Report { passed: 0, failed: Vec::new() };

    // 1. Every output file matches the checksum recorded in files.json.
    for (rel, f) in d.meta["files"].as_object().ok_or("files.json has no files")? {
        let bytes = fs::read(out.join(rel)).map_err(|e| format!("{rel}: {e}"))?;
        r.check(f["sha256"].as_str() == Some(&sha256_bytes(&bytes)), format!("{rel} checksum"));
    }

    // 2. Structure.
    let n = d.vz.verse_count();
    r.check(n == 31_102, format!("verse count is {n}, expected 31,102 (BSB)"));
    let plain = fs::read_to_string(out.join("bsb.txt")).map_err(|e| format!("bsb.txt: {e}"))?;
    r.check(plain.lines().count() == n as usize, "search text has one line per verse");
    r.check(d.vz.chapter_count() == 1_189, format!("chapter count is {}, expected 1,189", d.vz.chapter_count()));
    for (ok, what) in crate::extra_notes::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_voices::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_customs::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::poetry_lines::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::layers_index::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::shards::verify(&d)? { r.check(ok, what); }
    r.check(d.graph.validate().is_ok(), format!("cross-reference CSR: {:?}", d.graph.validate()));
    r.check(d.graph.edge_count() > 330_000, format!("only {} cross-references", d.graph.edge_count()));
    for (ok, what) in crate::extra_hard_verses::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_figures::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_structure::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_patterns::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_prophecies::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_grammar::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::world::verify(&d)? { r.check(ok, what); }
    let c = d.container();
    let l_off = c.u32s("l_off").map_err(|e| format!("{e:?}"))?;
    let l_verse = c.u32s("l_verse").map_err(|e| format!("{e:?}"))?;
    let l_pos = c.u16s("l_pos").map_err(|e| format!("{e:?}"))?;
    let counts: Vec<u64> = d.lemmas["count"].as_array().unwrap().iter().map(|x| x.as_u64().unwrap()).collect();
    r.check(l_off.len() == counts.len() + 1, "root offsets match root table");
    r.check(l_off.windows(2).zip(&counts).all(|(w, &c)| (w[1] - w[0]) as u64 == c), "root postings match root counts");
    r.check(l_verse.iter().all(|&v| v < n), "every root posting points at a real verse");
    let rank = c.f32s("v_rank").map_err(|e| format!("{e:?}"))?;
    r.check(rank.len() == n as usize && rank.iter().all(|x| x.is_finite() && *x >= 0.0 && *x <= 1.0), "PageRank in [0, 1]");
    for (ok, what) in crate::extra_quotes::verify(&d)? { r.check(ok, what); }

    // 3. Every posting lands on a word that really has that root.
    let mut bad = 0;
    let step = (l_verse.len() / 4000).max(1);
    for i in (0..l_verse.len()).step_by(step) {
        let lemma = l_off.partition_point(|&o| o as usize <= i) - 1;
        let verse = d.verse(l_verse[i])?;
        if verse[1][l_pos[i] as usize][3].as_i64() != Some(lemma as i64) {
            bad += 1;
        }
    }
    r.check(bad == 0, format!("{bad} sampled root postings point at the wrong word"));
    for (ok, what) in crate::extra_wordplay::verify(&d)? { r.check(ok, what); }

    // Themes: ids pinned, groups and levels, readable sizes, the word senses
    // left out stay out, the verses they are about stay in, coverage, the
    // themes they are often linked with, the links rule's pins, and related
    // words checked against config/theme-related.json and the word families.
    for (ok, what) in crate::themes::verify(&d, root)? { r.check(ok, what); }

    // 4. Facts known independently of this project.
    let gen11 = d.verse(d.resolve("Gen 1:1")?.0)?;
    r.check(gen11[0].as_str().unwrap_or("").starts_with("In the beginning God created"), "Genesis 1:1 English");
    r.check(consonants(gen11[1][0][0].as_str().unwrap_or("")) == "בראשית", "Genesis 1:1 begins בראשית");
    r.check(gen11[1].as_array().map(|a| a.len()) == Some(7), "Genesis 1:1 has 7 Hebrew words");
    let jn = d.verse(d.resolve("John 3:16")?.0)?;
    r.check(bare_greek(jn[1][0][0].as_str().unwrap_or("")) == "ουτως", "John 3:16 begins Οὕτως");
    let jn1 = d.verse(d.resolve("John 1:1")?.0)?;
    let logos = d.lemma_index("G3056").ok_or("no root G3056 (logos)")?;
    r.check(jn1[1].as_array().unwrap().iter().filter(|w| w[3].as_i64() == Some(logos as i64)).count() == 3, "John 1:1 uses λόγος three times");
    let dan = d.verse(d.resolve("Dan 2:5")?.0)?;
    r.check(dan[1].as_array().unwrap().iter().all(|w| w[5].as_u64().unwrap_or(0) & 1 == 1), "Daniel 2:5 is Aramaic");
    let dan1 = d.verse(d.resolve("Dan 1:1")?.0)?;
    r.check(dan1[1].as_array().unwrap().iter().all(|w| w[5].as_u64().unwrap_or(0) & 1 == 0), "Daniel 1:1 is Hebrew");
    for (ok, what) in crate::eras::verify(&d)? { r.check(ok, what); }
    for (b, bk) in BOOKS.iter().enumerate() {
        let first = d.verse(d.vz.book_start(b as u8))?;
        let any = first[1].as_array().map(|a| !a.is_empty()).unwrap_or(false);
        r.check(any, format!("{} 1:1 has original-language words", bk.name));
    }
    for (ok, what) in crate::extra_real_map::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_people::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_journeys::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_readings::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_nouns::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::tours::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_peshitta::verify(&d)? { r.check(ok, what); }
    // Split points where NRSV and KJV numbering differ: the Greek must sit
    // under the English verse that translates it.
    let grace = d.lemma_index("G5485").ok_or("no root G5485 (grace)")?;
    let c1314 = d.verse(d.resolve("2 Cor 13:14")?.0)?;
    r.check(c1314[1].as_array().unwrap().iter().any(|w| w[3].as_i64() == Some(grace as i64)), "2 Corinthians 13:14 contains χάρις");
    let c1313 = d.verse(d.resolve("2 Cor 13:13")?.0)?;
    r.check(!c1313[1].as_array().unwrap().iter().any(|w| w[3].as_i64() == Some(grace as i64)), "2 Corinthians 13:13 does not contain χάρις");
    let empty = (0..n).filter(|&v| d.verse(v).map(|x| x[1].as_array().is_none_or(|a| a.is_empty())).unwrap_or(true)).count();
    r.check(empty == 0, format!("{empty} verses have no original-language words"));
    for (ok, what) in crate::extra_parallels::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_aramaic::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::shelf::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::layers::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::extra_dictionary::verify(&d)? { r.check(ok, what); }
    let elohim = d.lemma_index("H0430G").ok_or("no root H0430G (Elohim)")?;
    r.check(counts[elohim] > 2_000, format!("אֱלֹהִים occurs {} times", counts[elohim]));
    let (src, _) = d.resolve("Gen 1:1")?;
    r.check(d.graph.out(src).len() >= 10, "Genesis 1:1 has at least 10 cross-references");
    for (ok, what) in crate::ask::verify(&d)? { r.check(ok, what); }
    for (ok, what) in crate::naves::verify(&d, root)? { r.check(ok, what); }

    // Word alignment: the English word and the original word it translates
    // share a group: John 3:16 "loved" (4th English word) is ἠγάπησεν (3rd
    // Greek word); Isaiah 5:30 "sea" (14th) is יָם (6th Hebrew word).
    let group = |verse: &serde_json::Value, word: usize| -> Option<i64> {
        let w = &verse[2]["w"][word];
        w.as_i64().or_else(|| w[0][2].as_i64())
    };
    r.check(jn[2]["e"][3].as_i64().is_some_and(|g| g >= 0) && jn[2]["e"][3].as_i64() == group(&jn, 2), "John 3:16 \"loved\" is aligned to ἠγάπησεν");
    let isa = d.verse(d.resolve("Isa 5:30")?.0)?;
    r.check(isa[2]["e"][13].as_i64().is_some_and(|g| g >= 0) && isa[2]["e"][13].as_i64() == group(&isa, 5), "Isaiah 5:30 \"sea\" is aligned to יָם");
    // Links that name English positions of an older BSB revision are left
    // out, not shown a word off: δόξαν "glory" never lands on "and" in
    // Revelation 5:12, nor שֹׁפֵט "Judge" on "of all" in Genesis 18:25, nor
    // חַנּוּן "gracious" on "slow" or אַף "anger" on "abounding" in Exodus 34:6
    // (where commas moved the ids), nor the trumpets on "ark" or the ark on
    // "Obed-edom" in 1 Chronicles 15:24.
    let aligned_to = |verse: &str, key: &str| -> Result<Vec<String>, String> {
        let lemma = d.lemma_index(key).ok_or(format!("no root {key}"))?;
        let x = d.verse(d.resolve(verse)?.0)?;
        let mut groups: Vec<i64> = Vec::new();
        for (i, w) in x[1].as_array().into_iter().flatten().enumerate() {
            if w[3].as_i64() == Some(lemma as i64) {
                let g = &x[2]["w"][i];
                groups.extend(g.as_i64().into_iter().chain(g.as_array().into_iter().flatten().filter_map(|p| p[2].as_i64())).filter(|&g| g >= 0));
            }
        }
        let english = crate::align::english_words(x[0].as_str().unwrap_or(""));
        Ok(english.iter().enumerate().filter(|(k, _)| x[2]["e"][*k].as_i64().is_some_and(|g| groups.contains(&g))).map(|(_, w)| w.to_lowercase()).collect())
    };
    for (verse, key, wrong) in [
        ("Rev 5:12", "G1391", &["and"][..]),
        ("Gen 18:25", "H8199", &["of", "all"]),
        ("Exod 34:6", "H2587", &["slow"]),
        ("Exod 34:6", "H0639G", &["abounding"]),
        ("1 Chr 15:24", "H2689", &["ark", "of"]),
        ("1 Chr 15:24", "H0727", &["obed-edom"]),
    ] {
        let shown = aligned_to(verse, key)?;
        r.check(!shown.iter().any(|w| wrong.contains(&w.as_str())), format!("{verse}: {key} is not aligned to any of {wrong:?} (aligned to {shown:?})"));
    }
    // ... while a link whose article fits a "the" a few words back better
    // than its noun fits its own word stays: both of Daniel 12:5's שְׂפַת "bank".
    let banks = aligned_to("Dan 12:5", "H8193J")?;
    r.check(banks.iter().filter(|w| *w == "bank").count() == 2, format!("Daniel 12:5: H8193J is aligned to both \"bank\"s (aligned to {banks:?})"));
    let aligned = (0..n).filter(|&v| d.verse(v).map(|x| x[2].is_object()).unwrap_or(false)).count();
    r.check(aligned > 30_000, format!("only {aligned} verses have a word alignment"));

    // 5. The path engine finds a route between distant books.
    let adj = Adjacency::from_graph(&d.graph);
    let (a, _) = d.resolve("Gen 3:15")?;
    let (b, _) = d.resolve("Rev 12:9")?;
    let path = adj.shortest_path(a, b, 1);
    r.check(path.as_ref().is_some_and(|p| p.verses.len() <= 6), format!("Gen 3:15 to Rev 12:9 path: {:?}", path.map(|p| p.verses.len())));

    // 6. Septuagint word bridges (lxx.json): a well-formed table, pairs that
    // Abbott-Smith's notes are known to give, pairs they must not give (words
    // of a phrase, a look-alike spelling), and how many links between the
    // testaments they explain under the app's rule: base-text words, each
    // Strong's number used fewer than 1,500 times in all its senses.
    let lxx: serde_json::Value = serde_json::from_str(&fs::read_to_string(out.join("lxx.json")).map_err(|e| format!("lxx.json: {e}"))?).map_err(|e| format!("lxx.json: {e}"))?;
    let column = |k: &str| -> Vec<u32> { lxx[k].as_array().into_iter().flatten().filter_map(|x| x.as_u64()).map(|x| x as u32).collect() };
    let (greek, offsets, hebrew) = (column("greek"), column("offsets"), column("hebrew"));
    let langs: Vec<char> = d.lemmas["lang"].as_str().unwrap_or("").chars().collect();
    r.check(
        offsets.len() == greek.len() + 1 && offsets.first() == Some(&0) && offsets.last() == Some(&(hebrew.len() as u32)) && offsets.windows(2).all(|w| w[0] < w[1]) && greek.windows(2).all(|w| w[0] < w[1]),
        "lxx.json is a sorted table with one row per Greek root",
    );
    r.check(greek.iter().all(|&g| langs.get(g as usize) == Some(&'G')) && hebrew.iter().all(|&h| matches!(langs.get(h as usize), Some('H' | 'A'))), "lxx.json pairs Greek roots with Hebrew or Aramaic roots");
    let mut pairs = std::collections::HashSet::new();
    for (i, &g) in greek.iter().enumerate() {
        for &h in hebrew.get(offsets[i] as usize..offsets.get(i + 1).copied().unwrap_or(0) as usize).unwrap_or(&[]) {
            pairs.insert((g, h));
        }
    }
    // Strong's number without STEPBible's sub-entry letter (H1350A is H1350;
    // the extended G20286 is a number of its own).
    fn number(key: &str) -> &str {
        match key.as_bytes().get(5) {
            Some(b) if b.is_ascii_digit() => key,
            _ => key.get(..5).unwrap_or(key),
        }
    }
    let keys: Vec<&str> = d.lemmas["key"].as_array().into_iter().flatten().map(|k| k.as_str().unwrap_or("")).collect();
    let roots_of = |num: &str| -> Vec<u32> { keys.iter().enumerate().filter(|(_, k)| number(k) == num).map(|(i, _)| i as u32).collect() };
    let linked = |g: &str, h: &str| -> bool {
        let hs = roots_of(h);
        roots_of(g).iter().any(|gi| hs.iter().any(|hi| pairs.contains(&(*gi, *hi))))
    };
    for (g, h) in [
        ("G3468", "H2250"),
        ("G3933", "H5959"),
        ("G3933", "H1330"),
        ("G2435", "H3727"),
        ("G5547", "H4899"),
        ("G3957", "H6453"),
        ("G0025", "H0157"),
        ("G4139", "H7453"),
        ("G0266", "H5771"),
        ("G1242", "H1285"),
        ("G3841", "H7706"),
    ] {
        r.check(linked(g, h), format!("Septuagint bridge {g} to {h}"));
    }
    // σκολιός and (דֶּרֶךְ עָקַשׁ), ἀνεξιχνίαστος and (חֵקֶר אַיִן),
    // ἱεράτευμα and (כֹּהֵן מַמְלָכָה): words of a phrase. παντοκράτωρ and
    // שָׂדֶה 'field': the letters of שַׁדַּי 'Almighty' only.
    for (g, h) in [("G4646", "H1870"), ("G0421", "H2714"), ("G2406", "H4467"), ("G3841", "H7704")] {
        r.check(!linked(g, h), format!("no Septuagint bridge {g} to {h}"));
    }
    r.check(greek.len() >= 2_000, format!("{} Greek roots have a Septuagint bridge, expected 2,000 or more", greek.len()));
    let mut total: std::collections::HashMap<&str, u64> = std::collections::HashMap::new();
    for (k, &c) in keys.iter().zip(&counts) {
        *total.entry(number(k)).or_default() += c;
    }
    let rare: Vec<bool> = keys.iter().map(|k| total[number(k)] < 1_500).collect();
    let ot: Vec<bool> = (0..n).map(|v| d.vz.locate(v).is_some_and(|(b, _, _)| BOOKS[b as usize].testament == atlas_core::canon::Testament::Old)).collect();
    let roots: Vec<Vec<u32>> = (0..n)
        .map(|v| {
            let row = d.verse(v).unwrap_or_default();
            let base_text = row[1].as_array().into_iter().flatten().filter(|w| w[5].as_u64().unwrap_or(0) & u64::from(crate::build::FLAG_OTHER_EDITIONS) == 0);
            base_text.filter_map(|w| w[3].as_u64()).map(|x| x as u32).filter(|&x| rare.get(x as usize) == Some(&true)).collect()
        })
        .collect();
    let (mut across, mut bridged) = (0usize, 0usize);
    for s in 0..n {
        for e in d.graph.out(s) {
            let t = d.graph.dst[e];
            if d.graph.votes[e] < 8 || ot[s as usize] == ot[t as usize] {
                continue;
            }
            let (o, nt) = if ot[s as usize] { (s, t) } else { (t, s) };
            across += 1;
            bridged += roots[nt as usize].iter().any(|&g| roots[o as usize].iter().any(|&h| pairs.contains(&(g, h)))) as usize;
        }
    }
    r.check(bridged * 10 >= across * 3, format!("{bridged} of {across} links between the testaments with 8+ votes have a word bridge, expected 30% or more"));
    eprintln!("Septuagint bridges: {} Greek roots, {} pairs; {bridged} of {across} links between the testaments with 8+ votes ({:.1}%)", greek.len(), hebrew.len(), 100.0 * bridged as f64 / across.max(1) as f64);

    // 7. Manuscript notes: the app says Nestle-Aland prints a word in double
    // brackets when STEPBible does not class it as Ancient (no N outside the
    // brackets of its type) and lists the 27th edition. Those words must all
    // be in Mark 16:8-20 (with the shorter ending) or John 7:53-8:11.
    let passages = [(d.resolve("Mark 16:8")?.0, d.resolve("Mark 16:20")?.0), (d.resolve("John 7:53")?.0, d.resolve("John 8:11")?.0)];
    let (mut double_bracketed, mut elsewhere) = (0usize, Vec::new());
    for v in d.resolve("Matt 1:1")?.0..n {
        for w in d.verse(v)?[1].as_array().into_iter().flatten() {
            let (Some(kind), Some(editions)) = (w[6]["k"].as_str(), w[6]["e"].as_str()) else { continue };
            let mut depth = 0i32;
            let ancient = kind.chars().any(|c| {
                depth += i32::from(c == '(') - i32::from(c == ')');
                depth == 0 && c.eq_ignore_ascii_case(&'N')
            });
            if ancient || !editions.split('+').any(|e| e.trim() == "NA27") {
                continue;
            }
            if passages.iter().any(|&(a, b)| (a..=b).contains(&v)) {
                double_bracketed += 1;
            } else {
                elsewhere.push(d.label(v));
            }
        }
    }
    r.check(double_bracketed >= 300 && elsewhere.is_empty(), format!("{double_bracketed} words Nestle-Aland prints in double brackets; outside Mark 16:8-20 and John 7:53-8:11: {elsewhere:?}"));

    eprintln!("{} checks passed", r.passed);
    if r.failed.is_empty() {
        Ok(())
    } else {
        for f in &r.failed {
            eprintln!("FAILED: {f}");
        }
        Err(format!("{} check(s) failed", r.failed.len()))
    }
}
