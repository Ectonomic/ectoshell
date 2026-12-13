//! The files a session's Claude Code edits, before and after.
//!
//! Claude Code's hooks say which file an edit is about to touch and when the edit is done. They do not hand over
//! the file's text on both sides, so the text is read here: once before the edit and once after. That works the
//! same for every tool that names a file (Edit, Write, and others to come), and gives real line numbers.
//!
//! A file changed by a shell command Claude runs (`sed`, a script) passes through no such hook. In a folder git
//! keeps, those are found by asking git before and after the command which files differ from what it holds: a
//! file that already differed is kept as it was before the command, and one that did not is compared with git's
//! own copy. Files git is told to ignore are left out, which keeps build output off the list. Outside a folder
//! git keeps, a command's changes are not seen.

use crate::diff::{self, Line};
use serde::Serialize;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// A file's text is not kept above this size; such a file is listed without its lines.
pub const MAX_FILE_BYTES: u64 = 2_000_000;
/// How many unchanged lines are shown around a change.
pub const CONTEXT_LINES: usize = 2;

/// What a file held at one moment.
#[derive(Clone, Debug, PartialEq, Eq)]
enum Text {
    /// The file was not there.
    Absent,
    Is(String),
    /// Too large, or not text.
    Unreadable,
}

fn read(path: &str) -> Text {
    match std::fs::metadata(path) {
        Err(_) => Text::Absent,
        Ok(meta) if !meta.is_file() || meta.len() > MAX_FILE_BYTES => Text::Unreadable,
        Ok(_) => std::fs::read_to_string(path).map(Text::Is).unwrap_or(Text::Unreadable),
    }
}

struct Entry {
    /// The file as it was when the session first touched it, and when this turn first touched it.
    session_base: Text,
    turn_base: Text,
    /// The turn `turn_base` belongs to.
    turn: u64,
    /// The file after the latest edit; `None` while the first edit has not finished.
    now: Option<Text>,
    changed_ms: u64,
    /// The order files were first touched in.
    order: usize,
}

/// One session's edits.
#[derive(Default)]
pub(crate) struct Log {
    files: HashMap<String, Entry>,
    turn: u64,
    /// The shell command now running, if its folder is one git keeps.
    watch: Option<Watch>,
}

/// What a shell command is about to run over: the folder git keeps, and each file that already differs from
/// what git holds, as it is now.
struct Watch {
    root: PathBuf,
    held: HashMap<String, Text>,
}

/// A folder with more files than this differing from what git holds is not watched: reading them all would hold
/// every command up.
const MAX_WATCHED: usize = 300;

/// Run git in `dir` and return what it printed, or `None` when it failed or took more than two seconds.
fn git(dir: &Path, args: &[&str]) -> Option<Vec<u8>> {
    let mut child = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        // Reading must never get in the way of a git command Claude or the person is running in the same folder.
        .env("GIT_OPTIONAL_LOCKS", "0")
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    // What it prints is read as it comes, so a long answer does not fill the pipe and stall it.
    let mut pipe = child.stdout.take()?;
    let reader = std::thread::spawn(move || {
        let mut out = Vec::new();
        use std::io::Read;
        pipe.read_to_end(&mut out).map(|_| out).ok()
    });
    let deadline = Instant::now() + Duration::from_secs(2);
    loop {
        match child.try_wait().ok()? {
            Some(status) => return reader.join().ok().flatten().filter(|_| status.success()),
            None if Instant::now() > deadline => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
            None => std::thread::sleep(Duration::from_millis(3)),
        }
    }
}

/// The files under `root` that differ from what git holds, new ones among them, each by its whole path.
fn differing(root: &Path) -> Option<Vec<String>> {
    let out = git(root, &["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames"])?;
    let paths: Vec<String> = out
        .split(|byte| *byte == 0)
        .filter(|entry| entry.len() > 3)
        .filter_map(|entry| std::str::from_utf8(&entry[3..]).ok())
        .map(|path| root.join(path))
        .filter(|path| !path.is_dir())
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    (paths.len() <= MAX_WATCHED).then_some(paths)
}

