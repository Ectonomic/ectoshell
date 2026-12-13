//! Web addresses in a program's output, found for the pointer.

use ecto_term::links::{find, Link};

fn rows(lines: &[(&str, bool)]) -> Vec<(Vec<char>, bool)> {
    lines.iter().map(|(text, wraps)| (text.chars().collect(), *wraps)).collect()
}

#[test]
fn an_address_is_found_under_any_of_its_cells_and_nowhere_else() {
    let screen = rows(&[("see https://example.test/a?b=1 for more", false)]);
    let link = Link { url: "https://example.test/a?b=1".into(), spans: vec![(0, 4, 26)] };
    assert_eq!(find(&screen, 0, 4), Some(link.clone()), "its first cell");
    assert_eq!(find(&screen, 0, 29), Some(link), "its last cell");
    assert_eq!(find(&screen, 0, 3), None, "the blank before it");
    assert_eq!(find(&screen, 0, 30), None, "the blank after it");
    assert_eq!(find(&screen, 0, 99), None, "past the row's end");
}

#[test]
fn what_ends_a_sentence_is_not_part_of_the_address() {
    let found = |text: &str| find(&rows(&[(text, false)]), 0, text.find("http").unwrap() + 2).map(|link| link.url);
    assert_eq!(found("Open http://localhost:3000/."), Some("http://localhost:3000/".into()));
    assert_eq!(found("(see https://example.test/page)"), Some("https://example.test/page".into()));
    assert_eq!(found("https://en.example.test/wiki/Rust_(language), then"), Some("https://en.example.test/wiki/Rust_(language)".into()));
    assert_eq!(found("\"https://example.test/x\" and"), Some("https://example.test/x".into()));
    assert_eq!(find(&rows(&[("at file:///tmp/page.html!", false)]), 0, 5).map(|l| l.url), Some("file:///tmp/page.html".into()));
    assert_eq!(found("nothing after http:// here"), None, "a scheme alone is no address");
    assert_eq!(found("xhttp://example.test"), None, "a scheme in the middle of a word starts nothing");
}

#[test]
fn an_address_the_terminal_wrapped_is_one_address_on_two_rows() {
    let screen = rows(&[("first line", false), ("go to https://example.te", true), ("st/a/long/path now", false)]);
    let link = find(&screen, 2, 3).expect("found from its second row");
    assert_eq!(link.url, "https://example.test/a/long/path");
    assert_eq!(link.spans, vec![(1, 6, 18), (2, 0, 14)]);
    assert_eq!(find(&screen, 1, 10), Some(link), "and from its first");
    // A new line the program wrote itself ends the address.
    let hard = rows(&[("go to https://example.te", false), ("st/a/long/path now", false)]);
    assert_eq!(find(&hard, 0, 10).map(|l| l.url), Some("https://example.te".into()));
    assert_eq!(find(&hard, 1, 3), None);
}
