//! A stand-in browser and a stand-in client for the relay's tests. The browser is a DevTools port of this test's own
//! that speaks the few messages of the Target domain a client uses to find pages; the client is Node's own
//! WebSocket, an implementation this crate did not write.
#![allow(dead_code)]

use ecto_cdp::ws::{self, Message};
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

/// One page of the stand-in browser: its target id and the session it is attached with.
#[derive(Clone)]
pub struct Page {
    pub id: &'static str,
    pub session: &'static str,
}

struct State {
    pages: Vec<Page>,
    /// Every text message the browser's socket received, as it came.
    received: Mutex<Vec<String>>,
    /// The browser's sockets that are open, to say things on without being asked.
    sockets: Mutex<Vec<Arc<Mutex<TcpStream>>>>,
}

pub struct StandIn {
    pub port: u16,
    state: Arc<State>,
}

pub fn info(id: &str, kind: &str) -> Value {
    json!({"targetId": id, "type": kind, "title": id, "url": format!("https://example.test/{id}"), "attached": false, "canAccessOpener": false})
}

impl StandIn {
    /// A browser that holds `pages`, and a browser target of its own, which a client may always see.
    pub fn start(pages: &[Page]) -> StandIn {
        let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
        let port = listener.local_addr().unwrap().port();
        let state = Arc::new(State { pages: pages.to_vec(), received: Mutex::new(Vec::new()), sockets: Mutex::new(Vec::new()) });
        let for_thread = Arc::clone(&state);
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let state = Arc::clone(&for_thread);
                std::thread::spawn(move || handle(stream, port, &state));
            }
        });
        StandIn { port, state }
    }

    /// Say something to every client of the browser's socket, as the browser would.
    pub fn emit(&self, text: &str) {
        for socket in self.state.sockets.lock().unwrap().iter() {
            let _ = ws::write(&mut *socket.lock().unwrap(), &Message::Text(text.to_string()), false);
        }
    }

    pub fn received(&self) -> Vec<String> {
        self.state.received.lock().unwrap().clone()
    }

    /// The commands the browser's socket received, as JSON.
    pub fn received_json(&self) -> Vec<Value> {
        self.received().iter().filter_map(|text| serde_json::from_str(text).ok()).collect()
    }
}

fn reply(socket: &Arc<Mutex<TcpStream>>, value: Value) {
    let _ = ws::write(&mut *socket.lock().unwrap(), &Message::Text(value.to_string()), false);
}