/// A file as git holds it in the last commit; absent when git holds none by that name.
fn committed(root: &Path, path: &str) -> Text {
    let Ok(inside) = Path::new(path).strip_prefix(root) else { return Text::Absent };
    match git(root, &["show", &format!("HEAD:{}", inside.to_string_lossy())]) {
        None => Text::Absent,
        Some(bytes) if bytes.len() as u64 > MAX_FILE_BYTES => Text::Unreadable,
        Some(bytes) => String::from_utf8(bytes).map(Text::Is).unwrap_or(Text::Unreadable),
    }
}

/// Which stretch of work to show the changes of.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scope {
    Turn,
    Session,
}

/// One changed file, ready to draw.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct FileChange {
    pub path: String,
    pub added: u32,
    pub removed: u32,
    /// The file is new in this stretch of work, or was removed in it.
    pub created: bool,
    pub deleted: bool,
    /// When Claude last changed it, in milliseconds since 1970.
    pub changed_ms: u64,
    /// The changed lines with their neighbors. Empty for a file whose text could not be read.
    pub lines: Vec<Line>,
    /// The file is too large to compare, or is not text.
    pub unreadable: bool,
}

impl Log {
    /// The person sent a prompt: a new turn begins.
    pub(crate) fn new_turn(&mut self) {
        self.turn += 1;
    }

    /// An edit is about to touch `path`: keep what the file holds now.
    pub(crate) fn before(&mut self, path: &str) {
        let (turn, order) = (self.turn, self.files.len());
        match self.files.get_mut(path) {
            None => {
                let text = read(path);
                self.files.insert(path.to_string(), Entry { session_base: text.clone(), turn_base: text, turn, now: None, changed_ms: 0, order });
            }
            Some(entry) if entry.turn != turn => {
                entry.turn_base = read(path);
                entry.turn = turn;
            }
            Some(_) => {}
        }
    }

    /// The edit of `path` is done: keep what the file holds now. Returns whether anything was recorded.
    pub(crate) fn after(&mut self, path: &str) -> bool {
        let Some(entry) = self.files.get_mut(path) else { return false };
        entry.now = Some(read(path));
        entry.changed_ms = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0);
        true
    }

    /// A shell command is about to run in `folder`: when git keeps the folder, note which of its files already
    /// differ from what git holds, and keep each as it is now.
    pub(crate) fn before_command(&mut self, folder: &str) {
        self.watch = None;
        if folder.is_empty() {
            return;
        }
        let Some(top) = git(Path::new(folder), &["rev-parse", "--show-toplevel"]) else { return };
        let root = PathBuf::from(String::from_utf8_lossy(&top).trim());
        let Some(paths) = differing(&root) else { return };
        let held = paths.into_iter().map(|path| (path.clone(), read(&path))).collect();
        self.watch = Some(Watch { root, held });
    }

    /// The shell command is done: every file that differs now from what it was before the command is kept as
    /// a change, as an edit's would be. Returns whether anything was recorded.
    pub(crate) fn after_command(&mut self) -> bool {
        let Some(watch) = self.watch.take() else { return false };
        let Some(now_differing) = differing(&watch.root) else { return false };
        let mut paths: Vec<String> = watch.held.keys().cloned().collect();
        paths.extend(now_differing.into_iter().filter(|path| !watch.held.contains_key(path)));
        paths.sort();
        let changed_ms = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0);
        let mut any = false;
        for path in paths {
            let before = match watch.held.get(&path) {
                Some(text) => text.clone(),
                // It did not differ before the command, so git's own copy is what it was.
                None => committed(&watch.root, &path),
            };
            let now = read(&path);
            if before == now {
                continue;
            }
            let (turn, order) = (self.turn, self.files.len());
            let entry = self.files.entry(path).or_insert_with(|| Entry { session_base: before.clone(), turn_base: before.clone(), turn, now: None, changed_ms: 0, order });
            if entry.turn != turn {
                entry.turn_base = before;
                entry.turn = turn;
            }
            entry.now = Some(now);
            entry.changed_ms = changed_ms;
            any = true;
        }
        any
    }

    /// The changed files of a stretch of work, in the order they were first touched.
    pub(crate) fn changes(&self, scope: Scope) -> Vec<FileChange> {
        let mut entries: Vec<(&String, &Entry)> = self.files.iter().collect();
        entries.sort_by_key(|(_, entry)| entry.order);
        let mut list = Vec::new();
        for (path, entry) in entries {
            let Some(now) = &entry.now else { continue };
            let base = match scope {
                Scope::Turn if entry.turn != self.turn => continue,
                Scope::Turn => &entry.turn_base,
                Scope::Session => &entry.session_base,
            };
            if base == now && *now != Text::Unreadable {
                continue;
            }
            let text = |side: &Text| match side {
                Text::Is(text) => Some(text.clone()),
                Text::Absent => Some(String::new()),
                Text::Unreadable => None,
            };
            let lines = match (text(base), text(now)) {
                (Some(before), Some(after)) => diff::lines(&before, &after, CONTEXT_LINES),
                _ => Vec::new(),
            };
            let (added, removed) = diff::tally(&lines);
            list.push(FileChange {
                path: path.clone(),
                added,
                removed,
                created: *base == Text::Absent && *now != Text::Absent,
                deleted: *now == Text::Absent,
                changed_ms: entry.changed_ms,
                unreadable: *base == Text::Unreadable || *now == Text::Unreadable,
                lines,
            });
        }
        list
    }
}

