//! What the C++ terminal view may ask of a session's terminal, and the frame it gets back. The terminal itself
//! is the `ecto-term` crate; this file only carries its types across to C++.

#[cxx_qt::bridge(namespace = "ecto")]
pub mod ffi {
    /// A stretch of one row drawn in one style. Mirrors `ecto_term::Run`.
    struct Run {
        start: u32,
        len: u32,
        col: u16,
        cols: u16,
        fg: u32,
        bg: u32,
        flags: u16,
    }

    struct RowOut {
        y: u16,
        text: Vec<u16>,
        runs: Vec<Run>,
    }

    /// The program's own prompt at the bottom of the screen: its rows (`from` is -1 when there is none) and the
    /// words the window should carry for it.
    struct TailOut {
        from: i32,
        until: i32,
        text: String,
        /// The first row of Claude Code's own list under its prompt box, which is drawn; -1 for none.
        list_from: i32,
        /// The words of that list's rows, top to bottom.
        list: Vec<String>,
        /// What the program's own line holds up to its cursor, and whether that could be read.
        line: String,
        line_known: bool,
        /// The prompt's rows stay drawn (a prompt the shell marks); otherwise the view leaves them undrawn.
        drawn: bool,
        /// Claude Code's mark for Remote Control under its prompt box, in its own word ("active", "connecting",
        /// "reconnecting", "failed"); empty when there is no mark.
        remote: String,
    }

    /// One of the shell's commands with a row in view (see `ecto_term::blocks`). The rows count from the view's top
    /// and may lie above it or below it. `state`: 0 still running, 1 ended with `code`, 2 ended with no code said.
    struct BlockOut {
        id: u32,
        first: i32,
        last: i32,
        output: i32,
        state: u8,
        code: i32,
        ms: u64,
        command_known: bool,
    }

    /// A stretch of one row that a link covers.
    struct LinkSpan {
        row: u16,
        col: u16,
        cols: u16,
    }

    /// The web address under a cell, and the cells it covers; an empty address for none.
    struct LinkOut {
        url: String,
        spans: Vec<LinkSpan>,
    }

    /// Where one mark's row is. `state`: 0 on the viewport row `row`, 1 not in view, 2 gone.
    struct MarkAt {
        id: u32,
        state: u8,
        row: u16,
    }

    struct Frame {
        full: bool,
        cols: u16,
        rows: u16,
        dirty: Vec<RowOut>,
        bg: u32,
        fg: u32,
        cursor_visible: bool,
        cursor_x: u16,
        cursor_y: u16,
        /// 0 bar, 1 block, 2 underline, 3 hollow block.
        cursor_style: u8,
        /// Whether the cursor blinks (the program may ask for a steady one).
        cursor_blinking: bool,
        cursor_color: u32,
        blocks: Vec<BlockOut>,
        /// The row the prompt now waiting starts on, or -1.
        waiting_from: i32,
        scroll_total: u64,
        scroll_offset: u64,
        scroll_len: u64,
        marks: Vec<MarkAt>,
        /// The first row of the program's own prompt, which the view leaves undrawn; -1 for none.
        tail_from: i32,
        /// Those rows stay drawn all the same (a prompt the shell marks).
        tail_drawn: bool,
        /// The first row of Claude Code's own list in it, which the view draws after all; -1 for none.
        tail_list_from: i32,
    }

    struct Stats {
        bytes_in: u64,
        snapshots: u64,
        snapshot_us_last: u64,
        snapshot_us_max: u64,
        snapshot_us_mean: u64,
        rows_built: u64,
    }

