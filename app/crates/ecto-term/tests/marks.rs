//! Marks: places in the terminal's rows that follow their row, used from outside the way the view uses them. A
//! program stands in front of the terminal that prints whatever it is sent, so a test can write lines and escape
//! sequences and then ask where a mark is. No window, no Qt.

use ecto_term::{Config, MarkId, MarkPlace, Term, TurnStart};
use std::time::{Duration, Instant};

/// A terminal 80 columns wide and 24 rows high whose program hands back every byte it is given.
fn echo() -> Term {
    echo_sized(80, 24, 10_000)
}

fn echo_sized(cols: u16, rows: u16, scrollback: usize) -> Term {
    let mut term = Term::new(&Config {
        program: "stty -echo -icanon -isig; cat".into(),
        cols,
        rows,
        scrollback_lines: scrollback,
        ..Config::default()
    })
    .expect("the terminal starts");
    // The program's own first output is none, so wait for it to be reading: a line sent too early is lost.
    send(&mut term, "ready");
    term
}

/// Send text to the program, which prints it back, and wait until the terminal has taken it all in. The text is
/// followed by a line holding a word nothing else says, and the viewport must be at the bottom to see it.
fn send(term: &mut Term, text: &str) {
    static COUNTER: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
    let n = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let sentinel = format!("sentinel-{n}-done");
    term.write(format!("{text}{sentinel}\n").as_bytes());
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        if term.screen_text().contains(&sentinel) {
            return;
        }
        assert!(Instant::now() < deadline, "timed out waiting for the terminal to take in {text:?}; it showed:\n{}", term.screen_text());
        std::thread::sleep(Duration::from_millis(10));
    }
}

/// `count` numbered lines, "line 0" onward from `from`.
fn lines(from: usize, count: usize) -> String {
    (from..from + count).map(|n| format!("line {n}\n")).collect()
}

fn place(term: &mut Term, id: MarkId) -> MarkPlace {
    term.mark_place(id).expect("the mark is held")
}

/// The text of one viewport row, as the screen shows it.
fn row_text(term: &mut Term, row: u16) -> String {
    term.screen_text().lines().nth(row as usize).unwrap_or("").to_string()
}

#[test]
fn a_mark_follows_its_row_when_lines_are_added_below_it_and_when_the_row_scrolls_up() {
    let mut term = echo();
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 3"], "").expect("a row holds line 3");
    let at = match place(&mut term, mark) {
        MarkPlace::Row(row) => row,
        other => panic!("the row is in view, but the mark says {other:?}"),
    };
    assert_eq!(row_text(&mut term, at), "line 3");
    // Lines below it do not move it.
    send(&mut term, &lines(5, 4));
    assert_eq!(place(&mut term, mark), MarkPlace::Row(at));
    // Lines enough to scroll the screen carry it up by as many rows as the screen scrolled.
    send(&mut term, &lines(9, 12));
    let MarkPlace::Row(now) = place(&mut term, mark) else { panic!("line 3 is still in view") };
    assert!(now < at, "the screen scrolled, so the mark's row is higher: {at} then {now}");
    assert_eq!(row_text(&mut term, now), "line 3", "the mark still names its own row");
}

#[test]
fn a_mark_is_out_of_view_once_it_leaves_the_viewport_and_comes_back_when_the_view_scrolls_up_to_it() {
    let mut term = echo();
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 3"], "").unwrap();
    send(&mut term, &lines(5, 60));
    assert_eq!(place(&mut term, mark), MarkPlace::OutOfView, "the row is in the scrollback now");
    // Back to the top of the scrollback, where the row is in view again.
    term.scroll(-1000);
    let MarkPlace::Row(back) = place(&mut term, mark) else { panic!("scrolled to the top, line 3 is in view") };
    assert_eq!(row_text(&mut term, back), "line 3");
    // Two rows down the row has moved two rows up, and is still in view.
    term.scroll(2);
    let MarkPlace::Row(lower) = place(&mut term, mark) else { panic!("two rows down, line 3 has moved up but is in view") };
    assert_eq!(lower, back - 2, "scrolling down two rows moves the row up two");
}

#[test]
fn a_mark_below_the_viewport_is_out_of_view() {
    let mut term = echo();
    send(&mut term, &lines(0, 60));
    // The last line of the 60 is in view; scrolling up leaves it below the viewport's bottom.
    let mark = term.mark_lowest(&["line 59"], "").unwrap();
    assert!(matches!(place(&mut term, mark), MarkPlace::Row(_)));
    term.scroll(-30);
    assert_eq!(place(&mut term, mark), MarkPlace::OutOfView, "the row is below the last row in view");
    term.scroll(1000);
    assert!(matches!(place(&mut term, mark), MarkPlace::Row(_)), "scrolled back to the bottom it is in view again");
}

