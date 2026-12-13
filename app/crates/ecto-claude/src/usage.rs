//! What Claude Code's own records on this machine say was used, and when.
//!
//! Claude Code keeps every session as a file of JSON lines under its `projects` folder, a subagent's in a folder
//! beside its session's. Each reply from a model is a line of type "assistant" whose `message.usage` counts the
//! tokens the reply took. Claude Code writes that line once for every part of the reply, with the same counts, and
//! copies earlier lines into the file of a session that was resumed, so a reply is counted once, by its message id
//! and its request id. That is the route the usage tools people run over these records take; the records are not a
//! documented format, so this reader needs an update when Anthropic changes them.
//!
//! Models are added together by weighing each reply's tokens at Anthropic's API prices (`PRICES`). The result is
//! a weight for sharing out a plan's own percent between days and models, never a bill.

use std::collections::{BTreeMap, HashMap};
use std::hash::{Hash, Hasher};
use std::io::{BufRead, BufReader, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

/// Use is kept in steps of this many seconds.
pub const STEP: i64 = 600;

/// Dollars for a million tokens, by a part of the model's id: tokens read, tokens written, tokens read from the
/// cache. The first row whose part the id holds is the model's, so a model's own row comes before its family's,
/// and a family's row stands for the members not named. From Anthropic's price list on November 3, 2026.
const PRICES: &[(&str, f64, f64, f64)] = &[
    ("fable-5-2", 8.0, 40.0, 0.20),
    ("mythos-5-2", 8.0, 40.0, 0.20),
    ("fable-5-1", 10.0, 50.0, 0.25),
    ("mythos-5-1", 10.0, 50.0, 0.25),
    ("fable", 10.0, 50.0, 1.0),
    ("mythos", 10.0, 50.0, 1.0),
    ("opus-5-5", 4.0, 20.0, 0.20),
    ("opus", 5.0, 25.0, 0.50),
    ("sonnet-5-5", 2.0, 10.0, 0.10),
    ("sonnet-5", 2.0, 10.0, 0.20),
    ("sonnet", 3.0, 15.0, 0.30),
    ("haiku-5-5", 0.10, 0.50, 0.01),
    ("haiku", 1.0, 5.0, 0.10),
];
/// Writing to the cache costs this many times a token read: kept five minutes, and kept an hour.
const WRITE_5M: f64 = 1.25;
const WRITE_1H: f64 = 2.0;

/// A model's prices. A model of no family named in `PRICES` is weighed at the dearest row, so a model newer
/// than this list is counted, and counted as the heavy use a new top model is.
fn prices(model: &str) -> (f64, f64, f64) {
    let model = model.to_ascii_lowercase();
    PRICES
        .iter()
        .find(|(part, ..)| model.contains(part))
        .or_else(|| PRICES.iter().max_by(|a, b| a.2.total_cmp(&b.2)))
        .map_or((0.0, 0.0, 0.0), |(_, read, written, cached)| (*read, *written, *cached))
}

/// How dear a model is: dollars for a million tokens written. It puts models in order, the dearest first.
pub fn rate(model: &str) -> f64 {
    prices(model).1
}

/// The weight of one reply: its tokens at the model's prices, in dollars.
pub fn weight(model: &str, usage: &serde_json::Value) -> f64 {
    let count = |value: Option<&serde_json::Value>| value.and_then(serde_json::Value::as_f64).unwrap_or(0.0).max(0.0);
    let (read, written, cached) = prices(model);
    // Tokens written to the cache are counted by how long they are kept; older records give one count for both.
    let (kept_5m, kept_1h) = match usage.get("cache_creation").filter(|kept| kept.is_object()) {
        Some(kept) => (count(kept.get("ephemeral_5m_input_tokens")), count(kept.get("ephemeral_1h_input_tokens"))),
        None => (count(usage.get("cache_creation_input_tokens")), 0.0),
    };
    (count(usage.get("input_tokens")) * read
        + count(usage.get("output_tokens")) * written
        + kept_5m * read * WRITE_5M
        + kept_1h * read * WRITE_1H
        + count(usage.get("cache_read_input_tokens")) * cached)
        / 1e6
}

/// A model's name for a person, from its id: "claude-fable-5-2" is "Fable 5.2", and "claude-3-5-sonnet-20241022"
/// is "Sonnet 3.5". The words of the id come first and its numbers after, without the date some ids end in.
pub fn name(model: &str) -> String {
    let mut words = Vec::new();
    let mut numbers = Vec::new();
    for part in model.split(['-', '.', ':', '/', '@']).filter(|part| !part.is_empty()) {
        let digits = part.chars().all(|c| c.is_ascii_digit());
        if digits && part.len() >= 8 {
            continue;
        }
        if digits {
            numbers.push(part.to_string());
        } else if !part.eq_ignore_ascii_case("claude") && !part.eq_ignore_ascii_case("anthropic") {
            let mut chars = part.chars();
            let first = chars.next().map(|c| c.to_uppercase().collect::<String>()).unwrap_or_default();
            words.push(first + chars.as_str());
        }
    }
    let mut out = words.join(" ");
    if !numbers.is_empty() {
        if !out.is_empty() {
            out.push(' ');
        }
        out.push_str(&numbers.join("."));
    }
    if out.is_empty() { model.to_string() } else { out }
}

/// Seconds since 1970 for a time as Claude Code writes it, "2026-11-14T12:04:49.040Z" (always in UTC).
pub fn seconds(stamp: &str) -> Option<i64> {
    let digits = |from: usize, to: usize| stamp.get(from..to)?.parse::<i64>().ok();
    let (year, month, day) = (digits(0, 4)?, digits(5, 7)?, digits(8, 10)?);
    let (hour, minute, second) = (digits(11, 13)?, digits(14, 16)?, digits(17, 19)?);
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) || hour > 23 || minute > 59 || second > 60 {
        return None;
    }
    // Days from the calendar date (Howard Hinnant's days_from_civil).
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let of_era = y.rem_euclid(400);
    let of_year = (153 * (if month > 2 { month - 3 } else { month + 9 }) + 2) / 5 + day - 1;
    let days = era * 146_097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719_468;
    Some(days * 86_400 + hour * 3600 + minute * 60 + second)
}

