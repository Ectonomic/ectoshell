//! The folder the windows share, and the file each window keeps in it.
//!
//! A window's file is `<id>.json`. It holds one JSON object, written whole (to a temporary file, then renamed over
//! the old one, which is atomic on one filesystem, so a reader sees the old file or the new one and never half of
//! either):
//!
//! ```text
//! {"version": 1, "id": "<the file's name>", "pid": 4242, "start": 123456, "published_at": 1700000000000, "value": ...}
//! ```
//!
//! `pid` and `start` are the window's process id and that process's start time (see `process.rs`), `published_at` is
//! milliseconds since 1970, and `value` is whatever the window published.

use crate::process::start_time_of;
use crate::Window;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::fs::{DirBuilder, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// The most a published value, a request or an answer may hold.
pub(crate) const MAX_BYTES: usize = 1024 * 1024;
/// A window's file holds the value and a few small fields around it.
const MAX_FILE: u64 = MAX_BYTES as u64 + 4096;
const VERSION: u32 = 1;

#[derive(Serialize, Deserialize)]
pub(crate) struct Record {
    version: u32,
    id: String,
    pid: u32,
    start: u64,
    published_at: u64,
    value: Value,
}

impl Record {
    pub(crate) fn new(id: &str, pid: u32, start: u64, published_at: u64, value: Value) -> Record {
        Record { version: VERSION, id: id.to_string(), pid, start, published_at, value }
    }
}

pub(crate) fn now_millis() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as u64)
}

fn refuse(why: String) -> io::Error {
    io::Error::new(io::ErrorKind::PermissionDenied, why)
}

/// The user id that files this process creates belong to (the "fs uid", the fourth number on the `Uid:` line of
/// `/proc/self/status`). Read from there because the standard library has no call for it and this crate takes no
/// other dependency.
pub(crate) fn my_uid() -> io::Result<u32> {
    let status = std::fs::read_to_string("/proc/self/status")?;
    status
        .lines()
        .find_map(|line| line.strip_prefix("Uid:"))
        .and_then(|numbers| numbers.split_whitespace().nth(3)?.parse().ok())
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "no Uid line in /proc/self/status"))
}

/// A window's id is a plain name, so that it can be a file's name and can never reach another folder.
pub(crate) fn is_plain_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// A new id: 8 bytes from the kernel, as hex.
pub(crate) fn new_id() -> io::Result<String> {
    let mut bytes = [0u8; 8];
    File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// Makes the folder if it is missing (private to the user), then refuses it unless it is a plain folder, owned by
/// this user, that nobody else can enter. Those are the conditions the XDG Base Directory Specification sets for
/// `XDG_RUNTIME_DIR`, and a folder this crate is pointed at has to meet them too, since sockets and files in it are
/// trusted by what they are named and where they sit. Returns an open handle on the folder.
pub(crate) fn open_folder(dir: &Path) -> io::Result<File> {
    match std::fs::symlink_metadata(dir) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            if let Some(parent) = dir.parent().filter(|p| !p.as_os_str().is_empty()) {
                std::fs::create_dir_all(parent)?;
            }
            match DirBuilder::new().mode(0o700).create(dir) {
                Err(e) if e.kind() != io::ErrorKind::AlreadyExists => return Err(e),
                _ => {}
            }
        }
        Err(e) => return Err(e),
        Ok(_) => {}
    }
    let meta = std::fs::symlink_metadata(dir)?;
    if !meta.is_dir() {
        return Err(refuse(format!("{} is not a plain folder (a link or a file is not accepted)", dir.display())));
    }
    if meta.uid() != my_uid()? {
        return Err(refuse(format!("{} is owned by someone else", dir.display())));
    }
    if meta.mode() & 0o077 != 0 {
        return Err(refuse(format!(
            "{} can be entered by its group or by others (mode {:o}); it must be 700",
            dir.display(),
            meta.mode() & 0o777
        )));
    }
    // The folder must still be the one that was checked when it is opened.
    let handle = File::open(dir)?;
    let opened = handle.metadata()?;
    if (opened.dev(), opened.ino()) != (meta.dev(), meta.ino()) {
        return Err(refuse(format!("{} changed while it was being checked", dir.display())));
    }
    Ok(handle)
}

pub(crate) fn file_path(dir: &Path, id: &str) -> PathBuf {
    dir.join(format!("{id}.json"))
}

pub(crate) fn socket_name(id: &str) -> String {
    format!("{id}.sock")
}

