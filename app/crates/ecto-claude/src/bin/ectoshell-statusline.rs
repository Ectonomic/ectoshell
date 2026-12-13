//! Claude Code's status line command inside an Ectoshell terminal.
//!
//! Claude Code hands its status line command a JSON description of the session (the model, how full the context
//! window is) each time something changes. This program passes that on to Ectoshell's listener, then runs the
//! person's own status line command, if they have one, with the same input, so their status line still shows.
//!
//! Called as `ectoshell-statusline <port> <slot>`. The listener's token comes from `ECTOSHELL_TOKEN`.

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

fn post(port: u16, slot: &str, token: &str, body: &[u8]) -> std::io::Result<()> {
    let address = SocketAddr::from(([127, 0, 0, 1], port));
    let mut stream = TcpStream::connect_timeout(&address, Duration::from_millis(300))?;
    stream.set_write_timeout(Some(Duration::from_millis(500)))?;
    stream.set_read_timeout(Some(Duration::from_millis(500)))?;
    write!(
        stream,
        "POST /status/{slot} HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    )?;
    stream.write_all(body)?;
    let mut reply = [0u8; 256];
    let _ = stream.read(&mut reply);
    Ok(())
}

/// The status line command in one settings file, when it has one.
fn command_in(file: &Path) -> Option<String> {
    let settings: serde_json::Value = serde_json::from_slice(&std::fs::read(file).ok()?).ok()?;
    let command = settings.pointer("/statusLine/command")?.as_str()?.trim();
    (!command.is_empty()).then(|| command.to_string())
}

/// The person's own status line command: the project's settings come before their own, as in Claude Code.
fn own_command(input: &serde_json::Value) -> Option<String> {
    let mut files: Vec<PathBuf> = Vec::new();
    let project = input.pointer("/workspace/project_dir").or_else(|| input.get("cwd")).and_then(|v| v.as_str());
    if let Some(project) = project.filter(|p| !p.is_empty()) {
        files.push(Path::new(project).join(".claude/settings.local.json"));
        files.push(Path::new(project).join(".claude/settings.json"));
    }
    let own = std::env::var_os("CLAUDE_CONFIG_DIR")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".claude")));
    if let Some(own) = own {
        files.push(own.join("settings.json"));
    }
    files.iter().find_map(|file| command_in(file))
}

fn main() {
    let mut input = Vec::new();
    let _ = std::io::stdin().read_to_end(&mut input);

    let mut arguments = std::env::args().skip(1);
    let port = arguments.next().and_then(|p| p.parse::<u16>().ok());
    let slot = arguments.next();
    if let (Some(port), Some(slot), Ok(token)) = (port, slot, std::env::var("ECTOSHELL_TOKEN")) {
        // Ectoshell may have closed while this Claude Code lives on; the person's status line still runs.
        let _ = post(port, &slot, &token, &input);
    }

    let parsed: serde_json::Value = serde_json::from_slice(&input).unwrap_or(serde_json::Value::Null);
    let Some(command) = own_command(&parsed) else { return };
    let Ok(mut child) = Command::new("sh").arg("-c").arg(&command).stdin(Stdio::piped()).spawn() else { return };
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(&input);
    }
    let code = child.wait().ok().and_then(|status| status.code()).unwrap_or(0);
    std::process::exit(code);
}
