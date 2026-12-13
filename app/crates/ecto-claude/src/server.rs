//! The listener: a very small HTTP server for one kind of request, a hook's POST. It listens on 127.0.0.1 only.

use crate::{state, Inner};
use serde_json::Value;
use std::io::{self, Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::sync::Arc;
use std::time::Duration;

const MAX_HEAD: usize = 64 * 1024;
const MAX_BODY: usize = 16 * 1024 * 1024;

pub(crate) fn bind() -> io::Result<(TcpListener, u16)> {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?;
    let port = listener.local_addr()?.port();
    Ok((listener, port))
}

/// A secret no other program on the machine can guess: 32 bytes from the kernel, written as hex.
pub(crate) fn new_token() -> io::Result<String> {
    let mut bytes = [0u8; 32];
    std::fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

pub(crate) fn serve(listener: TcpListener, inner: Arc<Inner>) -> io::Result<()> {
    std::thread::Builder::new().name("claude-hooks".into()).spawn(move || {
        for stream in listener.incoming().flatten() {
            let inner = Arc::clone(&inner);
            // One thread for each post: a request for permission holds its connection open while the person
            // decides, and must not hold up the notes that keep arriving.
            let _ = std::thread::Builder::new().name("claude-hook".into()).spawn(move || {
                let _ = answer(stream, &inner);
            });
        }
    })?;
    Ok(())
}

struct Post {
    method: String,
    path: String,
    authorization: String,
    /// The page that made the request, when a browser made it.
    origin: String,
    body: Vec<u8>,
}

fn read_post(stream: &mut TcpStream) -> io::Result<Post> {
    let invalid = |why: &str| io::Error::new(io::ErrorKind::InvalidData, why.to_string());
    let mut data = Vec::new();
    let mut chunk = [0u8; 8192];
    let head_end = loop {
        if let Some(at) = data.windows(4).position(|w| w == b"\r\n\r\n") {
            break at;
        }
        if data.len() > MAX_HEAD {
            return Err(invalid("the request's head is too long"));
        }
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            return Err(invalid("the connection closed before the request ended"));
        }
        data.extend_from_slice(&chunk[..n]);
    };
    let head = String::from_utf8_lossy(&data[..head_end]).into_owned();
    let mut lines = head.split("\r\n");
    let mut first = lines.next().unwrap_or_default().split_whitespace();
    let (method, path) = (first.next().unwrap_or_default().to_string(), first.next().unwrap_or_default().to_string());
    let (mut length, mut authorization, mut origin) = (0usize, String::new(), String::new());
    for line in lines {
        let Some((name, value)) = line.split_once(':') else { continue };
        match name.trim().to_ascii_lowercase().as_str() {
            "content-length" => length = value.trim().parse().map_err(|_| invalid("a bad Content-Length"))?,
            "authorization" => authorization = value.trim().to_string(),
            "origin" => origin = value.trim().to_string(),
            _ => {}
        }
    }
    if length > MAX_BODY {
        return Err(invalid("the request's body is too long"));
    }
    let mut body = data[head_end + 4..].to_vec();
    while body.len() < length {
        let n = stream.read(&mut chunk)?;
        if n == 0 {
            return Err(invalid("the connection closed before the body ended"));
        }
        body.extend_from_slice(&chunk[..n]);
    }
    body.truncate(length);
    Ok(Post { method, path, authorization, origin, body })
}

fn respond(stream: &mut TcpStream, status: &str, body: &str) -> io::Result<()> {
    let head = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    stream.write_all(head.as_bytes())?;
    stream.write_all(body.as_bytes())?;
    stream.flush()
}

/// The slot named by a path of the form `<prefix><slot>` (`/hooks/<slot>`), when the name is a plain one.
fn slot_of<'a>(path: &'a str, prefix: &str) -> Option<&'a str> {
    let slot = path.split('?').next()?.strip_prefix(prefix)?;
    let plain = !slot.is_empty() && slot.len() <= 64 && slot.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_');
    plain.then_some(slot)
}

fn answer(mut stream: TcpStream, inner: &Inner) -> io::Result<()> {
    stream.set_read_timeout(Some(Duration::from_secs(10)))?;
    let post = match read_post(&mut stream) {
        Ok(post) => post,
        Err(_) => return respond(&mut stream, "400 Bad Request", "{}"),
    };
    // Nothing here is for a web page: a request that names the page it came from is turned away, which is the
    // MCP specification's guard against a page reaching a local server.
    if !post.origin.is_empty() {
        return respond(&mut stream, "403 Forbidden", "{}");
    }
    if let Some(slot) = slot_of(&post.path, "/mcp/") {
        if post.authorization != format!("Bearer {}", inner.token) {
            return respond(&mut stream, "401 Unauthorized", "{}");
        }
        // No stream is offered from the server, so only POST is taken.
        if post.method != "POST" {
            return respond(&mut stream, "405 Method Not Allowed", "{}");
        }
        let Ok(message) = serde_json::from_slice::<Value>(&post.body) else {
            return respond(&mut stream, "400 Bad Request", r#"{"jsonrpc":"2.0","error":{"code":-32700,"message":"Parse error"}}"#);
        };
        return match crate::mcp::handle(inner, slot, &message) {
            Some(reply) => respond(&mut stream, "200 OK", &reply.to_string()),
            // A notification or a response: accepted, with no body.
            None => {
                stream.write_all(b"HTTP/1.1 202 Accepted\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")?;
                stream.flush()
            }
        };
    }
    // Two addresses: `/hooks/<slot>` for Claude Code's hooks, `/status/<slot>` for its status line.
    let hook = slot_of(&post.path, "/hooks/");
    let status = slot_of(&post.path, "/status/");
    let Some(slot) = (post.method == "POST").then_some(hook.or(status)).flatten() else {
        return respond(&mut stream, "404 Not Found", "{}");
    };
    if post.authorization != format!("Bearer {}", inner.token) {
        return respond(&mut stream, "401 Unauthorized", "{}");
    }
    let Ok(event) = serde_json::from_slice::<Value>(&post.body) else {
        return respond(&mut stream, "400 Bad Request", "{}");
    };
    if status.is_some() {
        state::status_line(inner, slot, &event);
        return respond(&mut stream, "200 OK", "{}");
    }
    // A request for permission returns only when the person has answered, so there is no limit on this call.
    let reply = state::handle(inner, slot, &event, std::str::from_utf8(&post.body).unwrap_or_default());
    respond(&mut stream, "200 OK", &reply.to_string())
}
