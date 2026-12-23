//! The relay used from outside. The client is Node's own WebSocket (an implementation this crate did not write);
//! the browser is a stand-in DevTools port that refuses the command Qt's Chromium refuses.

use ecto_cdp::ws::{self, Message};
use ecto_cdp::{Relay, ANSWERED_HERE};
use std::io::Write;
use std::net::TcpListener;
use std::process::Command;

#[test]
fn the_handshake_values_are_the_standards_own_examples() {
    // RFC 3174's test string, and RFC 6455's example key.
    let hex: String = ws::sha1(b"abc").iter().map(|b| format!("{b:02x}")).collect();
    assert_eq!(hex, "a9993e364706816aba3e25717850c26c9cd0d89d");
    assert_eq!(ws::base64(b"foobar"), "Zm9vYmFy");
    assert_eq!(ws::base64(b"fo"), "Zm8=");
    assert_eq!(ws::accept_value("dGhlIHNhbXBsZSBub25jZQ=="), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
}

/// A stand-in for the browser's DevTools port: `/json/version` over HTTP, and a WebSocket that answers each
/// command with an echo of it, except the refused one, which gets the error Qt's Chromium gives.
fn stand_in_browser() -> u16 {
    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    std::thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            std::thread::spawn(move || {
                let head = ws::read_head(&mut stream).unwrap();
                if head.get("upgrade").is_none() {
                    let body = format!(r#"{{"Browser":"Stand-in","webSocketDebuggerUrl":"ws://127.0.0.1:{port}/devtools/browser/abc"}}"#);
                    write!(stream, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}", body.len()).unwrap();
                    return;
                }
                assert!(head.get("origin").is_none(), "the relay must not name an origin to the browser");
                ws::accept(&mut stream, &head).unwrap();
                while let Ok(Message::Text(text)) = ws::read(&mut stream) {
                    let message: serde_json::Value = serde_json::from_str(&text).unwrap();
                    let reply = if message["method"] == "Browser.setDownloadBehavior" {
                        serde_json::json!({"id": message["id"], "error": {"code": -32000, "message": "Browser context management is not supported."}})
                    } else {
                        serde_json::json!({"id": message["id"], "result": {"echo": message["params"], "path": head.first}})
                    };
                    ws::write(&mut stream, &Message::Text(reply.to_string()), false).unwrap();
                }
            });
        }
    });
    port
}

#[test]
fn a_client_finds_the_browser_through_the_relay_and_the_refused_command_is_answered() {
    let relay = Relay::start(stand_in_browser()).unwrap();
    // What a DevTools client does: read /json/version, connect to the address it names, send commands.
    let script = r#"
const endpoint = process.argv[1];
const version = await (await fetch(endpoint + "/json/version")).json();
const socket = new WebSocket(version.webSocketDebuggerUrl);
const replies = [];
await new Promise((resolve, reject) => {
  socket.onerror = () => reject(new Error("socket error"));
  socket.onopen = () => {
    socket.send(JSON.stringify({id: 1, method: "Browser.getVersion", params: {n: 1}}));
    socket.send(JSON.stringify({id: 2, method: "Browser.setDownloadBehavior", sessionId: "S", params: {behavior: "allow"}}));
    // A long message, as a screenshot is: its length takes the 64 bit form on the way out and back.
    socket.send(JSON.stringify({id: 3, method: "Page.captureScreenshot", params: {data: "x".repeat(200000)}}));
  };
  socket.onmessage = (event) => { replies.push(JSON.parse(event.data)); if (replies.length === 3) resolve(); };
});
socket.close();
replies.sort((a, b) => a.id - b.id);
console.log(JSON.stringify({url: version.webSocketDebuggerUrl, one: replies[0], two: replies[1], long: replies[2].result.echo.data.length}));
"#;
    let output = Command::new("node").args(["--input-type=module", "-e", script, &relay.endpoint()]).output().expect("node 22 runs");
    assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    let seen: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(seen["url"], format!("ws://127.0.0.1:{}/devtools/browser/abc", relay.port()), "the address names the relay, not the browser");
    assert_eq!(seen["one"]["result"]["echo"], serde_json::json!({"n": 1}), "an ordinary command passes through");
    assert!(seen["one"]["result"]["path"].as_str().unwrap().contains("/devtools/browser/abc"), "the path is kept");
    assert_eq!(seen["two"], serde_json::json!({"id": 2, "result": {}, "sessionId": "S"}), "the refused command is answered here");
    assert_eq!(seen["long"], 200000);
    assert_eq!(relay.answered().get(ANSWERED_HERE[0]), Some(&1));
}

#[test]
fn a_clients_mouse_commands_are_noted_as_they_pass_and_still_reach_the_page() {
    use std::sync::{Arc, Mutex};
    let relay = Relay::start(stand_in_browser()).unwrap();
    let told: Arc<Mutex<Vec<ecto_cdp::Pointer>>> = Arc::new(Mutex::new(Vec::new()));
    let for_watch = Arc::clone(&told);
    relay.watch_pointer(move |pointer| for_watch.lock().unwrap().push(pointer));
    assert_eq!(relay.pointer(), None, "no pointer before a client has used the mouse");
    // What a client's press is: a move to the place, a press and a release there. And a command that only
    // names the mouse in its words, which is no mouse command.
    let script = r#"
const endpoint = process.argv[1];
const version = await (await fetch(endpoint + "/json/version")).json();
const socket = new WebSocket(version.webSocketDebuggerUrl);
const replies = [];
await new Promise((resolve, reject) => {
  socket.onerror = () => reject(new Error("socket error"));
  socket.onopen = () => {
    socket.send(JSON.stringify({id: 1, method: "Input.dispatchMouseEvent", sessionId: "S", params: {type: "mouseMoved", x: 120.5, y: 80}}));
    socket.send(JSON.stringify({id: 2, method: "Input.dispatchMouseEvent", sessionId: "S", params: {type: "mousePressed", x: 120.5, y: 80, button: "left", clickCount: 1}}));
    socket.send(JSON.stringify({id: 3, method: "Input.dispatchMouseEvent", sessionId: "S", params: {type: "mouseReleased", x: 120.5, y: 80, button: "left", clickCount: 1}}));
    socket.send(JSON.stringify({id: 4, method: "Runtime.evaluate", params: {expression: "'Input.dispatchMouseEvent'"}}));
  };
  socket.onmessage = (event) => { replies.push(JSON.parse(event.data)); if (replies.length === 4) resolve(); };
});
socket.close();
replies.sort((a, b) => a.id - b.id);
console.log(JSON.stringify(replies.map((reply) => reply.result.echo)));
"#;
    let output = Command::new("node").args(["--input-type=module", "-e", script, &relay.endpoint()]).output().expect("node 22 runs");
    assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    let passed: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(passed[1]["type"], "mousePressed", "the commands still reach the page: {passed}");
    let told = told.lock().unwrap().clone();
    assert_eq!(told.len(), 3, "each mouse command is told once, and nothing else is: {told:?}");
    assert_eq!(told[1], ecto_cdp::Pointer { page: None, x: 120.5, y: 80.0, pressed: true, count: 2 });
    assert_eq!(relay.pointer(), Some(ecto_cdp::Pointer { page: None, x: 120.5, y: 80.0, pressed: false, count: 3 }), "the pointer is where the last command left it");
}
