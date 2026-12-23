//! The terminal behind a session: a program on a pseudo-terminal, libghostty-vt reading what it prints, and the
//! screen handed out as rows of styled runs.
//!
//! Nothing here knows about Qt or the window. A view asks for a [`Frame`] when it wants to draw, and sends keys,
//! pastes and size changes back.
//!
//! Threads, after Alacritty and Zed:
//! - the **reader** takes the program's output and feeds libghostty under a lock;
//! - the **writer** owns every write to the program, so neither the reader nor the window can block on one;
//! - the **window** takes the lock only long enough to copy the screen into libghostty's render state, then walks
//!   that copy with the lock released.

pub mod blocks;
mod ghostty;
pub mod keys;
pub mod links;
pub mod tail;

use ghostty as g;
use std::ffi::{c_void, CString};
use std::io;
use std::mem::{size_of, zeroed};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{channel, Sender};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread::JoinHandle;
use std::collections::VecDeque;
use std::time::{Duration, Instant};

pub use keys::{Key, KeyAction, Layout, Mods, Typed};

/// A run has a ground of its own (`bg` counts).
pub const RUN_HAS_BG: u16 = 1;
pub const RUN_BOLD: u16 = 2;
pub const RUN_ITALIC: u16 = 4;
pub const RUN_UNDERLINE: u16 = 8;
pub const RUN_STRIKE: u16 = 16;
/// One glyph that must sit exactly on its cell (anything outside printable ASCII).
pub const RUN_GRID: u16 = 32;

/// A stretch of one row drawn in one style.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Run {
    /// Where the run's text starts in the row's UTF-16 text, and how many units it takes.
    pub start: u32,
    pub len: u32,
    /// First column, and how many columns the run covers.
    pub col: u16,
    pub cols: u16,
    /// Colors as 0xRRGGBB.
    pub fg: u32,
    pub bg: u32,
    pub flags: u16,
}

#[derive(Clone, Debug, Default)]
pub struct Row {
    pub y: u16,
    pub text: Vec<u16>,
    pub runs: Vec<Run>,
}

impl Row {
    /// The row as plain text, `cols` wide before trailing blanks are cut.
    pub fn to_text(&self, cols: usize) -> String {
        let mut line = vec![' '; cols];
        for run in &self.runs {
            let units = &self.text[run.start as usize..(run.start + run.len) as usize];
            let chars = char::decode_utf16(units.iter().copied()).map(|c| c.unwrap_or('?'));
            if run.flags & RUN_GRID != 0 {
                if let (Some(slot), Some(ch)) = (line.get_mut(run.col as usize), chars.into_iter().next()) {
                    *slot = ch;
                }
            } else {
                for (i, ch) in chars.enumerate() {
                    if let Some(slot) = line.get_mut(run.col as usize + i) {
                        *slot = ch;
                    }
                }
            }
        }
        line.iter().collect::<String>().trim_end().to_string()
    }
}

/// A mouse event reported to a program that asked for the mouse.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MouseAction {
    Press,
    Release,
    Motion,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MouseButton {
    /// Motion with no button held.
    None,
    Left,
    Right,
    Middle,
    WheelUp,
    WheelDown,
}

/// The view's layout in its own pixels, for turning a pointer position into a cell.
#[derive(Clone, Copy, Debug, Default)]
pub struct MouseLayout {
    pub width: u32,
    pub height: u32,
    pub cell_width: u32,
    pub cell_height: u32,
    pub padding_left: u32,
    pub padding_right: u32,
    pub padding_top: u32,
    pub padding_bottom: u32,
    pub any_button_pressed: bool,
}

/// What the mouse did over the terminal.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pointer {
    Press,
    Drag,
    Release,
}

/// Which way a held selection drag wants the view to scroll, as libghostty's gesture reports it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Autoscroll {
    #[default]
    None,
    Up,
    Down,
}

/// How the view lays the terminal out, in the view's pixels. A drag needs it to tell which side of a cell the
/// pointer is on.
#[derive(Clone, Copy, Debug, Default)]
pub struct Geometry {
    pub cell_width: u32,
    pub padding_left: u32,
    pub height: u32,
    /// The desktop's double-click time in milliseconds; 0 means 500.
    pub repeat_interval_ms: u32,
}

/// The cursor's look, as the program asked for it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum CursorStyle {
    Bar,
    #[default]
    Block,
    Underline,
    HollowBlock,
}

#[derive(Clone, Debug, Default)]
pub struct Frame {
    /// Every row is in `dirty`; the view should rebuild all of them.
    pub full: bool,
    pub cols: u16,
    pub rows: u16,
    pub dirty: Vec<Row>,
    pub bg: u32,
    pub fg: u32,
    pub cursor_visible: bool,
    pub cursor_x: u16,
    pub cursor_y: u16,
    pub cursor_style: CursorStyle,
    /// Whether the cursor blinks: as the terminal starts, and as the program sets it (DECSCUSR, mode 12).
    pub cursor_blinking: bool,
    pub cursor_color: u32,
    /// The scrollbar: all rows kept, the first row shown, and how many rows show.
    pub scroll_total: u64,
    pub scroll_offset: u64,
    pub scroll_len: u64,
    /// Where every mark's row is, read under the same lock as the rows in this frame.
    pub marks: Vec<(MarkId, MarkPlace)>,
    /// The program's own prompt at the bottom of the screen, when the terminal was asked to look for one (see
    /// [`Term::look_for_tail`]) and it is in view.
    pub tail: Option<tail::Tail>,
    /// The shell's commands that have a row in view, each as a block (see `blocks`), top to bottom.
    pub blocks: Vec<blocks::Block>,
    /// The row the prompt now waiting starts on, when the shell marked it and it is in view: the view parts it
    /// from the command above it as it parts one command from the next.
    pub waiting: Option<u16>,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Stats {
    pub bytes_in: u64,
    pub snapshots: u64,
    pub snapshot_us_last: u64,
    pub snapshot_us_max: u64,
    pub snapshot_us_mean: u64,
    pub rows_built: u64,
}

/// A held place in the terminal's rows. It follows its row while lines are added below it, while the screen
/// scrolls and while a resize rewraps the lines, as libghostty's tracked references do.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct MarkId(pub u32);

/// What a line that starts a turn looks like (see [`Term::mark_lowest_in_last_turn`]).
#[derive(Clone, Copy, Debug)]
pub struct TurnStart<'a> {
    /// The words such a line begins with, at the row's first cell.
    pub starts: &'a [&'a str],
    /// A line right under a line that begins with this does not start a turn. Empty for no such rule.
    pub not_under: &'a str,
}

/// Where a mark's row is now.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MarkPlace {
    /// On this row of the viewport (0 is the top row).
    Row(u16),
    /// Still in the terminal's lines, but not in view: scrolled out of the viewport, or the screen the mark was made
    /// on is not the one showing (a full-screen program has the screen).
    OutOfView,
    /// The row was erased, or fell out of the scrollback. A gone mark never comes back; drop it.
    Gone,
}

/// The colors a terminal starts with. The view's theme supplies them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Colors {
    pub foreground: u32,
    pub background: u32,
    pub selection: u32,
    /// The sixteen colors programs name, in the terminal's order (black, red, green, yellow, blue, magenta, cyan,
    /// white, then the bright eight), or None for the library's own.
    pub named: Option<[u32; 16]>,
}

/// The whole table of 256 colors a terminal holds: the sixteen named ones as given, then the color cube and the
/// grays every terminal has in the same places.
fn palette(named: &[u32; 16]) -> [g::GhosttyColorRgb; 256] {
    const STEPS: [u32; 6] = [0, 95, 135, 175, 215, 255];
    let mut table = [to_rgb(0); 256];
    for (at, color) in table.iter_mut().enumerate() {
        *color = to_rgb(match at {
            0..=15 => named[at],
            16..=231 => {
                let cube = at as u32 - 16;
                STEPS[(cube / 36) as usize] << 16 | STEPS[(cube / 6 % 6) as usize] << 8 | STEPS[(cube % 6) as usize]
            }
            _ => {
                let gray = 8 + 10 * (at as u32 - 232);
                gray << 16 | gray << 8 | gray
            }
        });
    }
    table
}

/// Give a terminal its colors: the default text and ground, and the named colors (or the library's own again).
///
/// # Safety
/// `term` must be a live terminal that nothing else is using.
unsafe fn apply_colors(term: g::GhosttyTerminal, colors: &Colors) {
    let (fg, bg) = (to_rgb(colors.foreground), to_rgb(colors.background));
    g::ghostty_terminal_set(term, g::GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &fg as *const _ as *const c_void);
    g::ghostty_terminal_set(term, g::GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &bg as *const _ as *const c_void);
    match &colors.named {
        Some(named) => {
            let table = palette(named);
            g::ghostty_terminal_set(term, g::GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, table.as_ptr() as *const c_void);
        }
        None => {
            g::ghostty_terminal_set(term, g::GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, std::ptr::null());
        }
    }
}

impl Default for Colors {
    fn default() -> Self {
        Self { foreground: 0xe4e4e7, background: 0x18181b, selection: 0x3a3a52, named: None }
    }
}

/// What to start, and at what size.
#[derive(Clone, Debug)]
pub struct Config {
    /// A shell command line. Empty starts the user's shell.
    pub program: String,
    /// The folder to start in. Empty keeps the caller's.
    pub directory: String,
    pub cols: u16,
    pub rows: u16,
    pub cell_width: u32,
    pub cell_height: u32,
    pub scrollback_lines: usize,
    pub colors: Colors,
    /// Words to start the user's shell with, after its name, when `program` is empty (a startup file to read).
    pub shell_args: Vec<String>,
    /// Environment variable names, or prefixes ending in `*`, that the program must not inherit.
    pub env_remove: Vec<String>,
    /// Variables to set for the program, each taking the place of one it would have inherited.
    pub env_set: Vec<(String, String)>,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            program: String::new(),
            directory: String::new(),
            cols: 80,
            rows: 24,
            cell_width: 8,
            cell_height: 16,
            scrollback_lines: 10_000,
            colors: Colors::default(),
            shell_args: Vec::new(),
            env_remove: Vec::new(),
            env_set: Vec::new(),
        }
    }
}

struct TermHandle(g::GhosttyTerminal);
// libghostty's handles are plain heap objects with no thread affinity; every use is under the mutex.
unsafe impl Send for TermHandle {}

struct Shared {
    term: Mutex<TermHandle>,
    /// Set by the window while it waits for the lock, so a flood of output cannot starve it.
    window_waiting: AtomicBool,
    master: i32,
    /// Readable when the screen may have changed. One wake answers any number of reads.
    wake: i32,
    /// Readable when the terminal is being closed; it ends the reader.
    shutdown: i32,
    exited: AtomicBool,
    title_changed: AtomicBool,
    bytes_in: AtomicU64,
    size: Mutex<g::GhosttySizeReportSize>,
    /// Answers libghostty wants sent to the program. Filled while the terminal's lock is held, sent after.
    replies: Mutex<Vec<u8>>,
    to_writer: Mutex<Sender<Vec<u8>>>,
    /// The shell's commands, from the marks it sends (see `blocks`). Touched only with the terminal's lock held.
    commands: Mutex<Commands>,
}

/// One command of the shell's: the rows it holds, by places that follow their rows as the screen scrolls.
struct Command {
    id: u32,
    /// The row its prompt starts on.
    start: Tracked,
    /// Where the typed command starts, when the shell said: its row, and the column.
    typed: Option<(Tracked, u16)>,
    /// The first row of its output, and, once it has ended, its last row.
    output: Tracked,
    last: Option<Tracked>,
    code: Option<i32>,
    began: Instant,
    took: Option<Duration>,
    /// The words of its first line (a wrapped line whole) as they stood when it was taken. A program that later writes
    /// over those rows (Claude Code erases and draws the whole screen again when the terminal changes size) keeps the
    /// rows and so the places held on them: the words are how the command is known to be gone from them.
    words: Option<String>,
}

impl Command {
    /// Let go of the places it holds. With the terminal's lock held.
    unsafe fn free(self) {
        g::ghostty_tracked_grid_ref_free(self.start.0);
        g::ghostty_tracked_grid_ref_free(self.output.0);
        if let Some((typed, _)) = self.typed {
            g::ghostty_tracked_grid_ref_free(typed.0);
        }
        if let Some(last) = self.last {
            g::ghostty_tracked_grid_ref_free(last.0);
        }
    }
}

/// The shell's commands as its marks told them: the prompt now showing, the command now running, and the ones
/// that have ended.
#[derive(Default)]
struct Commands {
    prompt: Option<Tracked>,
    typed: Option<(Tracked, u16)>,
    running: Option<Command>,
    ended: VecDeque<Command>,
    next: u32,
}

/// No more ended commands than this are kept as blocks; the oldest is let go.
const BLOCKS_KEPT: usize = 400;

