//! A shell's commands as blocks, from outside: a program stands in front of the terminal that prints whatever it
//! is sent, so a test can write what a shell with its marks would. No window, no Qt.

use ecto_term::blocks::Ended;
use ecto_term::{Config, Term};
use std::time::{Duration, Instant};

fn echo() -> Term {
    let mut term = Term::new(&Config { program: "stty -echo -icanon -isig; cat".into(), cols: 80, rows: 24, scrollback_lines: 10_000, ..Config::default() })
        .expect("the terminal starts");
    send(&mut term, "ready");
    term
}

/// Send text to the program, which prints it back, and wait until the terminal has taken it all in.
fn send(term: &mut Term, text: &str) {
    static COUNTER: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
    let n = COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let sentinel = format!("sentinel-{n}-done");
    term.write(format!("{text}{sentinel}\n").as_bytes());
    let deadline = Instant::now() + Duration::from_secs(10);
    while !term.screen_text().contains(&sentinel) {
        assert!(Instant::now() < deadline, "timed out waiting for the terminal to take in {text:?}; it showed:\n{}", term.screen_text());
        std::thread::sleep(Duration::from_millis(10));
    }
}

const A: &str = "\x1b]133;A\x07";
const B: &str = "\x1b]133;B\x07";
const C: &str = "\x1b]133;C\x07";

#[test]
fn a_shells_marks_make_blocks_with_their_rows_exit_codes_and_words() {
    let mut term = echo();
    assert!(term.snapshot(true).blocks.is_empty(), "a program that sends no marks has no blocks");
    // Three commands: one that printed two lines, one that printed nothing
    // and failed, and one still running.
    let text = format!("{A}$ {B}ls -la\n{C}one\ntwo\n\x1b]133;D;0\x07{A}$ {B}false\n{C}\x1b]133;D;1\x07{A}$ {B}sleep 9\n{C}going\n");
    send(&mut term, &text);
    let blocks = term.snapshot(true).blocks;
    // The rows count from wherever the first command's line is on the screen.
    let top = term.screen_text().lines().position(|line| line.starts_with("$ ls -la")).expect("the first command's line is on the screen") as i32;
    let seen: Vec<(i32, i32, i32, Ended, bool)> = blocks.iter().map(|b| (b.first - top, b.last - top, b.output - top, b.ended, b.command_known)).collect();
    assert_eq!(seen, vec![(0, 2, 1, Ended::With(Some(0)), true), (3, 3, 4, Ended::With(Some(1)), true), (4, 7, 5, Ended::Not, true)], "{blocks:?}");
    assert!(!blocks[0].failed() && blocks[1].failed() && !blocks[2].failed());
    let ids: Vec<u32> = blocks.iter().map(|b| b.id).collect();
    assert_eq!(term.block_output(ids[0]).as_deref(), Some("one\ntwo"));
    assert_eq!(term.block_command(ids[0]).as_deref(), Some("ls -la"));
    assert_eq!(term.block_output(ids[1]).as_deref(), Some(""), "a command that printed nothing has no output");
    assert_eq!(term.block_command(ids[1]).as_deref(), Some("false"));
    assert_eq!(term.block_output(9999), None);

    // Forty more lines push the first commands out of view: they are no longer among the frame's blocks, their
    // words are still there to read, and scrolled back to, they are where they were.
    let more: String = (0..40).map(|n| format!("line {n}\n")).collect();
    send(&mut term, &more);
    let now = term.snapshot(true).blocks;
    assert_eq!(now.len(), 1, "only the running command has a row in view: {now:?}");
    assert!(now[0].first < 0 && now[0].id == ids[2], "it began above the view: {now:?}");
    assert_eq!(term.block_output(ids[0]).as_deref(), Some("one\ntwo"), "a block out of view is still read");
    term.scroll(-10_000);
    let back = term.snapshot(true).blocks;
    assert_eq!((back[0].first, back[0].last, back[0].id), (top, top + 2, ids[0]), "scrolled back to, the first block is on its rows: {back:?}");
    term.scroll(10_000);

    // The running command ends when the shell says so, and a shell inside a shell that says nothing leaves no
    // block open for ever: the next command's start ends it.
    send(&mut term, &format!("\x1b]133;D;130\x07{A}$ {B}bash\n{C}"));
    send(&mut term, &format!("{A}$ {B}echo inner\n{C}inner\n\x1b]133;D;0\x07"));
    let last = term.snapshot(true).blocks;
    let ended: Vec<Ended> = last.iter().map(|b| b.ended).collect();
    assert!(ended.contains(&Ended::With(Some(130))), "the command that was running ended with its code: {last:?}");
    assert!(!ended.contains(&Ended::Not), "nothing is left running: {last:?}");
    assert_eq!(ended.iter().filter(|e| **e == Ended::With(None)).count(), 1, "the shell that said nothing ended without a code: {last:?}");
}

