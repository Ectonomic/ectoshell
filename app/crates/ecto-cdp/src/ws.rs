//! WebSocket, as much of it as a DevTools connection uses (RFC 6455): the opening handshake from either side, and
//! whole messages read and written as frames. Written here because Ectoshell takes no outside WebSocket library.

use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::TcpStream;

fn invalid(why: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, why.to_string())
}

/// SHA-1 (FIPS 180-4), used only for the handshake's accept value.
pub fn sha1(data: &[u8]) -> [u8; 20] {
    let mut h: [u32; 5] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let mut message = data.to_vec();
    message.push(0x80);
    while message.len() % 64 != 56 {
        message.push(0);
    }
    message.extend_from_slice(&((data.len() as u64) * 8).to_be_bytes());
    for block in message.chunks(64) {
        let mut w = [0u32; 80];
        for (i, word) in block.chunks(4).enumerate() {
            w[i] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let [mut a, mut b, mut c, mut d, mut e] = h;
        for (i, word) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | (!b & d), 0x5A827999),
                20..=39 => (b ^ c ^ d, 0x6ED9EBA1),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDC),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let t = a.rotate_left(5).wrapping_add(f).wrapping_add(e).wrapping_add(k).wrapping_add(*word);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = t;
        }
        for (slot, value) in h.iter_mut().zip([a, b, c, d, e]) {
            *slot = slot.wrapping_add(value);
        }
    }
    let mut out = [0u8; 20];
    for (i, word) in h.iter().enumerate() {
        out[i * 4..i * 4 + 4].copy_from_slice(&word.to_be_bytes());
    }
    out
}

pub fn base64(data: &[u8]) -> String {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    for chunk in data.chunks(3) {
        let n = (chunk[0] as u32) << 16 | (*chunk.get(1).unwrap_or(&0) as u32) << 8 | *chunk.get(2).unwrap_or(&0) as u32;
        out.push(ALPHABET[(n >> 18) as usize & 63] as char);
        out.push(ALPHABET[(n >> 12) as usize & 63] as char);
        out.push(if chunk.len() > 1 { ALPHABET[(n >> 6) as usize & 63] as char } else { '=' });
        out.push(if chunk.len() > 2 { ALPHABET[n as usize & 63] as char } else { '=' });
    }
    out
}

/// The value a server answers a client's key with.
pub fn accept_value(key: &str) -> String {
    base64(&sha1(format!("{key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11").as_bytes()))
}

/// Random bytes from the system.
pub fn random<const N: usize>() -> io::Result<[u8; N]> {
    let mut bytes = [0u8; N];
    std::fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(bytes)
}

/// The head of an HTTP request or response: its first line and its header lines, names in lower case.
pub struct Head {
    pub first: String,
    pub headers: Vec<(String, String)>,
}

impl Head {
    pub fn get(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(n, _)| n == name).map(|(_, v)| v.as_str())
    }
}

/// Read an HTTP head, a byte at a time so nothing after it is taken from the stream.
pub fn read_head(stream: &mut TcpStream) -> io::Result<Head> {
    let mut data = Vec::new();
    let mut byte = [0u8; 1];
    while !data.ends_with(b"\r\n\r\n") {
        if data.len() > 16 * 1024 {
            return Err(invalid("the head is too long"));
        }
        stream.read_exact(&mut byte)?;
        data.push(byte[0]);
    }
    let text = String::from_utf8_lossy(&data).into_owned();
    let mut lines = text.split("\r\n");
    let first = lines.next().unwrap_or_default().to_string();
    let headers = lines
        .filter_map(|line| line.split_once(':'))
        .map(|(name, value)| (name.trim().to_ascii_lowercase(), value.trim().to_string()))
        .collect();
    Ok(Head { first, headers })
}

/// Finish the opening handshake as the server, for a request whose head has been read.
pub fn accept(stream: &mut TcpStream, request: &Head) -> io::Result<()> {
    let key = request.get("sec-websocket-key").ok_or_else(|| invalid("no Sec-WebSocket-Key"))?;
    write!(
        stream,
        "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {}\r\n\r\n",
        accept_value(key)
    )?;
    stream.flush()
}

