//! Folders and files, for the window's own file chooser: what a folder holds (folders first, then files, sorted),
//! what a typed path means, and which files a page's `accept` list lets through.
//!
//! The chooser draws what this returns and decides nothing about the files: a folder that cannot be read comes back
//! with its reason in plain words, a name that is not valid UTF-8 is listed but marked as one that cannot be chosen
//! (a chosen file travels to the page as text, and a name that does not survive that would name another file), and a
//! link that leads nowhere is listed as a file that cannot be chosen. Nothing here knows about Qt or the window.

use std::cmp::Ordering;
use std::io::ErrorKind;
use std::path::{Component, Path, PathBuf};
use std::time::UNIX_EPOCH;

/// What a listing is sorted by.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SortKey {
    Name,
    Size,
    Modified,
}

impl SortKey {
    /// "name", "size" or "modified"; anything else sorts by name.
    pub fn from_word(word: &str) -> SortKey {
        match word {
            "size" => SortKey::Size,
            "modified" => SortKey::Modified,
            _ => SortKey::Name,
        }
    }
}

/// What to leave out and how to order the rest.
#[derive(Clone, Debug)]
pub struct Options {
    pub sort: SortKey,
    pub descending: bool,
    /// Show the names that start with a dot.
    pub hidden: bool,
    /// Leave every file out (a chooser of folders).
    pub folders_only: bool,
    /// Globs (`*.png`) a file's name must match to be listed; empty lists every file. Folders are always listed.
    pub patterns: Vec<String>,
}

impl Default for Options {
    fn default() -> Options {
        Options { sort: SortKey::Name, descending: false, hidden: false, folders_only: false, patterns: Vec::new() }
    }
}

/// One thing in a folder.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    /// The name, as text. A name that is not valid UTF-8 has its bad bytes shown as U+FFFD and `usable` false.
    pub name: String,
    /// A folder, or a link that leads to one.
    pub folder: bool,
    /// The file's length in bytes (0 for a folder).
    pub size: u64,
    /// When it was last changed, in milliseconds since 1970, where the file system says.
    pub modified: Option<i64>,
    /// It is a symbolic link.
    pub link: bool,
    /// It can be chosen, or entered if a folder: false for a name that is not valid UTF-8 and for a link that leads nowhere.
    pub usable: bool,
}

/// What a folder holds, or why it could not be read.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Listing {
    pub path: PathBuf,
    pub entries: Vec<Entry>,
    /// Plain words for why the folder could not be read; `None` when it was.
    pub error: Option<String>,
}

/// The reason a folder could not be read, as a person would say it.
pub fn reason(error: &std::io::Error) -> String {
    match error.kind() {
        ErrorKind::PermissionDenied => "You do not have permission to open this folder.".into(),
        ErrorKind::NotFound => "This folder does not exist.".into(),
        ErrorKind::NotADirectory => "This is not a folder.".into(),
        _ => match error.raw_os_error() {
            // ELOOP: a chain of links that never ends.
            Some(40) => "This folder is a link that leads back to itself.".into(),
            _ => "This folder could not be read.".into(),
        },
    }
}

/// Everything in `path`, folders first and then files, each group sorted as asked.
pub fn list_folder(path: &Path, options: &Options) -> Listing {
    let mut listing = Listing { path: path.to_path_buf(), entries: Vec::new(), error: None };
    let reading = match std::fs::read_dir(path) {
        Ok(reading) => reading,
        Err(error) => {
            listing.error = Some(reason(&error));
            return listing;
        }
    };
    let lower: Vec<String> = options.patterns.iter().map(|p| p.to_lowercase()).collect();
    for found in reading {
        // An entry that cannot be read as it is listed (it went while the folder was read) is left out.
        let Ok(found) = found else { continue };
        let raw = found.file_name();
        let usable_name = raw.to_str().is_some();
        let name = raw.to_string_lossy().into_owned();
        if !options.hidden && name.starts_with('.') {
            continue;
        }
        // `metadata` follows a link; a link that leads nowhere has only its own.
        let link = found.file_type().is_ok_and(|t| t.is_symlink());
        let (meta, broken) = match std::fs::metadata(found.path()) {
            Ok(meta) => (meta, false),
            Err(_) => match found.metadata() {
                Ok(meta) => (meta, true),
                Err(_) => continue,
            },
        };
        let folder = !broken && meta.is_dir();
        if !folder && (options.folders_only || (!lower.is_empty() && !matches_any(&name, &lower))) {
            continue;
        }
        let modified = meta.modified().ok().and_then(|time| match time.duration_since(UNIX_EPOCH) {
            Ok(after) => i64::try_from(after.as_millis()).ok(),
            Err(before) => i64::try_from(before.duration().as_millis()).ok().map(|ms| -ms),
        });
        listing.entries.push(Entry {
            name,
            folder,
            size: if folder { 0 } else { meta.len() },
            modified,
            link,
            usable: usable_name && !broken,
        });
    }
    listing.entries.sort_by(|a, b| compare(a, b, options));
    listing
}