impl Commands {
    /// A mark went by: the cursor is where it is. With the terminal's lock held.
    unsafe fn note(&mut self, term: &TermHandle, mark: blocks::Mark) {
        let (mut x, mut y) = (0u16, 0u16);
        if !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_X, &mut x as *mut _ as *mut c_void))
            || !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_Y, &mut y as *mut _ as *mut c_void))
        {
            return;
        }
        let hold = |row: u16| -> Option<Tracked> {
            let mut point: g::GhosttyPoint = zeroed();
            point.tag = g::GHOSTTY_POINT_TAG_ACTIVE;
            point.value.coordinate = g::GhosttyPointCoordinate { x: 0, y: row as u32 };
            let mut tracked: g::GhosttyTrackedGridRef = zeroed();
            ok(g::ghostty_terminal_grid_ref_track(term.0, point, &mut tracked)).then_some(Tracked(tracked))
        };
        match mark {
            blocks::Mark::Prompt => {
                if let Some(old) = std::mem::replace(&mut self.prompt, hold(y)) {
                    g::ghostty_tracked_grid_ref_free(old.0);
                }
                if let Some((old, _)) = self.typed.take() {
                    g::ghostty_tracked_grid_ref_free(old.0);
                }
            }
            blocks::Mark::Typed => {
                if let Some((old, _)) = std::mem::replace(&mut self.typed, hold(y).map(|row| (row, x))) {
                    g::ghostty_tracked_grid_ref_free(old.0);
                }
            }
            blocks::Mark::Output => {
                // A command that never said it ended (a shell inside the shell took over) ends here.
                if let Some(mut open) = self.running.take() {
                    open.last = hold(y.saturating_sub(1));
                    open.took = Some(open.began.elapsed());
                    self.keep(open);
                }
                // With no prompt mark, the command's line is the row above its output.
                let (Some(start), Some(output)) = (self.prompt.take().or_else(|| hold(y.saturating_sub(1))), hold(y)) else { return };
                self.next += 1;
                let words = held_line(term, &start);
                self.running = Some(Command { id: self.next, start, typed: self.typed.take(), output, last: None, code: None, began: Instant::now(), took: None, words });
            }
            blocks::Mark::Done(code) => {
                let Some(mut done) = self.running.take() else { return };
                // The cursor is where the next prompt will start: on a new row, unless the output ended mid-row.
                done.last = hold(if x == 0 { y.saturating_sub(1) } else { y });
                done.code = code;
                done.took = Some(done.began.elapsed());
                self.keep(done);
            }
        }
    }

    unsafe fn keep(&mut self, command: Command) {
        self.ended.push_back(command);
        while self.ended.len() > BLOCKS_KEPT {
            if let Some(oldest) = self.ended.pop_front() {
                oldest.free();
            }
        }
    }

    unsafe fn free_all(&mut self) {
        for command in self.ended.drain(..).chain(self.running.take()) {
            command.free();
        }
        for held in self.prompt.take().into_iter().chain(self.typed.take().map(|(row, _)| row)) {
            g::ghostty_tracked_grid_ref_free(held.0);
        }
    }
}

impl Shared {
    fn lock_for_window(&self) -> MutexGuard<'_, TermHandle> {
        self.window_waiting.store(true, Ordering::Release);
        let guard = self.term.lock().unwrap();
        self.window_waiting.store(false, Ordering::Release);
        guard
    }

    /// Queue bytes for the program. Never blocks: the writer thread does the writing.
    fn send(&self, data: &[u8]) {
        if !data.is_empty() {
            let _ = self.to_writer.lock().unwrap().send(data.to_vec());
        }
    }

    fn flush_replies(&self) {
        let replies = std::mem::take(&mut *self.replies.lock().unwrap());
        self.send(&replies);
    }

    fn wake(&self) {
        let one: u64 = 1;
        unsafe { libc::write(self.wake, &one as *const u64 as *const c_void, 8) };
    }
}

fn write_all(fd: i32, mut data: &[u8]) -> bool {
    while !data.is_empty() {
        let n = unsafe { libc::write(fd, data.as_ptr() as *const c_void, data.len()) };
        if n > 0 {
            data = &data[n as usize..];
        } else if n < 0 && io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
            continue;
        } else {
            return false;
        }
    }
    true
}

// ── what libghostty asks of us while it reads output ──

unsafe extern "C" fn effect_write_pty(_t: g::GhosttyTerminal, userdata: *mut c_void, data: *const u8, len: usize) {
    let shared = &*(userdata as *const Shared);
    shared.replies.lock().unwrap().extend_from_slice(std::slice::from_raw_parts(data, len));
}

unsafe extern "C" fn effect_size(
    _t: g::GhosttyTerminal,
    userdata: *mut c_void,
    out: *mut g::GhosttySizeReportSize,
) -> bool {
    let shared = &*(userdata as *const Shared);
    *out = *shared.size.lock().unwrap();
    true
}

unsafe extern "C" fn effect_xtversion(_t: g::GhosttyTerminal, _userdata: *mut c_void) -> g::GhosttyString {
    const NAME: &[u8] = b"ectoshell";
    g::GhosttyString { ptr: NAME.as_ptr(), len: NAME.len() }
}

unsafe extern "C" fn effect_title_changed(_t: g::GhosttyTerminal, userdata: *mut c_void) {
    let shared = &*(userdata as *const Shared);
    shared.title_changed.store(true, Ordering::Release);
}

fn rgb(c: g::GhosttyColorRgb) -> u32 {
    ((c.r as u32) << 16) | ((c.g as u32) << 8) | c.b as u32
}

fn to_rgb(c: u32) -> g::GhosttyColorRgb {
    g::GhosttyColorRgb { r: (c >> 16) as u8, g: (c >> 8) as u8, b: c as u8 }
}

fn blend(a: u32, b: u32) -> u32 {
    let mix = |sh: u32| ((((a >> sh) & 0xff) + ((b >> sh) & 0xff)) / 2) << sh;
    mix(16) | mix(8) | mix(0)
}

fn ok(result: g::GhosttyResult) -> bool {
    result == g::GHOSTTY_SUCCESS
}

fn winsize(cols: u16, rows: u16, cell_w: u32, cell_h: u32) -> libc::winsize {
    libc::winsize {
        ws_row: rows,
        ws_col: cols,
        ws_xpixel: (cols as u32 * cell_w).min(u16::MAX as u32) as u16,
        ws_ypixel: (rows as u32 * cell_h).min(u16::MAX as u32) as u16,
    }
}

/// Start the program on a new pseudo-terminal. Returns the terminal's end of it and the program's process id.
fn spawn(config: &Config) -> io::Result<(i32, libc::pid_t)> {
    let shell = std::env::var("SHELL").ok().filter(|s| !s.is_empty()).unwrap_or_else(|| "/bin/sh".into());
    let c = |s: &str| CString::new(s).map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "a NUL in a string"));
    let argv: Vec<CString> = if config.program.is_empty() {
        let mut words = vec![c(&shell)?];
        for word in &config.shell_args {
            words.push(c(word)?);
        }
        words
    } else {
        vec![c(&shell)?, c("-c")?, c(&config.program)?]
    };
    let mut argv_ptrs: Vec<*const libc::c_char> = argv.iter().map(|a| a.as_ptr()).collect();
    argv_ptrs.push(std::ptr::null());
    let directory = if config.directory.is_empty() { None } else { Some(c(&config.directory)?) };

    // Everything the child needs is built before the fork; after it, only async-signal-safe calls run.
    let removed = |name: &str| {
        name == "TERM"
            || config.env_set.iter().any(|(set, _)| set == name)
            || name == "COLORTERM"
            || config.env_remove.iter().any(|rule| match rule.strip_suffix('*') {
                Some(prefix) => name.starts_with(prefix),
                None => name == rule,
            })
    };
    let mut env: Vec<CString> = std::env::vars_os()
        .filter_map(|(k, v)| {
            let (k, v) = (k.into_string().ok()?, v.into_string().ok()?);
            if removed(&k) {
                return None;
            }
            CString::new(format!("{k}={v}")).ok()
        })
        .collect();
    for (name, value) in &config.env_set {
        env.push(c(&format!("{name}={value}"))?);
    }
    env.push(c("TERM=xterm-256color")?);
    env.push(c("COLORTERM=truecolor")?);
    let mut env_ptrs: Vec<*const libc::c_char> = env.iter().map(|e| e.as_ptr()).collect();
    env_ptrs.push(std::ptr::null());

    let ws = winsize(config.cols, config.rows, config.cell_width, config.cell_height);
    let mut master: i32 = -1;
    let pid = unsafe { libc::forkpty(&mut master, std::ptr::null_mut(), std::ptr::null_mut(), &ws) };
    if pid < 0 {
        return Err(io::Error::last_os_error());
    }
    if pid == 0 {
        unsafe {
            if let Some(dir) = &directory {
                libc::chdir(dir.as_ptr());
            }
            libc::execve(argv_ptrs[0], argv_ptrs.as_ptr(), env_ptrs.as_ptr());
            libc::_exit(127);
        }
    }
    // The terminal's end must not leak into programs the app starts later. Qt WebEngine's helper processes once
    // inherited it and wrote stray text into the shell.
    unsafe { libc::fcntl(master, libc::F_SETFD, libc::FD_CLOEXEC) };
    Ok((master, pid))
}

/// What ends a word when a double click selects one: blanks, quotes, brackets, `|`, `;`, `,`, `<`, `>` and `$`.
/// Letters, digits and `_ - . / ~ : @ % + = ? & #` belong to a word, so a path or an address (with its port) is
/// taken whole. These are libghostty's own boundaries without the colon.
fn word_boundaries() -> Vec<u32> {
    "\0 \t'\"\u{2502}`|;,()[]{}<>$".chars().map(|c| c as u32).collect()
}

pub struct Term {
    shared: Arc<Shared>,
    child: libc::pid_t,
    reader: Option<JoinHandle<()>>,
    writer: Option<JoinHandle<()>>,
    render: g::GhosttyRenderState,
    row_iter: g::GhosttyRenderStateRowIterator,
    cells: g::GhosttyRenderStateRowCells,
    key_encoder: g::GhosttyKeyEncoder,
    key_event: g::GhosttyKeyEvent,
    gesture: g::GhosttySelectionGesture,
    mouse_encoder: g::GhosttyMouseEncoder,
    mouse_event: g::GhosttyMouseEvent,
    /// The cell of the last mouse report, so a move inside one cell says nothing new.
    last_mouse_cell: Option<(i64, i64)>,
    started: Instant,
    colors: Colors,
    cols: u16,
    rows: u16,
    stats: Stats,
    snapshot_us_sum: u64,
    /// The marks held, each a libghostty tracked reference. Only used with the terminal's lock held.
    marks: Vec<(MarkId, Tracked)>,
    next_mark: u32,
    /// Whose prompt to look for at the bottom of the screen, the one found last, and what the screen had taken
    /// in when it was found (so the screen's text is read again only after something new arrived).
    tail_kind: Option<tail::TailKind>,
    tail_found: Option<tail::Tail>,
    tail_read_at: Option<(u64, u16, u16)>,
}

/// A libghostty tracked grid reference.
struct Tracked(g::GhosttyTrackedGridRef);
// A tracked reference is a plain heap object; every use is under the terminal's lock.
unsafe impl Send for Tracked {}

// The handles a `Term` holds besides the shared terminal are only ever touched through `&mut self`.
unsafe impl Send for Term {}

impl Term {
    pub fn new(config: &Config) -> io::Result<Term> {
        let (cols, rows) = (config.cols.max(2), config.rows.max(1));
        let config = Config { cols, rows, ..config.clone() };
        unsafe {
            let mut term: g::GhosttyTerminal = zeroed();
            if !ok(g::ghostty_terminal_new(std::ptr::null(), &mut term, cols, rows)) {
                return Err(io::Error::other("libghostty could not make a terminal"));
            }
            g::ghostty_terminal_resize(term, cols, rows, config.cell_width, config.cell_height);
            let set = |option: g::GhosttyTerminalOption, value: *const c_void| {
                g::ghostty_terminal_set(term, option, value);
            };
            set(g::GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &config.scrollback_lines as *const _ as *const c_void);
            apply_colors(term, &config.colors);
            // The cursor blinks unless the program asks for a steady one (a reset with CSI 0 q blinks again).
            let blink = true;
            g::ghostty_terminal_set(term, g::GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_BLINK, &blink as *const bool as *const c_void);

            let (master, child) = match spawn(&config) {
                Ok(pair) => pair,
                Err(e) => {
                    g::ghostty_terminal_free(term);
                    return Err(e);
                }
            };
            let wake = libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC);
            let shutdown = libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC);
            let (to_writer, from_shared) = channel::<Vec<u8>>();

