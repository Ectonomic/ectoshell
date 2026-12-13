//! What a session is running: the commands under its terminal, read from `/proc`.
//!
//! A "run" is a command started in the session: a program the shell started, or a command a Claude Code in the
//! session started. Claude Code's own helpers (the servers it keeps for its tools) are not runs. The two are told
//! apart the way the kernel shows them: Claude Code gives each command a terminal session of its own, and keeps
//! its helpers in its own. That is how Claude Code 2.1 behaves, seen from outside, not something it documents.

use std::collections::HashMap;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

/// A command the session is running.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Run {
    pub pid: i32,
    /// When it started, in the kernel's own count. With the pid it names one process for good: a later
    /// process that is handed the same pid has another start.
    pub start_ticks: u64,
    /// When it started, in milliseconds since 1970.
    pub started_ms: u64,
    /// Its command line, the arguments joined with spaces.
    pub command_line: String,
    /// A Claude Code started it, not the shell.
    pub by_claude: bool,
    /// The short names of the programs running under it, oldest first.
    pub under: Vec<String>,
    /// The file its output goes to, when it goes to a file.
    pub output: Option<PathBuf>,
}

struct Row {
    parent: i32,
    session: i32,
    start_ticks: u64,
    name: String,
}

/// One process: its parent, its terminal session, when it started and its short name. `None` for a process that is gone
/// or that has ended and waits for its parent to collect it (it is not running).
fn row_of(pid: i32) -> Option<Row> {
    let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    // The name sits in parentheses and may itself hold spaces and parentheses.
    let (open, close) = (stat.find('(')?, stat.rfind(')')?);
    let fields: Vec<&str> = stat[close + 1..].split_whitespace().collect();
    // After the name: state, parent, group, session, ... and the start time as the 20th.
    if fields.first() == Some(&"Z") {
        return None;
    }
    let number = |index: usize| fields.get(index).and_then(|f| f.parse::<i64>().ok());
    Some(Row { parent: number(1)? as i32, session: number(3)? as i32, start_ticks: number(19)? as u64, name: stat[open + 1..close].to_string() })
}

/// Every process on the machine.
fn table() -> HashMap<i32, Row> {
    let mut rows = HashMap::new();
    let Ok(entries) = std::fs::read_dir("/proc") else { return rows };
    for entry in entries.flatten() {
        let Some(pid) = entry.file_name().to_str().and_then(|s| s.parse::<i32>().ok()) else { continue };
        if let Some(row) = row_of(pid) {
            rows.insert(pid, row);
        }
    }
    rows
}

/// The machine's start, in milliseconds since 1970, and how many of the kernel's ticks make a second. A process's start
/// is counted from the machine's start in the boot clock, so the start is the difference of the two clocks now. (The
/// `btime` line of `/proc/stat` is the same difference cut down to whole seconds, which put every start up to a second
/// early.) The two clocks are read a moment apart, so each reading is a millisecond or so off the last; a run's start
/// must not move from one look to the next, so the machine's start is kept until a reading is further off than that
/// (the desktop's clock was set).
fn clock() -> (u64, u64) {
    static KEPT: AtomicU64 = AtomicU64::new(0);
    let read = |id| {
        let mut at = libc::timespec { tv_sec: 0, tv_nsec: 0 };
        (unsafe { libc::clock_gettime(id, &mut at) } == 0).then(|| at.tv_sec as i128 * 1000 + (at.tv_nsec / 1_000_000) as i128)
    };
    let boot = match (read(libc::CLOCK_BOOTTIME), read(libc::CLOCK_REALTIME)) {
        (Some(since_boot), Some(now)) if now > since_boot => {
            let found = (now - since_boot) as u64;
            let kept = KEPT.load(Ordering::Relaxed);
            if kept == 0 || kept.abs_diff(found) > 50 {
                KEPT.store(found, Ordering::Relaxed);
                found
            } else {
                kept
            }
        }
        _ => {
            std::fs::read_to_string("/proc/stat")
                .ok()
                .and_then(|text| text.lines().find_map(|line| line.strip_prefix("btime ")?.trim().parse::<u64>().ok()))
                .unwrap_or(0)
                * 1000
        }
    };
    let ticks = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
    (boot, if ticks > 0 { ticks as u64 } else { 100 })
}

fn command_line(pid: i32) -> String {
    let raw = std::fs::read(format!("/proc/{pid}/cmdline")).unwrap_or_default();
    let parts: Vec<String> = raw.split(|b| *b == 0).filter(|p| !p.is_empty()).map(|p| String::from_utf8_lossy(p).into_owned()).collect();
    parts.join(" ")
}

/// Where a program's output goes, when that is an ordinary file.
fn output_file(pid: i32) -> Option<PathBuf> {
    let target = std::fs::read_link(format!("/proc/{pid}/fd/1")).ok()?;
    (target.is_absolute() && !target.starts_with("/dev") && std::fs::metadata(&target).ok()?.is_file()).then_some(target)
}

