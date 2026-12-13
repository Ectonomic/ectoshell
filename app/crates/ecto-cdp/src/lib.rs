//! A pass-through between a DevTools client and the browser panel's Chromium.
//!
//! Playwright connects to a browser over the Chrome DevTools Protocol and, while connecting, sends a few
//! browser-wide commands that Qt's Chromium refuses ("Browser context management is not supported"). Playwright
//! gives up there. A [`Relay`] sits between the two: it answers those commands itself with an empty success and
//! passes everything else through untouched, in both directions.
//!
//! A client finds the browser by fetching `/json/version` over plain HTTP, which names the WebSocket to connect
//! to. The relay serves that page too, with its own port written in place of the browser's.
//!
//! One browser holds all of the app's pages. A relay shows a client one of them, the one it is told of with
//! [`Relay::show_only`], and hides the rest (see the `filter` module).

pub mod ws;

mod filter;

use filter::{Down, Filter, Up};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::io::{self, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use ws::Message;

/// The commands answered here, because Qt's Chromium refuses them and the client cannot go on without an answer.
pub const ANSWERED_HERE: &[&str] = &["Browser.setDownloadBehavior"];

/// Where a client's pointer is on the page it drives: the place of its latest mouse command, in the page's own
/// pixels, whether that command pressed a button, and how many mouse commands there have been.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pointer {
    pub x: f64,
    pub y: f64,
    pub pressed: bool,
    pub count: u64,
}

type PointerWatch = Box<dyn Fn(Pointer) + Send + Sync>;

struct Inner {
    /// The client's pointer, and who is told when it moves (see `Relay::watch_pointer`).
    pointer: Mutex<Option<Pointer>>,
    pointer_watch: Mutex<Option<PointerWatch>>,
    port: u16,
    upstream: u16,
    answered: Mutex<HashMap<String, u64>>,
    /// The one page a client may see, by its DevTools id. Nothing until it is told.
    shown: Mutex<Option<String>>,
    stopped: AtomicBool,
    next_connection: AtomicU64,
    /// Both ends of each connection being served, so that stopping can cut them.
    connections: Mutex<HashMap<u64, Vec<TcpStream>>>,
    /// Each browser-level connection's filter and the way to write to the browser for it, so that a page shown after
    /// the client connected can be announced to it (`Relay::show_only`).
    browsers: Mutex<HashMap<u64, (Arc<Mutex<Filter>>, Arc<Mutex<TcpStream>>)>>,
    listener: Mutex<Option<JoinHandle<()>>>,
    clients: Mutex<Vec<JoinHandle<()>>>,
}

impl Inner {
    fn shown(&self) -> Option<String> {
        self.shown.lock().unwrap().clone()
    }

    /// Keep a way to cut this connection's socket when the relay stops. When the relay has already stopped, cut it
    /// now.
    fn watch(&self, connection: u64, stream: &TcpStream) -> io::Result<()> {
        self.connections.lock().unwrap().entry(connection).or_default().push(stream.try_clone()?);
        if self.stopped.load(Ordering::SeqCst) {
            let _ = stream.shutdown(Shutdown::Both);
        }
        Ok(())
    }
}

/// A running relay. It runs until [`Relay::stop`].
#[derive(Clone)]
pub struct Relay {
    inner: Arc<Inner>,
}