            let shared = Arc::new(Shared {
                term: Mutex::new(TermHandle(term)),
                window_waiting: AtomicBool::new(false),
                master,
                wake,
                shutdown,
                exited: AtomicBool::new(false),
                title_changed: AtomicBool::new(false),
                bytes_in: AtomicU64::new(0),
                size: Mutex::new(g::GhosttySizeReportSize {
                    rows,
                    columns: cols,
                    cell_width: config.cell_width,
                    cell_height: config.cell_height,
                }),
                replies: Mutex::new(Vec::new()),
                to_writer: Mutex::new(to_writer),
                commands: Mutex::new(Commands::default()),
            });

            let userdata = Arc::as_ptr(&shared) as *const c_void;
            set(g::GHOSTTY_TERMINAL_OPT_USERDATA, userdata);
            set(g::GHOSTTY_TERMINAL_OPT_WRITE_PTY, effect_write_pty as *const c_void);
            set(g::GHOSTTY_TERMINAL_OPT_SIZE, effect_size as *const c_void);
            set(g::GHOSTTY_TERMINAL_OPT_XTVERSION, effect_xtversion as *const c_void);
            set(g::GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, effect_title_changed as *const c_void);

            let mut render: g::GhosttyRenderState = zeroed();
            let mut row_iter: g::GhosttyRenderStateRowIterator = zeroed();
            let mut cells: g::GhosttyRenderStateRowCells = zeroed();
            let mut key_encoder: g::GhosttyKeyEncoder = zeroed();
            let mut key_event: g::GhosttyKeyEvent = zeroed();
            let mut gesture: g::GhosttySelectionGesture = zeroed();
            let mut mouse_encoder: g::GhosttyMouseEncoder = zeroed();
            let mut mouse_event: g::GhosttyMouseEvent = zeroed();
            if !ok(g::ghostty_mouse_encoder_new(std::ptr::null(), &mut mouse_encoder))
                || !ok(g::ghostty_mouse_event_new(std::ptr::null(), &mut mouse_event))
            {
                return Err(io::Error::other("libghostty could not make its mouse state"));
            }
            if !ok(g::ghostty_selection_gesture_new(std::ptr::null(), &mut gesture)) {
                return Err(io::Error::other("libghostty could not make its selection state"));
            }
            let made = ok(g::ghostty_render_state_new(std::ptr::null(), &mut render))
                && ok(g::ghostty_render_state_row_iterator_new(std::ptr::null(), &mut row_iter))
                && ok(g::ghostty_render_state_row_cells_new(std::ptr::null(), &mut cells))
                && ok(g::ghostty_key_encoder_new(std::ptr::null(), &mut key_encoder))
                && ok(g::ghostty_key_event_new(std::ptr::null(), &mut key_event));
            if !made {
                return Err(io::Error::other("libghostty could not make its render state"));
            }

            // The writer: the only thread that writes to the program, so a program that stops reading can hold up
            // nothing but this thread.
            // It writes through its own handle, so closing the terminal never pulls a descriptor out from under it.
            let writer_fd = libc::fcntl(master, libc::F_DUPFD_CLOEXEC, 0);
            let writer = std::thread::Builder::new().name("pty-writer".into()).spawn(move || {
                for data in from_shared {
                    if !write_all(writer_fd, &data) {
                        break;
                    }
                }
                libc::close(writer_fd);
            })?;