/// The lines an edit Claude asks to make would change, for the card that asks: the file as it is now, compared
/// with the file as the edit would leave it. Empty when the tool names no file, the file cannot be read as
/// text, or the words the edit looks for are not in it.
pub fn proposed(tool: &str, input: &serde_json::Value) -> Vec<Line> {
    let Some(path) = edited_file(tool, input) else { return Vec::new() };
    let before = match read(&path) {
        Text::Is(text) => text,
        Text::Absent => String::new(),
        Text::Unreadable => return Vec::new(),
    };
    let word = |from: &serde_json::Value, key: &str| from.get(key).and_then(|v| v.as_str()).map(str::to_string);
    // One replacement, as the Edit tool makes it: the first place the words are, or every place.
    let replace = |text: &str, edit: &serde_json::Value| -> Option<String> {
        let (old, new) = (word(edit, "old_string")?, word(edit, "new_string")?);
        if old.is_empty() || !text.contains(&old) {
            return None;
        }
        Some(if edit.get("replace_all").and_then(|v| v.as_bool()).unwrap_or(false) { text.replace(&old, &new) } else { text.replacen(&old, &new, 1) })
    };
    let after = match tool {
        "Write" => word(input, "content"),
        "Edit" => replace(&before, input),
        "MultiEdit" => input.get("edits").and_then(|v| v.as_array()).and_then(|edits| edits.iter().try_fold(before.clone(), |text, edit| replace(&text, edit))),
        _ => None,
    };
    match after {
        Some(after) if after != before => diff::lines(&before, &after, CONTEXT_LINES),
        _ => Vec::new(),
    }
}

/// The tools whose input names the one file they change, by the field Claude Code's hooks reference gives.
pub(crate) fn edited_file(tool: &str, input: &serde_json::Value) -> Option<String> {
    let field = match tool {
        "Edit" | "Write" | "MultiEdit" => "file_path",
        "NotebookEdit" => "notebook_path",
        _ => return None,
    };
    input.get(field).and_then(|v| v.as_str()).filter(|p| !p.is_empty()).map(str::to_string)
}
