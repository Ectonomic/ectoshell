//! One window asking another for something: a Unix stream socket for each window, one line of JSON each way.
//!
//! The request is one line holding any JSON value. The answer is one line, `{"answer": <value>}` or
//! `{"error": "<why>"}`. A window answers one request on each connection and then closes it.
//!
//! Everything is bounded. A request and an answer may each hold up to a megabyte; a connection gets a few seconds to
//! send its request; a handler gets a limit to answer in; and only so many connections and handlers run at once.
//! One that breaks a bound is cut off or answered with an error, never waited on for good.
//!
//! The socket is reached through the folder's open handle (`/proc/self/fd/<n>/<name>`), not through the folder's
//! path. A socket's path may be at most 107 bytes long on Linux, and a folder deep inside a long path would break
//! that. The kernel resolves the handle's path to the same folder (systemd does the same for long socket paths). A
//! chdir into the folder would do it too, but it changes the whole process's working folder for every other thread.

use crate::store::{socket_name, MAX_BYTES};
use crate::Shared;
use serde_json::{json, Value};
use std::fs::File;
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{mpsc, Arc};
use std::time::{Duration, Instant};

pub(crate) type Handler = Arc<dyn Fn(&Value) -> Value + Send + Sync>;

/// How long a connection has to send its whole request.
const READ_LIMIT: Duration = Duration::from_secs(5);
/// How long a handler has to answer, before the connection is told it did not.
const HANDLER_LIMIT: Duration = Duration::from_secs(30);
/// How long the answer has to be written, for a connection that does not read it.
const WRITE_LIMIT: Duration = Duration::from_secs(5);
/// Connections served at once. More are closed as they arrive.
const MAX_CONNECTIONS: usize = 32;
/// Handlers running at once. A handler that never returns cannot be stopped, so only this many can be lost.
const MAX_HANDLERS: usize = 8;
/// The answer's envelope around a value of up to `MAX_BYTES`.
const ENVELOPE: usize = 64;

/// The path to the socket `name` in the folder `folder` has open.
pub(crate) fn socket_path(folder: &File, name: &str) -> PathBuf {
    PathBuf::from(format!("/proc/self/fd/{}/{name}", folder.as_raw_fd()))
}

pub(crate) fn bind(folder: &File, id: &str) -> io::Result<UnixListener> {
    let path = socket_path(folder, &socket_name(id));
    let listener = UnixListener::bind(&path)?;
    // The folder keeps others out already; the socket's own mode says the same.
    std::fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o600))?;
    Ok(listener)
}

/// Counts something in use while the guard lives, also when the thread holding it panics.
struct Slot(Arc<AtomicUsize>);

impl Slot {
    fn take(counter: &Arc<AtomicUsize>, most: usize) -> Option<Slot> {
        if counter.fetch_add(1, Ordering::SeqCst) < most {
            Some(Slot(Arc::clone(counter)))
        } else {
            counter.fetch_sub(1, Ordering::SeqCst);
            None
        }
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        self.0.fetch_sub(1, Ordering::SeqCst);
    }
}

/// Reads one line (without its newline) of at most `max` bytes before `deadline`. `TimedOut` past the deadline,
/// `InvalidData` over the limit, `UnexpectedEof` when the other side closes before the line ends.
fn read_line(stream: &mut UnixStream, deadline: Instant, max: usize) -> io::Result<Vec<u8>> {
    let mut line = Vec::new();
    let mut chunk = [0u8; 16 * 1024];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(io::Error::new(io::ErrorKind::TimedOut, "timed out waiting for a line"));
        }
        stream.set_read_timeout(Some(left.max(Duration::from_millis(1))))?;
        match stream.read(&mut chunk) {
            Ok(0) => return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "closed before the line ended")),
            Ok(n) => {
                let end = chunk[..n].iter().position(|&b| b == b'\n');
                line.extend_from_slice(&chunk[..end.unwrap_or(n)]);
                if line.len() > max {
                    return Err(io::Error::new(io::ErrorKind::InvalidData, "the line is too large"));
                }
                if end.is_some() {
                    return Ok(line);
                }
            }
            Err(e)
                if matches!(
                    e.kind(),
                    io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut | io::ErrorKind::Interrupted
                ) => {}
            Err(e) => return Err(e),
        }
    }
}

fn write_line(stream: &mut UnixStream, line: &[u8], wait: Duration) -> io::Result<()> {
    stream.set_write_timeout(Some(wait.max(Duration::from_millis(1))))?;
    let mut bytes = Vec::with_capacity(line.len() + 1);
    bytes.extend_from_slice(line);
    bytes.push(b'\n');
    stream.write_all(&bytes).map_err(|e| {
        if e.kind() == io::ErrorKind::WouldBlock {
            io::Error::new(io::ErrorKind::TimedOut, "timed out sending")
        } else {
            e
        }
    })?;
    stream.flush()
}

/// The listener's loop. Runs until the window is dropped, which wakes it with one connection of its own.
pub(crate) fn serve(listener: UnixListener, shared: Arc<Shared>) -> io::Result<std::thread::JoinHandle<()>> {
    std::thread::Builder::new().name("peers-listener".into()).spawn(move || {
        for stream in listener.incoming() {
            if shared.stop.load(Ordering::SeqCst) {
                break;
            }
            let Ok(stream) = stream else {
                // Out of descriptors, most likely: wait a little rather than spin.
                std::thread::sleep(Duration::from_millis(50));
                continue;
            };
            let shared = Arc::clone(&shared);
            // One thread for each connection: an answer may take a while and must not hold up the next request.
            let _ = std::thread::Builder::new().name("peers-request".into()).spawn(move || {
                // A connection past the limit is closed by dropping it.
                if let Some(_slot) = Slot::take(&shared.connections, MAX_CONNECTIONS) {
                    let _ = answer(stream, &shared);
                }
            });
        }
    })
}

