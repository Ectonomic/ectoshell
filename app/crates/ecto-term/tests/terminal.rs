//! The terminal crate used from outside, the way a view uses it: start a program, wait on the wake descriptor,
//! read the screen, send keys. No window, no Qt.

use ecto_term::{Config, Geometry, Key, KeyAction, Mods, MouseAction, MouseButton, MouseLayout, Pointer, Term, RUN_BOLD, RUN_HAS_BG};
use std::time::{Duration, Instant};

fn start(program: &str) -> Term {
    Term::new(&Config { program: program.into(), cols: 80, rows: 24, ..Config::default() }).expect("the terminal starts")
}

/// Wait until the screen's text passes `test`, or panic with what was on screen.
fn wait_for(term: &mut Term, what: &str, test: impl Fn(&str) -> bool) -> String {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let text = term.screen_text();
        if test(&text) {
            return text;
        }
        assert!(Instant::now() < deadline, "timed out waiting for {what}; the screen held:\n{text}");
        let mut fd = libc::pollfd { fd: term.wake_fd(), events: libc::POLLIN, revents: 0 };
        unsafe {
            libc::poll(&mut fd, 1, 100);
            let mut counter = 0u64;
            libc::read(term.wake_fd(), &mut counter as *mut u64 as *mut libc::c_void, 8);
        }
    }
}

#[test]
fn a_program_prints_and_the_screen_shows_it() {
    let mut term = start("printf 'hello from a program\\n'; sleep 5");
    let text = wait_for(&mut term, "the program's line", |t| t.contains("hello from a program"));
    assert_eq!(text.lines().next().unwrap(), "hello from a program");
}

#[test]
fn colors_and_styles_arrive_as_runs() {
    let mut term = start("printf '\\033[1;38;2;10;20;30mBOLD\\033[0m \\033[48;2;1;2;3mGROUND\\033[0m\\n'; sleep 5");
    wait_for(&mut term, "the styled line", |t| t.contains("GROUND"));
    let frame = term.snapshot(true);
    let row = &frame.dirty[0];
    let text_of = |run: &ecto_term::Run| String::from_utf16_lossy(&row.text[run.start as usize..(run.start + run.len) as usize]);
    // A blank joins the run before it, so the run for BOLD carries the space that follows.
    let bold = row.runs.iter().find(|r| text_of(r).trim_end() == "BOLD").expect("a run for BOLD");
    assert_eq!(bold.fg, 0x0a141e);
    assert_ne!(bold.flags & RUN_BOLD, 0);
    let ground = row.runs.iter().find(|r| text_of(r) == "GROUND").expect("a run for GROUND");
    assert_ne!(ground.flags & RUN_HAS_BG, 0);
    assert_eq!(ground.bg, 0x010203);
}

#[test]
fn only_changed_rows_come_back() {
    let mut term = start("printf 'one\\n'; sleep 1; printf 'two\\n'; sleep 5");
    wait_for(&mut term, "the first line", |t| t.contains("one"));
    let first = term.snapshot(true);
    assert_eq!(first.dirty.len(), 24, "a full frame carries every row");
    wait_for_raw(&mut term, Duration::from_secs(3));
    let second = term.snapshot(false);
    assert!(!second.full);
    assert!(second.dirty.len() < 24, "a later frame carries only what changed, got {} rows", second.dirty.len());
    assert!(second.dirty.iter().any(|row| row.to_text(80) == "two"));
}

/// Wait for output without reading the screen (reading it marks every row as changed).
fn wait_for_raw(term: &mut Term, limit: Duration) {
    let before = term.stats().bytes_in;
    let deadline = Instant::now() + limit;
    while term.stats().bytes_in == before && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(20));
    }
    std::thread::sleep(Duration::from_millis(50));
}

#[test]
fn a_resize_reaches_the_program() {
    let mut term = start("trap 'stty size' WINCH; stty size; while :; do sleep 0.1; done");
    wait_for(&mut term, "the first size", |t| t.contains("24 80"));
    term.resize(100, 30, 8, 16);
    wait_for(&mut term, "the new size", |t| t.contains("30 100"));
    assert_eq!(term.size(), (100, 30));
}