fn handle(mut stream: TcpStream, port: u16, state: &Arc<State>) {
    let Ok(head) = ws::read_head(&mut stream) else { return };
    let path = head.first.split_whitespace().nth(1).unwrap_or("/").to_string();
    if head.get("upgrade").is_none() {
        let body = if path.starts_with("/json/list") || path == "/json" {
            let list: Vec<Value> = state
                .pages
                .iter()
                .map(|page| {
                    let mut entry = info(page.id, "page");
                    entry["id"] = json!(page.id);
                    entry["webSocketDebuggerUrl"] = json!(format!("ws://127.0.0.1:{port}/devtools/page/{}", page.id));
                    entry
                })
                .collect();
            serde_json::to_string_pretty(&list).unwrap()
        } else {
            format!(r#"{{"Browser":"Stand-in","webSocketDebuggerUrl":"ws://127.0.0.1:{port}/devtools/browser/abc"}}"#)
        };
        let _ = write!(stream, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len());
        return;
    }
    if ws::accept(&mut stream, &head).is_err() {
        return;
    }
    let Ok(clone) = stream.try_clone() else { return };
    let socket = Arc::new(Mutex::new(clone));
    state.sockets.lock().unwrap().push(Arc::clone(&socket));
    while let Ok(Message::Text(text)) = ws::read(&mut stream) {
        state.received.lock().unwrap().push(text.clone());
        let Ok(message) = serde_json::from_str::<Value>(&text) else { continue };
        let id = message["id"].clone();
        let method = message["method"].as_str().unwrap_or("");
        let session = message.get("sessionId").cloned();
        let answer = |result: Value| {
            let mut out = json!({"id": id, "result": result});
            if let Some(session) = &session {
                out["sessionId"] = session.clone();
            }
            out
        };
        match method {
            "Target.setAutoAttach" => {
                reply(&socket, answer(json!({})));
                for page in &state.pages {
                    reply(&socket, json!({"method": "Target.attachedToTarget", "params": {"sessionId": page.session, "targetInfo": info(page.id, "page"), "waitingForDebugger": true}}));
                }
            }
            "Target.setDiscoverTargets" => {
                reply(&socket, answer(json!({})));
                for page in &state.pages {
                    reply(&socket, json!({"method": "Target.targetCreated", "params": {"targetInfo": info(page.id, "page")}}));
                }
            }
            "Target.getTargets" => {
                let mut infos: Vec<Value> = state.pages.iter().map(|page| info(page.id, "page")).collect();
                infos.push(info("BROWSER", "browser"));
                reply(&socket, answer(json!({"targetInfos": infos})));
            }
            "Target.attachToTarget" => reply(&socket, answer(json!({"sessionId": "S-NEW"}))),
            "Target.detachFromTarget" => {
                reply(&socket, answer(json!({})));
                reply(&socket, json!({"method": "Target.detachedFromTarget", "params": {"sessionId": message["params"]["sessionId"]}}));
            }
            _ => reply(&socket, answer(json!({"echo": method}))),
        }
    }
    // The client is gone: let go of the socket kept to speak on.
    state.sockets.lock().unwrap().retain(|other| !Arc::ptr_eq(other, &socket));
}

/// Node's WebSocket as a client of the relay: it connects the way a DevTools client does (`/json/version`, then the
/// address that names), sends what the test tells it to, byte for byte, and reports every message it gets.
pub struct Client {
    child: Child,
    stdin: ChildStdin,
    lines: Arc<Mutex<Vec<String>>>,
    sentinel: u64,
}

const DRIVER: &str = r#"
import readline from "node:readline";
const version = await (await fetch(process.argv[1] + "/json/version")).json();
const socket = new WebSocket(version.webSocketDebuggerUrl);
socket.onerror = () => { console.log("ERROR"); process.exit(1); };
socket.onmessage = (event) => console.log("M " + JSON.stringify(event.data));
socket.onclose = () => { console.log("CLOSED"); process.exit(0); };
socket.onopen = () => {
  console.log("OPEN");
  readline.createInterface({ input: process.stdin }).on("line", (line) => {
    const command = JSON.parse(line);
    if (command.close) socket.close(); else socket.send(command.raw);
  });
};
"#;

impl Client {
    pub fn connect(relay: &ecto_cdp::Relay) -> Client {
        let mut child = Command::new("node")
            .args(["--input-type=module", "-e", DRIVER, &relay.endpoint()])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::inherit())
            .spawn()
            .expect("node 22 runs");
        let stdin = child.stdin.take().unwrap();
        let stdout = child.stdout.take().unwrap();
        let lines = Arc::new(Mutex::new(Vec::new()));
        let for_thread = Arc::clone(&lines);
        std::thread::spawn(move || {
            for line in BufReader::new(stdout).lines().map_while(Result::ok) {
                for_thread.lock().unwrap().push(line);
            }
        });
        let client = Client { child, stdin, lines, sentinel: 100_000 };
        client.wait_for("the socket to open", |lines| lines.iter().any(|l| l == "OPEN"));
        client
    }

    pub fn wait_for(&self, what: &str, done: impl Fn(&[String]) -> bool) {
        let start = Instant::now();
        while start.elapsed() < Duration::from_secs(10) {
            if done(&self.lines.lock().unwrap()) {
                return;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        panic!("timed out waiting for {what}; the client has heard: {:?}", self.messages());
    }

    /// Send text as it is.
    pub fn send_raw(&mut self, raw: &str) {
        writeln!(self.stdin, "{}", json!({ "raw": raw })).unwrap();
        self.stdin.flush().unwrap();
    }

    pub fn send(&mut self, value: Value) {
        self.send_raw(&value.to_string());
    }

    /// Every message the client has been given, as the text it came in.
    pub fn messages(&self) -> Vec<String> {
        self.lines
            .lock()
            .unwrap()
            .iter()
            .filter_map(|line| line.strip_prefix("M "))
            .map(|json| serde_json::from_str::<String>(json).unwrap())
            .collect()
    }

    /// Wait until everything the browser said before now has reached the client: send a command that the browser
    /// answers, and wait for the answer. The relay passes messages in the order it got them.
    pub fn settle(&mut self) -> Vec<String> {
        self.sentinel += 1;
        let id = self.sentinel;
        self.send(json!({"id": id, "method": "Sentinel"}));
        self.wait_for("the answer to the sentinel", |lines| lines.iter().any(|l| l.starts_with("M ") && l.contains(&format!("\\\"id\\\":{id},"))));
        self.messages()
    }

    pub fn close(mut self) {
        let _ = writeln!(self.stdin, "{}", json!({"close": true}));
        let _ = self.child.wait();
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// Wait for a condition of the browser's side, such as the relay's own commands arriving.
pub fn wait_until(what: &str, done: impl Fn() -> bool) {
    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(10) {
        if done() {
            return;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    panic!("timed out waiting for {what}");
}
