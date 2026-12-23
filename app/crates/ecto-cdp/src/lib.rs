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
//! One browser holds all of the app's pages. A relay shows a client some of them, the ones it is told of with
//! [`Relay::show_only`], and hides the rest (see the `filter` module).
//!
//! A client may also ask for a new page, for a page to close and for a page to come to the front. Qt's Chromium refuses
//! the first and does nothing for the others, because the pages belong to the window: the relay asks the window
//! ([`Relay::watch_asks`]) and gives the client the answer. The order of it (the page made, the client told of the new target,
//! then the answer with the target's id) is the one Playwright's own relay for its Chrome extension keeps.
//!
//! A page's file choosers stay the person's: a client gets the ones its own presses open, and no others (see
//! `Filter::before_input`).

pub mod ws;

mod filter;

use filter::{Down, Filter, Request, Shown, Up};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::io::{self, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};
use ws::Message;

/// The commands answered here, because Qt's Chromium refuses them and the client cannot go on without an answer.
pub const ANSWERED_HERE: &[&str] = &["Browser.setDownloadBehavior"];

/// Where a client's pointer is: the page it is on (by its DevTools id; none when the client sent the command to a session
/// the relay knows no page of), the place of its latest mouse command, in the page's own pixels, whether that command
/// pressed a button, and how many mouse commands there have been.
#[derive(Clone, Debug, PartialEq)]
pub struct Pointer {
    pub page: Option<String>,
    pub x: f64,
    pub y: f64,
    pub pressed: bool,
    pub count: u64,
}

type PointerWatch = Box<dyn Fn(Pointer) + Send + Sync>;

/// What a client asks of the window that owns the pages. Pages are named by their DevTools ids, and only pages the client
/// may see are named.
#[derive(Clone, Debug, PartialEq)]
pub enum Ask {
    /// Make a new page at `url`. The window shows the page to the client ([`Relay::show_only`]) and then answers with
    /// [`Relay::opened`] and the same `ticket`.
    Open { ticket: u64, url: String },
    /// Close a page. `next` is the page the client goes on with.
    Close { page: String, next: Option<String> },
    /// Bring a page to the front.
    Front { page: String },
}

type AskWatch = Arc<dyn Fn(Ask) + Send + Sync>;

/// One browser-level connection: its filter, and the ways to write to the browser and to the client for it. The filter
/// stays locked while what it decided is written to the client, so that the client hears things in the order they were decided.
#[derive(Clone)]
struct Line {
    filter: Arc<Mutex<Filter>>,
    /// Told when the browser has answered something the relay asked on its own account.
    heard: Arc<Condvar>,
    to_browser: Arc<Mutex<TcpStream>>,
    to_client: Arc<Mutex<TcpStream>>,
}

impl Line {
    fn tell_browser(&self, text: String) -> io::Result<()> {
        ws::write(&mut *self.to_browser.lock().unwrap(), &Message::Text(text), true)
    }

    fn tell_client(&self, text: String) -> io::Result<()> {
        ws::write(&mut *self.to_client.lock().unwrap(), &Message::Text(text), false)
    }
}

/// What the window said, for the clients to be told of. A thread of the relay's own does the telling: the window's thread
/// must never wait for a client that is slow to read.
enum News {
    /// Pages that are no longer shown, and whether others now are.
    Shown { gone: Vec<String>, more: bool },
    /// The window's answer to [`Ask::Open`].
    Opened { ticket: u64, page: Result<String, String> },
    Over,
}

struct Inner {
    /// The client's pointer, and who is told when it moves (see `Relay::watch_pointer`).
    pointer: Mutex<Option<Pointer>>,
    pointer_watch: Mutex<Option<PointerWatch>>,
    port: u16,
    upstream: u16,
    answered: Mutex<HashMap<String, u64>>,
    /// The pages a client may see, by their DevTools ids. Nothing until it is told.
    shown: Mutex<Arc<Shown>>,
    /// Who is asked for a new page, to close one or to bring one to the front (see `Relay::watch_asks`).
    ask_watch: Mutex<Option<AskWatch>>,
    /// The new pages asked of the window and not answered yet: the connection and the client's request, by ticket.
    asked: Mutex<HashMap<u64, (u64, Request)>>,
    next_ticket: AtomicU64,
    news: Sender<News>,
    stopped: AtomicBool,
    next_connection: AtomicU64,
    /// Both ends of each connection being served, so that stopping can cut them.
    connections: Mutex<HashMap<u64, Vec<TcpStream>>>,
    /// Each browser-level connection, so that a page shown or hidden after the client connected can be told to it.
    browsers: Mutex<HashMap<u64, Line>>,
    /// The connections that are a page's own socket, with that page.
    page_sockets: Mutex<HashMap<u64, String>>,
    teller: Mutex<Option<JoinHandle<()>>>,
    listener: Mutex<Option<JoinHandle<()>>>,
    clients: Mutex<Vec<JoinHandle<()>>>,
}