    /// How a terminal starts. Colors are 0xRRGGBB, from the window's theme.
    struct Start<'a> {
        program: &'a str,
        directory: &'a str,
        /// Variables to set for the program: one `NAME=value` on each line.
        environment: &'a str,
        /// Whether the person's own shell is set up to send the marks its commands are shown as blocks from.
        marks: bool,
        /// Whether that shell's prompt is Ectoshell's own (the folder and branch on a line, the command under it in
        /// bold), as the blocks are drawn; otherwise the person's own prompt stays.
        prompt: bool,
        cols: u16,
        rows: u16,
        cell_width: u32,
        cell_height: u32,
        foreground: u32,
        background: u32,
        selection: u32,
        /// The sixteen colors programs name, as sixteen numbers like "b91c1c" with spaces between, in the
        /// terminal's order; anything else leaves the terminal library's own.
        named: &'a str,
    }

    extern "Rust" {
        type TermSession;

        fn term_new(start: &Start) -> Box<TermSession>;
        /// Why the terminal did not start; empty when it did.
        fn error(self: &TermSession) -> String;
        fn wake_fd(self: &TermSession) -> i32;
        /// The process id of the terminal's first program (the shell), or 0 when there is none.
        fn child(self: &TermSession) -> i32;
        fn resize(self: &mut TermSession, cols: u16, rows: u16, cell_w: u32, cell_h: u32);
        fn snapshot(self: &mut TermSession, force_full: bool) -> Frame;
        /// A key from Qt: its key code, modifier flags, text and native scan code (0 when Qt has none).
        /// `action`: 0 release, 1 press, 2 repeat.
        fn key(self: &mut TermSession, qt_key: i32, qt_mods: u32, text: &str, action: u8, scan_code: u32) -> bool;
        /// The letter (0 is A, 25 is Z) on the key at a native scan code, or -1 when it is not a letter key. A
        /// shortcut uses it to find its key on a layout whose own character for that key is not Latin.
        fn physical_letter(scan_code: u32) -> i32;
        fn paste(self: &mut TermSession, text: &str);
        fn write_text(self: &mut TermSession, text: &str);
        fn scroll(self: &mut TermSession, delta_rows: i32);
        /// Back to the foot of the scrollback, where the newest lines are.
        fn scroll_to_bottom(self: &mut TermSession);
        /// New starting colors (0xRRGGBB), when the window's theme changes.
        fn set_colors(self: &mut TermSession, foreground: u32, background: u32, selection: u32, named: &str);
        fn focus(self: &mut TermSession, gained: bool);
        fn screen_text(self: &mut TermSession) -> String;
        fn stats(self: &TermSession) -> Stats;
        /// The new title, or a single NUL character when it has not changed.
        fn take_title(self: &mut TermSession) -> String;
        fn exited(self: &TermSession) -> bool;
        /// The mouse over the terminal, for selecting. `kind`: 0 press, 1 drag, 2 release. `col` and `row` name the
        /// cell under the pointer; `x` and `y` are the pointer in the view's pixels. Returns which way a held
        /// drag wants the view to scroll: 0 not at all, 1 up, 2 down.
        #[allow(clippy::too_many_arguments)]
        fn pointer(
            self: &mut TermSession,
            kind: u8,
            col: u16,
            row: u16,
            x: f64,
            y: f64,
            cell_w: u32,
            pad_left: u32,
            height: u32,
            repeat_ms: u32,
        ) -> u8;
        /// One step of a drag held past the top or bottom edge, on a timer: scrolls one row and carries the
        /// selection on. The arguments are the held pointer's, as for `pointer`. Returns the direction still
        /// wanted (0 means stop the timer).
        #[allow(clippy::too_many_arguments)]
        fn autoscroll_tick(
            self: &mut TermSession,
            col: u16,
            row: u16,
            x: f64,
            y: f64,
            cell_w: u32,
            pad_left: u32,
            height: u32,
        ) -> u8;
        fn clear_selection(self: &mut TermSession);
        /// Whether the program asked to be told about the mouse.
        fn mouse_tracking(self: &TermSession) -> bool;
        /// Whether a full-screen program has the screen.
        fn alternate_screen(self: &TermSession) -> bool;
        /// A mouse event for the program. `action`: 0 press, 1 release, 2 motion. `button`: 0 none, 1 left,
        /// 2 right, 3 middle, 4 wheel up, 5 wheel down. Positions and sizes are in the view's pixels.
        #[allow(clippy::too_many_arguments)]
        fn mouse(
            self: &mut TermSession,
            action: u8,
            button: u8,
            qt_mods: u32,
            x: f32,
            y: f32,
            width: u32,
            height: u32,
            cell_w: u32,
            cell_h: u32,
            pad_x: u32,
            pad_y: u32,
            any_pressed: bool,
        ) -> bool;
        /// The selected text; empty when nothing is selected.
        fn selection_text(self: &mut TermSession) -> String;
        /// A block's output, and the command it ran as it was typed; empty when there is no such block, or the
        /// shell did not say where the typed words start.
        fn block_output(self: &mut TermSession, id: u32) -> String;
        fn block_command(self: &mut TermSession, id: u32) -> String;
        /// The web address under a cell of the view (see `ecto_term::links`).
        fn link_at(self: &mut TermSession, col: u16, row: u16) -> LinkOut;
        /// Hold a place on the lowest row in view whose text holds every one of `words` (one on each line of
        /// `words`). With `under` set, a result line starting with it right below takes the mark; with
        /// `need_result` too, a line with no such result line below it is not marked. Returns the mark's number,
        /// or 0 when no row matches.
        fn settle_mark(self: &mut TermSession, id: u32, sets: &str, under: &str, taken: &[u32], turn_starts: &str, turn_not_under: &str) -> u32;
        fn mark_line(self: &mut TermSession, words: &str, under: &str, need_result: bool, turn_starts: &str, turn_not_under: &str) -> u32;
        fn drop_mark(self: &mut TermSession, id: u32);
        /// Where every held mark's row is now.
        fn mark_places(self: &mut TermSession) -> Vec<MarkAt>;
        /// Look for a program's own prompt at the bottom of the screen: 0 for none, 1 a shell's, 2 Claude Code's
        /// prompt box, 3 Claude Code's own question about a tool.
        fn look_for_tail(self: &mut TermSession, kind: u8);
        /// The prompt as the screen stands now.
        fn tail(self: &mut TermSession) -> TailOut;
    }

    unsafe extern "C++" {
        include!("app_init.h");
        /// Settings Qt needs before the application object exists (for the browser panel's Chromium).
        fn pre_app_init();
        /// Registers the fonts shipped inside the program. Call once the application object exists.
        fn load_fonts() -> i32;
        /// Gives every window the product's mark as its icon. Call once the application object exists.
        fn set_window_icon() -> bool;
        /// Points the browser at Ectoshell's own copy of the inspector where the system has none. Call once the
        /// application object exists, before any page is made.
        fn inspector_setup() -> bool;
    }
}