/// A program that writes over the rows of the commands before it takes those blocks with it, however it erases:
/// Claude Code, when the terminal changes size, puts the cursor at the top and erases the screen a line at a time
/// before drawing itself again; `clear` erases the whole screen. The rows themselves are kept (and so the places held
/// on them), so a failed command's ground and exit code would otherwise be drawn over what the program draws. The
/// command that runs the program is still its block.
#[test]
fn a_program_that_writes_over_the_earlier_commands_takes_their_blocks_with_it() {
    for (how, erase) in [("a line at a time", "\x1b[H".to_string() + &"\x1b[2K\x1b[1B".repeat(24) + "\x1b[H"), ("the whole screen", "\x1b[2J\x1b[3J\x1b[H".to_string())] {
        let mut term = echo();
        let text = format!("{A}$ {B}cd nowhere\n{C}no such folder\n\x1b]133;D;127\x07{A}$ {B}Use the tool\n{C}command not found\n\x1b]133;D;127\x07{A}$ {B}claude\n{C}");
        send(&mut term, &text);
        assert_eq!(term.snapshot(true).blocks.len(), 3, "{how}: three commands before the program draws");
        send(&mut term, &format!("{erase} Claude Code\n\n> \n"));
        let blocks = term.snapshot(true).blocks;
        assert!(blocks.iter().all(|b| !b.failed()), "{how}: the failed commands' rows were written over, so their blocks must be gone, got {blocks:?}\nscreen:\n{}", term.screen_text());
        assert_eq!(blocks.len(), 1, "{how}: the command that runs the program is still its block: {blocks:?}");
        assert!(blocks[0].first < 0, "{how}: its own line was written over, so its block begins above the view (no line over it): {blocks:?}");
        // Once it ends, its line is still not there: its block goes too.
        send(&mut term, "bye\n\x1b]133;D;0\x07");
        let blocks = term.snapshot(true).blocks;
        assert!(blocks.is_empty(), "{how}: an ended command whose line was written over has no block: {blocks:?}");
    }
}

/// A narrower terminal wraps a long command's line onto more rows; that is the same line, and its block stays.
#[test]
fn a_block_stays_when_its_line_is_wrapped_anew() {
    let mut term = echo();
    let long = "x".repeat(70);
    let text = format!("{A}$ {B}echo {long}\n{C}{long}\n\x1b]133;D;3\x07{A}$ ");
    send(&mut term, &text);
    assert_eq!(term.snapshot(true).blocks.len(), 1);
    term.resize(40, 24, 8, 16);
    send(&mut term, "");
    let blocks = term.snapshot(true).blocks;
    assert_eq!(blocks.len(), 1, "the line wrapped anew is the same line: {blocks:?}\nscreen:\n{}", term.screen_text());
    assert!(blocks[0].failed());
}

/// An erase from the cursor down (a shell or a program clearing what is under its line) leaves the blocks above
/// the cursor as they were.
#[test]
fn an_erase_below_the_cursor_leaves_the_blocks_above_it() {
    let mut term = echo();
    let text = format!("{A}$ {B}false\n{C}\x1b]133;D;1\x07{A}$ {B}ls\n{C}one\ntwo\n\x1b]133;D;0\x07{A}$ ");
    send(&mut term, &text);
    let before = term.snapshot(true).blocks;
    assert_eq!(before.len(), 2, "{before:?}");
    send(&mut term, "\x1b[J\x1b[0J\n");
    let after = term.snapshot(true).blocks;
    assert_eq!(after, before, "nothing above the cursor was erased");
}
