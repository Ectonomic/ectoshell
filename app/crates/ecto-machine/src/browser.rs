//! The person's own web browser, asked for a new window.
//!
//! The desktop's usual way to open an address hands it to the browser that is already running, which adds a tab
//! to whichever of its windows was used last, on whatever virtual desktop that is. A new window opens where the
//! person is. So the default browser is found the way the desktop finds it (the `mimeapps.list` files and the
//! browser's desktop file) and started with its own flag for a new window. Chromium's family and Firefox's both
//! take `--new-window`; a browser this does not know is left to the desktop's usual way.

use std::path::{Path, PathBuf};

/// Names that tell a browser taking `--new-window` from its desktop file's command.
const KNOWN: [&str; 14] =
    ["chrome", "chromium", "brave", "vivaldi", "msedge", "microsoft-edge", "opera", "firefox", "librewolf", "waterfox", "floorp", "zen", "ungoogled", "thorium"];

/// The folders the desktop reads its choices and its programs' desktop files from, most preferred first:
/// (folders that may hold a `mimeapps.list`, folders that hold `applications`).
pub fn desktop_dirs() -> (Vec<PathBuf>, Vec<PathBuf>) {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default();
    let var = |name: &str| std::env::var(name).ok().filter(|v| !v.is_empty());
    let mut config = vec![var("XDG_CONFIG_HOME").map(PathBuf::from).unwrap_or_else(|| home.join(".config"))];
    config.extend(var("XDG_CONFIG_DIRS").unwrap_or_else(|| "/etc/xdg".into()).split(':').map(PathBuf::from));
    let mut data = vec![var("XDG_DATA_HOME").map(PathBuf::from).unwrap_or_else(|| home.join(".local/share"))];
    data.extend(var("XDG_DATA_DIRS").unwrap_or_else(|| "/usr/local/share:/usr/share".into()).split(':').map(PathBuf::from));
    (config, data)
}

/// The value of `key` in the `[group]` of a desktop-style file's text.
fn value<'a>(text: &'a str, group: &str, key: &str) -> Option<&'a str> {
    let mut inside = false;
    for line in text.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            inside = line == format!("[{group}]");
        } else if inside {
            if let Some((name, rest)) = line.split_once('=') {
                if name.trim() == key {
                    return Some(rest.trim());
                }
            }
        }
    }
    None
}

/// The desktop file of the default browser: the first choice for web addresses, in the desktop's own order of
/// files, that names a desktop file there is. `desktops` are the names in XDG_CURRENT_DESKTOP, lower case.
fn default_browser(config: &[PathBuf], data: &[PathBuf], desktops: &[String]) -> Option<PathBuf> {
    let places: Vec<PathBuf> = config.iter().cloned().chain(data.iter().map(|d| d.join("applications"))).collect();
    let mut names: Vec<String> = desktops.iter().map(|d| format!("{d}-mimeapps.list")).collect();
    names.push("mimeapps.list".into());
    for place in &places {
        for name in &names {
            let Ok(text) = std::fs::read_to_string(place.join(name)) else { continue };
            for scheme in ["x-scheme-handler/https", "x-scheme-handler/http"] {
                let Some(ids) = value(&text, "Default Applications", scheme) else { continue };
                for id in ids.split(';').map(str::trim).filter(|id| !id.is_empty()) {
                    if let Some(file) = data.iter().map(|d| d.join("applications").join(id)).find(|f| f.is_file()) {
                        return Some(file);
                    }
                }
            }
        }
    }
    None
}

/// A desktop file's command as its words, without the places it leaves for addresses (`%u`, `%U` and the like, and
/// Flatpak's `@@u` and `@@` around them).
fn words(exec: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut word = String::new();
    let mut quoted = false;
    let mut chars = exec.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '"' => quoted = !quoted,
            '\\' if quoted => {
                if let Some(next) = chars.next() {
                    word.push(next);
                }
            }
            c if c.is_whitespace() && !quoted => {
                if !word.is_empty() {
                    out.push(std::mem::take(&mut word));
                }
            }
            c => word.push(c),
        }
    }
    if !word.is_empty() {
        out.push(word);
    }
    out.retain(|w| !(w.len() == 2 && w.starts_with('%')) && w != "@@" && w != "@@u");
    out
}

/// The command that opens `url` in a new window of the person's default browser, or `None` when the address is
/// not a web address, no default browser is found, or the browser is not one known to take `--new-window`.
pub fn new_window_command(url: &str, config: &[PathBuf], data: &[PathBuf], desktops: &[String]) -> Option<Vec<String>> {
    command_for(url, false, config, data, desktops)
}

/// The same for a page that was shown in the Browser panel. That page is a web page whether it came from the web or
/// from a file, so a `file://` address goes to the browser too (the desktop's usual way would hand an HTML file to
/// whatever program is set to edit it).
pub fn new_window_command_for_page(url: &str, config: &[PathBuf], data: &[PathBuf], desktops: &[String]) -> Option<Vec<String>> {
    command_for(url, true, config, data, desktops)
}

fn command_for(url: &str, file_too: bool, config: &[PathBuf], data: &[PathBuf], desktops: &[String]) -> Option<Vec<String>> {
    let lower = url.to_ascii_lowercase();
    if !(lower.starts_with("http://") || lower.starts_with("https://") || (file_too && lower.starts_with("file://"))) {
        return None;
    }
    let file = default_browser(config, data, desktops)?;
    let text = std::fs::read_to_string(&file).ok()?;
    let exec = value(&text, "Desktop Entry", "Exec")?;
    let name = file.file_name().map(|n| n.to_string_lossy().to_ascii_lowercase()).unwrap_or_default();
    let told = format!("{} {}", exec.to_ascii_lowercase(), name);
    if !KNOWN.iter().any(|known| told.contains(known)) {
        return None;
    }
    let mut command = words(exec);
    if command.is_empty() || !Path::new(&command[0]).components().next().is_some() {
        return None;
    }
    command.push("--new-window".into());
    command.push(url.into());
    Some(command)
}

/// Open `url` in a new window of the person's default browser. False when that cannot be done this way (see
/// `new_window_command`) or the browser did not start; the caller then opens the address the desktop's usual way.
pub fn open_in_new_window(url: &str) -> bool {
    open(url, false)
}

/// `open_in_new_window` for a page shown in the Browser panel (see `new_window_command_for_page`).
pub fn open_page_in_new_window(url: &str) -> bool {
    open(url, true)
}

fn open(url: &str, page: bool) -> bool {
    let (config, data) = desktop_dirs();
    let desktops: Vec<String> =
        std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default().split(':').filter(|d| !d.is_empty()).map(str::to_ascii_lowercase).collect();
    let Some(command) = command_for(url, page, &config, &data, &desktops) else { return false };
    use std::process::{Command, Stdio};
    let child = Command::new(&command[0]).args(&command[1..]).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
    match child {
        Ok(mut child) => {
            // Collected when it ends (a running browser's starter ends at once), so none is left dead and uncollected.
            let _ = std::thread::Builder::new().name("ecto-browser-reap".into()).spawn(move || {
                let _ = child.wait();
            });
            true
        }
        Err(_) => false,
    }
}
