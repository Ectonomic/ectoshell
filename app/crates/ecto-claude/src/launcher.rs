//! Pointing a terminal's Claude Code at its slot, without touching the person's own Claude Code settings.
//!
//! Two files are written into a private folder: the slot's settings (the hooks, from [`crate::Hub::settings`]),
//! and a small `claude` program that sits first on the terminal's `PATH`. When the person types `claude`, that
//! program starts the real one with `--settings <the slot's file>` added, and gets out of the way. Outside an
//! Ectoshell terminal nothing changes: the wrapper is on no other `PATH`.

use crate::Hub;
use std::io;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::Path;

/// The wrapper: find the next `claude` on PATH that is not this file, and start it with the slot's settings.
const WRAPPER: &str = r#"#!/bin/sh
# Written by Ectoshell. Starts the real Claude Code with this terminal's hooks added, then gets out of the way.
self_dir=$(cd "$(dirname "$0")" && pwd)
real=
old_ifs=$IFS
IFS=:
for dir in $PATH; do
  [ "$dir" = "$self_dir" ] && continue
  if [ -x "$dir/claude" ] && [ ! -d "$dir/claude" ]; then
    real=$dir/claude
    break
  fi
done
IFS=$old_ifs
if [ -z "$real" ]; then
  echo "ectoshell: claude was not found on PATH" >&2
  exit 127
fi
if [ -n "$ECTOSHELL_SETTINGS" ] && [ -r "$ECTOSHELL_SETTINGS" ]; then
  if [ -n "$ECTOSHELL_MCP" ] && [ -r "$ECTOSHELL_MCP" ]; then
    exec "$real" --settings "$ECTOSHELL_SETTINGS" --mcp-config "$ECTOSHELL_MCP" "$@"
  fi
  exec "$real" --settings "$ECTOSHELL_SETTINGS" "$@"
fi
exec "$real" "$@"
"#;

/// Write a slot's files under `dir` and return the environment variables its terminal needs: the settings file's
/// path, the hub's token, and a `PATH` that starts with the wrapper's folder. `status_helper` is the
/// `ectoshell-statusline` program, when it is at hand: with it the settings also carry a status line command.
pub fn prepare(hub: &Hub, slot: &str, dir: &Path, status_helper: Option<&Path>) -> io::Result<Vec<(String, String)>> {
    prepare_with_browser(hub, slot, dir, status_helper, None)
}

/// The Playwright MCP server on this machine, when the person has installed it: the first `playwright-mcp` on
/// `PATH`. Ectoshell downloads nothing; it uses what is there.
pub fn find_browser_tools() -> Option<std::path::PathBuf> {
    let path = std::env::var_os("PATH")?;
    std::env::split_paths(&path).map(|dir| dir.join("playwright-mcp")).find(|file| {
        std::fs::metadata(file).is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & 0o111 != 0)
    })
}

/// [`prepare`], with the Browser panel's tools: `browser` is the Playwright MCP program and the address of the
/// panel's DevTools relay.
pub fn prepare_with_browser(
    hub: &Hub,
    slot: &str,
    dir: &Path,
    status_helper: Option<&Path>,
    browser: Option<(&Path, &str)>,
) -> io::Result<Vec<(String, String)>> {
    let bin = dir.join("bin");
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&bin)?;
    std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700))?;

    let wrapper = bin.join("claude");
    std::fs::write(&wrapper, WRAPPER)?;
    std::fs::set_permissions(&wrapper, std::fs::Permissions::from_mode(0o755))?;

    let settings = dir.join(format!("settings-{slot}.json"));
    let value = match status_helper {
        Some(helper) => hub.settings_with_status_line(slot, helper),
        None => hub.settings(slot),
    };
    let text = serde_json::to_string_pretty(&value).map_err(io::Error::other)?;
    let mut file = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&settings)?;
    io::Write::write_all(&mut file, text.as_bytes())?;

    let mcp = dir.join(format!("mcp-{slot}.json"));
    let config = match browser {
        Some((program, endpoint)) => hub.mcp_config_with_browser(slot, program, endpoint),
        None => hub.mcp_config(slot),
    };
    let text = serde_json::to_string_pretty(&config).map_err(io::Error::other)?;
    let mut file = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&mcp)?;
    io::Write::write_all(&mut file, text.as_bytes())?;

    let path = match std::env::var("PATH") {
        Ok(old) if !old.is_empty() => format!("{}:{old}", bin.display()),
        _ => bin.display().to_string(),
    };
    Ok(vec![
        ("PATH".to_string(), path),
        ("ECTOSHELL_SLOT".to_string(), slot.to_string()),
        ("ECTOSHELL_SETTINGS".to_string(), settings.display().to_string()),
        ("ECTOSHELL_MCP".to_string(), mcp.display().to_string()),
        ("ECTOSHELL_TOKEN".to_string(), hub.token().to_string()),
    ])
}