impl Inner {
    fn shown(&self) -> Arc<Shown> {
        Arc::clone(&self.shown.lock().unwrap())
    }

    fn ask_watch(&self) -> Option<AskWatch> {
        self.ask_watch.lock().unwrap().clone()
    }

    /// Tell the clients what the window said, one thing after another, until the relay stops.
    fn tell(&self, news: &Receiver<News>) {
        while let Ok(news) = news.recv() {
            match news {
                News::Over => break,
                News::Shown { gone, more } => self.tell_shown(&gone, more),
                News::Opened { ticket, page } => {
                    let Some((connection, request)) = self.asked.lock().unwrap().remove(&ticket) else { continue };
                    let Some(line) = self.browsers.lock().unwrap().get(&connection).cloned() else { continue };
                    let mut filter = line.filter.lock().unwrap();
                    let answer = match page {
                        Ok(page) if self.shown().contains(&page) => filter.opened(&page, request),
                        Ok(_) => Some(request.failed("The new tab was closed")),
                        Err(why) => Some(request.failed(&why)),
                    };
                    if let Some(answer) = answer {
                        let _ = line.tell_client(answer);
                    }
                }
            }
        }
    }

    fn tell_shown(&self, gone: &[String], more: bool) {
        let lines: Vec<Line> = self.browsers.lock().unwrap().values().cloned().collect();
        for line in lines {
            let mut filter = line.filter.lock().unwrap();
            for page in gone {
                let (to_client, to_browser) = filter.hide(page);
                for event in to_client {
                    let _ = line.tell_client(event);
                }
                for command in to_browser {
                    let _ = line.tell_browser(command);
                }
            }
            if more {
                for command in filter.announce_again() {
                    let _ = line.tell_browser(command);
                }
            }
        }
        // A page's own socket ends with the permission to see the page.
        for (connection, page) in self.page_sockets.lock().unwrap().iter() {
            if gone.contains(page) {
                for stream in self.connections.lock().unwrap().get(connection).into_iter().flatten() {
                    let _ = stream.shutdown(Shutdown::Both);
                }
            }
        }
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
        let (news, heard) = channel();
        let inner = Arc::new(Inner {
            pointer: Mutex::new(None),
            pointer_watch: Mutex::new(None),
            port: listener.local_addr()?.port(),
            upstream,
            answered: Mutex::new(HashMap::new()),
            shown: Mutex::new(Arc::new(HashSet::new())),
            ask_watch: Mutex::new(None),
            asked: Mutex::new(HashMap::new()),
            next_ticket: AtomicU64::new(1),
            news,
            stopped: AtomicBool::new(false),
            next_connection: AtomicU64::new(0),
            connections: Mutex::new(HashMap::new()),
            browsers: Mutex::new(HashMap::new()),
            page_sockets: Mutex::new(HashMap::new()),
            teller: Mutex::new(None),
            listener: Mutex::new(None),
            clients: Mutex::new(Vec::new()),
        });
        let for_teller = Arc::clone(&inner);
        let teller = std::thread::Builder::new().name("cdp-teller".into()).spawn(move || for_teller.tell(&heard))?;
        *inner.teller.lock().unwrap() = Some(teller);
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
                    inner.page_sockets.lock().unwrap().remove(&connection);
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

    /// The pages a client may see, by the ids Qt gives them (`WebEngineView.devToolsId`), or none at all. The
    /// browser holds other pages (a chart, another session's tabs); a client is told of none of them, and the
    /// plain pages `/json/list` and `/json` list none of them. It takes effect for the next message.
    ///
    /// A client that is connected is told of the change: a page shown now is announced to it, and one no longer shown has
    /// closed, as far as the client hears. (A page appears in the browser before it is named here, so each
    /// browser-level connection is asked to be told of pages again; without it Playwright never hears of a page opened after it
    /// connected.)
    pub fn show_only(&self, pages: &[&str]) {
        let now: Shown = pages.iter().map(|page| page.to_string()).collect();
        let before = std::mem::replace(&mut *self.inner.shown.lock().unwrap(), Arc::new(now.clone()));
        let gone: Vec<String> = before.difference(&now).cloned().collect();
        let more = now.difference(&before).next().is_some();
        if more || !gone.is_empty() {
            let _ = self.inner.news.send(News::Shown { gone, more });
        }
    }

    /// Be asked for what only the window can do with the pages (see [`Ask`]). Without anyone to ask, those commands go on to the
    /// browser like any other.
    pub fn watch_asks(&self, asked: impl Fn(Ask) + Send + Sync + 'static) {
        *self.inner.ask_watch.lock().unwrap() = Some(Arc::new(asked));
    }

    /// The window's answer to [`Ask::Open`]: the new page's id, once the page is shown to the client with [`Relay::show_only`],
    /// or why there is none. The client gets its answer after it has been told of the page.
    pub fn opened(&self, ticket: u64, page: Result<&str, &str>) {
        let page = page.map(str::to_string).map_err(str::to_string);
        let _ = self.inner.news.send(News::Opened { ticket, page });
    }

    /// Where the client's pointer last was, if it has sent a mouse command.
    pub fn pointer(&self) -> Option<Pointer> {
        self.inner.pointer.lock().unwrap().clone()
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
        // (Its sockets are cut, so it is not left writing to a client that does not read.)
        let _ = inner.news.send(News::Over);
        if let Some(teller) = inner.teller.lock().unwrap().take() {
            let _ = teller.join();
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

/// A list of the browser's pages (`/json/list`, `/json`) with only the shown pages in it.
fn only_shown(body: &str, shown: &Shown) -> String {
    match serde_json::from_str::<Value>(body) {
        Ok(Value::Array(entries)) => {
            let kept: Vec<Value> = entries.into_iter().filter(|entry| entry.get("id").and_then(Value::as_str).is_some_and(|id| shown.contains(id))).collect();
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
        // the browser's, and with no page but the shown ones in a list of pages.
        if let Some(page) = path.strip_prefix("/json/activate/").or_else(|| path.strip_prefix("/json/close/")) {
            if !shown.contains(page) {
                return refuse(&mut client, "404 Not Found", &format!("No such target id: {page}"));
            }
            if let Some(ask) = inner.ask_watch() {
                let page = page.to_string();
                ask(if path.starts_with("/json/close/") { Ask::Close { page, next: None } } else { Ask::Front { page } });
            }
        }
        let (first, body) = ws::http_get(inner.upstream, &target)?;
        let mut text = String::from_utf8_lossy(&body)
            .replace(&format!("127.0.0.1:{}", inner.upstream), &format!("127.0.0.1:{}", inner.port))
            .replace(&format!("localhost:{}", inner.upstream), &format!("127.0.0.1:{}", inner.port));
        if matches!(path.trim_end_matches('/'), "/json" | "/json/list") {
            text = only_shown(&text, &shown);
        }
        let status = first.split_once(' ').map(|(_, rest)| rest.to_string()).unwrap_or_else(|| "502 Bad Gateway".into());
        write!(client, "HTTP/1.1 {status}\r\nContent-Type: application/json; charset=UTF-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{text}", text.len())?;
        return client.flush();
    }
    // A page's own socket is for that page only. The browser's socket is the one that lists and attaches to pages.
    let own_page = path.strip_prefix("/devtools/page/").map(str::to_string);
    if let Some(page) = &own_page {
        inner.page_sockets.lock().unwrap().insert(connection, page.clone());
        if !inner.shown().contains(page) {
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
    let line = filter.map(|filter| Line { filter, heard: Arc::default(), to_browser: Arc::clone(&to_upstream), to_client: Arc::clone(&to_client) });
    if let Some(line) = &line {
        inner.browsers.lock().unwrap().insert(connection, line.clone());
    }
    let (client_for_down, upstream_for_down, inner_for_down, line_for_down) =
        (Arc::clone(&to_client), Arc::clone(&to_upstream), Arc::clone(inner), line.clone());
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
                    let sent = match &line_for_down {
                        Some(line) => pass_down(line, &inner_for_down, text),
                        None => ws::write(&mut *client_for_down.lock().unwrap(), &Message::Text(text), false),
                    };
                    if sent.is_err() {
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
                if let Some(reply) = answer_here(inner, &text) {
                    ws::write(&mut *to_client.lock().unwrap(), &Message::Text(reply), false)?;
                    continue;
                }
                let verdict = match &line {
                    Some(line) => {
                        let mut filter = line.filter.lock().unwrap();
                        let verdict = filter.from_client(&inner.shown(), &text);
                        if verdict == Up::Pass {
                            note_pointer(inner, &text, |session| filter.page_of_session(session?));
                        }
                        verdict
                    }
                    None => {
                        note_pointer(inner, &text, |_| own_page.clone());
                        Up::Pass
                    }
                };
                let (reply, pass) = match (verdict, inner.ask_watch()) {
                    (Up::Pass, _) | (Up::Open { .. } | Up::Close { .. } | Up::Front { .. }, None) => (None, true),
                    (Up::Drop, _) => (None, false),
                    (Up::Reply(reply), _) => (Some(reply), false),
                    (Up::Open { url, request }, Some(ask)) => {
                        let ticket = inner.next_ticket.fetch_add(1, Ordering::SeqCst);
                        inner.asked.lock().unwrap().insert(ticket, (connection, request));
                        ask(Ask::Open { ticket, url });
                        (None, false)
                    }
                    (Up::Close { page, next, reply }, Some(ask)) => {
                        ask(Ask::Close { page, next });
                        (reply, false)
                    }
                    (Up::Front { page }, Some(ask)) => {
                        ask(Ask::Front { page });
                        (None, true)
                    }
                };
                if let Some(reply) = reply {
                    ws::write(&mut *to_client.lock().unwrap(), &Message::Text(reply), false)?;
                }
                if let Some(line) = line.as_ref().filter(|_| pass) {
                    choosers_for(line, &text)?;
                }
                if pass && ws::write(&mut *to_upstream.lock().unwrap(), &Message::Text(text), true).is_err() {
                    break;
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
    inner.asked.lock().unwrap().retain(|_, (asker, _)| *asker != connection);
    let _ = upstream.shutdown(Shutdown::Both);
    let _ = down.join();
    Ok(())
}

/// A message from the browser to one browser-level connection: the client gets what the filter lets through, and the
/// browser what the filter says to it.
fn pass_down(line: &Line, inner: &Inner, text: String) -> io::Result<()> {
    let mut filter = line.filter.lock().unwrap();
    // (Read with the filter locked: a page hidden while this waited is hidden for this message too.)
    let heard = filter.from_browser(&inner.shown(), &text);
    for command in heard.to_browser {
        line.tell_browser(command)?;
    }
    match heard.down {
        Down::Pass => line.tell_client(text)?,
        Down::Replace(changed) => line.tell_client(changed)?,
        Down::Drop => line.heard.notify_all(),
    }
    heard.to_client.into_iter().try_for_each(|answer| line.tell_client(answer))
}

/// Before a client's press or key reaches a page, the page's file choosers are the client's; a moment after, they are the
/// person's again (see `Filter::before_input`). One thread waits for that moment, and ends with it.
fn choosers_for(line: &Line, text: &str) -> io::Result<()> {
    let (commands, until) = line.filter.lock().unwrap().before_input(text, Instant::now());
    commands.into_iter().try_for_each(|command| line.tell_browser(command))?;
    if let Some(mut at) = until {
        // The press waits for the browser to say that the switch is on: a page's own process takes the two from different
        // sides, and a press sent right behind the switch came first in about half of the runs.
        drop(line.heard.wait_timeout_while(line.filter.lock().unwrap(), Duration::from_secs(1), |filter| filter.chooser_unanswered()));
        let line = line.clone();
        std::thread::Builder::new().name("cdp-choosers".into()).spawn(move || loop {
            std::thread::sleep(at.saturating_duration_since(Instant::now()));
            let (commands, next) = line.filter.lock().unwrap().choosers_back(Instant::now());
            // (The connection may be gone by now, and the browser's switch with it.)
            let told = commands.into_iter().try_for_each(|command| line.tell_browser(command));
            match next {
                Some(next) if told.is_ok() => at = next,
                _ => break,
            }
        })?;
    }
    Ok(())
}

/// A client's mouse command, noted as it goes by: where its pointer is now. `page_of` names the page the message's
/// session is of.
fn note_pointer(inner: &Inner, text: &str, page_of: impl Fn(Option<&str>) -> Option<String>) {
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
    let page = page_of(message.get("sessionId").and_then(Value::as_str));
    let pointer = {
        let mut held = inner.pointer.lock().unwrap();
        let pointer = Pointer { page, x, y, pressed, count: held.as_ref().map_or(0, |before| before.count) + 1 };
        *held = Some(pointer.clone());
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