            // The reader: everything the program prints goes through libghostty here, off the window's thread.
            let for_reader = Arc::clone(&shared);
            let reader = std::thread::Builder::new().name("pty-reader".into()).spawn(move || {
                let shared = for_reader;
                let mut marks = blocks::Scanner::default();
                let mut buf = vec![0u8; 64 * 1024];
                let mut fds = [
                    libc::pollfd { fd: shared.master, events: libc::POLLIN, revents: 0 },
                    libc::pollfd { fd: shared.shutdown, events: libc::POLLIN, revents: 0 },
                ];
                loop {
                    let ready = libc::poll(fds.as_mut_ptr(), 2, -1);
                    if ready < 0 {
                        if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
                            continue;
                        }
                        break;
                    }
                    if fds[1].revents != 0 {
                        return; // the terminal is being closed; nobody is left to tell
                    }
                    let n = libc::read(shared.master, buf.as_mut_ptr() as *mut c_void, buf.len());
                    if n > 0 {
                        while shared.window_waiting.load(Ordering::Acquire) {
                            std::thread::yield_now();
                        }
                        {
                            let term = shared.term.lock().unwrap();
                            // The shell's marks have no place of their own: each is where the cursor is once
                            // the bytes up to it are in, so the bytes go in up to each mark in turn.
                            let mut fed = 0;
                            for (until, mark) in marks.feed(&buf[..n as usize]) {
                                g::ghostty_terminal_vt_write(term.0, buf.as_ptr().add(fed), until - fed);
                                fed = until;
                                shared.commands.lock().unwrap().note(&term, mark);
                            }
                            g::ghostty_terminal_vt_write(term.0, buf.as_ptr().add(fed), n as usize - fed);
                        }
                        shared.flush_replies();
                        shared.bytes_in.fetch_add(n as u64, Ordering::Relaxed);
                        shared.wake();
                    } else if n < 0 && io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
                        continue;
                    } else {
                        break; // the program closed its end
                    }
                }
                shared.exited.store(true, Ordering::Release);
                shared.wake();
            })?;

            Ok(Term {
                shared,
                child,
                reader: Some(reader),
                writer: Some(writer),
                render,
                row_iter,
                cells,
                key_encoder,
                key_event,
                gesture,
                mouse_encoder,
                mouse_event,
                last_mouse_cell: None,
                started: Instant::now(),
                colors: config.colors,
                cols,
                rows,
                stats: Stats::default(),
                snapshot_us_sum: 0,
                marks: Vec::new(),
                next_mark: 1,
                tail_kind: None,
                tail_found: None,
                tail_read_at: None,
            })
        }
    }

    /// A file descriptor that becomes readable when the screen may have changed or the program ended.
    /// Read eight bytes from it to clear it.
    pub fn wake_fd(&self) -> i32 {
        self.shared.wake
    }

    /// The program's process id.
    pub fn child(&self) -> i32 {
        self.child
    }

    pub fn size(&self) -> (u16, u16) {
        (self.cols, self.rows)
    }

    pub fn exited(&self) -> bool {
        self.shared.exited.load(Ordering::Acquire)
    }

    pub fn resize(&mut self, cols: u16, rows: u16, cell_w: u32, cell_h: u32) {
        let (cols, rows) = (cols.max(2), rows.max(1));
        if cols == self.cols && rows == self.rows {
            return;
        }
        self.cols = cols;
        self.rows = rows;
        *self.shared.size.lock().unwrap() =
            g::GhosttySizeReportSize { rows, columns: cols, cell_width: cell_w, cell_height: cell_h };
        {
            let term = self.shared.lock_for_window();
            unsafe { g::ghostty_terminal_resize(term.0, cols, rows, cell_w, cell_h) };
        }
        self.shared.flush_replies();
        let ws = winsize(cols, rows, cell_w, cell_h);
        unsafe { libc::ioctl(self.shared.master, libc::TIOCSWINSZ, &ws) };
    }

    /// The title the program set, if it changed since the last call.
    pub fn take_title(&mut self) -> Option<String> {
        if !self.shared.title_changed.swap(false, Ordering::AcqRel) {
            return None;
        }
        let term = self.shared.lock_for_window();
        let mut title: g::GhosttyString = unsafe { zeroed() };
        unsafe {
            if ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_TITLE, &mut title as *mut _ as *mut c_void))
                && !title.ptr.is_null()
            {
                return Some(String::from_utf8_lossy(std::slice::from_raw_parts(title.ptr, title.len)).into_owned());
            }
        }
        Some(String::new())
    }

    /// Copy the screen out of the terminal and return the rows that changed since the last call.
    pub fn snapshot(&mut self, force_full: bool) -> Frame {
        let started = Instant::now();
        let mut frame = Frame {
            full: force_full,
            cols: self.cols,
            rows: self.rows,
            bg: self.colors.background,
            fg: self.colors.foreground,
            cursor_color: self.colors.foreground,
            ..Frame::default()
        };

        unsafe {
            {
                let shared = Arc::clone(&self.shared);
                let term = shared.lock_for_window();
                g::ghostty_render_state_update(self.render, term.0);
                let mut bar: g::GhosttyTerminalScrollbar = zeroed();
                if ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_SCROLLBAR, &mut bar as *mut _ as *mut c_void)) {
                    frame.scroll_total = bar.total;
                    frame.scroll_offset = bar.offset;
                    frame.scroll_len = bar.len;
                }
                frame.marks = self.mark_places_locked(&term);
                frame.blocks = self.blocks_locked(&term, frame.scroll_offset, frame.scroll_total, frame.scroll_len);
                let at_bottom = frame.scroll_offset + frame.scroll_len >= frame.scroll_total;
                frame.tail = self.tail_locked(&term, at_bottom);
                frame.waiting = self.waiting_locked(&term, frame.scroll_offset);
            }
            // From here the lock is released: the render state is our own copy of the screen.

            let mut dirty: g::GhosttyRenderStateDirty = g::GHOSTTY_RENDER_STATE_DIRTY_FALSE;
            g::ghostty_render_state_get(self.render, g::GHOSTTY_RENDER_STATE_DATA_DIRTY, &mut dirty as *mut _ as *mut c_void);
            if dirty == g::GHOSTTY_RENDER_STATE_DIRTY_FULL {
                frame.full = true;
            }
            g::ghostty_render_state_get(self.render, g::GHOSTTY_RENDER_STATE_DATA_COLS, &mut frame.cols as *mut _ as *mut c_void);
            g::ghostty_render_state_get(self.render, g::GHOSTTY_RENDER_STATE_DATA_ROWS, &mut frame.rows as *mut _ as *mut c_void);

            let mut colors: g::GhosttyRenderStateColors = zeroed();
            colors.size = size_of::<g::GhosttyRenderStateColors>();
            if ok(g::ghostty_render_state_get(self.render, g::GHOSTTY_RENDER_STATE_DATA_COLORS, &mut colors as *mut _ as *mut c_void)) {
                frame.bg = rgb(colors.background);
                frame.fg = rgb(colors.foreground);
                frame.cursor_color = if colors.cursor_has_value { rgb(colors.cursor) } else { frame.fg };
            }

            if frame.full || dirty != g::GHOSTTY_RENDER_STATE_DIRTY_FALSE {
                let (fg, bg) = (frame.fg, frame.bg);
                let all = frame.full;
                self.walk_rows(all, fg, bg, |row| frame.dirty.push(row));
                let clean: g::GhosttyRenderStateDirty = g::GHOSTTY_RENDER_STATE_DIRTY_FALSE;
                g::ghostty_render_state_set(self.render, g::GHOSTTY_RENDER_STATE_OPT_DIRTY, &clean as *const _ as *const c_void);
            }

            let mut cursor: g::GhosttyRenderStateCursor = zeroed();
            cursor.size = size_of::<g::GhosttyRenderStateCursor>();
            if ok(g::ghostty_render_state_get(self.render, g::GHOSTTY_RENDER_STATE_DATA_CURSOR, &mut cursor as *mut _ as *mut c_void)) {
                frame.cursor_visible = cursor.visible && cursor.viewport_has_value;
                frame.cursor_blinking = cursor.blinking;
                if cursor.viewport_has_value {
                    frame.cursor_x = cursor.viewport_x;
                    frame.cursor_y = cursor.viewport_y;
                }
                frame.cursor_style = match cursor.visual_style {
                    g::GHOSTTY_CURSOR_STYLE_BAR => CursorStyle::Bar,
                    g::GHOSTTY_CURSOR_STYLE_UNDERLINE => CursorStyle::Underline,
                    g::GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW => CursorStyle::HollowBlock,
                    _ => CursorStyle::Block,
                };
            }
        }

        let us = started.elapsed().as_micros() as u64;
        self.stats.snapshots += 1;
        self.stats.snapshot_us_last = us;
        self.stats.snapshot_us_max = self.stats.snapshot_us_max.max(us);
        self.snapshot_us_sum += us;
        self.stats.rows_built += frame.dirty.len() as u64;
        frame
    }

    /// Walk the render state's rows. `all` visits every row; otherwise only rows libghostty marked as changed.
    unsafe fn walk_rows(&mut self, all: bool, default_fg: u32, default_bg: u32, mut emit: impl FnMut(Row)) {
        if !ok(g::ghostty_render_state_get(
            self.render,
            g::GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR,
            &mut self.row_iter as *mut _ as *mut c_void,
        )) {
            return;
        }
        let mut y: u16 = 0;
        while g::ghostty_render_state_row_iterator_next(self.row_iter) {
            let mut row_dirty = false;
            g::ghostty_render_state_row_get(self.row_iter, g::GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &mut row_dirty as *mut _ as *mut c_void);
            if all || row_dirty {
                emit(self.build_row(y, default_fg, default_bg));
                let clean = false;
                g::ghostty_render_state_row_set(self.row_iter, g::GHOSTTY_RENDER_STATE_ROW_OPT_DIRTY, &clean as *const _ as *const c_void);
            }
            y += 1;
        }
    }

    unsafe fn build_row(&mut self, y: u16, default_fg: u32, default_bg: u32) -> Row {
        let mut out = Row { y, text: Vec::with_capacity(self.cols as usize), runs: Vec::new() };
        if !ok(g::ghostty_render_state_row_get(
            self.row_iter,
            g::GHOSTTY_RENDER_STATE_ROW_DATA_CELLS,
            &mut self.cells as *mut _ as *mut c_void,
        )) {
            return out;
        }

        let mut selection: g::GhosttyRenderStateRowSelection = zeroed();
        selection.size = size_of::<g::GhosttyRenderStateRowSelection>();
        let selected = ok(g::ghostty_render_state_row_get(
            self.row_iter,
            g::GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION,
            &mut selection as *mut _ as *mut c_void,
        ))
        .then_some((selection.start_x, selection.end_x));

        let get = |cells: g::GhosttyRenderStateRowCells, key: g::GhosttyRenderStateRowCellsData, out: *mut c_void| {
            ok(g::ghostty_render_state_row_cells_get(cells, key, out))
        };

        // The run being grown: plain text that flows at the font's own advance.
        let mut open: Option<Run> = None;
        let mut x: u16 = 0;
        while g::ghostty_render_state_row_cells_next(self.cells) {
            let col = x;
            x += 1;

            let mut raw: g::GhosttyCell = zeroed();
            get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &mut raw as *mut _ as *mut c_void);
            let mut wide: g::GhosttyCellWide = g::GHOSTTY_CELL_WIDE_NARROW;
            g::ghostty_cell_get(raw, g::GHOSTTY_CELL_DATA_WIDE, &mut wide as *mut _ as *mut c_void);
            if wide == g::GHOSTTY_CELL_WIDE_SPACER_TAIL {
                continue; // the second half of a wide character, already covered
            }

            let mut codepoints = [0u32; 16];
            let mut graphemes = g::GhosttyCodepointBuffer { ptr: codepoints.as_mut_ptr(), cap: codepoints.len(), len: 0 };
            get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &mut graphemes as *mut _ as *mut c_void);
            let mut count = graphemes.len.min(codepoints.len());

            let mut color: g::GhosttyColorRgb = zeroed();
            let mut fg = default_fg;
            if get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &mut color as *mut _ as *mut c_void) {
                fg = rgb(color);
            }
            let mut bg = default_bg;
            let mut has_bg = false;
            if get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &mut color as *mut _ as *mut c_void) {
                bg = rgb(color);
                has_bg = true;
            }

            let mut flags: u16 = 0;
            let mut styled = false;
            get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &mut styled as *mut _ as *mut c_void);
            if styled {
                let mut style: g::GhosttyStyle = zeroed();
                get(self.cells, g::GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &mut style as *mut _ as *mut c_void);
                let f = style.flags;
                if f & g::STYLE_INVERSE != 0 {
                    std::mem::swap(&mut fg, &mut bg);
                    has_bg = true;
                }
                if f & g::STYLE_FAINT != 0 {
                    fg = blend(fg, bg);
                }
                if f & g::STYLE_INVISIBLE != 0 {
                    count = 0;
                }
                if f & g::STYLE_BOLD != 0 {
                    flags |= RUN_BOLD;
                }
                if f & g::STYLE_ITALIC != 0 {
                    flags |= RUN_ITALIC;
                }
                if f & g::STYLE_UNDERLINE_MASK != 0 {
                    flags |= RUN_UNDERLINE;
                }
                if f & g::STYLE_STRIKETHROUGH != 0 {
                    flags |= RUN_STRIKE;
                }
            }
            if let Some((start, end)) = selected {
                if col >= start && col <= end {
                    bg = self.colors.selection;
                    has_bg = true;
                }
            }
            if has_bg {
                flags |= RUN_HAS_BG;
            }

            let blank = count == 0 || (count == 1 && codepoints[0] == 0x20);
            let ascii = count == 1 && (0x21..=0x7e).contains(&codepoints[0]) && wide == g::GHOSTTY_CELL_WIDE_NARROW;
            let width: u16 = if wide == g::GHOSTTY_CELL_WIDE_WIDE { 2 } else { 1 };

            // Does this cell continue the open run?
            let continues = match &open {
                Some(run) if blank || ascii => {
                    let same_ground = (run.flags & RUN_HAS_BG) == (flags & RUN_HAS_BG) && (!has_bg || run.bg == bg);
                    if blank {
                        // A blank joins the run it follows, unless that run draws a line under or through its text.
                        same_ground && (run.flags | flags) & (RUN_UNDERLINE | RUN_STRIKE) == 0
                    } else {
                        same_ground && run.fg == fg && (run.flags & !RUN_HAS_BG) == (flags & !RUN_HAS_BG)
                    }
                }
                _ => false,
            };

            if continues {
                let run = open.as_mut().unwrap();
                out.text.push(if blank { 0x20 } else { codepoints[0] as u16 });
                run.len += 1;
                run.cols += 1;
                continue;
            }
            if let Some(run) = open.take() {
                out.runs.push(run);
            }
            if blank && !has_bg {
                continue; // empty ground: nothing to draw, and no run to start
            }

            let start = out.text.len() as u32;
            if blank {
                out.text.push(0x20);
            } else {
                for &cp in &codepoints[..count] {
                    if let Some(ch) = char::from_u32(cp) {
                        let mut units = [0u16; 2];
                        out.text.extend_from_slice(ch.encode_utf16(&mut units));
                    }
                }
            }
            let run = Run {
                start,
                len: out.text.len() as u32 - start,
                col,
                cols: width,
                fg,
                bg,
                flags: if blank || ascii { flags } else { flags | RUN_GRID },
            };
            if run.flags & RUN_GRID != 0 {
                out.runs.push(run);
            } else {
                open = Some(run);
            }
        }
        if let Some(run) = open.take() {
            out.runs.push(run);
        }
        out
    }

    /// The viewport as plain text, one line per row.
    pub fn screen_text(&mut self) -> String {
        let mut text = String::new();
        unsafe {
            {
                let term = self.shared.lock_for_window();
                g::ghostty_render_state_update(self.render, term.0);
            }
            let cols = self.cols as usize;
            self.walk_rows(true, 0, 0, |row| {
                text.push_str(&row.to_text(cols));
                text.push('\n');
            });
            // Reading rows this way cleared their changed marks, so the next frame must redraw them all.
            let full: g::GhosttyRenderStateDirty = g::GHOSTTY_RENDER_STATE_DIRTY_FULL;
            g::ghostty_render_state_set(self.render, g::GHOSTTY_RENDER_STATE_OPT_DIRTY, &full as *const _ as *const c_void);
        }
        text
    }

    fn mode(&self, term: &TermHandle, mode: g::GhosttyMode) -> bool {
        let mut config = g::GhosttyTerminalModeConfig { mode, value: false };
        unsafe { g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_MODE, &mut config as *mut _ as *mut c_void) };
        config.value
    }

    fn scroll_to_bottom(&self, term: &TermHandle) {
        let mut target: g::GhosttyTerminalScrollViewport = unsafe { zeroed() };
        target.tag = g::GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM;
        unsafe { g::ghostty_terminal_scroll_viewport(term.0, target) };
    }

    /// A key press, repeat or release. `unshifted` is the character the key gives with no modifier held (0 when
    /// it gives none), and `text` is what the press produced. Returns whether anything was sent to the program.
    pub fn key(&mut self, key: Key, unshifted: u32, mods: Mods, text: &str, action: KeyAction) -> bool {
        // Control characters are not text (Ctrl+C arrives from some toolkits as 0x03). The encoder wants real text.
        let printable = !text.is_empty() && !text.chars().any(|c| c.is_control());
        let text = if printable && action != KeyAction::Release { text } else { "" };

        let mut buf = [0u8; 128];
        let mut written: usize = 0;
        unsafe {
            {
                let term = self.shared.lock_for_window();
                g::ghostty_key_encoder_set_from_terminal(self.key_encoder, term.0);
                if action != KeyAction::Release {
                    self.scroll_to_bottom(&term);
                }
            }
            if key.0 == g::GHOSTTY_KEY_UNIDENTIFIED {
                self.shared.send(text.as_bytes());
                return !text.is_empty();
            }
            g::ghostty_key_event_set_action(
                self.key_event,
                match action {
                    KeyAction::Release => g::GHOSTTY_KEY_ACTION_RELEASE,
                    KeyAction::Repeat => g::GHOSTTY_KEY_ACTION_REPEAT,
                    KeyAction::Press => g::GHOSTTY_KEY_ACTION_PRESS,
                },
            );
            g::ghostty_key_event_set_key(self.key_event, key.0);
            g::ghostty_key_event_set_mods(self.key_event, mods.0);
            g::ghostty_key_event_set_unshifted_codepoint(self.key_event, unshifted);
            let shift_made_text = unshifted != 0 && mods.0 & g::MODS_SHIFT != 0 && !text.is_empty();
            g::ghostty_key_event_set_consumed_mods(self.key_event, if shift_made_text { g::MODS_SHIFT } else { 0 });
            g::ghostty_key_event_set_utf8(self.key_event, g::GhosttyString { ptr: text.as_ptr(), len: text.len() });
            let result = g::ghostty_key_encoder_encode(self.key_encoder, self.key_event, buf.as_mut_ptr(), buf.len(), &mut written);
            if ok(result) && written > 0 {
                self.shared.send(&buf[..written]);
                return true;
            }
        }
        false
    }

    /// Text pasted by the user, wrapped as a bracketed paste when the program asked for that.
    pub fn paste(&mut self, text: &str) {
        let bracketed = {
            let term = self.shared.lock_for_window();
            self.scroll_to_bottom(&term);
            self.mode(&term, g::MODE_BRACKETED_PASTE)
        };
        let mut out = vec![0u8; text.len() + 32];
        let mut written: usize = 0;
        unsafe {
            let mut encode = |out: &mut Vec<u8>, written: &mut usize| {
                let mut data = text.as_bytes().to_vec(); // the encoder cleans the text in place
                g::ghostty_paste_encode(data.as_mut_ptr() as *mut libc::c_char, data.len(), bracketed, out.as_mut_ptr(), out.len(), written)
            };
            let mut result = encode(&mut out, &mut written);
            if result == g::GHOSTTY_OUT_OF_SPACE {
                out.resize(written, 0);
                result = encode(&mut out, &mut written);
            }
            if ok(result) {
                self.shared.send(&out[..written]);
            }
        }
    }

    /// Bytes sent to the program exactly as given.
    pub fn write(&mut self, bytes: &[u8]) {
        self.shared.send(bytes);
    }

    /// Move the view over the scrollback by rows; negative goes back in history.
    pub fn scroll(&mut self, delta_rows: i32) {
        {
            let term = self.shared.lock_for_window();
            let mut target: g::GhosttyTerminalScrollViewport = unsafe { zeroed() };
            target.tag = g::GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA;
            target.value.delta = delta_rows as isize;
            unsafe { g::ghostty_terminal_scroll_viewport(term.0, target) };
        }
        self.shared.wake();
    }

    /// Show the newest lines: the view goes back to the foot of the scrollback.
    pub fn scroll_to_bottom_view(&mut self) {
        {
            let term = self.shared.lock_for_window();
            self.scroll_to_bottom(&term);
        }
        self.shared.wake();
    }

    /// New starting colors, when the window's theme changes while the terminal runs: text and ground the program
    /// left at the defaults are drawn in the new ones from the next frame, which should be taken whole.
    pub fn set_colors(&mut self, colors: Colors) {
        if colors == self.colors {
            return;
        }
        self.colors = colors;
        {
            let term = self.shared.lock_for_window();
            unsafe { apply_colors(term.0, &colors) };
        }
        self.shared.wake();
    }

    /// Tell the program the window gained or lost focus, when it asked to be told.
    pub fn focus(&mut self, gained: bool) {
        let reporting = {
            let term = self.shared.lock_for_window();
            self.mode(&term, g::dec_mode(1004))
        };
        if !reporting {
            return;
        }
        let mut buf = [0u8; 8];
        let mut written: usize = 0;
        let event = if gained { g::GHOSTTY_FOCUS_GAINED } else { g::GHOSTTY_FOCUS_LOST };
        unsafe {
            if ok(g::ghostty_focus_encode(event, buf.as_mut_ptr(), buf.len(), &mut written)) {
                self.shared.send(&buf[..written]);
            }
        }
    }

    /// A mouse press, drag or release over the terminal, for selecting text. `col` and `row` name the cell under
    /// the pointer in the view; `x` and `y` are the pointer in the view's pixels. libghostty keeps the gesture:
    /// a drag selects cells, a double press a word, a triple press a line.
    ///
    /// Returns which way the gesture wants the view to scroll while the pointer is held past the top or bottom
    /// edge. The gesture has no timer of its own: while this says up or down, the view calls
    /// [`Term::autoscroll_tick`] on a timer, and stops when it says [`Autoscroll::None`] (a release says that).
    pub fn pointer(&mut self, kind: Pointer, col: u16, row: u16, x: f64, y: f64, geometry: Geometry) -> Autoscroll {
        let col = col.min(self.cols.saturating_sub(1));
        let row = row.min(self.rows.saturating_sub(1));
        let direction = unsafe {
            let term = self.shared.lock_for_window();
            let mut point: g::GhosttyPoint = zeroed();
            point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
            point.value.coordinate = g::GhosttyPointCoordinate { x: col, y: row as u32 };
            let mut cell: g::GhosttyGridRef = zeroed();
            if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell)) {
                return Autoscroll::None;
            }
            let kind_code = match kind {
                Pointer::Press => g::GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_PRESS,
                Pointer::Drag => g::GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_DRAG,
                Pointer::Release => g::GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_RELEASE,
            };
            let mut event: g::GhosttySelectionGestureEvent = zeroed();
            if !ok(g::ghostty_selection_gesture_event_new(std::ptr::null(), &mut event, kind_code)) {
                return Autoscroll::None;
            }
            let set = |option: g::GhosttySelectionGestureEventOption, value: *const c_void| {
                g::ghostty_selection_gesture_event_set(event, option, value);
            };
            set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REF, &cell as *const _ as *const c_void);
            if kind != Pointer::Release {
                let position = g::GhosttySurfacePosition { x, y };
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position as *const _ as *const c_void);
            }
            // A word is what a person would call one in a terminal: names, paths and addresses stay whole.
            let boundaries = word_boundaries();
            let words = g::GhosttyCodepoints { ptr: boundaries.as_ptr(), len: boundaries.len() };
            if kind != Pointer::Release {
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_WORD_BOUNDARY_CODEPOINTS, &words as *const _ as *const c_void);
            }
            if kind == Pointer::Press {
                let time_ns = self.started.elapsed().as_nanos() as u64;
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_TIME_NS, &time_ns as *const _ as *const c_void);
                // What counts as pressing again: within the desktop's double-click time, and within a cell's width.
                let interval_ns = if geometry.repeat_interval_ms == 0 { 500 } else { geometry.repeat_interval_ms } as u64 * 1_000_000;
                let distance = geometry.cell_width.max(1) as f64;
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_INTERVAL_NS, &interval_ns as *const _ as *const c_void);
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_DISTANCE, &distance as *const _ as *const c_void);
            }
            if kind == Pointer::Drag {
                let shape = self.gesture_geometry(geometry);
                set(g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &shape as *const _ as *const c_void);
            }
            let mut selection: g::GhosttySelection = zeroed();
            let result = g::ghostty_selection_gesture_event(self.gesture, term.0, event, &mut selection);
            g::ghostty_selection_gesture_event_free(event);
            if ok(result) {
                g::ghostty_terminal_set(term.0, g::GHOSTTY_TERMINAL_OPT_SELECTION, &selection as *const _ as *const c_void);
            } else if kind == Pointer::Press {
                // A single press selects nothing yet, and lets go of what was selected.
                g::ghostty_terminal_set(term.0, g::GHOSTTY_TERMINAL_OPT_SELECTION, std::ptr::null());
            }
            self.gesture_autoscroll(&term)
        };
        self.shared.wake();
        direction
    }

    /// One step of a selection drag held past the top or bottom edge: the view scrolls one row in the direction
    /// [`Term::pointer`] last reported, and the drag carries on at the pointer's place, so the selection takes in
    /// the row that came into view. `col` and `row` name the cell nearest the pointer (the first or last row when
    /// the pointer is past an edge); `x` and `y` are the pointer in the view's pixels, past the edge as it is.
    /// Returns the direction still wanted, which is [`Autoscroll::None`] once the view should stop its timer.
    ///
    /// Ghostty's own front ends tick every 15 milliseconds (`selection_scroll_ms` in `src/termio/Thread.zig`).
    pub fn autoscroll_tick(&mut self, col: u16, row: u16, x: f64, y: f64, geometry: Geometry) -> Autoscroll {
        let col = col.min(self.cols.saturating_sub(1));
        let row = row.min(self.rows.saturating_sub(1));
        let direction = unsafe {
            let term = self.shared.lock_for_window();
            let mut event: g::GhosttySelectionGestureEvent = zeroed();
            if !ok(g::ghostty_selection_gesture_event_new(std::ptr::null(), &mut event, g::GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_AUTOSCROLL_TICK)) {
                return Autoscroll::None;
            }
            let viewport = g::GhosttyPointCoordinate { x: col, y: row as u32 };
            let position = g::GhosttySurfacePosition { x, y };
            let shape = self.gesture_geometry(geometry);
            g::ghostty_selection_gesture_event_set(event, g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_VIEWPORT, &viewport as *const _ as *const c_void);
            g::ghostty_selection_gesture_event_set(event, g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position as *const _ as *const c_void);
            g::ghostty_selection_gesture_event_set(event, g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &shape as *const _ as *const c_void);
            let boundaries = word_boundaries();
            let words = g::GhosttyCodepoints { ptr: boundaries.as_ptr(), len: boundaries.len() };
            g::ghostty_selection_gesture_event_set(event, g::GHOSTTY_SELECTION_GESTURE_EVENT_OPT_WORD_BOUNDARY_CODEPOINTS, &words as *const _ as *const c_void);
            let mut selection: g::GhosttySelection = zeroed();
            let result = g::ghostty_selection_gesture_event(self.gesture, term.0, event, &mut selection);
            g::ghostty_selection_gesture_event_free(event);
            // A tick that makes no selection (nothing to scroll, or the press is gone) leaves the selection alone.
            if ok(result) {
                g::ghostty_terminal_set(term.0, g::GHOSTTY_TERMINAL_OPT_SELECTION, &selection as *const _ as *const c_void);
            }
            self.gesture_autoscroll(&term)
        };
        self.shared.wake();
        direction
    }

    fn gesture_geometry(&self, geometry: Geometry) -> g::GhosttySelectionGestureGeometry {
        g::GhosttySelectionGestureGeometry {
            columns: self.cols as u32,
            cell_width: geometry.cell_width.max(1),
            padding_left: geometry.padding_left,
            screen_height: geometry.height.max(1),
        }
    }

    /// Which way the selection gesture wants the view to scroll right now.
    unsafe fn gesture_autoscroll(&self, term: &TermHandle) -> Autoscroll {
        let mut want: g::GhosttySelectionGestureAutoscroll = g::GHOSTTY_SELECTION_GESTURE_AUTOSCROLL_NONE;
        let result = g::ghostty_selection_gesture_get(self.gesture, term.0, g::GHOSTTY_SELECTION_GESTURE_DATA_AUTOSCROLL, &mut want as *mut _ as *mut c_void);
        if !ok(result) {
            return Autoscroll::None;
        }
        match want {
            g::GHOSTTY_SELECTION_GESTURE_AUTOSCROLL_UP => Autoscroll::Up,
            g::GHOSTTY_SELECTION_GESTURE_AUTOSCROLL_DOWN => Autoscroll::Down,
            _ => Autoscroll::None,
        }
    }

    /// Whether the program asked to be told about the mouse. When it did, the view sends it mouse events with
    /// [`Term::mouse`] and keeps selection for a held Shift.
    pub fn mouse_tracking(&self) -> bool {
        let term = self.shared.lock_for_window();
        let mut tracking = false;
        unsafe { g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &mut tracking as *mut _ as *mut c_void) };
        tracking
    }

    /// Whether a full-screen program has the screen (the alternate screen), where there is no scrollback to move.
    pub fn alternate_screen(&self) -> bool {
        let term = self.shared.lock_for_window();
        let mut screen: g::GhosttyTerminalScreen = g::GHOSTTY_TERMINAL_SCREEN_PRIMARY;
        unsafe { g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &mut screen as *mut _ as *mut c_void) };
        screen == g::GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    /// Report a mouse event to the program, in whatever form it asked for. `x` and `y` are in the view's pixels.
    /// Returns whether anything was sent (nothing is, when the program did not ask for that kind of event).
    pub fn mouse(&mut self, action: MouseAction, button: MouseButton, mods: Mods, x: f32, y: f32, layout: MouseLayout) -> bool {
        let mut buf = [0u8; 64];
        let mut written: usize = 0;
        let pixel_reports;
        unsafe {
            {
                let term = self.shared.lock_for_window();
                g::ghostty_mouse_encoder_set_from_terminal(self.mouse_encoder, term.0);
                // Pixel reports (mode 1016) say every move, and the others only a move into another cell.
                pixel_reports = self.mode(&term, g::dec_mode(1016));
            }
            // The cell the pointer is in, counted from the grid's corner (the encoder's own count).
            let cell = (
                ((x as f64 - layout.padding_left as f64) / layout.cell_width.max(1) as f64).floor() as i64,
                ((y as f64 - layout.padding_top as f64) / layout.cell_height.max(1) as f64).floor() as i64,
            );
            if action == MouseAction::Motion && !pixel_reports && self.last_mouse_cell == Some(cell) {
                return false;
            }
            let mut size: g::GhosttyMouseEncoderSize = zeroed();
            size.size = size_of::<g::GhosttyMouseEncoderSize>();
            size.screen_width = layout.width.max(1);
            size.screen_height = layout.height.max(1);
            size.cell_width = layout.cell_width.max(1);
            size.cell_height = layout.cell_height.max(1);
            size.padding_top = layout.padding_top;
            size.padding_bottom = layout.padding_bottom;
            size.padding_left = layout.padding_left;
            size.padding_right = layout.padding_right;
            g::ghostty_mouse_encoder_set(self.mouse_encoder, g::GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size as *const _ as *const c_void);
            g::ghostty_mouse_encoder_set(self.mouse_encoder, g::GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &layout.any_button_pressed as *const _ as *const c_void);

            g::ghostty_mouse_event_set_action(
                self.mouse_event,
                match action {
                    MouseAction::Press => g::GHOSTTY_MOUSE_ACTION_PRESS,
                    MouseAction::Release => g::GHOSTTY_MOUSE_ACTION_RELEASE,
                    MouseAction::Motion => g::GHOSTTY_MOUSE_ACTION_MOTION,
                },
            );
            match button {
                MouseButton::None => {
                    g::ghostty_mouse_event_clear_button(self.mouse_event);
                }
                MouseButton::Left => {
                    g::ghostty_mouse_event_set_button(self.mouse_event, g::GHOSTTY_MOUSE_BUTTON_LEFT);
                }
                MouseButton::Right => {
                    g::ghostty_mouse_event_set_button(self.mouse_event, g::GHOSTTY_MOUSE_BUTTON_RIGHT);
                }
                MouseButton::Middle => {
                    g::ghostty_mouse_event_set_button(self.mouse_event, g::GHOSTTY_MOUSE_BUTTON_MIDDLE);
                }
                MouseButton::WheelUp => {
                    g::ghostty_mouse_event_set_button(self.mouse_event, g::GHOSTTY_MOUSE_BUTTON_FOUR);
                }
                MouseButton::WheelDown => {
                    g::ghostty_mouse_event_set_button(self.mouse_event, g::GHOSTTY_MOUSE_BUTTON_FIVE);
                }
            }
            g::ghostty_mouse_event_set_mods(self.mouse_event, mods.0);
            g::ghostty_mouse_event_set_position(self.mouse_event, g::GhosttyMousePosition { x, y });
            let result = g::ghostty_mouse_encoder_encode(self.mouse_encoder, self.mouse_event, buf.as_mut_ptr(), buf.len(), &mut written);
            if ok(result) && written > 0 {
                self.last_mouse_cell = Some(cell);
                self.shared.send(&buf[..written]);
                return true;
            }
        }
        false
    }

    /// Let go of the selection.
    pub fn clear_selection(&mut self) {
        {
            let term = self.shared.lock_for_window();
            unsafe {
                g::ghostty_selection_gesture_reset(self.gesture, term.0);
                g::ghostty_terminal_set(term.0, g::GHOSTTY_TERMINAL_OPT_SELECTION, std::ptr::null());
            }
        }
        self.shared.wake();
    }

    /// The selected text, with wrapped lines joined the way the program wrote them. `None` when nothing is selected.
    pub fn selection_text(&mut self) -> Option<String> {
        unsafe {
            let term = self.shared.lock_for_window();
            let mut selection: g::GhosttySelection = zeroed();
            if !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_SELECTION, &mut selection as *mut _ as *mut c_void)) {
                return None;
            }
            let mut formatter: g::GhosttyFormatter = zeroed();
            if !ok(g::ghostty_formatter_terminal_new(std::ptr::null(), &mut formatter, term.0)) {
                return None;
            }
            let yes = true;
            g::ghostty_formatter_set(formatter, g::GHOSTTY_FORMATTER_OPT_SELECTION, &selection as *const _ as *const c_void);
            g::ghostty_formatter_set(formatter, g::GHOSTTY_FORMATTER_OPT_UNWRAP, &yes as *const _ as *const c_void);
            g::ghostty_formatter_set(formatter, g::GHOSTTY_FORMATTER_OPT_TRIM, &yes as *const _ as *const c_void);
            let mut buf = vec![0u8; 16 * 1024];
            let mut written: usize = 0;
            let mut result = g::ghostty_formatter_format_buf(formatter, buf.as_mut_ptr(), buf.len(), &mut written);
            if result == g::GHOSTTY_OUT_OF_SPACE {
                buf.resize(written.max(buf.len() * 2), 0);
                result = g::ghostty_formatter_format_buf(formatter, buf.as_mut_ptr(), buf.len(), &mut written);
            }
            g::ghostty_formatter_free(formatter);
            if !ok(result) {
                return None;
            }
            buf.truncate(written);
            Some(String::from_utf8_lossy(&buf).into_owned())
        }
    }

    /// Whether a full-screen program has the screen, asked with the lock already held.
    fn on_alternate_screen(&self, term: &TermHandle) -> bool {
        let mut screen: g::GhosttyTerminalScreen = g::GHOSTTY_TERMINAL_SCREEN_PRIMARY;
        unsafe { g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &mut screen as *mut _ as *mut c_void) };
        screen == g::GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    /// Look for a program's own prompt at the bottom of the screen from now on (`None` to stop). What is found
    /// rides on each [`Frame`], and [`Term::tail`] reads it between frames.
    pub fn look_for_tail(&mut self, kind: Option<tail::TailKind>) {
        if self.tail_kind != kind {
            self.tail_kind = kind;
            self.tail_read_at = None;
            self.tail_found = None;
        }
    }

    /// The program's own prompt as the screen stands now.
    pub fn tail(&mut self) -> Option<tail::Tail> {
        let shared = Arc::clone(&self.shared);
        let term = shared.lock_for_window();
        let mut bar: g::GhosttyTerminalScrollbar = unsafe { zeroed() };
        let at_bottom = unsafe { !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_SCROLLBAR, &mut bar as *mut _ as *mut c_void)) }
            || bar.offset + bar.len >= bar.total;
        self.tail_locked(&term, at_bottom)
    }

    /// The shell's commands that have a row in view, as blocks. With the lock held. A command whose rows the
    /// scrollback has let go of, or that were erased, is forgotten here.
    fn blocks_locked(&self, term: &TermHandle, offset: u64, total: u64, len: u64) -> Vec<blocks::Block> {
        if self.on_alternate_screen(term) {
            return Vec::new();
        }
        // A held row's place among all the rows kept; the view's top row is `offset` rows down.
        let row_of = |held: &Tracked| -> Option<i64> {
            unsafe {
                if !g::ghostty_tracked_grid_ref_has_value(held.0) {
                    return None;
                }
                let mut at: g::GhosttyPointCoordinate = zeroed();
                ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_SCREEN, &mut at)).then_some(at.y as i64)
            }
        };
        let mut commands = self.shared.commands.lock().unwrap();
        let mut out = Vec::new();
        let mut gone = Vec::new();
        let top = offset as i64;
        // A command still running reaches down to the cursor's row: the screen's rows are the last of the rows kept.
        let mut cursor_y = 0u16;
        unsafe { g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_Y, &mut cursor_y as *mut _ as *mut c_void) };
        let newest = total as i64 - self.rows as i64 + cursor_y as i64;
        for (at, command) in commands.ended.iter().chain(commands.running.iter()).enumerate() {
            let (Some(first), Some(output)) = (row_of(&command.start), row_of(&command.output)) else {
                gone.push(at);
                continue;
            };
            let last = match &command.last {
                Some(last) => match row_of(last) {
                    Some(row) => row.max(first),
                    None => {
                        gone.push(at);
                        continue;
                    }
                },
                None => newest,
            };
            if last < top || first >= top + len as i64 {
                continue;
            }
            // A command whose first line no longer holds its words was written over. One that has ended is gone; the
            // one running (the program that wrote over it, often) keeps its block, but its first line is no longer
            // there to be shown, so the block is told it begins above the view.
            let written_over = command.words.is_some() && command.words != unsafe { line_at(term, first as u32) };
            if written_over && command.last.is_some() {
                gone.push(at);
                continue;
            }
            let first = if written_over { first.min(top - 1) } else { first };
            out.push(blocks::Block {
                id: command.id,
                first: (first - top) as i32,
                last: (last - top) as i32,
                output: (output - top) as i32,
                ended: if command.last.is_some() { blocks::Ended::With(command.code) } else { blocks::Ended::Not },
                ms: command.took.unwrap_or_else(|| command.began.elapsed()).as_millis() as u64,
                command_known: command.typed.is_some(),
            });
        }
        // Forget the ended commands whose rows are gone (the running one is kept until it ends).
        for at in gone.into_iter().rev() {
            if at < commands.ended.len() {
                if let Some(command) = commands.ended.remove(at) {
                    unsafe { command.free() };
                }
            }
        }
        out
    }

    /// The words of one row among all the rows kept, with its trailing blanks cut, and whether the row wraps onto
    /// the next. With the lock held.
    unsafe fn kept_row(&self, term: &TermHandle, y: u32, from_col: u16) -> (String, bool) {
        row_words(term, y, from_col)
    }

    /// The rows from one kept row to another as text, a wrapped line as one line.
    unsafe fn kept_text(&self, term: &TermHandle, first: u32, last: u32, from_col: u16) -> String {
        let mut text = String::new();
        for y in first..=last.min(first + 20_000) {
            let (row, wraps) = self.kept_row(term, y, if y == first { from_col } else { 0 });
            text.push_str(&row);
            if !wraps && y < last {
                text.push('\n');
            }
        }
        text.trim_end().to_string()
    }

    /// A block's output as text (see `blocks`), whether or not it is in view. `None` for no such block.
    pub fn block_output(&mut self, id: u32) -> Option<String> {
        let shared = Arc::clone(&self.shared);
        let term = shared.lock_for_window();
        let commands = shared.commands.lock().unwrap();
        let command = commands.ended.iter().chain(commands.running.iter()).find(|command| command.id == id)?;
        unsafe {
            let row_of = |held: &Tracked| -> Option<u32> {
                let mut at: g::GhosttyPointCoordinate = zeroed();
                (g::ghostty_tracked_grid_ref_has_value(held.0) && ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_SCREEN, &mut at))).then_some(at.y)
            };
            let first = row_of(&command.output)?;
            let last = match &command.last {
                Some(last) => row_of(last)?,
                None => {
                    let mut bar: g::GhosttyTerminalScrollbar = zeroed();
                    g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_SCROLLBAR, &mut bar as *mut _ as *mut c_void);
                    bar.total.saturating_sub(1) as u32
                }
            };
            Some(if last < first { String::new() } else { self.kept_text(&term, first, last, 0) })
        }
    }

    /// The command a block ran, as it was typed, when the shell said where the typed words start.
    pub fn block_command(&mut self, id: u32) -> Option<String> {
        let shared = Arc::clone(&self.shared);
        let term = shared.lock_for_window();
        let commands = shared.commands.lock().unwrap();
        let command = commands.ended.iter().chain(commands.running.iter()).find(|command| command.id == id)?;
        let (typed, col) = command.typed.as_ref()?;
        unsafe {
            let row_of = |held: &Tracked| -> Option<u32> {
                let mut at: g::GhosttyPointCoordinate = zeroed();
                (g::ghostty_tracked_grid_ref_has_value(held.0) && ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_SCREEN, &mut at))).then_some(at.y)
            };
            let (first, output) = (row_of(typed)?, row_of(&command.output)?);
            Some(self.kept_text(&term, first, output.saturating_sub(1).max(first), *col))
        }
    }

    /// The web address under a cell of the view, with the cells it covers (see `links`). An address a program
    /// named for its text (an OSC 8 hyperlink) comes first; otherwise the text itself is read.
    pub fn link_at(&mut self, col: u16, row: u16) -> Option<links::Link> {
        if row >= self.rows || col >= self.cols {
            return None;
        }
        let shared = Arc::clone(&self.shared);
        let term = shared.lock_for_window();
        unsafe {
            if let Some(url) = self.named_link(&term, col, row) {
                // Its cells: the stretch of the row that carries the same address.
                let same = |x: u16| self.named_link(&term, x, row).as_deref() == Some(url.as_str());
                let mut first = col;
                while first > 0 && same(first - 1) {
                    first -= 1;
                }
                let mut last = col;
                while last + 1 < self.cols && same(last + 1) {
                    last += 1;
                }
                return Some(links::Link { url, spans: vec![(row, first, last - first + 1)] });
            }
            // The line the row is part of: the rows above that wrap into it, and the rows it wraps onto.
            let mut first = row;
            while first > 0 && row - first < 40 && self.viewport_cells(&term, first - 1).1 {
                first -= 1;
            }
            let mut rows = Vec::new();
            for y in first..self.rows.min(first + 80) {
                let cells = self.viewport_cells(&term, y);
                let wraps = cells.1;
                rows.push(cells);
                if y >= row && !wraps {
                    break;
                }
            }
            let found = links::find(&rows, (row - first) as usize, col as usize)?;
            Some(links::Link { url: found.url, spans: found.spans.into_iter().map(|(y, x, n)| (y + first, x, n)).collect() })
        }
    }

    /// The address a program named for the cell's text (OSC 8), with the lock held.
    unsafe fn named_link(&self, term: &TermHandle, col: u16, row: u16) -> Option<String> {
        let mut point: g::GhosttyPoint = zeroed();
        point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
        point.value.coordinate = g::GhosttyPointCoordinate { x: col, y: row as u32 };
        let mut cell_ref: g::GhosttyGridRef = zeroed();
        if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) {
            return None;
        }
        let mut len: usize = 0;
        g::ghostty_grid_ref_hyperlink_uri(&cell_ref, std::ptr::null_mut(), 0, &mut len);
        if len == 0 || len > 8192 {
            return None;
        }
        let mut bytes = vec![0u8; len];
        if !ok(g::ghostty_grid_ref_hyperlink_uri(&cell_ref, bytes.as_mut_ptr(), bytes.len(), &mut len)) {
            return None;
        }
        bytes.truncate(len);
        String::from_utf8(bytes).ok().filter(|url| !url.is_empty())
    }

    /// One row of the view as a character for each column (a blank where a column holds nothing of its own),
    /// and whether the row wraps onto the next. With the lock held.
    unsafe fn viewport_cells(&self, term: &TermHandle, y: u16) -> (Vec<char>, bool) {
        let mut cells = vec![' '; self.cols as usize];
        let mut wraps = false;
        for x in 0..self.cols {
            let mut point: g::GhosttyPoint = zeroed();
            point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
            point.value.coordinate = g::GhosttyPointCoordinate { x, y: y as u32 };
            let mut cell_ref: g::GhosttyGridRef = zeroed();
            if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) {
                break;
            }
            if x == 0 {
                let mut row: g::GhosttyRow = 0;
                if ok(g::ghostty_grid_ref_row(&cell_ref, &mut row)) {
                    g::ghostty_row_get(row, g::GHOSTTY_ROW_DATA_WRAP, &mut wraps as *mut _ as *mut c_void);
                }
            }
            let mut codepoints = [0u32; 16];
            let mut count: usize = 0;
            if ok(g::ghostty_grid_ref_graphemes(&cell_ref, codepoints.as_mut_ptr(), codepoints.len(), &mut count)) && count > 0 {
                cells[x as usize] = char::from_u32(codepoints[0]).unwrap_or(' ');
            }
        }
        (cells, wraps)
    }

    /// With the lock held: the view's row the prompt now waiting starts on, from the shell's own mark.
    fn waiting_locked(&self, term: &TermHandle, offset: u64) -> Option<u16> {
        if self.on_alternate_screen(term) {
            return None;
        }
        let commands = self.shared.commands.lock().unwrap_or_else(|e| e.into_inner());
        let held = commands.prompt.as_ref()?;
        let row = unsafe {
            if !g::ghostty_tracked_grid_ref_has_value(held.0) {
                return None;
            }
            let mut at: g::GhosttyPointCoordinate = zeroed();
            if !ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_SCREEN, &mut at)) {
                return None;
            }
            at.y as i64 - offset as i64
        };
        (0..self.rows as i64).contains(&row).then_some(row as u16)
    }

    /// With the lock held: the prompt, read from the screen's text only when the screen has taken in something
    /// new since the last look. Nothing while the view is scrolled back, or while a full-screen program other than Claude
    /// Code has the screen (`kind` says which program is in front: a shell's prompt is never on that screen).
    fn tail_locked(&mut self, term: &TermHandle, at_bottom: bool) -> Option<tail::Tail> {
        let kind = self.tail_kind?;
        let full = self.on_alternate_screen(term);
        if !at_bottom || (full && kind == tail::TailKind::Shell) {
            return None;
        }
        let now = (self.shared.bytes_in.load(Ordering::Relaxed), self.cols, self.rows);
        if self.tail_read_at != Some(now) {
            let rows = unsafe { self.viewport_lines(term) };
            let cursor = unsafe { self.cursor_in_text(term) };
            // Where the shell's own marks say its prompt is, as rows of the screen. (The view is at the bottom, so
            // the screen's rows are the view's.)
            let marked = {
                let row_of = |held: &Tracked| -> Option<usize> {
                    unsafe {
                        if !g::ghostty_tracked_grid_ref_has_value(held.0) {
                            return None;
                        }
                        let mut at: g::GhosttyPointCoordinate = zeroed();
                        ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_ACTIVE, &mut at)).then_some(at.y as usize)
                    }
                };
                let commands = self.shared.commands.lock().unwrap_or_else(|e| e.into_inner());
                commands.prompt.as_ref().and_then(&row_of).map(|from| tail::Marked { from, typed: commands.typed.as_ref().and_then(|(held, column)| row_of(held).map(|row| (row, *column as usize))) })
            };
            self.tail_found = if full { tail::find_full_screen(kind, &rows, cursor) } else { tail::find_marked(kind, &rows, cursor, marked) };
            // Claude Code's mark for Remote Control with no word beside it: its color says how things stand.
            let bare = self.tail_found.as_ref().and_then(|tail| tail.remote.as_ref()).filter(|remote| remote.word.is_empty()).map(|remote| remote.row);
            if let Some(row) = bare {
                let word = unsafe { self.remote_by_color(term, row) };
                if let Some(remote) = self.tail_found.as_mut().and_then(|tail| tail.remote.as_mut()) {
                    remote.word = word.to_string();
                }
            }
            self.tail_read_at = Some(now);
        }
        self.tail_found.clone()
    }

    /// What the color of Claude Code's bare "/rc" mark on a row says. Claude Code draws it in its color for
    /// success, for a warning or for an error: red reads as "failed", yellow or amber as "connecting" (the mark is
    /// the same for a first try and a new one), and any other as "active". With the lock held.
    unsafe fn remote_by_color(&self, term: &TermHandle, row: u16) -> &'static str {
        let cells = self.viewport_cells(term, row).0;
        // The mark is the last thing on its row: the slash is two columns before its end.
        let Some(slash) = cells.iter().rposition(|c| !c.is_whitespace()).and_then(|end| end.checked_sub(2)) else { return "active" };
        let mut point: g::GhosttyPoint = zeroed();
        point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
        point.value.coordinate = g::GhosttyPointCoordinate { x: slash as u16, y: row as u32 };
        let mut cell_ref: g::GhosttyGridRef = zeroed();
        let mut style: g::GhosttyStyle = zeroed();
        if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) || !ok(g::ghostty_grid_ref_style(&cell_ref, &mut style)) {
            return "active";
        }
        let color = style.fg_color;
        if u32::from(color.tag) == g::GHOSTTY_STYLE_COLOR_PALETTE as u32 {
            return match color.value.palette {
                1 | 9 => "failed",
                3 | 11 => "connecting",
                _ => "active",
            };
        }
        if u32::from(color.tag) != g::GHOSTTY_STYLE_COLOR_RGB as u32 {
            return "active";
        }
        let (r, g_, b) = (f32::from(color.value.rgb.r), f32::from(color.value.rgb.g), f32::from(color.value.rgb.b));
        let (most, least) = (r.max(g_).max(b), r.min(g_).min(b));
        if most - least < 24.0 {
            return "active";
        }
        // Where the color is on the wheel, in degrees: red at 0, yellow at 60, green at 120.
        let turn = if most == r { 60.0 * ((g_ - b) / (most - least)).rem_euclid(6.0) } else if most == g_ { 60.0 * ((b - r) / (most - least) + 2.0) } else { 60.0 * ((r - g_) / (most - least) + 4.0) };
        if !(25.0..335.0).contains(&turn) {
            "failed"
        } else if turn < 75.0 {
            "connecting"
        } else {
            "active"
        }
    }

    /// Where the program's cursor is in the screen's text: its row, and how many characters of that row's text
    /// (as `viewport_lines` gives it) come before it. With the lock held, and only with the view at the bottom,
    /// where the screen's rows are the view's.
    unsafe fn cursor_in_text(&self, term: &TermHandle) -> Option<tail::Cursor> {
        let (mut x, mut y, mut pending) = (0u16, 0u16, false);
        if !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_X, &mut x as *mut _ as *mut c_void))
            || !ok(g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_Y, &mut y as *mut _ as *mut c_void))
        {
            return None;
        }
        g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_CURSOR_PENDING_WRAP, &mut pending as *mut _ as *mut c_void);
        // A cursor that has filled the row waits on its last cell: everything on the row is before it.
        let before = if pending { self.cols } else { x.min(self.cols) };
        let mut chars = 0;
        for cell in 0..before {
            let mut point: g::GhosttyPoint = zeroed();
            point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
            point.value.coordinate = g::GhosttyPointCoordinate { x: cell, y: y as u32 };
            let mut cell_ref: g::GhosttyGridRef = zeroed();
            if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) {
                break;
            }
            let mut raw: g::GhosttyCell = 0;
            if !ok(g::ghostty_grid_ref_cell(&cell_ref, &mut raw)) {
                chars += 1;
                continue;
            }
            let mut wide: g::GhosttyCellWide = g::GHOSTTY_CELL_WIDE_NARROW;
            g::ghostty_cell_get(raw, g::GHOSTTY_CELL_DATA_WIDE, &mut wide as *mut _ as *mut c_void);
            if wide == g::GHOSTTY_CELL_WIDE_SPACER_TAIL || wide == g::GHOSTTY_CELL_WIDE_SPACER_HEAD {
                continue;
            }
            let mut codepoints = [0u32; 16];
            let mut count: usize = 0;
            let result = g::ghostty_grid_ref_graphemes(&cell_ref, codepoints.as_mut_ptr(), codepoints.len(), &mut count);
            chars += if ok(result) && count > 0 { count.min(codepoints.len()) } else { 1 };
        }
        Some(tail::Cursor { row: y as usize, chars })
    }

    /// Where each mark's row is, with the lock held.
    fn mark_places_locked(&self, term: &TermHandle) -> Vec<(MarkId, MarkPlace)> {
        let alternate = self.on_alternate_screen(term);
        self.marks.iter().map(|(id, tracked)| (*id, self.place_of(tracked, alternate))).collect()
    }

    fn place_of(&self, tracked: &Tracked, alternate: bool) -> MarkPlace {
        unsafe {
            // libghostty keeps no value for a row that was erased or that the scrollback let go of.
            if !g::ghostty_tracked_grid_ref_has_value(tracked.0) {
                return MarkPlace::Gone;
            }
            // A mark lives on the screen it was made on, and a full-screen program has the other one.
            if alternate {
                return MarkPlace::OutOfView;
            }
            let mut at: g::GhosttyPointCoordinate = zeroed();
            // The viewport's own count says how far a row is from the viewport's top, and does not stop at its
            // bottom: a row below the view comes back as a row past the last, which is not in view.
            if ok(g::ghostty_tracked_grid_ref_point(tracked.0, g::GHOSTTY_POINT_TAG_VIEWPORT, &mut at)) && at.y < self.rows as u32 {
                MarkPlace::Row(at.y as u16)
            } else {
                MarkPlace::OutOfView
            }
        }
    }

    /// Hold a place on the lowest row in view whose text holds every one of `words`, and return it. A line the
    /// program wrapped onto more rows counts as one line, and the mark goes on its last row. When `under` is not
    /// empty and the line right below starts with it (after its leading blanks), the mark goes on that line
    /// instead: the Read tool's result line is `  ⎿  Read image`, and the pictures belong under it.
    ///
    /// `None` when no row in view holds the words, or a full-screen program has the screen.
    pub fn mark_lowest(&mut self, words: &[&str], under: &str) -> Option<MarkId> {
        self.mark_line(words, under, false)
    }

    /// Like [`Term::mark_lowest`], but only a line with a result line right under it (one that starts with
    /// `under`) is marked, and the mark goes on the result line. For a caller that must not mark a call whose
    /// result has not been drawn yet.
    pub fn mark_lowest_with_result(&mut self, words: &[&str], under: &str) -> Option<MarkId> {
        self.mark_line(words, under, true)
    }

    /// Like [`Term::mark_lowest`] (or [`Term::mark_lowest_with_result`] when `need_result`), but only the lines of
    /// the last turn count: those below the lowest line in view that starts a turn. A line starts a turn when it
    /// begins, at the row's first cell, with one of `turn.starts` and the line above it does not begin with
    /// `turn.not_under` (when that is not empty). Claude Code draws what the person sent as `❯ words`, and its own
    /// box to write in as the same mark under a rule of `─`: the first starts a turn, the second does not. With no
    /// such line in view every line counts.
    ///
    /// For a caller that looks for the line of a call that has just been made: the person's own words can hold the
    /// same words as the call's line, and so can the lines of earlier turns.
    pub fn mark_lowest_in_last_turn(&mut self, words: &[&str], under: &str, need_result: bool, turn: &TurnStart) -> Option<MarkId> {
        self.mark_line_since(words, under, need_result, Some(turn))
    }

    fn mark_line(&mut self, words: &[&str], under: &str, need_result: bool) -> Option<MarkId> {
        self.mark_line_since(words, under, need_result, None)
    }

    fn mark_line_since(&mut self, words: &[&str], under: &str, need_result: bool, turn: Option<&TurnStart>) -> Option<MarkId> {
        if words.is_empty() || (need_result && under.is_empty()) {
            return None;
        }
        let term = self.shared.lock_for_window();
        if self.on_alternate_screen(&term) {
            return None;
        }
        let lines = unsafe { self.viewport_lines(&term) };
        // Whole lines, from the lowest up: (first row, last row, text).
        let mut logical: Vec<(usize, usize, String)> = Vec::new();
        let mut start = 0;
        for (y, (_, wraps)) in lines.iter().enumerate() {
            if !*wraps || y + 1 == lines.len() {
                let joined: String = lines[start..=y].iter().map(|(text, _)| text.as_str()).collect();
                logical.push((start, y, joined.trim_end().to_string()));
                start = y + 1;
            }
        }
        let has_result = |at: usize| logical.get(at + 1).is_some_and(|(_, _, text)| text.trim_start().starts_with(under));
        // The first line that counts: the one after the lowest line that starts a turn.
        let first = turn.map_or(0, |turn| {
            let starts_turn = |at: usize| {
                turn.starts.iter().any(|start| !start.is_empty() && logical[at].2.starts_with(start))
                    && !(at > 0 && !turn.not_under.is_empty() && logical[at - 1].2.starts_with(turn.not_under))
            };
            (0..logical.len()).rev().find(|&at| starts_turn(at)).map_or(0, |at| at + 1)
        });
        let holds = |at: usize| at >= first && words.iter().all(|word| logical[at].2.contains(word));
        let found = (0..logical.len())
            .rev()
            .find(|&at| holds(at))
            .filter(|&at| !need_result || has_result(at))
            .or_else(|| {
                // The lowest line with the words may be a later mention of them; a line with a result under it is
                // the call itself.
                if need_result {
                    (0..logical.len()).rev().find(|&at| holds(at) && has_result(at))
                } else {
                    None
                }
            })?;
        let mut row = logical[found].1;
        if !under.is_empty() && has_result(found) {
            row = logical[found + 1].1;
        }
        let mut point: g::GhosttyPoint = unsafe { zeroed() };
        point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
        point.value.coordinate = g::GhosttyPointCoordinate { x: 0, y: row as u32 };
        let mut tracked: g::GhosttyTrackedGridRef = unsafe { zeroed() };
        if !ok(unsafe { g::ghostty_terminal_grid_ref_track(term.0, point, &mut tracked) }) {
            return None;
        }
        let id = MarkId(self.next_mark);
        self.next_mark += 1;
        self.marks.push((id, Tracked(tracked)));
        Some(id)
    }

    /// Put a mark back on its line after the program redrew its lines. A program that draws its screen anew (Claude
    /// Code does, each time something is added above what it last drew) writes the same words on other rows, and a
    /// mark stays with its row, not with the words. `sets` are the words the mark's line may hold (every word of any
    /// one set), and `under` is the start of a result line, as in [`Term::mark_lowest`].
    ///
    /// A line that starts a turn (see [`TurnStart`]) is never the mark's line: what the person sent can hold the same
    /// words.
    ///
    /// `None` when the mark still stands on such a line (or on its result line), when the mark is not in view, and
    /// when no such line is in view. Otherwise a new mark on the nearest such line that none of `taken` stands on;
    /// the old mark is left for the caller to drop.
    pub fn settle_mark(&mut self, id: MarkId, sets: &[Vec<&str>], under: &str, taken: &[MarkId], turn: Option<&TurnStart>) -> Option<MarkId> {
        let term = self.shared.lock_for_window();
        if self.on_alternate_screen(&term) {
            return None;
        }
        let row_of = |this: &Self, id: MarkId| {
            this.marks.iter().find(|(m, _)| *m == id).and_then(|(_, tracked)| match this.place_of(tracked, false) {
                MarkPlace::Row(row) => Some(row as usize),
                _ => None,
            })
        };
        let row = row_of(self, id)?;
        let lines = unsafe { self.viewport_lines(&term) };
        let mut logical: Vec<(usize, usize, String)> = Vec::new();
        let mut start = 0;
        for (y, (_, wraps)) in lines.iter().enumerate() {
            if !*wraps || y + 1 == lines.len() {
                let joined: String = lines[start..=y].iter().map(|(text, _)| text.as_str()).collect();
                logical.push((start, y, joined.trim_end().to_string()));
                start = y + 1;
            }
        }
        let starts_turn = |at: usize| {
            turn.is_some_and(|turn| {
                turn.starts.iter().any(|start| !start.is_empty() && logical[at].2.starts_with(start))
                    && !(at > 0 && !turn.not_under.is_empty() && logical[at - 1].2.starts_with(turn.not_under))
            })
        };
        let holds = |at: usize| !starts_turn(at) && sets.iter().any(|set| !set.is_empty() && set.iter().all(|word| logical[at].2.contains(word)));
        let is_result = |at: usize| !under.is_empty() && logical[at].2.trim_start().starts_with(under);
        // The row a mark for line `at` stands on: its result line's, when one follows.
        let stand = |at: usize| if at + 1 < logical.len() && is_result(at + 1) { logical[at + 1].1 } else { logical[at].1 };
        let here = logical.iter().position(|(first, last, _)| *first <= row && row <= *last)?;
        if holds(here) || (is_result(here) && here > 0 && holds(here - 1)) {
            return None;
        }
        let taken_rows: Vec<usize> = taken.iter().filter(|other| **other != id).filter_map(|other| row_of(self, *other)).collect();
        let best = (0..logical.len())
            .filter(|&at| holds(at) && !taken_rows.contains(&stand(at)))
            .min_by_key(|&at| (stand(at) as i64 - row as i64).abs())?;
        let mut point: g::GhosttyPoint = unsafe { zeroed() };
        point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
        point.value.coordinate = g::GhosttyPointCoordinate { x: 0, y: stand(best) as u32 };
        let mut tracked: g::GhosttyTrackedGridRef = unsafe { zeroed() };
        if !ok(unsafe { g::ghostty_terminal_grid_ref_track(term.0, point, &mut tracked) }) {
            return None;
        }
        let new = MarkId(self.next_mark);
        self.next_mark += 1;
        self.marks.push((new, Tracked(tracked)));
        Some(new)
    }

    /// Each viewport row as text, and whether it wraps onto the next one. Reading cells one at a time is not fast
    /// enough to draw a frame, so this is for finding a row, a few times a second at most.
    unsafe fn viewport_lines(&self, term: &TermHandle) -> Vec<(String, bool)> {
        let mut lines = Vec::with_capacity(self.rows as usize);
        for y in 0..self.rows {
            let mut text = String::with_capacity(self.cols as usize);
            let mut wraps = false;
            for x in 0..self.cols {
                let mut point: g::GhosttyPoint = zeroed();
                point.tag = g::GHOSTTY_POINT_TAG_VIEWPORT;
                point.value.coordinate = g::GhosttyPointCoordinate { x, y: y as u32 };
                let mut cell_ref: g::GhosttyGridRef = zeroed();
                if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) {
                    break;
                }
                if x == 0 {
                    let mut row: g::GhosttyRow = 0;
                    if ok(g::ghostty_grid_ref_row(&cell_ref, &mut row)) {
                        g::ghostty_row_get(row, g::GHOSTTY_ROW_DATA_WRAP, &mut wraps as *mut _ as *mut c_void);
                    }
                }
                let mut raw: g::GhosttyCell = 0;
                if !ok(g::ghostty_grid_ref_cell(&cell_ref, &mut raw)) {
                    text.push(' ');
                    continue;
                }
                let mut wide: g::GhosttyCellWide = g::GHOSTTY_CELL_WIDE_NARROW;
                g::ghostty_cell_get(raw, g::GHOSTTY_CELL_DATA_WIDE, &mut wide as *mut _ as *mut c_void);
                if wide == g::GHOSTTY_CELL_WIDE_SPACER_TAIL || wide == g::GHOSTTY_CELL_WIDE_SPACER_HEAD {
                    continue;
                }
                let mut codepoints = [0u32; 16];
                let mut count: usize = 0;
                let result = g::ghostty_grid_ref_graphemes(&cell_ref, codepoints.as_mut_ptr(), codepoints.len(), &mut count);
                if !ok(result) || count == 0 {
                    text.push(' ');
                    continue;
                }
                for &c in &codepoints[..count.min(codepoints.len())] {
                    text.push(char::from_u32(c).unwrap_or('?'));
                }
            }
            lines.push((text, wraps));
        }
        lines
    }

    /// Where every mark's row is now.
    pub fn mark_places(&mut self) -> Vec<(MarkId, MarkPlace)> {
        let term = self.shared.lock_for_window();
        self.mark_places_locked(&term)
    }

    /// Where one mark's row is now; `None` for a mark that was dropped or never made.
    pub fn mark_place(&mut self, id: MarkId) -> Option<MarkPlace> {
        let term = self.shared.lock_for_window();
        let alternate = self.on_alternate_screen(&term);
        self.marks.iter().find(|(held, _)| *held == id).map(|(_, tracked)| self.place_of(tracked, alternate))
    }

    /// Let go of a mark. Dropping one that is already gone is fine.
    pub fn drop_mark(&mut self, id: MarkId) {
        // The lock keeps the reader from changing the lines while the reference is let go.
        let _term = self.shared.lock_for_window();
        if let Some(at) = self.marks.iter().position(|(held, _)| *held == id) {
            let (_, tracked) = self.marks.remove(at);
            unsafe { g::ghostty_tracked_grid_ref_free(tracked.0) };
        }
    }

    pub fn stats(&self) -> Stats {
        Stats {
            bytes_in: self.shared.bytes_in.load(Ordering::Relaxed),
            snapshot_us_mean: if self.stats.snapshots == 0 { 0 } else { self.snapshot_us_sum / self.stats.snapshots },
            ..self.stats
        }
    }
}