impl Relay {
    /// Listen on a free port of this machine's own address and pass connections on to the DevTools port
    /// `upstream`, also on this machine. A client sees no page until [`Relay::show_only`] names one.
    pub fn start(upstream: u16) -> io::Result<Relay> {
        let listener = TcpListener::bind(("127.0.0.1", 0))?;
        let inner = Arc::new(Inner {
            pointer: Mutex::new(None),
            pointer_watch: Mutex::new(None),
            port: listener.local_addr()?.port(),
            upstream,
            answered: Mutex::new(HashMap::new()),
            shown: Mutex::new(None),
            stopped: AtomicBool::new(false),
            next_connection: AtomicU64::new(0),
            connections: Mutex::new(HashMap::new()),
            browsers: Mutex::new(HashMap::new()),
            listener: Mutex::new(None),
            clients: Mutex::new(Vec::new()),
        });
        let for_thread = Arc::clone(&inner);
        let handle = std::thread::Builder::new().name("cdp-relay".into()).spawn(move || {
            for stream in listener.incoming() {
                if for_thread.stopped.load(Ordering::SeqCst) {
                    break;
                }
                let Ok(stream) = stream else { continue };
                let connection = for_thread.next_connection.fetch_add(1, Ordering::SeqCst);
                if for_thread.watch(connection, &stream).is_err() {
                    continue;
                }
                let inner = Arc::clone(&for_thread);
                let spawned = std::thread::Builder::new().name("cdp-client".into()).spawn(move || {
                    let _ = serve(stream, &inner, connection);
                    inner.connections.lock().unwrap().remove(&connection);
                });
                if let Ok(handle) = spawned {
                    let mut clients = for_thread.clients.lock().unwrap();
                    clients.retain(|client| !client.is_finished());
                    clients.push(handle);
                }
            }
        })?;
        *inner.listener.lock().unwrap() = Some(handle);
        Ok(Relay { inner })
    }

    pub fn port(&self) -> u16 {
        self.inner.port
    }

    /// The address a DevTools client is given, such as Playwright's `--cdp-endpoint`.
    pub fn endpoint(&self) -> String {
        format!("http://127.0.0.1:{}", self.inner.port)
    }

    /// How many times each command was answered here and not passed on.
    pub fn answered(&self) -> HashMap<String, u64> {
        self.inner.answered.lock().unwrap().clone()
    }

    /// The one page a client may see, by the id Qt gives it (`WebEngineView.devToolsId`), or none at all. The
    /// browser holds other pages (a chart, another session's page); a client is told of none of them, and the
    /// plain pages `/json/list` and `/json` list none of them. It takes effect for the next message.
    ///
    /// A client that connected before the page was shown was not told of it then (a page appears before it is named
    /// here), so each browser-level connection is asked to be told of pages again; without it Playwright, used before
    /// the Browser panel had a page, keeps asking the browser for a new page, which Qt WebEngine refuses.
    pub fn show_only(&self, target_id: Option<&str>) {
        let changed = {
            let mut shown = self.inner.shown.lock().unwrap();
            let changed = shown.as_deref() != target_id;
            *shown = target_id.map(str::to_string);
            changed
        };
        if !changed || target_id.is_none() {
            return;
        }
        for (filter, upstream) in self.inner.browsers.lock().unwrap().values() {
            if let Some(command) = filter.lock().unwrap().announce_again() {
                let _ = ws::write(&mut *upstream.lock().unwrap(), &Message::Text(command), true);
            }
        }
    }

    /// Where the client's pointer last was, if it has sent a mouse command.
    pub fn pointer(&self) -> Option<Pointer> {
        *self.inner.pointer.lock().unwrap()
    }

    /// Be told of every mouse command a client sends (`Input.dispatchMouseEvent`: a move, a press, a release),
    /// as it is passed on to the page. The window draws the client's pointer from it.
    pub fn watch_pointer(&self, told: impl Fn(Pointer) + Send + Sync + 'static) {
        *self.inner.pointer_watch.lock().unwrap() = Some(Box::new(told));
    }

    /// End the relay: the listening port is let go, every connection is cut and every thread has ended when this
    /// returns. Calling it again does nothing.
    pub fn stop(&self) {
        let inner = &self.inner;
        inner.stopped.store(true, Ordering::SeqCst);
        // The listener thread waits in `accept`; a connection of its own wakes it to see the flag.
        let _ = TcpStream::connect(("127.0.0.1", inner.port));
        if let Some(listener) = inner.listener.lock().unwrap().take() {
            let _ = listener.join();
        }
        for streams in inner.connections.lock().unwrap().values() {
            for stream in streams {
                let _ = stream.shutdown(Shutdown::Both);
            }
        }
        let clients = std::mem::take(&mut *inner.clients.lock().unwrap());
        for client in clients {
            let _ = client.join();
        }
    }
}

fn refuse(client: &mut TcpStream, status: &str, why: &str) -> io::Result<()> {
    write!(client, "HTTP/1.1 {status}\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{why}", why.len())?;
    client.flush()
}

