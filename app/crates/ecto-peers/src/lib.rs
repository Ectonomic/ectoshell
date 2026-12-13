//! The windows of one user on one machine: how they find each other and talk.
//!
//! Each window publishes its state as a JSON file in one private folder, lists the files of the others, and asks
//! another window for something through a socket in the same folder. The crate does not know what a session is: what
//! a window publishes and what a request holds are `serde_json::Value`s the caller chooses.
//!
//! Nothing leaves the machine, and nothing is shared with another user: the folder must be the user's own and
//! private to them (mode 700), as the XDG Base Directory Specification requires of `XDG_RUNTIME_DIR`, and every file
//! is checked to be the user's own regular file before it is read.

mod process;
mod rpc;
mod store;

pub use process::{parse_start_time, start_time_of};

use serde_json::Value;
use std::fs::File;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::Duration;
use std::time::SystemTime;

/// The folder the windows meet in by default: `ectoshell` inside `$XDG_RUNTIME_DIR`. `None` when the variable is
/// unset, empty or not an absolute path; the caller then runs with no peers. There is no fallback to `/tmp`: a
/// shared folder is not a private one.
pub fn default_dir() -> Option<PathBuf> {
    let runtime = PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR").filter(|v| !v.is_empty())?);
    runtime.is_absolute().then(|| runtime.join("ectoshell"))
}

/// Another window, as its file last said.
#[derive(Clone, Debug, PartialEq)]
pub struct Window {
    pub id: String,
    pub pid: u32,
    /// What the window published (`null` before its first publish).
    pub value: Value,
    pub published_at: SystemTime,
}

struct Shared {
    id: String,
    dir: PathBuf,
    /// An open handle on the folder, kept for as long as the window lives. Sockets are reached through it.
    folder: File,
    uid: u32,
    pid: u32,
    start: u64,
    /// The last published value and when. Held while a publish writes, so two publishes never overlap.
    last: Mutex<(Value, u64)>,
    /// The ids of the windows the last scan found.
    known: Mutex<Vec<String>>,
    handler: Mutex<Option<rpc::Handler>>,
    /// Set when the window is dropped, for the listener to see.
    stop: AtomicBool,
    /// Connections and handlers in use now.
    connections: Arc<AtomicUsize>,
    handlers: Arc<AtomicUsize>,
    change: Mutex<Option<Callback>>,
}

type Callback = Arc<dyn Fn() + Send + Sync>;

/// How often the folder is looked at for changes.
const DEFAULT_POLL: Duration = Duration::from_millis(500);

impl Shared {
    fn scan(&self) -> Vec<Window> {
        let mut known = self.known.lock().unwrap_or_else(|e| e.into_inner());
        let windows = store::scan(&self.dir, &self.id, self.uid, &known);
        *known = windows.iter().map(|w| w.id.clone()).collect();
        windows
    }
}

/// One window's place among its peers. Dropping it removes its file and its socket.
pub struct Peers {
    shared: Arc<Shared>,
    listener: Mutex<Option<std::thread::JoinHandle<()>>>,
    /// The poller's thread, and the channel whose closing tells it to end.
    poller: Option<(mpsc::Sender<()>, std::thread::JoinHandle<()>)>,
}

/// Looks at the folder every `every` and calls the callback when the other windows are not what they were: one
/// appeared, one went, or one published something new.
fn poll(shared: &Shared, mut before: Vec<Window>, every: Duration, ended: &mpsc::Receiver<()>) {
    // Nothing is ever sent on the channel: its sender being dropped ends the wait at once.
    while let Err(mpsc::RecvTimeoutError::Timeout) = ended.recv_timeout(every) {
        let now = shared.scan();
        if now == before {
            continue;
        }
        before = now;
        let callback = shared.change.lock().unwrap_or_else(|e| e.into_inner()).clone();
        if let Some(callback) = callback {
            // A callback that panics must not end the listening.
            let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| callback()));
        }
    }
}

impl Peers {
    /// Joins the folder `dir`, making it (private to the user) if it is missing. Refuses a folder that someone else
    /// owns, that is a link, or that group or others can enter. The window is listed to the others at once, with no
    /// value until it publishes.
    pub fn start(dir: impl AsRef<Path>) -> io::Result<Peers> {
        Peers::start_polling(dir, DEFAULT_POLL)
    }

