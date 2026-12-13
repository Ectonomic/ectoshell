//! The table that turns a toolkit's native key code into a key must agree with the library's own table.
//!
//! Ghostty's own front ends look physical keys up in `src/input/keycodes.zig` (the xkb column). This reads that
//! file from the vendored source, takes its names for the keys it maps from the file itself, and fails when this
//! crate's table lacks a code the library has, or holds one it does not.

use std::collections::BTreeSet;
use std::path::PathBuf;

fn vendored_keycodes() -> Option<String> {
    let src = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../vendor/src");
    for entry in std::fs::read_dir(src).ok()?.flatten() {
        let path = entry.path().join("src/input/keycodes.zig");
        if let Ok(text) = std::fs::read_to_string(path) {
            return Some(text);
        }
    }
    None
}

/// The xkb codes of the rows whose W3C code the library maps to a key (the `code_to_key` list in the same file).
fn library_codes(zig: &str) -> BTreeSet<u32> {
    // `.{ "KeyA", .key_a },` names every code that becomes a key.
    let mut mapped = BTreeSet::new();
    for line in zig.lines() {
        let line = line.trim();
        if let Some(rest) = line.strip_prefix(".{ \"") {
            if let Some((name, tail)) = rest.split_once("\", .") {
                if tail.ends_with(" },") && !tail.contains('"') {
                    mapped.insert(name.to_string());
                }
            }
        }
    }
    // `.{ 0x000000, 0x0000, 0x0000, 0x0000, 0xffff, "Code" },` is a row: usb, evdev, xkb, win, mac, code.
    let mut codes = BTreeSet::new();
    for line in zig.lines() {
        let Some(row) = line.trim().strip_prefix(".{ 0x") else { continue };
        // A row may carry a comment after its closing brace.
        let Some((row, _)) = row.split_once(" },") else { continue };
        let fields: Vec<&str> = row.split(", ").collect();
        if fields.len() != 6 {
            continue;
        }
        let name = fields[5].trim_matches('"');
        let xkb = u32::from_str_radix(fields[2].trim_start_matches("0x"), 16).unwrap();
        if xkb != 0 && mapped.contains(name) {
            codes.insert(xkb);
        }
    }
    codes
}

#[test]
fn the_key_table_matches_the_librarys_own() {
    let Some(zig) = vendored_keycodes() else {
        eprintln!("skipped: the library's source is not in vendor/src, so there is nothing to compare with");
        return;
    };
    let library = library_codes(&zig);
    assert!(library.len() > 100, "the check read only {} codes; has the file's layout changed?", library.len());
    let ours: BTreeSet<u32> = ecto_term::keys::known_xkb_keycodes().into_iter().collect();
    let missing: Vec<_> = library.difference(&ours).collect();
    let extra: Vec<_> = ours.difference(&library).collect();
    assert!(missing.is_empty() && extra.is_empty(), "native key codes the library maps but this table lacks: {missing:?}; this table holds but the library does not: {extra:?}");
}
