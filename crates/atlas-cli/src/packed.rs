//! `atlas.bin` cut into the three parts a page needs at different times, each
//! packed so that gzip (which GitHub Pages applies) shrinks it further:
//!
//! - `start.bin`: verses, links and book ribbons, for the first screen;
//! - `roots.bin`: where every Hebrew, Aramaic and Greek root stands, for word
//!   studies and themes;
//! - `english.bin`: where every English word stands, for search.
//!
//! A packed part is an `.atlas` container (see `atlas-core/src/container.rs`)
//! with the magic `ATLP`. Its header, offsets and length are the container's
//! own; the last field of each section's record, zero in a container, says how
//! the section's bytes are stored: 1, the first byte of every number, then the
//! second byte of every number, and so on; 2, the same, of each number's
//! difference from the one before it. Undoing that in place gives back a plain
//! container, which the page's typed arrays and the engine read as they are.

use atlas_core::Container;

pub const PARTS: [(&str, &[&str]); 3] = [("start.bin", &["vz_", "v_", "x_", "b_"]), ("roots.bin", &["l_"]), ("english.bin", &["e_"])];
const MAGIC: &[u8; 4] = b"ATLP";
/// Sections of rising numbers, stored as differences.
const RISING: [&str; 6] = ["x_off", "l_off", "l_verse", "e_off", "e_verse", "vz_chap"];
const HEADER: usize = 16;
const RECORD: usize = 32;

fn align8(n: usize) -> usize {
    n.div_ceil(8) * 8
}

fn at(b: &[u8], i: usize) -> usize {
    u32::from_le_bytes(b[i..i + 4].try_into().unwrap()) as usize
}

/// The sections of a container whose names start with one of `prefixes`, packed.
pub fn pack(bin: &[u8], prefixes: &[&str]) -> Result<Vec<u8>, String> {
    let c = Container::parse(bin).map_err(|e| format!("atlas.bin: {e:?}"))?;
    let keep: Vec<_> = c.sections.iter().filter(|s| prefixes.iter().any(|p| s.name.starts_with(p))).collect();
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&bin[4..8]);
    out.extend_from_slice(&(keep.len() as u32).to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    let mut offset = align8(HEADER + keep.len() * RECORD);
    let mut body = Vec::new();
    for s in keep {
        let size = s.dtype.size();
        let raw = &bin[s.offset..s.offset + s.count * size];
        let code = if RISING.contains(&s.name.as_str()) { 2u32 } else { 1 };
        let mut numbers = raw.to_vec();
        if code == 2 {
            if size != 4 {
                return Err(format!("section {} is stored as differences, so it must hold 32-bit numbers", s.name));
            }
            for i in (1..s.count).rev() {
                let d = (at(raw, i * 4) as u32).wrapping_sub(at(raw, i * 4 - 4) as u32);
                numbers[i * 4..i * 4 + 4].copy_from_slice(&d.to_le_bytes());
            }
        }
        let mut name = [0u8; 16];
        name[..s.name.len()].copy_from_slice(s.name.as_bytes());
        out.extend_from_slice(&name);
        for x in [s.dtype as u32, s.count as u32, offset as u32, code] {
            out.extend_from_slice(&x.to_le_bytes());
        }
        for k in 0..size {
            body.extend(numbers.iter().skip(k).step_by(size));
        }
        offset += align8(raw.len());
        body.resize(align8(body.len()), 0);
    }
    out.resize(align8(out.len()), 0);
    out.extend_from_slice(&body);
    Ok(out)
}

/// The plain container a packed part stands for, as `web/src/data/atlas.ts` unpacks it.
pub fn unpack(part: &[u8]) -> Result<Vec<u8>, String> {
    if part.get(0..4) != Some(MAGIC.as_slice()) {
        return Err("not a packed part".into());
    }
    let mut out = part.to_vec();
    out[..4].copy_from_slice(b"ATLS");
    for i in 0..at(part, 8) {
        let rec = HEADER + i * RECORD;
        let size = [1, 2, 4, 2, 4, 4][at(part, rec + 16)];
        let (count, offset, code) = (at(part, rec + 20), at(part, rec + 24), at(part, rec + 28));
        out[rec + 28..rec + 32].fill(0);
        for k in 0..size {
            for j in 0..count {
                out[offset + j * size + k] = part[offset + k * count + j];
            }
        }
        if code == 2 {
            for j in 1..count {
                let x = (at(&out, offset + j * 4) as u32).wrapping_add(at(&out, offset + j * 4 - 4) as u32);
                out[offset + j * 4..offset + j * 4 + 4].copy_from_slice(&x.to_le_bytes());
            }
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use atlas_core::ContainerWriter;

    #[test]
    fn a_packed_part_unpacks_to_its_sections() {
        let mut w = ContainerWriter::new();
        w.u32s("x_off", &[0, 3, 3, 70_000]);
        w.i16s("x_votes", &[-5, 300, 7]);
        w.u8s("v_book", &[1, 2, 3]);
        w.u32s("l_verse", &[9, 40, 2, 4_000_000_000]);
        let bin = w.finish();
        let part = unpack(&pack(&bin, &["x_", "v_"]).unwrap()).unwrap();
        let c = Container::parse(&part).unwrap();
        assert_eq!(c.sections.len(), 3);
        assert_eq!(c.u32s("x_off").unwrap(), [0, 3, 3, 70_000]);
        assert_eq!(c.i16s("x_votes").unwrap(), [-5, 300, 7]);
        assert_eq!(c.u8s("v_book").unwrap(), [1, 2, 3]);
        let all = unpack(&pack(&bin, &["x_", "v_", "l_"]).unwrap()).unwrap();
        assert_eq!(all, bin);
    }
}