#[test]
fn keys_use_the_kitty_protocol_when_the_program_asks() {
    let mut term = start("printf '\\033[>1u'; cat -v");
    std::thread::sleep(Duration::from_millis(300));
    term.key(Key::ENTER, 0, Mods::SHIFT, "", KeyAction::Press);
    term.key(Key::letter(0), 'a' as u32, Mods::CTRL | Mods::SHIFT, "", KeyAction::Press);
    term.key(Key::ESCAPE, 0, Mods::NONE, "", KeyAction::Press);
    wait_for(&mut term, "the three encoded keys", |t| t.contains("^[[13;2u^[[97;6u^[[27u"));
}

#[test]
fn plain_typing_and_a_bracketed_paste() {
    let mut term = start("printf '\\033[?2004h'; cat -v");
    std::thread::sleep(Duration::from_millis(300));
    term.key(Key::letter(7), 'h' as u32, Mods::NONE, "h", KeyAction::Press);
    term.key(Key::letter(8), 'i' as u32, Mods::SHIFT, "I", KeyAction::Press);
    term.paste("two\nlines");
    let text = wait_for(&mut term, "typed and pasted text", |t| t.contains("lines"));
    assert!(text.contains("hI^[[200~two"), "typing then the paste's opening mark, got:\n{text}");
    assert!(text.contains("lines^[[201~"), "the paste's closing mark, got:\n{text}");
}

#[test]
fn a_flood_does_not_hold_up_the_window() {
    let mut term = start("seq 1 300000; echo FLOOD-''DONE; sleep 5");
    let mut worst = Duration::ZERO;
    let deadline = Instant::now() + Duration::from_secs(20);
    loop {
        let began = Instant::now();
        let frame = term.snapshot(false);
        worst = worst.max(began.elapsed());
        if frame.dirty.iter().any(|row| row.to_text(80).contains("FLOOD-DONE")) {
            break;
        }
        assert!(Instant::now() < deadline, "the flood never finished");
        std::thread::sleep(Duration::from_millis(4));
    }
    assert!(worst < Duration::from_millis(50), "a frame waited {worst:?} for the terminal during a flood");
}