    /// Like `start`, looking at the folder for changes every `every` instead of twice a second.
    pub fn start_polling(dir: impl AsRef<Path>, every: Duration) -> io::Result<Peers> {
        let dir = dir.as_ref().to_path_buf();
        let folder = store::open_folder(&dir)?;
        let uid = store::my_uid()?;
        let pid = std::process::id();
        let start = start_time_of(pid)?;
        let id = loop {
            let id = store::new_id()?;
            if std::fs::symlink_metadata(store::file_path(&dir, &id)).is_err() {
                break id;
            }
        };
        let published_at = store::now_millis();
        // The socket is made before the file that announces it, so a window that is listed can be reached.
        let listener = rpc::bind(&folder, &id)?;
        if let Err(e) = store::write(&dir, &store::Record::new(&id, pid, start, published_at, Value::Null)) {
            store::remove_window(&dir, &id);
            return Err(e);
        }
        let shared = Arc::new(Shared {
            id,
            dir,
            folder,
            uid,
            pid,
            start,
            last: Mutex::new((Value::Null, published_at)),
            known: Mutex::new(Vec::new()),
            handler: Mutex::new(None),
            stop: AtomicBool::new(false),
            connections: Arc::new(AtomicUsize::new(0)),
            handlers: Arc::new(AtomicUsize::new(0)),
            change: Mutex::new(None),
        });
        let listener = match rpc::serve(listener, Arc::clone(&shared)) {
            Ok(thread) => thread,
            Err(e) => {
                store::remove_window(&shared.dir, &shared.id);
                return Err(e);
            }
        };
        // What is there now is not news. The poller compares each look at the folder with the one before.
        let first = shared.scan();
        let (end, ended) = mpsc::channel();
        let poller = {
            let shared = Arc::clone(&shared);
            std::thread::Builder::new().name("peers-poller".into()).spawn(move || poll(&shared, first, every, &ended))
        };
        let poller = match poller {
            Ok(thread) => thread,
            Err(e) => {
                // Without its poller the window is not started: the listener is ended and the files removed.
                drop(Peers { shared, listener: Mutex::new(Some(listener)), poller: None });
                return Err(e);
            }
        };
        Ok(Peers { shared, listener: Mutex::new(Some(listener)), poller: Some((end, poller)) })
    }

    pub fn id(&self) -> &str {
        &self.shared.id
    }

    /// Makes `value` this window's state, replacing the last. Written whole or not at all. Over a megabyte is
    /// refused (`InvalidInput`) and the last value stays. The same value again changes nothing.
    pub fn publish(&self, value: &Value) -> io::Result<()> {
        let size = serde_json::to_vec(value).map_err(io::Error::other)?.len();
        if size > store::MAX_BYTES {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("a published value of {size} bytes is over the limit"),
            ));
        }
        let mut last = self.shared.last.lock().unwrap_or_else(|e| e.into_inner());
        if &last.0 == value {
            return Ok(());
        }
        let published_at = store::now_millis().max(last.1 + 1);
        let s = &self.shared;
        store::write(&s.dir, &store::Record::new(&s.id, s.pid, s.start, published_at, value.clone()))?;
        *last = (value.clone(), published_at);
        Ok(())
    }

    /// Every other live window. A file left by a process that has ended is removed; a file that is cut short, is not
    /// JSON, is a link or is not the user's own is skipped.
    pub fn others(&self) -> Vec<Window> {
        self.shared.scan()
    }

    /// Sets what is done when another window appears, goes, or publishes something new (and not when nothing
    /// changed, and not for this window's own publishes). The callback runs on a thread of this crate's, one call at
    /// a time, soon after the change (the folder is looked at twice a second), and may list the others with
    /// `others`. It should be quick. Setting another replaces it.
    pub fn on_change<F: Fn() + Send + Sync + 'static>(&self, callback: F) {
        *self.shared.change.lock().unwrap_or_else(|e| e.into_inner()) = Some(Arc::new(callback));
    }

    /// Sets what this window does with a request from another: `handler` gets the request and returns the answer.
    /// It runs on a thread of its own, so it may take a moment, but a request waits for it only so long. A handler
    /// that panics gives the asker an error; one that never returns costs a thread and is never waited on for good.
    pub fn on_request<F: Fn(&Value) -> Value + Send + Sync + 'static>(&self, handler: F) {
        *self.shared.handler.lock().unwrap_or_else(|e| e.into_inner()) = Some(Arc::new(handler));
    }

    /// Asks the window `to` for something and waits up to `wait` for its one answer. The limit covers connecting,
    /// sending and waiting for the answer together. Errors: `InvalidInput` for a name that is not a window's id or a
    /// request over a megabyte, `NotFound` when that window has gone, `TimedOut` past the limit, and an error
    /// carrying the other window's own words when it refused or its handler failed.
    pub fn send(&self, to: &str, request: &Value, wait: Duration) -> io::Result<Value> {
        rpc::send(&self.shared.folder, to, request, wait)
    }
}

impl Drop for Peers {
    fn drop(&mut self) {
        let s = &self.shared;
        if let Some((end, poller)) = self.poller.take() {
            drop(end);
            let _ = poller.join();
        }
        s.stop.store(true, Ordering::SeqCst);
        // The listener waits in `accept`, so it is woken by a connection of this window's own. If that cannot be
        // made the thread is left to end with the process rather than waited for.
        let woke = rpc::wake(&s.folder, &s.id);
        if let Some(thread) = self.listener.lock().unwrap_or_else(|e| e.into_inner()).take() {
            if woke {
                let _ = thread.join();
            }
        }
        store::remove_window(&s.dir, &s.id);
    }
}