use ecto_term::{Autoscroll, Colors, Config, CursorStyle, Geometry, Key, KeyAction, Layout, MarkId, MarkPlace, MouseAction, MouseButton, MouseLayout, Pointer, Term};

/// A terminal, or the reason there is none.
pub struct TermSession {
    term: Option<Term>,
    error: String,
    /// What the keyboard layout has given each key so far.
    layout: Layout,
}

/// The letter (0 is A, 25 is Z) on the key at a native scan code, or -1.
pub fn physical_letter(scan_code: u32) -> i32 {
    Key::from_xkb_keycode(scan_code).letter_index().map_or(-1, i32::from)
}

/// A check (a run with a list of steps) types commands into a shell. They are not the person's, and must never
/// reach the person's own shell history, so the shell is told to keep its history nowhere: bash and zsh by
/// `HISTFILE`, fish by an empty `fish_history`. (A shell setup that names its own history file undoes this.)
fn check_shell_env() -> Vec<(String, String)> {
    if std::env::var_os("ECTO_SCRIPT").is_none() {
        return Vec::new();
    }
    vec![("HISTFILE".to_string(), "/dev/null".to_string()), ("fish_history".to_string(), String::new())]
}

/// The setup the person's own shell is started with, so it sends the marks blocks are made from (see
/// `ecto_term::blocks` and the files in `shell/`): the words to start it with and what to add to its environment.
/// Bash is started with a startup file of the app's own (`--rcfile`) that reads the person's `.bashrc` first. Zsh
/// is started with `ZDOTDIR` naming a folder whose `.zshenv` puts `ZDOTDIR` back (as `ECTOSHELL_ZDOTDIR` hands it
/// over) and reads the person's own; zsh then reads the person's `.zshrc` as always. Fish is started with a command
/// it runs after the person's configuration (`--init-command`). The files are written beside the app's other files
/// of the run; nothing of the person's own setup is touched. Another shell is started as it is, with no marks. The
/// settings switch it off for shells opened afterward (`Start::marks`), and `ECTO_NO_SHELL_MARKS` set to anything
/// switches it off for the whole run.
struct ShellSetup {
    args: Vec<String>,
    env: Vec<(String, String)>,
}