#[test]
fn closing_ends_the_program_and_its_threads() {
    let term = start("sleep 300");
    let child = term.child();
    assert_eq!(unsafe { libc::kill(child, 0) }, 0, "the program is running");
    let began = Instant::now();
    drop(term);
    assert!(began.elapsed() < Duration::from_secs(2), "closing took {:?}", began.elapsed());
    let deadline = Instant::now() + Duration::from_secs(3);
    loop {
        let mut status = 0;
        let reaped = unsafe { libc::waitpid(child, &mut status, libc::WNOHANG) };
        if reaped == child || reaped < 0 {
            break; // gone, and collected here or by the terminal's own close
        }
        assert!(Instant::now() < deadline, "the program outlived its terminal");
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn the_cursor_blinks_unless_the_program_asks_for_a_steady_one() {
    // A program that asks nothing gets a blinking cursor; CSI 2 q asks for a steady block, CSI 1 q for a blinking
    // one, and CSI 0 q for the terminal's own again, which blinks.
    let mut term = start("printf 'one\\n'; sleep 1; printf '\\033[2 qtwo\\n'; sleep 1; printf '\\033[0 qthree\\n'; sleep 5");
    wait_for(&mut term, "the first line", |t| t.contains("one"));
    assert!(term.snapshot(true).cursor_blinking, "a program that asks nothing gets a blinking cursor");
    wait_for(&mut term, "the second line", |t| t.contains("two"));
    assert!(!term.snapshot(true).cursor_blinking, "CSI 2 q asks for a steady cursor");
    wait_for(&mut term, "the third line", |t| t.contains("three"));
    assert!(term.snapshot(true).cursor_blinking, "CSI 0 q gives the terminal's own cursor again, which blinks");
}

#[test]
fn closing_collects_the_ended_program_itself() {
    // The terminal's own close must collect its program once the hang-up has ended it: the window never waits on a
    // program, so a program left uncollected stays in the process table, dead, for as long as the app runs (one
    // for every shell closed; seen with the real Claude Code on November 30, 2026). Nothing here collects it. The
    // program takes a moment to end after the hang-up, as a shell does while the program in it ends.
    let term = start("trap 'sleep 0.5; exit 0' HUP; while true; do sleep 0.1; done");
    std::thread::sleep(Duration::from_millis(300));
    let child = term.child();
    drop(term);
    let deadline = Instant::now() + Duration::from_secs(3);
    let proc_dir = format!("/proc/{child}");
    while std::path::Path::new(&proc_dir).exists() {
        let state = std::fs::read_to_string(format!("{proc_dir}/stat")).unwrap_or_default();
        assert!(Instant::now() < deadline, "the program was not collected after its terminal closed: {}", state.trim());
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn a_program_that_never_reads_cannot_block_the_caller() {
    let mut term = start("sleep 300");
    let began = Instant::now();
    let megabyte = vec![b'x'; 1 << 20];
    for _ in 0..8 {
        term.write(&megabyte); // far more than a pseudo-terminal's buffer holds
    }
    assert!(began.elapsed() < Duration::from_secs(1), "writing blocked for {:?}", began.elapsed());
    let began = Instant::now();
    drop(term);
    assert!(began.elapsed() < Duration::from_secs(2), "closing blocked for {:?}", began.elapsed());
}

#[test]
fn the_named_variables_stay_out_of_the_program() {
    std::env::set_var("ECTO_TEST_SECRET_ONE", "leak");
    std::env::set_var("ECTO_TEST_KEEP", "kept");
    let mut term = Term::new(&Config {
        program: "echo one=[$ECTO_TEST_SECRET_ONE] keep=[$ECTO_TEST_KEEP] term=[$TERM]; sleep 5".into(),
        env_remove: vec!["ECTO_TEST_SECRET_*".into()],
        ..Config::default()
    })
    .unwrap();
    wait_for(&mut term, "the program's view of its environment", |t| t.contains("one=[] keep=[kept] term=[xterm-256color]"));

    // A variable that is set takes the place of the inherited one, and a new one is added.
    let mut term = Term::new(&Config {
        program: "echo keep=[$ECTO_TEST_KEEP] new=[$ECTO_TEST_NEW]; sleep 5".into(),
        env_set: vec![("ECTO_TEST_KEEP".into(), "replaced".into()), ("ECTO_TEST_NEW".into(), "added".into())],
        ..Config::default()
    })
    .unwrap();
    wait_for(&mut term, "the set variables", |t| t.contains("keep=[replaced] new=[added]"));
}

/// The view's layout in these tests: cells 8 pixels wide and 16 high, no padding.
const SHAPE: Geometry = Geometry { cell_width: 8, padding_left: 0, height: 24 * 16, repeat_interval_ms: 0 };

/// The pointer on a cell. A press lands on the cell's left edge and a drag near its right edge: libghostty takes
/// a cell into a selection only once the pointer is well into it, as Ghostty does.
fn at(term: &mut Term, kind: Pointer, col: u16, row: u16) {
    let within = if kind == Pointer::Press { 1.0 } else { 7.0 };
    term.pointer(kind, col, row, col as f64 * 8.0 + within, row as f64 * 16.0 + 8.0, SHAPE);
}

#[test]
fn a_drag_selects_text_and_the_frame_shows_it() {
    let mut term = start("printf 'alpha beta gamma\\nsecond line here\\n'; sleep 5");
    wait_for(&mut term, "two lines", |t| t.contains("second line here"));
    assert_eq!(term.selection_text(), None, "nothing is selected at first");

    at(&mut term, Pointer::Press, 6, 0);
    at(&mut term, Pointer::Drag, 9, 0);
    at(&mut term, Pointer::Release, 9, 0);
    assert_eq!(term.selection_text().as_deref(), Some("beta"));

    let frame = term.snapshot(true);
    let selected: u16 = frame.dirty[0].runs.iter().filter(|r| r.flags & RUN_HAS_BG != 0 && r.bg == 0x3a3a52).map(|r| r.cols).sum();
    assert_eq!(selected, 4, "four cells carry the selection's ground");

    // A drag across two rows takes the end of the first and the start of the second.
    at(&mut term, Pointer::Press, 11, 0);
    at(&mut term, Pointer::Drag, 5, 1);
    at(&mut term, Pointer::Release, 5, 1);
    assert_eq!(term.selection_text().as_deref(), Some("gamma\nsecond"));

    term.clear_selection();
    assert_eq!(term.selection_text(), None);
}

#[test]
fn a_double_press_selects_a_word_and_a_triple_press_a_line() {
    let mut term = start("printf 'alpha beta gamma\\n'; sleep 5");
    wait_for(&mut term, "the line", |t| t.contains("alpha beta gamma"));
    for _ in 0..2 {
        at(&mut term, Pointer::Press, 7, 0);
        at(&mut term, Pointer::Release, 7, 0);
    }
    assert_eq!(term.selection_text().as_deref(), Some("beta"));
    at(&mut term, Pointer::Press, 7, 0);
    at(&mut term, Pointer::Release, 7, 0);
    assert_eq!(term.selection_text().as_deref(), Some("alpha beta gamma"));
}

#[test]
fn a_program_that_asks_for_the_mouse_gets_it() {
    let mut term = start("printf '\\033[?1000h\\033[?1006h'; cat -v");
    wait_for(&mut term, "the program to start", |_| true);
    std::thread::sleep(Duration::from_millis(300));
    assert!(term.mouse_tracking(), "the program asked for the mouse");
    let layout = MouseLayout { width: 640, height: 384, cell_width: 8, cell_height: 16, ..MouseLayout::default() };
    // The pointer on column 3, row 2 (both counted from 1 in a report).
    assert!(term.mouse(MouseAction::Press, MouseButton::Left, Mods::NONE, 20.0, 24.0, layout));
    assert!(term.mouse(MouseAction::Release, MouseButton::Left, Mods::NONE, 20.0, 24.0, layout));
    assert!(term.mouse(MouseAction::Press, MouseButton::WheelUp, Mods::NONE, 20.0, 24.0, layout));
    wait_for(&mut term, "three mouse reports", |t| t.contains("^[[<0;3;2M^[[<0;3;2m^[[<64;3;2M"));
}

#[test]
fn a_program_that_did_not_ask_gets_no_mouse() {
    let mut term = start("cat -v");
    std::thread::sleep(Duration::from_millis(300));
    assert!(!term.mouse_tracking());
    let layout = MouseLayout { width: 640, height: 384, cell_width: 8, cell_height: 16, ..MouseLayout::default() };
    assert!(!term.mouse(MouseAction::Press, MouseButton::Left, Mods::NONE, 20.0, 24.0, layout));
}

#[test]
fn the_alternate_screen_is_known() {
    let mut term = start("printf '\\033[?1049h'; echo FULL; sleep 5");
    wait_for(&mut term, "the full-screen program", |t| t.contains("FULL"));
    assert!(term.alternate_screen());
}

// ---- Keys by the physical key (the layout gives the text, the key's place gives the key) ----

use ecto_term::{Autoscroll, Layout};

/// A program that takes keys raw and shows what arrived, with Kitty's keyboard flags set first when asked.
fn show_keys(kitty_flags: &str) -> Term {
    let set = if kitty_flags.is_empty() { String::new() } else { format!("printf '\\033[>{kitty_flags}u'; ") };
    let term = start(&format!("stty -isig -icanon -echo; {set}cat -v"));
    std::thread::sleep(Duration::from_millis(400));
    term
}

/// A press through the whole path a view takes: the layout's reading of the key, then the terminal.
fn press(term: &mut Term, layout: &mut Layout, xkb: u32, layout_char: char, mods: Mods, text: &str) {
    let typed = layout.press(xkb, layout_char as u32, mods, text).expect("a known key");
    term.key(typed.key, typed.unshifted, mods, &typed.text, KeyAction::Press);
}

// Native key codes of the X keyboard: the kernel's code from linux/input-event-codes.h plus 8.
const XKB_Q: u32 = 24; // KEY_Q is 16
const XKB_A: u32 = 38; // KEY_A is 30
const XKB_C: u32 = 54; // KEY_C is 46
const XKB_DIGIT_1: u32 = 10; // KEY_1 is 2
const XKB_ENTER: u32 = 36; // KEY_ENTER is 28
const XKB_ARROW_UP: u32 = 111; // KEY_UP is 103
const XKB_F1: u32 = 67; // KEY_F1 is 59
const XKB_Z: u32 = 52; // KEY_Z is 44

#[test]
fn a_native_key_code_names_the_key_by_its_place() {
    assert_eq!(Key::from_xkb_keycode(XKB_Q), Key::letter(16));
    assert_eq!(Key::from_xkb_keycode(XKB_A), Key::letter(0));
    assert_eq!(Key::from_xkb_keycode(XKB_Z), Key::letter(25));
    assert_eq!(Key::from_xkb_keycode(XKB_DIGIT_1), Key::digit(1));
    assert_eq!(Key::from_xkb_keycode(XKB_ENTER), Key::ENTER);
    assert_eq!(Key::from_xkb_keycode(XKB_ARROW_UP), Key::ARROW_UP);
    assert_eq!(Key::from_xkb_keycode(XKB_F1), Key::function(1));
    assert_eq!(Key::from_xkb_keycode(XKB_Q).letter_index(), Some(16));
    assert_eq!(Key::from_xkb_keycode(XKB_ENTER).letter_index(), None);
    assert_eq!(Key::from_xkb_keycode(0), Key::UNIDENTIFIED, "a missing code names no key");
    assert_eq!(Key::from_xkb_keycode(100_000), Key::UNIDENTIFIED, "an unknown code names no key");
}

#[test]
fn on_a_french_layout_the_key_in_the_q_place_is_reported_as_a_with_q_as_its_base() {
    // On AZERTY the key in the Q place types "a". Kitty's protocol reports the character (97) and, with
    // "report alternate keys" set, the key's place on a US keyboard (113) as the base layout key.
    let mut term = show_keys("5");
    let mut layout = Layout::new();
    press(&mut term, &mut layout, XKB_Q, 'A', Mods::CTRL, "\u{1}");
    wait_for(&mut term, "Ctrl and the key in the Q place", |t| t.contains("^[[97::113;5u"));
}

#[test]
fn on_a_french_layout_ctrl_and_the_key_in_the_q_place_is_ctrl_a() {
    let mut term = show_keys("");
    let mut layout = Layout::new();
    press(&mut term, &mut layout, XKB_Q, 'A', Mods::CTRL, "\u{1}");
    wait_for(&mut term, "Ctrl+A", |t| t.contains("^A"));
}

#[test]
fn on_a_russian_layout_ctrl_and_the_key_in_the_c_place_is_ctrl_c() {
    // Qt reports the key as the upper case Cyrillic letter (U+0421) and the text as the control character.
    let mut term = show_keys("");
    let mut layout = Layout::new();
    press(&mut term, &mut layout, XKB_C, '\u{421}', Mods::CTRL, "\u{3}");
    wait_for(&mut term, "Ctrl+C", |t| t.contains("^C"));
}

#[test]
fn on_a_russian_layout_alt_and_a_letter_reaches_a_program_that_asked_for_modifiers() {
    // The key in the A place types U+0444; with Alt held Kitty's protocol reports its code point and Alt.
    let mut term = show_keys("1");
    let mut layout = Layout::new();
    press(&mut term, &mut layout, XKB_A, '\u{424}', Mods::ALT, "\u{444}");
    wait_for(&mut term, "Alt and a Cyrillic letter", |t| t.contains("^[[1092;3u"));
}

#[test]
fn a_shifted_symbol_remembers_what_its_key_gives_unshifted() {
    let mut layout = Layout::new();
    // On a French layout the digit row gives "&" and, with Shift, "1".
    let plain = layout.press(XKB_DIGIT_1, '&' as u32, Mods::NONE, "&").unwrap();
    assert_eq!((plain.key, plain.unshifted, plain.text.as_str()), (Key::digit(1), '&' as u32, "&"));
    let shifted = layout.press(XKB_DIGIT_1, '1' as u32, Mods::SHIFT, "1").unwrap();
    assert_eq!((shifted.key, shifted.unshifted, shifted.text.as_str()), (Key::digit(1), '&' as u32, "1"));
    // A layout this has not heard from yet falls back to the key's character on a US keyboard.
    let mut fresh = Layout::new();
    let shifted = fresh.press(XKB_DIGIT_1, '!' as u32, Mods::SHIFT, "!").unwrap();
    assert_eq!(shifted.unshifted, '1' as u32);
}

#[test]
fn letters_keep_their_case_and_their_unshifted_form() {
    let mut layout = Layout::new();
    let low = layout.press(XKB_A, 'A' as u32, Mods::NONE, "a").unwrap();
    assert_eq!((low.key, low.unshifted, low.text.as_str()), (Key::letter(0), 'a' as u32, "a"));
    let high = layout.press(XKB_A, 'A' as u32, Mods::SHIFT, "A").unwrap();
    assert_eq!((high.unshifted, high.text.as_str()), ('a' as u32, "A"));
    // Ctrl swallows the text in Qt; the layout's character stands in for it, in the case the modifiers give.
    let ctrl = layout.press(XKB_A, 'A' as u32, Mods::CTRL, "\u{1}").unwrap();
    assert_eq!(ctrl.text, "a");
    let ctrl_shift = layout.press(XKB_A, 'A' as u32, Mods::CTRL | Mods::SHIFT, "\u{1}").unwrap();
    assert_eq!(ctrl_shift.text, "A");
}

#[test]
fn keys_that_type_nothing_carry_no_text() {
    let mut layout = Layout::new();
    let enter = layout.press(XKB_ENTER, 0, Mods::NONE, "\r").unwrap();
    assert_eq!((enter.key, enter.unshifted, enter.text.as_str()), (Key::ENTER, 0, ""));
    let up = layout.press(XKB_ARROW_UP, 0, Mods::NONE, "").unwrap();
    assert_eq!((up.key, up.text.as_str()), (Key::ARROW_UP, ""));
    assert!(layout.press(0, 'A' as u32, Mods::NONE, "a").is_none(), "no native code, so the caller decides");
}

// ---- A program that asks for every mouse move ----

#[test]
fn a_move_with_no_button_down_is_reported_only_in_any_motion_mode() {
    let layout = MouseLayout { width: 640, height: 384, cell_width: 8, cell_height: 16, ..MouseLayout::default() };
    // Press-only (1000), drag (1002) and any-motion (1003) reporting, each with the SGR format (1006).
    for (mode, reported) in [(1000, false), (1002, false), (1003, true)] {
        let mut term = start(&format!("printf '\\033[?{mode}h\\033[?1006h'; cat -v"));
        std::thread::sleep(Duration::from_millis(300));
        assert!(term.mouse_tracking(), "mode {mode} asks for the mouse");
        let sent = term.mouse(MouseAction::Motion, MouseButton::None, Mods::NONE, 20.0, 24.0, layout);
        assert_eq!(sent, reported, "mode {mode}: a move with no button down");
        if reported {
            // Column 3, row 2; the code is 35 (no button, plus 32 for motion).
            wait_for(&mut term, "the move", |t| t.contains("^[[<35;3;2M"));
            // The same cell again says nothing new, and another cell does.
            assert!(!term.mouse(MouseAction::Motion, MouseButton::None, Mods::NONE, 22.0, 26.0, layout));
            assert!(term.mouse(MouseAction::Motion, MouseButton::None, Mods::NONE, 60.0, 26.0, layout));
            wait_for(&mut term, "the move to another cell", |t| t.contains("^[[<35;8;2M"));
        }
    }
}

#[test]
fn a_move_with_no_button_down_outside_the_view_is_not_reported() {
    let layout = MouseLayout { width: 640, height: 384, cell_width: 8, cell_height: 16, ..MouseLayout::default() };
    let mut term = start("printf '\\033[?1003h\\033[?1006h'; cat -v");
    std::thread::sleep(Duration::from_millis(300));
    assert!(!term.mouse(MouseAction::Motion, MouseButton::None, Mods::NONE, -5.0, 24.0, layout));
}

// ---- Dragging a selection past an edge ----

/// Fill the screen and its history with numbered lines, then scroll the view up into the history.
fn numbered_history() -> Term {
    let mut term = start("seq 1 200; sleep 30");
    wait_for(&mut term, "the numbers", |t| t.contains("200"));
    term.scroll(-60);
    term
}

fn offset(term: &mut Term) -> u64 {
    term.snapshot(true).scroll_offset
}

#[test]
fn a_drag_held_past_the_bottom_edge_scrolls_and_extends_the_selection() {
    let mut term = numbered_history();
    let start_offset = offset(&mut term);
    at(&mut term, Pointer::Press, 0, 5);
    // The pointer goes below the last row, and stays there.
    let below = SHAPE.height as f64 + 4.0;
    let direction = term.pointer(Pointer::Drag, 0, 23, 4.0, below, SHAPE);
    assert_eq!(direction, Autoscroll::Down, "the gesture asks for a scroll down");
    let before = term.selection_text().unwrap_or_default().lines().count();
    for _ in 0..10 {
        assert_eq!(term.autoscroll_tick(0, 23, 4.0, below, SHAPE), Autoscroll::Down);
    }
    assert_eq!(offset(&mut term), start_offset + 10, "ten ticks scroll ten rows");
    let after = term.selection_text().unwrap_or_default().lines().count();
    assert!(after >= before + 10, "the selection grew by the rows scrolled past: {before} then {after} lines");
}

#[test]
fn a_drag_held_past_the_top_edge_scrolls_up_and_extends_the_selection() {
    let mut term = numbered_history();
    let start_offset = offset(&mut term);
    at(&mut term, Pointer::Press, 0, 18);
    let direction = term.pointer(Pointer::Drag, 0, 0, 4.0, -4.0, SHAPE);
    assert_eq!(direction, Autoscroll::Up);
    for _ in 0..7 {
        assert_eq!(term.autoscroll_tick(0, 0, 4.0, -4.0, SHAPE), Autoscroll::Up);
    }
    assert_eq!(offset(&mut term), start_offset - 7, "seven ticks scroll seven rows back");
    let lines = term.selection_text().unwrap_or_default().lines().count();
    assert!(lines >= 7 + 18, "the selection reaches the rows scrolled into view, got {lines} lines");
}

#[test]
fn a_drag_inside_the_view_asks_for_no_scroll_and_a_tick_then_does_nothing() {
    let mut term = numbered_history();
    let start_offset = offset(&mut term);
    at(&mut term, Pointer::Press, 0, 5);
    assert_eq!(term.pointer(Pointer::Drag, 3, 9, 28.0, 9.0 * 16.0 + 8.0, SHAPE), Autoscroll::None);
    assert_eq!(term.autoscroll_tick(3, 9, 28.0, 9.0 * 16.0 + 8.0, SHAPE), Autoscroll::None);
    assert_eq!(offset(&mut term), start_offset, "a tick with no scroll asked for moves nothing");
}

#[test]
fn letting_go_ends_the_scroll() {
    let mut term = numbered_history();
    at(&mut term, Pointer::Press, 0, 5);
    let below = SHAPE.height as f64 + 4.0;
    assert_eq!(term.pointer(Pointer::Drag, 0, 23, 4.0, below, SHAPE), Autoscroll::Down);
    assert_eq!(term.pointer(Pointer::Release, 0, 23, 4.0, below, SHAPE), Autoscroll::None);
    let held = offset(&mut term);
    assert_eq!(term.autoscroll_tick(0, 23, 4.0, below, SHAPE), Autoscroll::None);
    assert_eq!(offset(&mut term), held);
}

#[test]
fn the_named_colors_are_the_ones_given_and_change_while_the_program_runs() {
    use ecto_term::Colors;
    let mut named = [0u32; 16];
    for (at, color) in named.iter_mut().enumerate() {
        *color = 0x100000 + at as u32;
    }
    let colors = Colors { named: Some(named), ..Colors::default() };
    let mut term = Term::new(&Config { program: "printf '\\033[31mRED\\033[0m \\033[92mLIME\\033[0m \\033[38;5;196mCUBE\\033[0m\\n'; sleep 5".into(), cols: 80, rows: 24, colors, ..Config::default() })
        .expect("the terminal starts");
    wait_for(&mut term, "the colored line", |t| t.contains("CUBE"));
    let fg_of = |term: &mut Term, word: &str| {
        let frame = term.snapshot(true);
        let row = &frame.dirty[0];
        let text_of = |run: &ecto_term::Run| String::from_utf16_lossy(&row.text[run.start as usize..(run.start + run.len) as usize]);
        row.runs.iter().find(|r| text_of(r).trim_end() == word).unwrap_or_else(|| panic!("a run for {word}")).fg
    };
    assert_eq!(fg_of(&mut term, "RED"), 0x100001, "red is the second of the sixteen");
    assert_eq!(fg_of(&mut term, "LIME"), 0x10000a, "bright green is the eleventh");
    assert_eq!(fg_of(&mut term, "CUBE"), 0xff0000, "the color cube past the sixteen is every terminal's own");
    // The window turns light: the words already printed take the new colors.
    named[1] = 0xb91c1c;
    term.set_colors(Colors { named: Some(named), ..Colors::default() });
    assert_eq!(fg_of(&mut term, "RED"), 0xb91c1c);
    // With none given, the library's own red comes back, which is neither.
    term.set_colors(Colors::default());
    let own = fg_of(&mut term, "RED");
    assert!(own != 0xb91c1c && own != 0x100001, "the library's own red, got {own:06x}");
}