/// Open a connection as the client. No `Origin` is sent: Chromium's DevTools port turns away a request that names
/// one it was not told to allow.
pub fn connect(port: u16, path: &str) -> io::Result<TcpStream> {
    let mut stream = TcpStream::connect(("127.0.0.1", port))?;
    let key = base64(&random::<16>()?);
    write!(
        stream,
        "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    )?;
    let head = read_head(&mut stream)?;
    if !head.first.contains(" 101") || head.get("sec-websocket-accept") != Some(accept_value(&key).as_str()) {
        return Err(invalid(&format!("the other end did not agree to a WebSocket: {}", head.first)));
    }
    Ok(stream)
}

/// One whole message.
#[derive(Debug, PartialEq, Eq)]
pub enum Message {
    Text(String),
    Binary(Vec<u8>),
    Ping(Vec<u8>),
    Pong(Vec<u8>),
    Close,
}

/// The largest message taken: a page's screenshot, sent as text, runs to tens of megabytes.
const MAX_MESSAGE: u64 = 512 * 1024 * 1024;

/// Read the next whole message, joining a message sent in several frames.
pub fn read(stream: &mut impl Read) -> io::Result<Message> {
    let mut whole: Vec<u8> = Vec::new();
    let mut kind = 0u8;
    loop {
        let mut head = [0u8; 2];
        stream.read_exact(&mut head)?;
        let (last, opcode, masked) = (head[0] & 0x80 != 0, head[0] & 0x0F, head[1] & 0x80 != 0);
        let mut length = (head[1] & 0x7F) as u64;
        if length == 126 {
            let mut more = [0u8; 2];
            stream.read_exact(&mut more)?;
            length = u16::from_be_bytes(more) as u64;
        } else if length == 127 {
            let mut more = [0u8; 8];
            stream.read_exact(&mut more)?;
            length = u64::from_be_bytes(more);
        }
        if length + whole.len() as u64 > MAX_MESSAGE {
            return Err(invalid("the message is too long"));
        }
        let mut mask = [0u8; 4];
        if masked {
            stream.read_exact(&mut mask)?;
        }
        let mut payload = vec![0u8; length as usize];
        stream.read_exact(&mut payload)?;
        if masked {
            for (i, byte) in payload.iter_mut().enumerate() {
                *byte ^= mask[i % 4];
            }
        }
        match opcode {
            // Control frames may arrive between the frames of a message; they are whole by themselves.
            0x8 => return Ok(Message::Close),
            0x9 => return Ok(Message::Ping(payload)),
            0xA => return Ok(Message::Pong(payload)),
            0x0 => whole.extend_from_slice(&payload),
            0x1 | 0x2 => {
                kind = opcode;
                whole = payload;
            }
            _ => return Err(invalid("an unknown kind of frame")),
        }
        if last {
            return Ok(match kind {
                0x1 => Message::Text(String::from_utf8(whole).map_err(|_| invalid("text that is not UTF-8"))?),
                _ => Message::Binary(whole),
            });
        }
    }
}

/// Write one message as one frame. A client must mask what it sends; a server must not.
pub fn write(stream: &mut impl Write, message: &Message, mask: bool) -> io::Result<()> {
    let (opcode, payload): (u8, &[u8]) = match message {
        Message::Text(text) => (0x1, text.as_bytes()),
        Message::Binary(bytes) => (0x2, bytes),
        Message::Ping(bytes) => (0x9, bytes),
        Message::Pong(bytes) => (0xA, bytes),
        Message::Close => (0x8, &[]),
    };
    let mut frame = Vec::with_capacity(payload.len() + 14);
    frame.push(0x80 | opcode);
    let flag = if mask { 0x80 } else { 0 };
    match payload.len() {
        n if n < 126 => frame.push(flag | n as u8),
        n if n <= u16::MAX as usize => {
            frame.push(flag | 126);
            frame.extend_from_slice(&(n as u16).to_be_bytes());
        }
        n => {
            frame.push(flag | 127);
            frame.extend_from_slice(&(n as u64).to_be_bytes());
        }
    }
    if mask {
        let key = random::<4>()?;
        frame.extend_from_slice(&key);
        frame.extend(payload.iter().enumerate().map(|(i, byte)| byte ^ key[i % 4]));
    } else {
        frame.extend_from_slice(payload);
    }
    stream.write_all(&frame)?;
    stream.flush()
}

/// Fetch a small page over plain HTTP from this machine: the DevTools port's `/json/version` and the like.
pub fn http_get(port: u16, path: &str) -> io::Result<(String, Vec<u8>)> {
    let mut stream = TcpStream::connect(("127.0.0.1", port))?;
    write!(stream, "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n")?;
    let mut reader = BufReader::new(stream);
    let mut first = String::new();
    reader.read_line(&mut first)?;
    let mut length: Option<usize> = None;
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line)? == 0 || line == "\r\n" {
            break;
        }
        if let Some((name, value)) = line.split_once(':') {
            if name.eq_ignore_ascii_case("content-length") {
                length = value.trim().parse().ok();
            }
        }
    }
    let mut body = Vec::new();
    match length {
        Some(length) => {
            body.resize(length, 0);
            reader.read_exact(&mut body)?;
        }
        None => {
            reader.read_to_end(&mut body)?;
        }
    }
    Ok((first.trim_end().to_string(), body))
}