/// A list of the browser's pages (`/json/list`, `/json`) with only the shown page in it.
fn only_shown(body: &str, shown: Option<&str>) -> String {
    match serde_json::from_str::<Value>(body) {
        Ok(Value::Array(entries)) => {
            let kept: Vec<Value> = entries.into_iter().filter(|entry| shown.is_some() && entry.get("id").and_then(Value::as_str) == shown).collect();
            serde_json::to_string_pretty(&kept).unwrap_or_else(|_| "[]".into())
        }
        _ => "[]".into(),
    }
}

fn serve(mut client: TcpStream, inner: &Arc<Inner>, connection: u64) -> io::Result<()> {
    let head = ws::read_head(&mut client)?;
    let target = head.first.split_whitespace().nth(1).unwrap_or("/").to_string();
    let path = target.split('?').next().unwrap_or("/").to_string();
    let shown = inner.shown();
    let wants_socket = head.get("upgrade").is_some_and(|u| u.eq_ignore_ascii_case("websocket"));
    if !wants_socket {
        // A page of the browser's own over plain HTTP, such as /json/version: with this relay's port in place of
        // the browser's, and with no page but the shown one in a list of pages.
        if let Some(page) = path.strip_prefix("/json/activate/").or_else(|| path.strip_prefix("/json/close/")) {
            if shown.as_deref() != Some(page) {
                return refuse(&mut client, "404 Not Found", &format!("No such target id: {page}"));
            }
        }
        let (first, body) = ws::http_get(inner.upstream, &target)?;
        let mut text = String::from_utf8_lossy(&body)
            .replace(&format!("127.0.0.1:{}", inner.upstream), &format!("127.0.0.1:{}", inner.port))
            .replace(&format!("localhost:{}", inner.upstream), &format!("127.0.0.1:{}", inner.port));
        if matches!(path.trim_end_matches('/'), "/json" | "/json/list") {
            text = only_shown(&text, shown.as_deref());
        }
        let status = first.split_once(' ').map(|(_, rest)| rest.to_string()).unwrap_or_else(|| "502 Bad Gateway".into());
        write!(client, "HTTP/1.1 {status}\r\nContent-Type: application/json; charset=UTF-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{text}", text.len())?;
        return client.flush();
    }
    // A page's own socket is for that page only. The browser's socket is the one that lists and attaches to pages.
    if let Some(page) = path.strip_prefix("/devtools/page/") {
        if shown.as_deref() != Some(page) {
            return refuse(&mut client, "404 Not Found", &format!("No such target id: {page}"));
        }
    }
    let filter = path.starts_with("/devtools/browser/").then(|| Arc::new(Mutex::new(Filter::default())));

    let upstream = ws::connect(inner.upstream, &target)?;
    inner.watch(connection, &upstream)?;
    ws::accept(&mut client, &head)?;

    // Two directions, a thread each. Both write to the client (the browser's messages, and the answers given
    // here), and both write to the browser (the client's messages, and the commands the filter makes on its own),
    // so each writing side is shared behind a lock.
    let to_client = Arc::new(Mutex::new(client.try_clone()?));
    let to_upstream = Arc::new(Mutex::new(upstream.try_clone()?));
    let mut from_upstream = upstream.try_clone()?;
    if let Some(filter) = &filter {
        inner.browsers.lock().unwrap().insert(connection, (Arc::clone(filter), Arc::clone(&to_upstream)));
    }
    let (client_for_down, upstream_for_down, inner_for_down, filter_for_down) =
        (Arc::clone(&to_client), Arc::clone(&to_upstream), Arc::clone(inner), filter.clone());
    let down = std::thread::Builder::new().name("cdp-down".into()).spawn(move || {
        loop {
            match ws::read(&mut from_upstream) {
                Ok(Message::Ping(data)) => {
                    if ws::write(&mut *upstream_for_down.lock().unwrap(), &Message::Pong(data), true).is_err() {
                        break;
                    }
                }
                Ok(Message::Pong(_)) => {}
                Ok(Message::Close) | Err(_) => break,
                Ok(Message::Text(text)) => {
                    let (verdict, say) = match &filter_for_down {
                        Some(filter) => filter.lock().unwrap().from_browser(inner_for_down.shown().as_deref(), &text),
                        None => (Down::Pass, Vec::new()),
                    };
                    let mut failed = false;
                    for command in say {
                        failed |= ws::write(&mut *upstream_for_down.lock().unwrap(), &Message::Text(command), true).is_err();
                    }
                    let sent = match verdict {
                        Down::Pass => ws::write(&mut *client_for_down.lock().unwrap(), &Message::Text(text), false),
                        Down::Replace(changed) => ws::write(&mut *client_for_down.lock().unwrap(), &Message::Text(changed), false),
                        Down::Drop => Ok(()),
                    };
                    if failed || sent.is_err() {
                        break;
                    }
                }
                Ok(message) => {
                    if ws::write(&mut *client_for_down.lock().unwrap(), &message, false).is_err() {
                        break;
                    }
                }
            }
        }
        let _ = client_for_down.lock().unwrap().shutdown(Shutdown::Both);
    })?;

    loop {
        match ws::read(&mut client) {
            Ok(Message::Text(text)) => {
                note_pointer(inner, &text);
                if let Some(reply) = answer_here(inner, &text) {
                    ws::write(&mut *to_client.lock().unwrap(), &Message::Text(reply), false)?;
                    continue;
                }
                let verdict = match &filter {
                    Some(filter) => filter.lock().unwrap().from_client(inner.shown().as_deref(), &text),
                    None => Up::Pass,
                };
                match verdict {
                    Up::Pass => {
                        if ws::write(&mut *to_upstream.lock().unwrap(), &Message::Text(text), true).is_err() {
                            break;
                        }
                    }
                    Up::Reply(reply) => ws::write(&mut *to_client.lock().unwrap(), &Message::Text(reply), false)?,
                    Up::Drop => {}
                }
            }
            Ok(Message::Ping(data)) => ws::write(&mut *to_client.lock().unwrap(), &Message::Pong(data), false)?,
            Ok(Message::Pong(_)) => {}
            Ok(Message::Close) | Err(_) => break,
            Ok(message) => {
                if ws::write(&mut *to_upstream.lock().unwrap(), &message, true).is_err() {
                    break;
                }
            }
        }
    }
    inner.browsers.lock().unwrap().remove(&connection);
    let _ = upstream.shutdown(Shutdown::Both);
    let _ = down.join();
    Ok(())
}

