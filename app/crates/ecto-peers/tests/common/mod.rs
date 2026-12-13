//! Helpers the tests share. Every test works in its own folder under the temp folder and never touches the real
//! runtime folder.
#![allow(dead_code)]

use serde_json::{json, Value};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::{Duration, Instant};

/// A new, empty folder with the private mode a runtime folder has. The folder is the test's alone.
pub fn private_dir(label: &str) -> PathBuf {
    static COUNT: AtomicUsize = AtomicUsize::new(0);
    let n = COUNT.fetch_add(1, Ordering::SeqCst);
    let dir = std::env::temp_dir().join(format!("ecto-peers-{}-{n}-{label}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700)).unwrap();
    dir
}

/// Writes a window's file by hand, in the form the crate documents.
pub fn write_record(dir: &Path, id: &str, pid: u32, start: u64, value: Value) {
    let record = json!({"version": 1, "id": id, "pid": pid, "start": start, "published_at": 1_700_000_000_000u64, "value": value});
    std::fs::write(dir.join(format!("{id}.json")), record.to_string()).unwrap();
}

/// A process id that no process has: a child that was started and waited for.
pub fn dead_pid() -> u32 {
    let mut child = std::process::Command::new("true").spawn().unwrap();
    let pid = child.id();
    child.wait().unwrap();
    pid
}

pub fn names_in(dir: &Path) -> Vec<String> {
    let mut names: Vec<String> =
        std::fs::read_dir(dir).unwrap().map(|e| e.unwrap().file_name().to_string_lossy().into_owned()).collect();
    names.sort();
    names
}

/// Waits up to five seconds for `check` to hold.
pub fn eventually(what: &str, mut check: impl FnMut() -> bool) {
    let until = Instant::now() + Duration::from_secs(5);
    while Instant::now() < until {
        if check() {
            return;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    panic!("timed out waiting for: {what}");
}

/// A path to a socket named `name` in `folder`, through the open folder's handle. Socket paths are limited to 107
/// bytes and a test folder's path can be longer than that.
pub fn socket_in(folder: &std::fs::File, name: &str) -> PathBuf {
    use std::os::fd::AsRawFd;
    PathBuf::from(format!("/proc/self/fd/{}/{name}", folder.as_raw_fd()))
}
