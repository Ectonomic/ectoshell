//! What a session is doing, read from outside it: which program is in front on its terminal, the folder that
//! program is in, and that folder's git state. Everything comes from `/proc` and the `git` program; a session
//! does not have to cooperate, so this works for a plain shell and for Claude Code alike.

pub mod git;
pub mod history;
pub mod runs;

use std::path::PathBuf;

/// A running program.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Program {
    pub pid: i32,
    /// The program's short name, as the kernel reports it (at most 15 characters).
    pub name: String,
}

/// The fields of `/proc/<pid>/stat` after the program's name, split on spaces. The name itself may hold spaces
/// and parentheses, so the split starts after the last `)`.
fn stat_fields(pid: i32) -> Option<Vec<String>> {
    let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    let rest = &stat[stat.rfind(')')? + 1..];
    Some(rest.split_whitespace().map(str::to_string).collect())
}

fn name_of(pid: i32) -> Option<String> {
    Some(std::fs::read_to_string(format!("/proc/{pid}/comm")).ok()?.trim_end().to_string())
}

/// The program in front on the terminal that `shell` (a session's first program) runs on: the one that reads the
/// keyboard right now. It is the shell itself while the shell waits at its prompt.
pub fn foreground(shell: i32) -> Option<Program> {
    // Field 8 of stat is the terminal's foreground process group; after the name it is index 5.
    let group: i32 = stat_fields(shell)?.get(5)?.parse().ok()?;
    if group <= 0 {
        return None;
    }
    // The group's leader usually still runs; when it has gone, any member of the group stands in.
    if let Some(name) = name_of(group) {
        return Some(Program { pid: group, name });
    }
    for entry in std::fs::read_dir("/proc").ok()?.flatten() {
        let Some(pid) = entry.file_name().to_str().and_then(|s| s.parse::<i32>().ok()) else { continue };
        if stat_fields(pid).and_then(|f| f.get(2)?.parse::<i32>().ok()) == Some(group) {
            return Some(Program { pid, name: name_of(pid)? });
        }
    }
    None
}

/// The folder a program is working in.
pub fn folder(pid: i32) -> Option<PathBuf> {
    std::fs::read_link(format!("/proc/{pid}/cwd")).ok()
}

/// A folder as people write it: the home folder becomes `~`.
pub fn display_folder(path: &std::path::Path) -> String {
    let text = path.to_string_lossy();
    match std::env::var("HOME") {
        Ok(home) if !home.is_empty() && text == home => "~".to_string(),
        Ok(home) if !home.is_empty() && text.starts_with(&format!("{home}/")) => format!("~{}", &text[home.len()..]),
        _ => text.into_owned(),
    }
}

/// What is in front in a session, read from `/proc` alone. Cheap enough to read several times a second.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Front {
    /// The program in front; empty when it could not be read.
    pub program: String,
    /// The session's own shell is the program in front: it is waiting at its prompt.
    pub at_prompt: bool,
    /// The folder of the program in front (or of the shell).
    pub path: Option<PathBuf>,
}

pub fn front(shell: i32) -> Front {
    let program = foreground(shell);
    let path = program.as_ref().and_then(|p| folder(p.pid)).or_else(|| folder(shell));
    Front {
        at_prompt: program.as_ref().is_some_and(|p| p.pid == shell),
        program: program.map(|p| p.name).unwrap_or_default(),
        path,
    }
}

/// Everything the session bar shows about a session, read in one go. The git part starts the `git` program a
/// few times, so call this every couple of seconds at most; [`front`] is the cheap part.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Snapshot {
    pub program: String,
    pub at_prompt: bool,
    /// The folder as people write it; empty when unknown.
    pub folder: String,
    pub git: Option<git::Facts>,
}

pub fn snapshot(shell: i32) -> Snapshot {
    let front = front(shell);
    Snapshot {
        program: front.program,
        at_prompt: front.at_prompt,
        folder: front.path.as_deref().map(display_folder).unwrap_or_default(),
        git: front.path.as_deref().and_then(git::facts),
    }
}
