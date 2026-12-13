//! Telling a live process from a dead one, and from a different program that was given the same process id.

use ecto_peers::{parse_start_time, start_time_of};
use std::io::ErrorKind;
use std::process::Command;

/// A line of `/proc/<pid>/stat` with the given name and start time. The other fields are as the kernel writes them.
fn stat_line(name: &str, start: u64) -> String {
    format!(
        "4242 ({name}) S 1 4242 4242 0 -1 4194304 100 0 0 0 1 2 0 0 20 0 1 0 {start} 1000000 200 18446744073709551615 0 0 0 0 0 0 0 0 0 0 0 0 17 0 0 0 0 0 0\n"
    )
}

#[test]
fn the_start_time_is_field_22() {
    assert_eq!(parse_start_time(&stat_line("ectoshell", 987654)), Some(987654));
}

#[test]
fn a_name_with_spaces_and_brackets_does_not_shift_the_fields() {
    for name in ["a b c", "x) S 1 2 3 (y", "))((", "(((", "tmux: server", "a ) b"] {
        assert_eq!(parse_start_time(&stat_line(name, 555)), Some(555), "name {name:?}");
    }
}

#[test]
fn a_cut_short_or_empty_line_has_no_start_time() {
    assert_eq!(parse_start_time(""), None);
    assert_eq!(parse_start_time("1 (x) S 1 2 3"), None);
    assert_eq!(parse_start_time("no parentheses at all"), None);
    assert_eq!(parse_start_time(&stat_line("x", 1).replace(" 1 1000000 200", " words 1000000 200")), None);
}

#[test]
fn this_process_has_a_start_time_that_stays_the_same() {
    let first = start_time_of(std::process::id()).unwrap();
    assert!(first > 0);
    assert_eq!(start_time_of(std::process::id()).unwrap(), first);
}

#[test]
fn a_process_that_has_ended_is_not_found() {
    let mut child = Command::new("true").spawn().unwrap();
    let pid = child.id();
    assert!(start_time_of(pid).is_ok() || child.try_wait().is_ok());
    child.wait().unwrap();
    assert_eq!(start_time_of(pid).unwrap_err().kind(), ErrorKind::NotFound);
}