fn shell_setup() -> ShellSetup {
    const BASH: &str = include_str!("../shell/ectoshell.bash");
    const ZSH: &str = include_str!("../shell/ectoshell.zsh");
    const FISH: &str = include_str!("../shell/ectoshell.fish");
    let none = || ShellSetup { args: Vec::new(), env: Vec::new() };
    if std::env::var_os("ECTO_NO_SHELL_MARKS").is_some() {
        return none();
    }
    let shell = std::env::var("SHELL").unwrap_or_default();
    let name = std::path::Path::new(&shell).file_name().and_then(|name| name.to_str()).unwrap_or_default().to_string();
    let dir = crate::claude::runtime_dir().join("shell");
    let (file, text) = match name.as_str() {
        "bash" => (dir.join("ectoshell.bash"), BASH),
        "zsh" => (dir.join("zsh").join(".zshenv"), ZSH),
        "fish" => (dir.join("ectoshell.fish"), FISH),
        _ => return none(),
    };
    let written = (|| -> std::io::Result<()> {
        use std::os::unix::fs::DirBuilderExt;
        std::fs::DirBuilder::new().recursive(true).mode(0o700).create(file.parent().unwrap_or(&dir))?;
        if std::fs::read_to_string(&file).ok().as_deref() != Some(text) {
            std::fs::write(&file, text)?;
        }
        Ok(())
    })();
    if let Err(e) = written {
        eprintln!("ectoshell: could not write the shell's setup file ({e}); commands will not be shown as blocks");
        return none();
    }
    let path = file.to_string_lossy().into_owned();
    match name.as_str() {
        "bash" => ShellSetup { args: vec!["--rcfile".to_string(), path], env: Vec::new() },
        "zsh" => {
            let folder = file.parent().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
            let mut env = vec![("ZDOTDIR".to_string(), folder)];
            if let Some(theirs) = std::env::var_os("ZDOTDIR") {
                env.push(("ECTOSHELL_ZDOTDIR".to_string(), theirs.to_string_lossy().into_owned()));
            }
            ShellSetup { args: Vec::new(), env }
        }
        _ => {
            // The file's name in fish's own quotes: a backslash and a single quote are escaped.
            let quoted = format!("'{}'", path.replace('\\', "\\\\").replace('\'', "\\'"));
            ShellSetup { args: vec!["--init-command".to_string(), format!("source {quoted}")], env: Vec::new() }
        }
    }
}

/// With blocks switched off: fish from version 4 sends the marks by itself, so it is told not to for this shell
/// alone (its `mark-prompt` feature). Bash and zsh send none without the setup.
fn shell_unmarked() -> ShellSetup {
    let shell = std::env::var("SHELL").unwrap_or_default();
    let fish = std::path::Path::new(&shell).file_name().and_then(|name| name.to_str()) == Some("fish");
    ShellSetup { args: if fish { vec!["--features".to_string(), "no-mark-prompt".to_string()] } else { Vec::new() }, env: Vec::new() }
}

/// The sixteen named colors from their text (see `Start::named`): exactly sixteen numbers, or none at all.
fn named_colors(text: &str) -> Option<[u32; 16]> {
    let colors: Vec<u32> = text.split_whitespace().map(|word| u32::from_str_radix(word, 16).ok().filter(|c| *c <= 0xff_ffff)).collect::<Option<_>>()?;
    colors.try_into().ok()
}

pub fn term_new(start: &ffi::Start) -> Box<TermSession> {
    let setup = if !start.program.is_empty() {
        ShellSetup { args: Vec::new(), env: Vec::new() }
    } else if start.marks {
        shell_setup()
    } else {
        shell_unmarked()
    };
    let config = Config {
        program: start.program.to_string(),
        directory: start.directory.to_string(),
        cols: start.cols,
        rows: start.rows,
        cell_width: start.cell_width,
        cell_height: start.cell_height,
        colors: Colors { foreground: start.foreground, background: start.background, selection: start.selection, named: named_colors(start.named) },
        shell_args: setup.args,
        // A Claude Code started inside must not think it is nested in a session that launched the app.
        env_remove: vec!["CLAUDECODE".into(), "CLAUDE_CODE_*".into()],
        env_set: start
            .environment
            .lines()
            .filter_map(|line| line.split_once('='))
            .map(|(name, value)| (name.to_string(), value.to_string()))
            .chain(check_shell_env())
            .chain(setup.env)
            .chain((start.program.is_empty() && start.marks && start.prompt).then(|| ("ECTOSHELL_PROMPT".to_string(), "1".to_string())))
            .collect(),
        ..Config::default()
    };
    Box::new(match Term::new(&config) {
        Ok(term) => TermSession { term: Some(term), error: String::new(), layout: Layout::new() },
        Err(e) => TermSession { term: None, error: e.to_string(), layout: Layout::new() },
    })
}