/// Every process under `pid`, oldest first.
fn descendants(rows: &HashMap<i32, Row>, pid: i32) -> Vec<i32> {
    let mut found = Vec::new();
    let mut frontier = vec![pid];
    while let Some(parent) = frontier.pop() {
        for (child, row) in rows {
            if row.parent == parent && *child != pid && !found.contains(child) {
                found.push(*child);
                frontier.push(*child);
            }
        }
    }
    found.sort_by_key(|p| (rows[p].start_ticks, *p));
    found
}

/// Claude Code's short name, as the kernel reports it.
const CLAUDE: &str = "claude";

/// The commands running in the session whose first program is `shell`, oldest first.
pub fn runs(shell: i32) -> Vec<Run> {
    let rows = table();
    let (boot_ms, ticks) = clock();
    let mut list = Vec::new();
    let mut add = |pid: i32, by_claude: bool| {
        let row = &rows[&pid];
        list.push(Run {
            pid,
            start_ticks: row.start_ticks,
            started_ms: boot_ms + row.start_ticks * 1000 / ticks,
            command_line: command_line(pid),
            by_claude,
            under: descendants(&rows, pid).iter().map(|p| rows[p].name.clone()).collect(),
            output: output_file(pid),
        });
    };
    let mut claudes = Vec::new();
    for (pid, row) in &rows {
        if row.parent != shell {
            continue;
        }
        if row.name == CLAUDE {
            claudes.push(*pid);
        } else {
            add(*pid, false);
        }
    }
    for claude in claudes {
        for (pid, row) in &rows {
            // A command of Claude Code's leads a terminal session of its own; its helpers stay in Claude Code's.
            if row.parent == claude && row.session == *pid {
                add(*pid, true);
            }
        }
    }
    list.sort_by_key(|run| (run.start_ticks, run.pid));
    list
}

/// Whether a command line runs `command`: Claude Code wraps each command in a shell line of its own, with the
/// command inside it, quoted.
pub fn names_command(command_line: &str, command: &str) -> bool {
    let command = command.trim();
    !command.is_empty() && (command_line.contains(command) || command_line.contains(&command.replace('\'', "'\\''")))
}

/// Ask a run and everything under it to end (SIGTERM). Returns how many processes were asked. Nothing is sent
/// when the pid now belongs to another process than the run named.
pub fn stop(run: &Run) -> usize {
    let rows = table();
    if rows.get(&run.pid).map(|row| row.start_ticks) != Some(run.start_ticks) {
        return 0;
    }
    let mut all = descendants(&rows, run.pid);
    all.push(run.pid);
    all.iter().filter(|pid| unsafe { libc::kill(**pid, libc::SIGTERM) } == 0).count()
}

/// The last lines of a run's output file, without blank lines and control characters.
pub fn tail(path: &Path, lines: usize) -> Vec<String> {
    use std::io::{Read, Seek, SeekFrom};
    let Ok(mut file) = std::fs::File::open(path) else { return Vec::new() };
    let length = file.metadata().map(|m| m.len()).unwrap_or(0);
    let _ = file.seek(SeekFrom::Start(length.saturating_sub(4096)));
    let mut bytes = Vec::new();
    let _ = file.take(4096).read_to_end(&mut bytes);
    let text = String::from_utf8_lossy(&bytes);
    let mut kept: Vec<String> = text
        .lines()
        .map(|line| line.chars().filter(|c| !c.is_control()).take(240).collect::<String>())
        .filter(|line| !line.trim().is_empty())
        .collect();
    // The first line may be cut in the middle when the file is longer than what was read.
    if length > 4096 && !kept.is_empty() {
        kept.remove(0);
    }
    kept.split_off(kept.len().saturating_sub(lines))
}

/// A run the session has had: still going, or finished.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub run: Run,
    /// When it was found gone, in milliseconds since 1970. `None` while it runs.
    pub ended_ms: Option<u64>,
    /// The last lines of its output.
    pub tail: Vec<String>,
}

/// Remembers a session's runs, so the finished ones can still be listed.
///
/// A run's end is the moment the tracker looks and finds it gone, so how soon it looks is how true the end is. The
/// tracker holds a process file descriptor (`pidfd_open`, Linux 5.3) for each run it lists, which is readable the
/// moment that process ends; `wait` sleeps on them, and the caller looks again as soon as one is.
#[derive(Default)]
pub struct Tracker {
    entries: Vec<Entry>,
    watches: Vec<Watch>,
    /// When the youngest run that is too young to list will be old enough, in milliseconds since 1970.
    due_ms: Option<u64>,
}

/// The descriptor of one run, and how many times it was readable while the run was still listed.
struct Watch {
    key: (i32, u64),
    fd: OwnedFd,
    early: u8,
}