/// The folder Claude Code keeps its records in: `projects` in the folder `CLAUDE_CONFIG_DIR` names, or in
/// `.claude` in the person's home folder.
pub fn records_dir() -> Option<PathBuf> {
    let base = match std::env::var_os("CLAUDE_CONFIG_DIR").filter(|dir| !dir.is_empty()) {
        Some(dir) => PathBuf::from(dir),
        None => PathBuf::from(std::env::var_os("HOME")?).join(".claude"),
    };
    Some(base.join("projects"))
}

#[derive(serde::Deserialize)]
struct Line {
    #[serde(rename = "type")]
    kind: Option<String>,
    uuid: Option<String>,
    #[serde(rename = "requestId")]
    request: Option<String>,
    timestamp: Option<String>,
    message: Option<Message>,
}

#[derive(serde::Deserialize)]
struct Message {
    id: Option<String>,
    model: Option<String>,
    usage: Option<serde_json::Value>,
}

/// One reply as counted: the step it fell in, its model (a place in `Records::models`) and its weight.
#[derive(Clone, Copy)]
struct Counted {
    step: i64,
    model: u16,
    weight: f64,
}

/// The use the records hold, kept between readings so a reading takes only what was written since the last.
#[derive(Default)]
pub struct Records {
    /// How far into each file the last reading got, in bytes.
    read_to: HashMap<PathBuf, u64>,
    replies: HashMap<u64, Counted>,
    models: Vec<String>,
    spent: BTreeMap<(i64, u16), f64>,
}

impl Records {
    pub fn new() -> Self {
        Self::default()
    }