#[test]
fn a_mark_survives_a_resize_that_rewraps_its_line() {
    let mut term = echo();
    let tail = "the-end-of-the-wrapped-line";
    // One line of 100 characters then a tail: it wraps at 80 columns onto a second row.
    send(&mut term, &format!("{}{tail}\nplain\n", "x".repeat(100)));
    let mark = term.mark_lowest(&[tail], "").expect("the wrapped line is found by its tail");
    let MarkPlace::Row(before) = place(&mut term, mark) else { panic!("in view") };
    assert!(row_text(&mut term, before).contains(tail));
    // Narrower: the same line wraps onto more rows. The mark must still be on a row of that line, and the line's
    // end must still be on it or above it.
    term.resize(40, 24, 8, 16);
    let _ = term.screen_text();
    std::thread::sleep(Duration::from_millis(100));
    let MarkPlace::Row(after) = place(&mut term, mark) else { panic!("in view after the resize") };
    let screen = term.screen_text();
    let wrapped_rows: Vec<&str> = screen.lines().filter(|line| line.contains('x') || line.contains("end-of")).collect();
    assert!(wrapped_rows.len() >= 3, "the line wraps onto three rows at 40 columns, got:\n{screen}");
    assert!(
        row_text(&mut term, after).contains('x') || row_text(&mut term, after).contains("the-end"),
        "the mark must still be on a row of its own line, but row {after} reads {:?}",
        row_text(&mut term, after)
    );
    assert!(after >= before, "narrower rows push the line's end further down, not up: {before} then {after}");
}

#[test]
fn a_mark_whose_row_is_erased_from_the_scrollback_is_gone() {
    let mut term = echo();
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 3"], "").unwrap();
    send(&mut term, &lines(5, 60));
    assert_eq!(place(&mut term, mark), MarkPlace::OutOfView);
    // The program clears the scrollback (the sequence `clear` sends).
    send(&mut term, "\x1b[3J");
    assert_eq!(place(&mut term, mark), MarkPlace::Gone);
    // Gone is for good: more lines do not bring it back. And it can still be dropped.
    send(&mut term, &lines(100, 3));
    assert_eq!(place(&mut term, mark), MarkPlace::Gone);
    term.drop_mark(mark);
    assert_eq!(term.mark_place(mark), None, "a dropped mark is not held");
}

#[test]
fn a_mark_whose_row_falls_out_of_a_short_scrollback_is_gone() {
    let mut term = echo_sized(80, 24, 40);
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 3"], "").unwrap();
    send(&mut term, &lines(5, 20_000));
    assert_eq!(place(&mut term, mark), MarkPlace::Gone, "the scrollback is small; line 3 is long past");
}

#[test]
fn marking_finds_the_lowest_matching_row_and_needs_every_word() {
    let mut term = echo();
    send(&mut term, "dup one\nother\ndup two\nlast\n");
    let lowest = term.mark_lowest(&["dup"], "").unwrap();
    let MarkPlace::Row(row) = place(&mut term, lowest) else { panic!() };
    assert_eq!(row_text(&mut term, row), "dup two");
    let both = term.mark_lowest(&["dup", "one"], "").unwrap();
    let MarkPlace::Row(row) = place(&mut term, both) else { panic!() };
    assert_eq!(row_text(&mut term, row), "dup one", "every word must be on the row");
    assert!(term.mark_lowest(&["dup", "nowhere"], "").is_none(), "a row that lacks a word is not a match");
    assert!(term.mark_lowest(&[], "").is_none(), "no words match nothing");
}

#[test]
fn the_mark_goes_under_the_result_line_when_one_follows() {
    let mut term = echo();
    send(&mut term, "\u{25cf} Read(review/v11f/reel-1.png)\n  \u{23bf}  Read image (762.9KB)\nafter\n");
    let mark = term.mark_lowest(&["Read(", "reel-1.png)"], "\u{23bf}").unwrap();
    let MarkPlace::Row(row) = place(&mut term, mark) else { panic!() };
    assert!(row_text(&mut term, row).contains("Read image"), "the mark is on the result line, got {:?}", row_text(&mut term, row));
    // With no result line right under it, the mark stays on the line itself.
    send(&mut term, "\u{25cf} Read(review/v11f/reel-6.png)\nsomething else\n");
    let alone = term.mark_lowest(&["Read(", "reel-6.png)"], "\u{23bf}").unwrap();
    let MarkPlace::Row(row) = place(&mut term, alone) else { panic!() };
    assert!(row_text(&mut term, row).contains("reel-6.png"), "got {:?}", row_text(&mut term, row));
}