/// A process file descriptor for a run, or `None` where the kernel gives none (it is older than Linux 5.3, or the process
/// is gone, or the pid belongs to another process by now).
fn watch(run: &Run) -> Option<Watch> {
    let fd = unsafe { libc::syscall(libc::SYS_pidfd_open, run.pid as libc::c_long, 0 as libc::c_long) };
    if fd < 0 {
        return None;
    }
    let fd = unsafe { OwnedFd::from_raw_fd(fd as i32) };
    // The descriptor names whatever process has the pid now: it must be the run.
    (row_of(run.pid)?.start_ticks == run.start_ticks).then_some(Watch { key: (run.pid, run.start_ticks), fd, early: 0 })
}

/// Whether the process of a descriptor of `watch` has ended: it is readable then.
fn ended(fd: &OwnedFd) -> bool {
    let mut one = libc::pollfd { fd: fd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
    (unsafe { libc::poll(&mut one, 1, 0) }) > 0
}

/// A run is listed once it has lived this long, so the quick commands of ordinary work do not fill the list.
pub const LISTED_AFTER_MS: u64 = 1000;
const TAIL_LINES: usize = 2;
const KEPT_FINISHED: usize = 30;

impl Tracker {
    /// Look at the session again. `now_ms` is the time in milliseconds since 1970. Returns whether the list
    /// changed.
    pub fn update(&mut self, shell: i32, now_ms: u64) -> bool {
        let before = self.entries.clone();
        let current = runs(shell);
        self.due_ms = None;
        for entry in self.entries.iter_mut().filter(|e| e.ended_ms.is_none()) {
            match current.iter().find(|run| (run.pid, run.start_ticks) == (entry.run.pid, entry.run.start_ticks)) {
                Some(run) => entry.run = run.clone(),
                None => entry.ended_ms = Some(now_ms),
            }
            if let Some(output) = &entry.run.output {
                entry.tail = tail(output, TAIL_LINES);
            }
        }
        for run in current {
            let known = self.entries.iter().any(|e| (e.run.pid, e.run.start_ticks) == (run.pid, run.start_ticks));
            if !known && now_ms.saturating_sub(run.started_ms) < LISTED_AFTER_MS {
                let due = run.started_ms + LISTED_AFTER_MS;
                self.due_ms = Some(self.due_ms.map_or(due, |at| at.min(due)));
            }
            if !known && now_ms.saturating_sub(run.started_ms) >= LISTED_AFTER_MS {
                let tail = run.output.as_deref().map(|output| tail(output, TAIL_LINES)).unwrap_or_default();
                self.watches.extend(watch(&run));
                self.entries.push(Entry { run, ended_ms: None, tail });
            }
        }
        // A run that has ended needs no watch. One whose process has ended while the run is still listed is given a
        // second look (the list was read a moment before); a third time, it is let go, or `wait` would return at once
        // for ever (a thread of the process left behind).
        let entries = &self.entries;
        self.watches.retain_mut(|watch| {
            if !entries.iter().any(|e| e.ended_ms.is_none() && (e.run.pid, e.run.start_ticks) == watch.key) {
                return false;
            }
            if ended(&watch.fd) {
                watch.early += 1;
            }
            watch.early < 2
        });
        // Finished ones beyond the newest thirty are let go.
        let mut finished: Vec<u64> = self.entries.iter().filter_map(|e| e.ended_ms).collect();
        if finished.len() > KEPT_FINISHED {
            finished.sort_unstable();
            let oldest_kept = finished[finished.len() - KEPT_FINISHED];
            self.entries.retain(|e| e.ended_ms.is_none_or(|ended| ended >= oldest_kept));
        }
        self.entries != before
    }

    /// The runs, oldest first.
    pub fn entries(&self) -> &[Entry] {
        &self.entries
    }

    /// Sleep for `period`, or until a run that is listed as going ends, or a run too young to list is old enough,
    /// whichever is first: the caller then looks again (`update`) and the end it records is the moment the run ended,
    /// and not the next time the period came round; a run that lives a little over `LISTED_AFTER_MS` is seen then and
    /// not missed between two looks.
    pub fn wait(&self, period: Duration) {
        let period = match self.due_ms {
            Some(due) => {
                let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0);
                // (A moment past the hour, so that the run is old enough when it is looked at.)
                period.min(Duration::from_millis(due.saturating_sub(now) + 5))
            }
            None => period,
        };
        let mut watched: Vec<libc::pollfd> = self.watches.iter().map(|w| libc::pollfd { fd: w.fd.as_raw_fd(), events: libc::POLLIN, revents: 0 }).collect();
        if watched.is_empty() {
            std::thread::sleep(period);
        } else {
            unsafe { libc::poll(watched.as_mut_ptr(), watched.len() as libc::nfds_t, period.as_millis().min(i32::MAX as u128) as i32) };
        }
    }
}