/// Folders before files; inside each group by the key (a folder has no size, so folders go by name then).
fn compare(a: &Entry, b: &Entry, options: &Options) -> Ordering {
    if a.folder != b.folder {
        return if a.folder { Ordering::Less } else { Ordering::Greater };
    }
    let by_name = || natural(&a.name, &b.name).then_with(|| a.name.cmp(&b.name));
    let key = if a.folder && options.sort == SortKey::Size { SortKey::Name } else { options.sort };
    let order = match key {
        SortKey::Name => by_name(),
        SortKey::Size => a.size.cmp(&b.size).then_with(by_name),
        // A file with no known time comes before every other.
        SortKey::Modified => a.modified.cmp(&b.modified).then_with(by_name),
    };
    if options.descending {
        order.reverse()
    } else {
        order
    }
}

/// Names in the order a person reads them: no regard for case, and the digits of a number as one number, so `file2`
/// comes before `file10`.
pub fn natural(a: &str, b: &str) -> Ordering {
    let (mut x, mut y) = (a.chars().peekable(), b.chars().peekable());
    loop {
        match (x.peek().copied(), y.peek().copied()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(p), Some(q)) if p.is_ascii_digit() && q.is_ascii_digit() => {
                let (mut m, mut n) = (String::new(), String::new());
                while let Some(&d) = x.peek().filter(|d| d.is_ascii_digit()) {
                    m.push(d);
                    x.next();
                }
                while let Some(&d) = y.peek().filter(|d| d.is_ascii_digit()) {
                    n.push(d);
                    y.next();
                }
                let (m, n) = (m.trim_start_matches('0'), n.trim_start_matches('0'));
                let order = m.len().cmp(&n.len()).then_with(|| m.cmp(n));
                if order != Ordering::Equal {
                    return order;
                }
            }
            (Some(p), Some(q)) => {
                let order = p.to_lowercase().cmp(q.to_lowercase());
                if order != Ordering::Equal {
                    return order;
                }
                x.next();
                y.next();
            }
        }
    }
}

/// Whether `name` matches one of the globs (already in lower case): `*` is any run of characters, `?` one.
fn matches_any(name: &str, lower_globs: &[String]) -> bool {
    let name: Vec<char> = name.to_lowercase().chars().collect();
    lower_globs.iter().any(|glob| glob_matches(&glob.chars().collect::<Vec<_>>(), &name))
}

fn glob_matches(glob: &[char], name: &[char]) -> bool {
    match glob.split_first() {
        None => name.is_empty(),
        Some(('*', rest)) => (0..=name.len()).any(|skip| glob_matches(rest, &name[skip..])),
        Some(('?', rest)) => !name.is_empty() && glob_matches(rest, &name[1..]),
        Some((c, rest)) => name.first() == Some(c) && glob_matches(rest, &name[1..]),
    }
}

/// What a path typed in the chooser's bar means: `~` is `home`, a path that is not absolute starts from `base`, and
/// `.` and `..` are taken out by their words (a link in the way is not followed, as in any file chooser's bar).
pub fn resolve(text: &str, base: &Path, home: &Path) -> PathBuf {
    let text = text.trim();
    let joined = if text.is_empty() {
        base.to_path_buf()
    } else if text == "~" {
        home.to_path_buf()
    } else if let Some(rest) = text.strip_prefix("~/") {
        home.join(rest)
    } else if Path::new(text).is_absolute() {
        PathBuf::from(text)
    } else {
        base.join(text)
    };
    let mut clean = PathBuf::new();
    for part in joined.components() {
        match part {
            Component::ParentDir => {
                // The parent of the root is the root.
                if clean.parent().is_some() {
                    clean.pop();
                }
            }
            Component::CurDir => {}
            other => clean.push(other.as_os_str()),
        }
    }
    if clean.as_os_str().is_empty() {
        clean.push("/");
    }
    clean
}

/// What a path is: "folder", "file" or "missing" (nothing there, or no way to tell).
pub fn kind_of(path: &Path) -> &'static str {
    match std::fs::metadata(path) {
        Ok(meta) if meta.is_dir() => "folder",
        Ok(_) => "file",
        Err(_) => "missing",
    }
}