fn mark_at((id, place): (MarkId, MarkPlace)) -> ffi::MarkAt {
    match place {
        MarkPlace::Row(row) => ffi::MarkAt { id: id.0, state: 0, row },
        MarkPlace::OutOfView => ffi::MarkAt { id: id.0, state: 1, row: 0 },
        MarkPlace::Gone => ffi::MarkAt { id: id.0, state: 2, row: 0 },
    }
}

fn autoscroll_code(direction: Autoscroll) -> u8 {
    match direction {
        Autoscroll::None => 0,
        Autoscroll::Up => 1,
        Autoscroll::Down => 2,
    }
}

impl TermSession {
    fn error(&self) -> String {
        self.error.clone()
    }

    fn child(&self) -> i32 {
        self.term.as_ref().map_or(0, Term::child)
    }

    fn wake_fd(&self) -> i32 {
        self.term.as_ref().map_or(-1, Term::wake_fd)
    }

    fn resize(&mut self, cols: u16, rows: u16, cell_w: u32, cell_h: u32) {
        if let Some(term) = &mut self.term {
            term.resize(cols, rows, cell_w, cell_h);
        }
    }

    fn snapshot(&mut self, force_full: bool) -> ffi::Frame {
        let frame = self.term.as_mut().map(|term| term.snapshot(force_full)).unwrap_or_default();
        ffi::Frame {
            full: frame.full,
            cols: frame.cols,
            rows: frame.rows,
            dirty: frame
                .dirty
                .into_iter()
                .map(|row| ffi::RowOut {
                    y: row.y,
                    text: row.text,
                    runs: row
                        .runs
                        .into_iter()
                        .map(|r| ffi::Run { start: r.start, len: r.len, col: r.col, cols: r.cols, fg: r.fg, bg: r.bg, flags: r.flags })
                        .collect(),
                })
                .collect(),
            bg: frame.bg,
            fg: frame.fg,
            cursor_visible: frame.cursor_visible,
            cursor_blinking: frame.cursor_blinking,
            cursor_x: frame.cursor_x,
            cursor_y: frame.cursor_y,
            cursor_style: match frame.cursor_style {
                CursorStyle::Bar => 0,
                CursorStyle::Block => 1,
                CursorStyle::Underline => 2,
                CursorStyle::HollowBlock => 3,
            },
            cursor_color: frame.cursor_color,
            scroll_total: frame.scroll_total,
            scroll_offset: frame.scroll_offset,
            scroll_len: frame.scroll_len,
            marks: frame.marks.into_iter().map(mark_at).collect(),
            waiting_from: frame.waiting.map_or(-1, i32::from),
            blocks: frame
                .blocks
                .iter()
                .map(|block| {
                    let (state, code) = match block.ended {
                        ecto_term::blocks::Ended::Not => (0, 0),
                        ecto_term::blocks::Ended::With(Some(code)) => (1, code),
                        ecto_term::blocks::Ended::With(None) => (2, 0),
                    };
                    ffi::BlockOut { id: block.id, first: block.first, last: block.last, output: block.output, state, code, ms: block.ms, command_known: block.command_known }
                })
                .collect(),
            tail_from: frame.tail.as_ref().map_or(-1, |tail| i32::from(tail.from)),
            tail_drawn: frame.tail.as_ref().is_some_and(|tail| tail.drawn),
            tail_list_from: frame.tail.as_ref().and_then(|tail| tail.list_from).map_or(-1, i32::from),
        }
    }

    fn key(&mut self, qt_key: i32, qt_mods: u32, text: &str, action: u8, scan_code: u32) -> bool {
        let Some(term) = &mut self.term else { return false };
        let mods = crate::qt_keys::mods(qt_mods);
        // By the key's place when Qt says it; otherwise (a test's key, or a platform with no scan codes) by the
        // character, which is right for a US layout only.
        let (key, unshifted, text) = match self.layout.press(scan_code, crate::qt_keys::layout_char(qt_key), mods, text) {
            Some(typed) => (typed.key, typed.unshifted, typed.text),
            None => {
                let (key, unshifted) = crate::qt_keys::key(qt_key, qt_mods);
                (key, unshifted, text.to_string())
            }
        };
        let action = match action {
            0 => KeyAction::Release,
            2 => KeyAction::Repeat,
            _ => KeyAction::Press,
        };
        term.key(key, unshifted, mods, &text, action)
    }