    /// Read what the records under `root` have gained since the last reading, and forget what is older than
    /// `since` (seconds since 1970). True when the use held changed.
    pub fn read(&mut self, root: &Path, since: i64) -> bool {
        let first = since.div_euclid(STEP) * STEP;
        let before = self.spent.len();
        self.replies.retain(|_, reply| reply.step >= first);
        self.spent.retain(|(step, _), _| *step >= first);
        let mut changed = self.spent.len() != before;
        let mut files = Vec::new();
        gather(root, since, 0, &mut files);
        self.read_to.retain(|path, _| files.iter().any(|(file, _)| file == path));
        for (path, length) in files {
            let from = self.read_to.get(&path).copied().filter(|at| *at <= length).unwrap_or(0);
            if from == length {
                continue;
            }
            if let Some(to) = self.read_file(&path, from, since) {
                changed |= to != from;
                self.read_to.insert(path, to);
            }
        }
        changed
    }

    /// Read one file from `from`, and give how far the whole lines went. A last line still being written is
    /// left for the next reading.
    fn read_file(&mut self, path: &Path, from: u64, since: i64) -> Option<u64> {
        let mut file = std::fs::File::open(path).ok()?;
        file.seek(SeekFrom::Start(from)).ok()?;
        let mut reader = BufReader::with_capacity(1 << 20, file);
        let mut line = Vec::new();
        let mut at = from;
        loop {
            line.clear();
            let took = reader.read_until(b'\n', &mut line).ok()?;
            if took == 0 || line.last() != Some(&b'\n') {
                return Some(at);
            }
            at += took as u64;
            // Most of a record is what was said and read, some of it very long; only replies carry counts.
            let Ok(text) = std::str::from_utf8(&line) else { continue };
            if text.contains("\"usage\"") && text.contains("\"assistant\"") {
                self.count(text, since);
            }
        }
    }

    fn count(&mut self, text: &str, since: i64) {
        let Ok(line) = serde_json::from_str::<Line>(text) else { return };
        if line.kind.as_deref() != Some("assistant") {
            return;
        }
        let Some(message) = line.message else { return };
        let (Some(model), Some(usage)) = (message.model, message.usage) else { return };
        let Some(at) = line.timestamp.as_deref().and_then(seconds).filter(|at| *at >= since) else { return };
        let weight = weight(&model, &usage);
        if weight <= 0.0 {
            return;
        }
        // A reply is told from the next by its message id and request id; one without a message id by its line.
        let mut hasher = std::collections::hash_map::DefaultHasher::new();
        match &message.id {
            Some(id) => (id, &line.request).hash(&mut hasher),
            None => ("line", &line.uuid, &line.timestamp).hash(&mut hasher),
        }
        let key = hasher.finish();
        let model = match self.models.iter().position(|known| *known == model) {
            Some(place) => place as u16,
            None => {
                self.models.push(model);
                (self.models.len() - 1) as u16
            }
        };
        let step = at.div_euclid(STEP) * STEP;
        match self.replies.get_mut(&key) {
            // Written again: the larger count stands (a reply's count can grow while it is still arriving).
            Some(counted) if weight > counted.weight => {
                *self.spent.entry((counted.step, counted.model)).or_default() += weight - counted.weight;
                counted.weight = weight;
            }
            Some(_) => {}
            None => {
                self.replies.insert(key, Counted { step, model, weight });
                *self.spent.entry((step, model)).or_default() += weight;
            }
        }
    }

    /// The use held, oldest first: the start of each step (seconds since 1970), the model's id, and the weight.
    pub fn spent(&self) -> impl Iterator<Item = (i64, &str, f64)> {
        self.spent.iter().map(|((step, model), weight)| (*step, self.models[*model as usize].as_str(), *weight))
    }
}

/// Every record file under `folder` written to since `since`, with its length.
fn gather(folder: &Path, since: i64, depth: u8, into: &mut Vec<(PathBuf, u64)>) {
    let Ok(entries) = std::fs::read_dir(folder) else { return };
    for entry in entries.flatten() {
        let path = entry.path();
        let Ok(meta) = entry.metadata() else { continue };
        if meta.is_dir() {
            // A project's folder, a session's, and its subagents'.
            if depth < 4 {
                gather(&path, since, depth + 1, into);
            }
        } else if path.extension().is_some_and(|ext| ext == "jsonl") {
            let written = meta.modified().ok().and_then(|at| at.duration_since(UNIX_EPOCH).ok()).map_or(i64::MAX, |d| d.as_secs() as i64);
            if written >= since {
                into.push((path, meta.len()));
            }
        }
    }
}