/// The folder above, or `None` at the root.
pub fn parent_of(path: &Path) -> Option<PathBuf> {
    path.parent().map(Path::to_path_buf)
}

/// Which files a page's `accept` list lets through: a label for the chooser's drop-down and the globs behind it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Filter {
    pub label: String,
    pub patterns: Vec<String>,
}

/// What a page that says `accept="image/*,.pdf"` means. Each word is a type (`image/png`, or a family such as
/// `image/*`) or an ending (`.pdf`). `globs` is the desktop's own list of which names belong to which type
/// (shared-mime-info's `globs2` file: lines of `weight:type:glob[:flags]`), or `None` where the machine has none,
/// when a short list of the common types stands in. `None` comes back for a list that says nothing useful.
pub fn accept_filter(accept: &[String], globs: Option<&str>) -> Option<Filter> {
    let mut patterns: Vec<String> = Vec::new();
    // What each word is called in the drop-down: a family by its plural, an ending as it is, a type by its first ending.
    let mut parts: Vec<String> = Vec::new();
    let mut add = |pattern: String| {
        if !patterns.contains(&pattern) {
            patterns.push(pattern);
        }
    };
    for word in accept.iter().map(|w| w.trim().to_lowercase()).filter(|w| !w.is_empty()) {
        let mut found: Vec<String> = Vec::new();
        let mut name = None;
        if let Some(ending) = word.strip_prefix('.') {
            if !ending.is_empty() {
                found.push(format!("*.{ending}"));
                name = Some(format!(".{ending}"));
            }
        } else if let Some((family, rest)) = word.split_once('/') {
            // (A database that does not know the type, such as one that holds nothing, is as good as none.)
            found = globs.map(|text| from_database(text, family, rest)).unwrap_or_default();
            if found.is_empty() {
                found = from_fallback(family, rest);
            }
            name = if rest == "*" {
                Some(match family {
                    "image" => "Images".to_string(),
                    "video" => "Videos".to_string(),
                    "audio" => "Audio".to_string(),
                    "text" => "Text".to_string(),
                    other => format!("{other} files"),
                })
            } else {
                found.first().and_then(|g| g.strip_prefix('*')).map(str::to_string)
            };
        }
        if found.is_empty() {
            continue;
        }
        for glob in found {
            add(glob);
        }
        if let Some(name) = name.filter(|n| !parts.contains(n)) {
            parts.push(name);
        }
    }
    if patterns.is_empty() {
        return None;
    }
    let label = if parts.len() > 3 { format!("{} and {} more", parts[..3].join(", "), parts.len() - 3) } else { parts.join(", ") };
    Some(Filter { label, patterns })
}

/// The globs of one type (or of a whole family, `rest` being `*`) in shared-mime-info's `globs2` text.
fn from_database(text: &str, family: &str, rest: &str) -> Vec<String> {
    let mut found = Vec::new();
    for line in text.lines().filter(|l| !l.starts_with('#')) {
        let mut parts = line.split(':');
        let (Some(_weight), Some(kind), Some(glob)) = (parts.next(), parts.next(), parts.next()) else { continue };
        let Some((kind_family, kind_rest)) = kind.split_once('/') else { continue };
        if kind_family == family && (rest == "*" || kind_rest == rest) && !glob.is_empty() {
            found.push(glob.to_lowercase());
        }
    }
    found
}

/// The common types, for a machine with no `globs2`.
fn from_fallback(family: &str, rest: &str) -> Vec<String> {
    let endings: &[&str] = match (family, rest) {
        ("image", "*") => &["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "tif", "tiff", "ico", "avif", "heic"],
        ("video", "*") => &["mp4", "webm", "mkv", "mov", "avi", "ogv", "m4v"],
        ("audio", "*") => &["mp3", "wav", "ogg", "flac", "m4a", "opus", "aac"],
        ("text", "*") => &["txt", "md", "csv", "html", "htm", "css", "js", "json", "xml", "log"],
        ("image", "png") => &["png"],
        ("image", "jpeg") => &["jpg", "jpeg"],
        ("image", "gif") => &["gif"],
        ("image", "webp") => &["webp"],
        ("image", "svg+xml") => &["svg"],
        ("text", "plain") => &["txt"],
        ("text", "csv") => &["csv"],
        ("text", "html") => &["html", "htm"],
        ("application", "pdf") => &["pdf"],
        ("application", "json") => &["json"],
        ("application", "zip") => &["zip"],
        ("application", "xml") => &["xml"],
        _ => &[],
    };
    endings.iter().map(|e| format!("*.{e}")).collect()
}