impl Drop for Term {
    fn drop(&mut self) {
        unsafe {
            // Hang up on our own child (started by forkpty in `spawn`), as closing a terminal does.
            libc::kill(self.child, libc::SIGHUP);
            // End the reader, then the writer (its channel closes when the last sender goes).
            let one: u64 = 1;
            libc::write(self.shared.shutdown, &one as *const u64 as *const c_void, 8);
            if let Some(reader) = self.reader.take() {
                let _ = reader.join();
            }
            // The writer ends when its channel closes. It is not waited for: a program that ignores the hang-up
            // and never reads could hold a last write, and closing a window must not wait on that.
            let (closed, _) = channel::<Vec<u8>>();
            *self.shared.to_writer.lock().unwrap() = closed;
            drop(self.writer.take());
            libc::close(self.shared.master);
            // Collect the program once the hang-up has ended it. A shell takes a moment (the program in it ends
            // first), so a program not yet gone is waited for on a thread of its own: the caller does not wait,
            // and a program that ignores the hang-up only holds that thread.
            let mut status = 0;
            if libc::waitpid(self.child, &mut status, libc::WNOHANG) == 0 {
                let child = self.child;
                let _ = std::thread::Builder::new().name("ecto-term-reap".into()).spawn(move || loop {
                    let mut status = 0;
                    let reaped = libc::waitpid(child, &mut status, 0);
                    if reaped == child || (reaped < 0 && *libc::__errno_location() != libc::EINTR) {
                        break;
                    }
                });
            }

            {
                // The places the shell's commands hold go with the terminal.
                let _term = self.shared.term.lock().unwrap();
                self.shared.commands.lock().unwrap().free_all();
            }
            g::ghostty_key_event_free(self.key_event);
            g::ghostty_key_encoder_free(self.key_encoder);
            g::ghostty_render_state_row_cells_free(self.cells);
            g::ghostty_render_state_row_iterator_free(self.row_iter);
            g::ghostty_render_state_free(self.render);
            // Both threads are gone, so nothing else holds the terminal.
            g::ghostty_mouse_event_free(self.mouse_event);
            g::ghostty_mouse_encoder_free(self.mouse_encoder);
            for (_, tracked) in self.marks.drain(..) {
                g::ghostty_tracked_grid_ref_free(tracked.0);
            }
            g::ghostty_selection_gesture_free(self.gesture, self.shared.term.lock().unwrap().0);
            g::ghostty_terminal_free(self.shared.term.lock().unwrap().0);
            libc::close(self.shared.wake);
            libc::close(self.shared.shutdown);
        }
    }
}