fn reply(stream: &mut UnixStream, message: Value) -> io::Result<()> {
    write_line(stream, message.to_string().as_bytes(), WRITE_LIMIT)
}

fn answer(mut stream: UnixStream, shared: &Shared) -> io::Result<()> {
    let line = match read_line(&mut stream, Instant::now() + READ_LIMIT, MAX_BYTES) {
        Ok(line) => line,
        Err(e) if e.kind() == io::ErrorKind::InvalidData => {
            return reply(&mut stream, json!({"error": "the request is too large (over a megabyte)"}));
        }
        Err(e) => return Err(e),
    };
    let Ok(request) = serde_json::from_slice::<Value>(&line) else {
        return reply(&mut stream, json!({"error": "the request is not JSON"}));
    };
    let handler = shared.handler.lock().unwrap_or_else(|e| e.into_inner()).clone();
    let Some(handler) = handler else {
        return reply(&mut stream, json!({"error": "this window takes no requests"}));
    };
    let Some(slot) = Slot::take(&shared.handlers, MAX_HANDLERS) else {
        return reply(&mut stream, json!({"error": "this window is busy with other requests"}));
    };
    // The handler runs on a thread of its own, so a handler that panics or never returns costs this connection
    // nothing more than its limit. A panic drops the sender, which the receiver sees as a disconnect. The handler's
    // slot is held until its thread ends, not until the answer is given, so a handler that is stuck keeps its slot
    // and only `MAX_HANDLERS` of them can ever pile up.
    let (sender, receiver) = mpsc::channel();
    let started = std::thread::Builder::new().name("peers-handler".into()).spawn(move || {
        let _slot = slot;
        let _ = sender.send(handler(&request));
    });
    if started.is_err() {
        return reply(&mut stream, json!({"error": "this window could not start its handler"}));
    }
    let outcome = receiver.recv_timeout(HANDLER_LIMIT);
    match outcome {
        Ok(value) => {
            let size = serde_json::to_vec(&value).map(|v| v.len()).unwrap_or(usize::MAX);
            if size > MAX_BYTES {
                return reply(&mut stream, json!({"error": "the answer is too large (over a megabyte)"}));
            }
            reply(&mut stream, json!({"answer": value}))
        }
        Err(mpsc::RecvTimeoutError::Disconnected) => reply(&mut stream, json!({"error": "the handler failed"})),
        Err(mpsc::RecvTimeoutError::Timeout) => {
            reply(&mut stream, json!({"error": "the handler did not answer in time"}))
        }
    }
}

/// Connects to `path`, giving up after `wait`. The standard library has no connect with a limit, and a connect to a
/// listener whose queue is full blocks, so the connect runs on its own thread; one that comes too late finds nobody
/// waiting and closes its connection.
fn connect(folder: File, name: String, wait: Duration) -> io::Result<UnixStream> {
    let (sender, receiver) = mpsc::channel();
    std::thread::Builder::new().name("peers-connect".into()).spawn(move || {
        // The thread holds its own handle on the folder, so the path stays right however late the connect returns.
        let _ = sender.send(UnixStream::connect(socket_path(&folder, &name)));
    })?;
    match receiver.recv_timeout(wait) {
        Ok(Ok(stream)) => Ok(stream),
        Ok(Err(e)) if matches!(e.kind(), io::ErrorKind::NotFound | io::ErrorKind::ConnectionRefused) => {
            Err(io::Error::new(io::ErrorKind::NotFound, "that window has gone"))
        }
        Ok(Err(e)) => Err(e),
        Err(_) => Err(io::Error::new(io::ErrorKind::TimedOut, "timed out connecting to that window")),
    }
}

pub(crate) fn send(folder: &File, to: &str, request: &Value, wait: Duration) -> io::Result<Value> {
    if !crate::store::is_plain_id(to) {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "that is not a window's id"));
    }
    let bytes = serde_json::to_vec(request).map_err(io::Error::other)?;
    if bytes.len() > MAX_BYTES {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "the request is too large (over a megabyte)"));
    }
    let deadline = Instant::now() + wait;
    let mut stream = connect(folder.try_clone()?, socket_name(to), wait)?;
    write_line(&mut stream, &bytes, deadline.saturating_duration_since(Instant::now()))?;
    let line = read_line(&mut stream, deadline, MAX_BYTES + ENVELOPE).map_err(|e| match e.kind() {
        io::ErrorKind::InvalidData => io::Error::new(io::ErrorKind::InvalidData, "the answer is too large"),
        io::ErrorKind::UnexpectedEof => {
            io::Error::new(io::ErrorKind::UnexpectedEof, "that window closed without answering")
        }
        _ => e,
    })?;
    let invalid = |why: &str| io::Error::new(io::ErrorKind::InvalidData, why.to_string());
    let Value::Object(mut envelope) = serde_json::from_slice(&line).map_err(|_| invalid("the answer is not JSON"))?
    else {
        return Err(invalid("the answer is not an answer"));
    };
    if let Some(answer) = envelope.remove("answer") {
        return Ok(answer);
    }
    match envelope.remove("error") {
        Some(Value::String(why)) => Err(io::Error::other(why)),
        _ => Err(invalid("the answer is not an answer")),
    }
}

/// Connects to this window's own listener once, so that it leaves `accept` and sees that the window is dropped.
/// False when the connection could not be made within a moment.
pub(crate) fn wake(folder: &File, id: &str) -> bool {
    match folder.try_clone() {
        Ok(folder) => connect(folder, socket_name(id), Duration::from_millis(500)).is_ok(),
        Err(_) => false,
    }
}
