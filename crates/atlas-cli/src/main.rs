//! `atlas` - build, verify and query the Bible Atlas data.
//!
//!   atlas fetch                download the pinned source files (git required)
//!   atlas build                raw sources -> web/public/data
//!   atlas verify               check the built data
//!   atlas query xref John 3:16
//!   atlas query path "Gen 3:15" "Rev 12:9"
//!   atlas query near "Isa 53:5"
//!   atlas query word G0026
//!   atlas themes-review --group nature    review sheet: each theme's words, leave-outs and samples
//!
//! Options: --raw <dir> (default data/raw), --out <dir> (default web/public/data)

mod align;
mod ask;
mod build;
mod english;
mod eras;
mod extra_aramaic;
mod extra_dictionary;
mod extra_parallels;
mod extra_people;
mod extra_nouns;
mod tours;
mod extra_peshitta;
mod extra_quotes;
mod extra_readings;
mod extra_journeys;
mod extra_real_map;
mod family;
mod fetch;
mod layers;
mod layers_index;
mod extra_notes;
mod extra_voices;
mod lexhtml;
mod extra_wordplay;
mod loaded;
mod packed;
mod shards;
mod extra_hard_verses;
mod extra_figures;
mod extra_customs;
mod extra_structure;
mod extra_patterns;
mod extra_prophecies;
mod extra_grammar;
mod lxx;
mod naves;
mod parse;
mod poetry;
mod poetry_lines;
mod query;
mod extra_translations;
mod shelf;
mod sources;
mod themes;
mod themes_review;
mod verify;
mod world;

use std::path::PathBuf;

/// The workspace root is the nearest ancestor containing sources.json.
fn find_root() -> Result<PathBuf, String> {
    let mut dir = std::env::current_dir().map_err(|e| e.to_string())?;
    loop {
        if dir.join("sources.json").exists() {
            return Ok(dir);
        }
        if !dir.pop() {
            return Err("run atlas from inside the bible-atlas repository (no sources.json found)".into());
        }
    }
}

fn take_opt(args: &mut Vec<String>, name: &str) -> Option<String> {
    let i = args.iter().position(|a| a == name)?;
    if i + 1 >= args.len() {
        return None;
    }
    let v = args.remove(i + 1);
    args.remove(i);
    Some(v)
}

fn main() {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let result = (|| -> Result<(), String> {
        let root = find_root()?;
        let raw = take_opt(&mut args, "--raw").map(PathBuf::from).unwrap_or_else(|| root.join("data/raw"));
        let out = take_opt(&mut args, "--out").map(PathBuf::from).unwrap_or_else(|| root.join("web/public/data"));
        match args.first().map(String::as_str) {
            Some("fetch") => fetch::run(&root, &raw),
            Some("build") => build::run(&root, &raw, &out),
            Some("verify") => verify::run(&root, &out),
            Some("query") => query::run(&out, &args[1..]),
            Some("themes-review") => themes_review::run(&out, &args[1..]),
            _ => Err("usage: atlas <fetch|build|verify|query|themes-review> [--raw DIR] [--out DIR]".into()),
        }
    })();
    if let Err(e) = result {
        eprintln!("error: {e}");
        std::process::exit(1);
    }
}