/// A client's mouse command, noted as it goes by: where its pointer is now.
fn note_pointer(inner: &Inner, text: &str) {
    if !text.contains("Input.dispatchMouseEvent") {
        return;
    }
    let Ok(message) = serde_json::from_str::<Value>(text) else { return };
    if message.get("method").and_then(Value::as_str) != Some("Input.dispatchMouseEvent") {
        return;
    }
    let Some(params) = message.get("params") else { return };
    let (Some(x), Some(y)) = (params.get("x").and_then(Value::as_f64), params.get("y").and_then(Value::as_f64)) else { return };
    let pressed = params.get("type").and_then(Value::as_str) == Some("mousePressed");
    let pointer = {
        let mut held = inner.pointer.lock().unwrap();
        let pointer = Pointer { x, y, pressed, count: held.map_or(0, |before| before.count) + 1 };
        *held = Some(pointer);
        pointer
    };
    if let Some(told) = inner.pointer_watch.lock().unwrap().as_ref() {
        told(pointer);
    }
}

/// The answer to a command that is answered here: an empty success under the command's own id and session.
fn answer_here(inner: &Inner, text: &str) -> Option<String> {
    let message: Value = serde_json::from_str(text).ok()?;
    let method = message.get("method")?.as_str()?;
    if !ANSWERED_HERE.contains(&method) {
        return None;
    }
    *inner.answered.lock().unwrap().entry(method.to_string()).or_insert(0) += 1;
    let mut reply = json!({ "id": message.get("id")?, "result": {} });
    if let Some(session) = message.get("sessionId") {
        reply["sessionId"] = session.clone();
    }
    Some(reply.to_string())
}
