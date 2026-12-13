//! A shell's marks, found in its output however the output is cut.

use ecto_term::blocks::{Mark, Scanner};

fn marks(pieces: &[&[u8]]) -> Vec<(usize, usize, Mark)> {
    let mut scanner = Scanner::default();
    let mut found = Vec::new();
    for (n, piece) in pieces.iter().enumerate() {
        found.extend(scanner.feed(piece).into_iter().map(|(at, mark)| (n, at, mark)));
    }
    found
}

#[test]
fn each_mark_is_found_with_where_its_sequence_ends() {
    let text = b"\x1b]133;A\x07$ ls\r\n\x1b]133;C\x07a b\r\n\x1b]133;D;2\x07";
    assert_eq!(marks(&[text]), vec![(0, 8, Mark::Prompt), (0, 22, Mark::Output), (0, 37, Mark::Done(Some(2)))]);
    // Ended the other way a command may end, and with fields after the code or with none.
    assert_eq!(marks(&[b"\x1b]133;B\x1b\\x"]), vec![(0, 9, Mark::Typed)]);
    assert_eq!(marks(&[b"\x1b]133;D;0;aid=7\x07"]), vec![(0, 16, Mark::Done(Some(0)))]);
    assert_eq!(marks(&[b"\x1b]133;D\x07"]), vec![(0, 8, Mark::Done(None))]);
    assert_eq!(marks(&[b"\x1b]133;A;k=i\x07"]), vec![(0, 12, Mark::Prompt)]);
}

#[test]
fn a_mark_cut_in_two_by_a_read_is_found_in_the_second_piece() {
    assert_eq!(marks(&[b"out\x1b]13", b"3;D;1", b"27\x07more"]), vec![(2, 3, Mark::Done(Some(127)))]);
    assert_eq!(marks(&[b"\x1b", b"]133;C\x1b", b"\\"]), vec![(2, 1, Mark::Output)]);
}

#[test]
fn other_commands_and_plain_words_are_no_marks() {
    assert!(marks(&[b"133;A and \x1b]0;a title\x07 and \x1b]1337;File=x\x07 and \x1b[133;Am"]).is_empty());
    assert!(marks(&[b"\x1b]133;AB\x07\x1b]133;Z\x07"]).is_empty(), "a letter that is no mark's, or more than a letter");
    // A command that never ends holds nothing up, and the next real mark is still found.
    let long = [b"\x1b]133;A".to_vec(), vec![b'x'; 500], b"\x07\x1b]133;C\x07".to_vec()].concat();
    assert_eq!(marks(&[&long]), vec![(0, long.len(), Mark::Output)]);
}
