//! The commands a person has run in their shell before, read from the shell's own history file.
//!
//! Each shell keeps its history in a file of its own shape: bash one command a line (with a `#<time>` line before
//! each when times are kept), zsh the same or `: <time>:<took>;command` with a backslash before each line break
//! inside a command, fish a list of `- cmd: ...` entries with its own escapes. This reads any of the three and
//! gives back the commands, oldest first.

use std::path::{Path, PathBuf};

/// The most commands given back: the newest ones.
pub const KEPT: usize = 5000;
/// The most of a history file that is read, from its end.
const READ_BYTES: u64 = 4 * 1024 * 1024;

/// Where a shell keeps its history when nothing says otherwise. `shell` is the program's name ("bash"); `home` is
/// the person's home folder; `named` is the file the person's `HISTFILE` names, when it is set.
pub fn file_of(shell: &str, home: &Path, named: Option<&Path>) -> Option<PathBuf> {
    match shell {
        "bash" | "sh" => Some(named.map(Path::to_path_buf).unwrap_or_else(|| home.join(".bash_history"))),
        "zsh" => Some(named.map(Path::to_path_buf).unwrap_or_else(|| home.join(".zsh_history"))),
        "fish" => Some(home.join(".local/share/fish/fish_history")),
        _ => None,
    }
}

/// The commands in a history file's text, oldest first, as `shell` writes them.
pub fn parse(shell: &str, text: &str) -> Vec<String> {
    let mut commands: Vec<String> = Vec::new();
    match shell {
        "fish" => {
            for line in text.lines() {
                if let Some(written) = line.strip_prefix("- cmd: ") {
                    // fish writes a line break inside a command as \n and a backslash as \\.
                    let mut command = String::with_capacity(written.len());
                    let mut chars = written.chars();
                    while let Some(c) = chars.next() {
                        match (c, c == '\\') {
                            (_, true) => match chars.next() {
                                Some('n') => command.push('\n'),
                                Some(other) => command.push(other),
                                None => command.push('\\'),
                            },
                            _ => command.push(c),
                        }
                    }
                    commands.push(command);
                }
            }
        }
        "zsh" => {
            let mut lines = text.lines();
            while let Some(line) = lines.next() {
                // The timed form: ": 1700000000:0;command".
                let timed = line.strip_prefix(": ").and_then(|rest| rest.split_once(';')).filter(|(stamp, _)| stamp.bytes().all(|b| b.is_ascii_digit() || b == b':'));
                let mut command = timed.map(|(_, command)| command).unwrap_or(line).to_string();
                // A command of several lines ends each line but the last with a backslash.
                while command.ends_with('\\') {
                    command.pop();
                    match lines.next() {
                        Some(next) => {
                            command.push('\n');
                            command.push_str(next);
                        }
                        None => break,
                    }
                }
                commands.push(command);
            }
        }
        _ => {
            for line in text.lines() {
                // A line that is only "#" and a number is the time of the command after it.
                let stamp = line.strip_prefix('#').is_some_and(|rest| !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()));
                if !stamp {
                    commands.push(line.to_string());
                }
            }
        }
    }
    commands.retain(|command| !command.trim().is_empty());
    // The same command run again and again is one step back, not many.
    commands.dedup();
    let extra = commands.len().saturating_sub(KEPT);
    commands.drain(..extra);
    commands
}

/// Read a shell's history file. Empty when the shell is not one of the three, or it has no file yet. Only the end
/// of a very long file is read, and a first line cut in half by that is dropped.
pub fn read(shell: &str, home: &Path, named: Option<&Path>) -> Vec<String> {
    use std::io::{Read, Seek, SeekFrom};
    let Some(path) = file_of(shell, home, named) else { return Vec::new() };
    let Ok(mut file) = std::fs::File::open(path) else { return Vec::new() };
    let length = file.metadata().map(|m| m.len()).unwrap_or(0);
    let from = length.saturating_sub(READ_BYTES);
    let mut bytes = Vec::new();
    if file.seek(SeekFrom::Start(from)).is_err() || file.read_to_end(&mut bytes).is_err() {
        return Vec::new();
    }
    let text = String::from_utf8_lossy(&bytes);
    let whole = if from > 0 { text.split_once('\n').map(|(_, rest)| rest).unwrap_or_default() } else { &text };
    parse(shell, whole)
}