#[test]
fn a_call_whose_result_is_not_drawn_yet_is_not_marked_when_the_result_is_required() {
    let mut term = echo();
    send(&mut term, "\u{25cf} Read(a/reel-1.png)\n");
    assert!(term.mark_lowest_with_result(&["Read(", "reel-1.png)"], "\u{23bf}").is_none(), "no result line yet");
    assert!(term.mark_lowest(&["Read(", "reel-1.png)"], "\u{23bf}").is_some(), "the plain mark takes the line itself");
    // The same call again, now with its result under it, and a later line that mentions it.
    send(&mut term, "\u{25cf} Read(b/reel-1.png)\n  \u{23bf}  Read image (1KB)\nClaude says it read Read( reel-1.png) again\n");
    let mark = term.mark_lowest_with_result(&["Read(", "reel-1.png)"], "\u{23bf}").expect("the result is drawn now");
    let MarkPlace::Row(row) = place(&mut term, mark) else { panic!() };
    assert!(row_text(&mut term, row).contains("Read image"), "got {:?}", row_text(&mut term, row));
}

#[test]
fn a_line_that_wraps_is_one_line_and_the_mark_goes_on_its_last_row() {
    let mut term = echo_sized(40, 24, 1000);
    let long = format!("Read({}/reel-1.png)", "a-very-long-folder-name".repeat(2));
    send(&mut term, &format!("{long}\n  \u{23bf}  Read image\n"));
    // The words are on different rows of the wrapped line.
    let mark = term.mark_lowest(&["Read(", "reel-1.png)"], "\u{23bf}").expect("the wrapped line is found whole");
    let MarkPlace::Row(row) = place(&mut term, mark) else { panic!() };
    assert!(row_text(&mut term, row).contains("Read image"), "got {:?}", row_text(&mut term, row));
    let plain = term.mark_lowest(&["Read(", "reel-1.png)"], "").unwrap();
    let MarkPlace::Row(last) = place(&mut term, plain) else { panic!() };
    assert!(row_text(&mut term, last).contains("reel-1.png)"), "the last row of the wrapped line, got {:?}", row_text(&mut term, last));
}

#[test]
fn a_full_screen_program_hides_the_marks_and_cannot_be_marked() {
    let mut term = echo();
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 3"], "").unwrap();
    assert!(matches!(place(&mut term, mark), MarkPlace::Row(_)));
    send(&mut term, "\x1b[?1049hfull screen words\n");
    assert_eq!(place(&mut term, mark), MarkPlace::OutOfView, "the primary screen's rows are not the ones showing");
    assert!(term.mark_lowest(&["full screen"], "").is_none(), "nothing is marked on the alternate screen");
    send(&mut term, "\x1b[?1049l");
    assert!(matches!(place(&mut term, mark), MarkPlace::Row(_)), "back on the primary screen the mark is in view again");
}

#[test]
fn each_frame_carries_where_the_marks_are() {
    let mut term = echo();
    send(&mut term, &lines(0, 5));
    let mark = term.mark_lowest(&["line 2"], "").unwrap();
    let at = place(&mut term, mark);
    assert!(matches!(at, MarkPlace::Row(_)));
    let frame = term.snapshot(true);
    assert_eq!(frame.marks, vec![(mark, at)]);
    term.drop_mark(mark);
    assert!(term.snapshot(false).marks.is_empty());
}