    fn paste(&mut self, text: &str) {
        if let Some(term) = &mut self.term {
            term.paste(text);
        }
    }

    fn write_text(&mut self, text: &str) {
        if let Some(term) = &mut self.term {
            term.write(text.as_bytes());
        }
    }

    fn set_colors(&mut self, foreground: u32, background: u32, selection: u32, named: &str) {
        if let Some(term) = &mut self.term {
            term.set_colors(Colors { foreground, background, selection, named: named_colors(named) });
        }
    }

    fn scroll(&mut self, delta_rows: i32) {
        if let Some(term) = &mut self.term {
            term.scroll(delta_rows);
        }
    }

    fn scroll_to_bottom(&mut self) {
        if let Some(term) = &mut self.term {
            term.scroll_to_bottom_view();
        }
    }

    fn focus(&mut self, gained: bool) {
        if let Some(term) = &mut self.term {
            term.focus(gained);
        }
    }

    fn screen_text(&mut self) -> String {
        self.term.as_mut().map(Term::screen_text).unwrap_or_default()
    }

    fn stats(&self) -> ffi::Stats {
        let s = self.term.as_ref().map(Term::stats).unwrap_or_default();
        ffi::Stats {
            bytes_in: s.bytes_in,
            snapshots: s.snapshots,
            snapshot_us_last: s.snapshot_us_last,
            snapshot_us_max: s.snapshot_us_max,
            snapshot_us_mean: s.snapshot_us_mean,
            rows_built: s.rows_built,
        }
    }

    fn take_title(&mut self) -> String {
        self.term.as_mut().and_then(Term::take_title).unwrap_or_else(|| "\u{0}".to_string())
    }

    #[allow(clippy::too_many_arguments)]
    fn pointer(&mut self, kind: u8, col: u16, row: u16, x: f64, y: f64, cell_w: u32, pad_left: u32, height: u32, repeat_ms: u32) -> u8 {
        let Some(term) = &mut self.term else { return 0 };
        let kind = match kind {
            0 => Pointer::Press,
            1 => Pointer::Drag,
            _ => Pointer::Release,
        };
        let geometry = Geometry { cell_width: cell_w, padding_left: pad_left, height, repeat_interval_ms: repeat_ms };
        autoscroll_code(term.pointer(kind, col, row, x, y, geometry))
    }

    #[allow(clippy::too_many_arguments)]
    fn autoscroll_tick(&mut self, col: u16, row: u16, x: f64, y: f64, cell_w: u32, pad_left: u32, height: u32) -> u8 {
        let Some(term) = &mut self.term else { return 0 };
        let geometry = Geometry { cell_width: cell_w, padding_left: pad_left, height, repeat_interval_ms: 0 };
        autoscroll_code(term.autoscroll_tick(col, row, x, y, geometry))
    }

    fn clear_selection(&mut self) {
        if let Some(term) = &mut self.term {
            term.clear_selection();
        }
    }

    fn mouse_tracking(&self) -> bool {
        self.term.as_ref().is_some_and(Term::mouse_tracking)
    }

    fn alternate_screen(&self) -> bool {
        self.term.as_ref().is_some_and(Term::alternate_screen)
    }

    #[allow(clippy::too_many_arguments)]
    fn mouse(&mut self, action: u8, button: u8, qt_mods: u32, x: f32, y: f32, width: u32, height: u32, cell_w: u32, cell_h: u32, pad_x: u32, pad_y: u32, any_pressed: bool) -> bool {
        let Some(term) = &mut self.term else { return false };
        let action = match action {
            0 => MouseAction::Press,
            1 => MouseAction::Release,
            _ => MouseAction::Motion,
        };
        let button = match button {
            1 => MouseButton::Left,
            2 => MouseButton::Right,
            3 => MouseButton::Middle,
            4 => MouseButton::WheelUp,
            5 => MouseButton::WheelDown,
            _ => MouseButton::None,
        };
        let layout = MouseLayout {
            width,
            height,
            cell_width: cell_w,
            cell_height: cell_h,
            padding_left: pad_x,
            padding_right: pad_x,
            padding_top: pad_y,
            padding_bottom: pad_y,
            any_button_pressed: any_pressed,
        };
        term.mouse(action, button, crate::qt_keys::mods(qt_mods), x, y, layout)
    }

    fn block_output(&mut self, id: u32) -> String {
        self.term.as_mut().and_then(|term| term.block_output(id)).unwrap_or_default()
    }