/// Writes the record whole, mode 0600: to a temporary file in the same folder, then renamed over the real one.
pub(crate) fn write(dir: &Path, record: &Record) -> io::Result<()> {
    let bytes = serde_json::to_vec(record).map_err(io::Error::other)?;
    let final_path = file_path(dir, &record.id);
    let temporary = dir.join(format!("{}.json.tmp", record.id));
    // Only this window writes this name. A file or link left under it is cleared first and the new one is made
    // with `create_new`, which fails on anything already there, so a link is never written through.
    match std::fs::remove_file(&temporary) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
        _ => {}
    }
    let result = (|| {
        let mut file = OpenOptions::new().write(true).create_new(true).mode(0o600).open(&temporary)?;
        file.write_all(&bytes)?;
        file.flush()?;
        std::fs::rename(&temporary, &final_path)
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&temporary);
    }
    result
}

/// Removes everything a window left in the folder: its file, its socket and a temporary file from a publish that
/// was cut off.
pub(crate) fn remove_window(dir: &Path, id: &str) {
    for name in [format!("{id}.json"), socket_name(id), format!("{id}.json.tmp")] {
        let _ = std::fs::remove_file(dir.join(name));
    }
}

/// How a file in the folder reads.
enum Reading {
    Live(Window),
    /// Its process has ended, or is another program now.
    Dead,
    /// Not usable, or not certain: left where it is.
    Skip,
}

/// The bytes of a window's file, when it is the user's own regular file (not a link, not a folder, not too big).
fn read_file(path: &Path, uid: u32) -> Option<Vec<u8>> {
    // A publish renames a new file over the old one. When that happens between looking at the file and opening it,
    // what was opened is the new file and the look no longer matches, so the whole read is tried again.
    for _ in 0..5 {
        // `symlink_metadata` does not follow a link: a link, a folder or any other kind of file is not a window's.
        let meta = std::fs::symlink_metadata(path).ok()?;
        if !meta.is_file() || meta.uid() != uid || meta.len() > MAX_FILE {
            return None;
        }
        let file = File::open(path).ok()?;
        let opened = file.metadata().ok()?;
        if (opened.dev(), opened.ino()) != (meta.dev(), meta.ino()) {
            continue;
        }
        // No more than the limit is read, even if the file grows meanwhile.
        let mut bytes = Vec::new();
        file.take(MAX_FILE + 1).read_to_end(&mut bytes).ok()?;
        return (bytes.len() as u64 <= MAX_FILE).then_some(bytes);
    }
    None
}

fn read_window(dir: &Path, id: &str, uid: u32) -> Reading {
    let Some(bytes) = read_file(&file_path(dir, id), uid) else { return Reading::Skip };
    let Ok(record) = serde_json::from_slice::<Record>(&bytes) else { return Reading::Skip };
    if record.version != VERSION || record.id != id {
        return Reading::Skip;
    }
    match start_time_of(record.pid) {
        Ok(start) if start == record.start => Reading::Live(Window {
            id: record.id,
            pid: record.pid,
            value: record.value,
            published_at: UNIX_EPOCH + Duration::from_millis(record.published_at),
        }),
        Ok(_) => Reading::Dead,
        Err(e) if e.kind() == io::ErrorKind::NotFound => Reading::Dead,
        // The kernel's line could not be read: it is not known whether the process lives, so nothing is removed.
        Err(_) => Reading::Skip,
    }
}

/// Every live window in the folder except `own_id`, in the order of their ids. Files of ended processes are removed.
///
/// A folder's listing is not exact while files in it are being replaced: a name that a publish renames over may be
/// missed by one listing (POSIX leaves it open whether an entry that is removed or added during a listing is
/// returned). A window seen by the last scan is therefore looked up by its name as well (`known`), which is exact.
pub(crate) fn scan(dir: &Path, own_id: &str, uid: u32, known: &[String]) -> Vec<Window> {
    let Ok(entries) = std::fs::read_dir(dir) else { return Vec::new() };
    let mut ids: Vec<String> = entries
        .flatten()
        .filter_map(|entry| entry.file_name().into_string().ok()?.strip_suffix(".json").map(str::to_string))
        .chain(known.iter().cloned())
        .filter(|id| is_plain_id(id) && id != own_id)
        .collect();
    ids.sort();
    ids.dedup();
    let mut windows = Vec::new();
    for id in ids {
        match read_window(dir, &id, uid) {
            Reading::Live(window) => windows.push(window),
            Reading::Dead => remove_window(dir, &id),
            Reading::Skip => {}
        }
    }
    windows
}