/// Two turns as Claude Code 2.1.325 drew them on December 2, 2026: what the person sent names the tool and the
/// file, lines of a hook's own stand under it, and the call is folded into a line with no names in it.
#[test]
fn only_the_last_turns_lines_are_marked_when_a_turn_start_is_given() {
    let mut term = echo();
    let turn = TurnStart { starts: &["\u{276f} ", "> "], not_under: "\u{2500}" };
    let under = "\u{23bf}";
    send(&mut term, "\u{276f} Use your media_show tool on clips/video-a.mp4 now\n  \u{23bf}  1 agent type available\n");
    // The call is not drawn yet: what the person sent is not the call, though it holds the call's words and has a
    // line that looks like a result under it.
    assert!(term.mark_lowest_in_last_turn(&["media_show", "video-a.mp4"], under, true, &turn).is_none(), "the person's own words are not the call");
    assert!(term.mark_lowest_in_last_turn(&["media_show", "video-a.mp4"], under, false, &turn).is_none());
    assert!(term.mark_lowest(&["media_show", "video-a.mp4"], under).is_some(), "the plain search does take that line");
    send(&mut term, "\n  Called ectoshell (ctrl+o to expand)\n\n\u{25cf} The panel shows video-a.mp4\n\n");
    let first = term.mark_lowest_in_last_turn(&["Called ectoshell"], under, false, &turn).expect("the first call's line");
    let MarkPlace::Row(first_row) = place(&mut term, first) else { panic!() };
    // The next turn, with its call not drawn yet: the turn before's line is not this call's.
    send(&mut term, "\u{276f} Use your media_show tool on clips/video-b.mp4 now\n\n");
    assert!(term.mark_lowest_in_last_turn(&["Called ectoshell"], under, false, &turn).is_none(), "the line of the turn before is not marked again");
    assert!(term.mark_lowest_in_last_turn(&["media_show", "video-b.mp4"], under, false, &turn).is_none());
    // Claude Code's own box to write in holds the same mark under a rule, and starts no turn.
    send(&mut term, "  Called ectoshell (ctrl+o to expand)\n\n\u{2500}\u{2500}\u{2500}\u{2500}\n\u{276f} \n\u{2500}\u{2500}\u{2500}\u{2500}\n");
    let second = term.mark_lowest_in_last_turn(&["Called ectoshell"], under, false, &turn).expect("the second call's line, above the box to write in");
    let MarkPlace::Row(second_row) = place(&mut term, second) else { panic!() };
    let MarkPlace::Row(first_now) = place(&mut term, first) else { panic!() };
    assert!(second_row > first_now, "the second call's line is its own, below the first's (first was at {first_row}, is at {first_now}; second at {second_row})");
    assert!(row_text(&mut term, second_row).contains("Called ectoshell"));
}

/// Claude Code draws its last lines anew when something is added above them (a recap of the session, seen with
/// Claude Code 2.1.334 on December 2, 2026): the same words land on lower rows, and a mark stays with its row.
#[test]
fn a_mark_is_put_back_on_its_line_after_the_program_redraws_its_lines() {
    let mut term = echo();
    let under = "\u{23bf}";
    let sets = vec![vec!["Called ectoshell"]];
    send(&mut term, "earlier\n  Called ectoshell (ctrl+o to expand)\n\n\u{25cf} Shown before.\n\n");
    let before = term.mark_lowest(&["Called ectoshell"], under).unwrap();
    send(&mut term, "\u{276f} show it again, as in Called ectoshell\n\n  Called ectoshell (ctrl+o to expand)\n\n\u{25cf} Shown.\n");
    let turn = TurnStart { starts: &["\u{276f} "], not_under: "" };
    let mark = term.mark_lowest_in_last_turn(&["Called ectoshell"], under, false, &turn).unwrap();
    assert!(term.settle_mark(mark, &sets, under, &[before], Some(&turn)).is_none(), "a mark that stands on its line stays");
    // The program goes back up five rows and draws them again with three rows added above.
    send(&mut term, "\u{1b}[5A\r\u{1b}[Jrecap one\nrecap two\n\n\u{276f} show it again, as in Called ectoshell\n\n  Called ectoshell (ctrl+o to expand)\n\n\u{25cf} Shown.\n");
    let MarkPlace::Row(stale) = place(&mut term, mark) else { panic!() };
    assert!(!row_text(&mut term, stale).contains("Called ectoshell"), "the redraw left the mark on other words: {:?}", row_text(&mut term, stale));
    let moved = term.settle_mark(mark, &sets, under, &[before], Some(&turn)).expect("the mark is put back on its line");
    let MarkPlace::Row(row) = place(&mut term, moved) else { panic!() };
    assert!(row_text(&mut term, row).trim_start().starts_with("Called ectoshell") && row > stale, "got row {row}: {:?}", row_text(&mut term, row));
    let MarkPlace::Row(first) = place(&mut term, before) else { panic!() };
    assert!(row != first, "the line of the earlier call, which has its own mark, is not taken");
    assert!(term.settle_mark(moved, &sets, under, &[before], Some(&turn)).is_none(), "and it stays there");
    // With its line gone from view altogether the mark is left where it is.
    assert!(term.settle_mark(before, &[vec!["no such words"]], under, &[], None).is_none());
}