/// The words of one row among all the rows kept (a row of the screen counts from the oldest row kept), with its
/// trailing blanks cut, and whether the row wraps onto the next. With the lock held.
unsafe fn row_words(term: &TermHandle, y: u32, from_col: u16) -> (String, bool) {
let mut cols = 0u16;
g::ghostty_terminal_get(term.0, g::GHOSTTY_TERMINAL_DATA_COLS, &mut cols as *mut _ as *mut c_void);
    let mut text = String::new();
    let mut wraps = false;
    for x in 0..cols {
        let mut point: g::GhosttyPoint = zeroed();
        point.tag = g::GHOSTTY_POINT_TAG_SCREEN;
        point.value.coordinate = g::GhosttyPointCoordinate { x, y };
        let mut cell_ref: g::GhosttyGridRef = zeroed();
        if !ok(g::ghostty_terminal_grid_ref(term.0, point, &mut cell_ref)) {
            break;
        }
        if x == 0 {
            let mut row: g::GhosttyRow = 0;
            if ok(g::ghostty_grid_ref_row(&cell_ref, &mut row)) {
                g::ghostty_row_get(row, g::GHOSTTY_ROW_DATA_WRAP, &mut wraps as *mut _ as *mut c_void);
            }
        }
        if x < from_col {
            continue;
        }
        let mut raw: g::GhosttyCell = 0;
        if !ok(g::ghostty_grid_ref_cell(&cell_ref, &mut raw)) {
            text.push(' ');
            continue;
        }
        let mut wide: g::GhosttyCellWide = g::GHOSTTY_CELL_WIDE_NARROW;
        g::ghostty_cell_get(raw, g::GHOSTTY_CELL_DATA_WIDE, &mut wide as *mut _ as *mut c_void);
        if wide == g::GHOSTTY_CELL_WIDE_SPACER_TAIL || wide == g::GHOSTTY_CELL_WIDE_SPACER_HEAD {
            continue;
        }
        let mut codepoints = [0u32; 16];
        let mut count: usize = 0;
        if !ok(g::ghostty_grid_ref_graphemes(&cell_ref, codepoints.as_mut_ptr(), codepoints.len(), &mut count)) || count == 0 {
            text.push(' ');
            continue;
        }
        for &c in &codepoints[..count.min(codepoints.len())] {
            text.push(char::from_u32(c).unwrap_or('?'));
        }
    }
    (if wraps { text } else { text.trim_end().to_string() }, wraps)
}

/// The words of the line that starts on a row among all the rows kept, its wrapped rows joined. With the lock held.
unsafe fn line_at(term: &TermHandle, y: u32) -> Option<String> {
    let mut text = String::new();
    for row in y..y + 64 {
        let (words, wraps) = row_words(term, row, 0);
        text.push_str(&words);
        if !wraps {
            return Some(text.trim_end().to_string());
        }
    }
    Some(text.trim_end().to_string())
}

/// The words of the line on a held row, or None when the row is gone. With the lock held.
unsafe fn held_line(term: &TermHandle, held: &Tracked) -> Option<String> {
    let mut at: g::GhosttyPointCoordinate = zeroed();
    (g::ghostty_tracked_grid_ref_has_value(held.0) && ok(g::ghostty_tracked_grid_ref_point(held.0, g::GHOSTTY_POINT_TAG_SCREEN, &mut at)))
        .then(|| line_at(term, at.y))
        .flatten()
}