    fn block_command(&mut self, id: u32) -> String {
        self.term.as_mut().and_then(|term| term.block_command(id)).unwrap_or_default()
    }

    fn link_at(&mut self, col: u16, row: u16) -> ffi::LinkOut {
        match self.term.as_mut().and_then(|term| term.link_at(col, row)) {
            Some(link) => ffi::LinkOut { url: link.url, spans: link.spans.into_iter().map(|(row, col, cols)| ffi::LinkSpan { row, col, cols }).collect() },
            None => ffi::LinkOut { url: String::new(), spans: Vec::new() },
        }
    }

    fn selection_text(&mut self) -> String {
        self.term.as_mut().and_then(Term::selection_text).unwrap_or_default()
    }

    /// `sets` holds the sets of words the mark's line may hold: a set to a paragraph (parted by an empty line), a
    /// word to a line. The new mark when the mark was moved (see `Term::settle_mark`), or 0.
    fn settle_mark(&mut self, id: u32, sets: &str, under: &str, taken: &[u32], turn_starts: &str, turn_not_under: &str) -> u32 {
        let Some(term) = &mut self.term else { return 0 };
        let sets: Vec<Vec<&str>> = sets.split("\n\n").map(|set| set.lines().filter(|w| !w.is_empty()).collect()).collect();
        let taken: Vec<ecto_term::MarkId> = taken.iter().map(|id| ecto_term::MarkId(*id)).collect();
        let starts: Vec<&str> = turn_starts.lines().filter(|w| !w.is_empty()).collect();
        let turn = ecto_term::TurnStart { starts: &starts, not_under: turn_not_under };
        term.settle_mark(ecto_term::MarkId(id), &sets, under, &taken, if starts.is_empty() { None } else { Some(&turn) }).map_or(0, |id| id.0)
    }

    /// `turn_starts` (one to a line) and `turn_not_under` are the lines that start a turn, when only the last
    /// turn's lines are to be looked at (see `Term::mark_lowest_in_last_turn`); empty for every line in view.
    fn mark_line(&mut self, words: &str, under: &str, need_result: bool, turn_starts: &str, turn_not_under: &str) -> u32 {
        let Some(term) = &mut self.term else { return 0 };
        let words: Vec<&str> = words.lines().filter(|w| !w.is_empty()).collect();
        let starts: Vec<&str> = turn_starts.lines().filter(|w| !w.is_empty()).collect();
        let mark = if !starts.is_empty() {
            term.mark_lowest_in_last_turn(&words, under, need_result, &ecto_term::TurnStart { starts: &starts, not_under: turn_not_under })
        } else if need_result {
            term.mark_lowest_with_result(&words, under)
        } else {
            term.mark_lowest(&words, under)
        };
        mark.map_or(0, |id| id.0)
    }

    fn drop_mark(&mut self, id: u32) {
        if let Some(term) = &mut self.term {
            term.drop_mark(MarkId(id));
        }
    }

    fn look_for_tail(&mut self, kind: u8) {
        use ecto_term::tail::TailKind;
        if let Some(term) = &mut self.term {
            term.look_for_tail(match kind {
                1 => Some(TailKind::Shell),
                2 => Some(TailKind::Claude),
                3 => Some(TailKind::Asking),
                _ => None,
            });
        }
    }

    fn tail(&mut self) -> ffi::TailOut {
        match self.term.as_mut().and_then(|term| term.tail()) {
            Some(tail) => ffi::TailOut {
                from: i32::from(tail.from),
                until: i32::from(tail.until),
                text: tail.text,
                list_from: tail.list_from.map_or(-1, i32::from),
                list: tail.list,
                line_known: tail.line.is_some(),
                line: tail.line.unwrap_or_default(),
                drawn: tail.drawn,
                remote: tail.remote.map(|remote| remote.word).unwrap_or_default(),
            },
            None => ffi::TailOut { from: -1, until: -1, text: String::new(), list_from: -1, list: Vec::new(), line: String::new(), line_known: false, drawn: false, remote: String::new() },
        }
    }

    fn mark_places(&mut self) -> Vec<ffi::MarkAt> {
        self.term.as_mut().map(|term| term.mark_places().into_iter().map(mark_at).collect()).unwrap_or_default()
    }

    fn exited(&self) -> bool {
        self.term.as_ref().is_none_or(Term::exited)
    }
}
