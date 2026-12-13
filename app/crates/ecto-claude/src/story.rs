//! A subagent's own account of its work: what it wrote between its tools and what each tool gave back, read from
//! the transcript Claude Code keeps for it.
//!
//! The hooks say which tools a subagent used; they do not carry what it wrote or what a tool returned. Claude
//! Code writes each subagent's turns to a file of its own as they happen, one JSON object a line, beside the
//! session's transcript: `<session>/subagents/agent-<id>.jsonl` (seen with Claude Code 2.1; `SubagentStop` names
//! the file itself as `agent_transcript_path`, which is used once it is known). The layout is Claude Code's own
//! and not a promise of its docs, so a file that is missing or reads as nothing leaves the view with what the
//! hooks said.

use serde::Serialize;
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

/// How many parts of a story are kept (the newest), and how much of one tool's result.
pub const PARTS_KEPT: usize = 400;
pub const RESULT_LINES: usize = 8;
pub const RESULT_CHARS: usize = 1200;

/// One part of the story, in order: words the subagent wrote, or a tool it used.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Part {
    /// "said" or "tool".
    pub kind: String,
    /// What it wrote (for "said").
    pub text: String,
    /// The tool's name and a few words for the call (for "tool").
    pub tool: String,
    pub what: String,
    /// Whether the tool has answered, the first lines of what it gave back, how many lines were left out, and
    /// whether it failed.
    pub done: bool,
    pub result: String,
    pub more_lines: usize,
    pub failed: bool,
}

/// Where Claude Code keeps a subagent's transcript, from the session's own transcript file and the subagent's
/// id. None when the id is not a plain name (it becomes part of a file's name).
pub fn transcript_for(session_transcript: &str, agent_id: &str) -> Option<PathBuf> {
    let plain = !agent_id.is_empty() && agent_id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_');
    let session = Path::new(session_transcript);
    if !plain || session.extension().and_then(|e| e.to_str()) != Some("jsonl") {
        return None;
    }
    Some(session.with_extension("").join("subagents").join(format!("agent-{agent_id}.jsonl")))
}

/// The first lines of a tool's result, and how many lines were left out.
fn clipped(whole: &str) -> (String, usize) {
    let whole = whole.trim_end();
    let lines: Vec<&str> = whole.lines().collect();
    let mut kept = lines.iter().take(RESULT_LINES).copied().collect::<Vec<_>>().join("\n");
    if kept.chars().count() > RESULT_CHARS {
        kept = kept.chars().take(RESULT_CHARS - 1).collect::<String>() + "…";
    }
    (kept, lines.len().saturating_sub(RESULT_LINES))
}

/// A tool result's words: Claude Code writes them as one string or as a list of blocks.
fn result_text(content: &Value) -> String {
    match content {
        Value::String(text) => text.clone(),
        Value::Array(blocks) => blocks
            .iter()
            .filter_map(|block| match block.get("type").and_then(Value::as_str) {
                Some("text") => block.get("text").and_then(Value::as_str).map(str::to_string),
                Some("image") => Some("(a picture)".to_string()),
                _ => None,
            })
            .collect::<Vec<_>>()
            .join("\n"),
        _ => String::new(),
    }
}

/// The story in a transcript's text. Lines that are not what they should be are passed over.
pub fn parse(transcript: &str) -> Vec<Part> {
    let mut parts: Vec<Part> = Vec::new();
    // Where each tool call is in the story, by the id its result names.
    let mut calls: HashMap<String, usize> = HashMap::new();
    for line in transcript.lines() {
        let Ok(entry) = serde_json::from_str::<Value>(line) else { continue };
        let Some(blocks) = entry.pointer("/message/content").and_then(Value::as_array) else { continue };
        match entry.get("type").and_then(Value::as_str) {
            Some("assistant") => {
                for block in blocks {
                    match block.get("type").and_then(Value::as_str) {
                        Some("text") => {
                            let text = block.get("text").and_then(Value::as_str).unwrap_or_default().trim();
                            if !text.is_empty() {
                                parts.push(Part { kind: "said".into(), text: text.to_string(), ..Part::default() });
                            }
                        }
                        Some("tool_use") => {
                            let tool = block.get("name").and_then(Value::as_str).unwrap_or_default().to_string();
                            let what = crate::state::describe(&tool, block.get("input").unwrap_or(&Value::Null));
                            if let Some(id) = block.get("id").and_then(Value::as_str) {
                                calls.insert(id.to_string(), parts.len());
                            }
                            parts.push(Part { kind: "tool".into(), tool, what, ..Part::default() });
                        }
                        _ => {}
                    }
                }
            }
            Some("user") => {
                for block in blocks.iter().filter(|b| b.get("type").and_then(Value::as_str) == Some("tool_result")) {
                    let Some(at) = block.get("tool_use_id").and_then(Value::as_str).and_then(|id| calls.get(id)) else { continue };
                    let (result, more_lines) = clipped(&result_text(block.get("content").unwrap_or(&Value::Null)));
                    let part = &mut parts[*at];
                    part.done = true;
                    part.result = result;
                    part.more_lines = more_lines;
                    part.failed = block.get("is_error").and_then(Value::as_bool).unwrap_or(false);
                }
            }
            _ => {}
        }
    }
    let over = parts.len().saturating_sub(PARTS_KEPT);
    parts.drain(..over);
    parts
}

/// The story in the file at `path`, as JSON (a list of parts). It is read again only when the file has grown
/// or changed, so asking once a second while a subagent runs costs a look at the file's size. "[]" when there is
/// no such file, or it is not a `.jsonl` file.
pub fn read_json(path: &str) -> String {
    static KEPT: OnceLock<Mutex<HashMap<PathBuf, (u64, std::time::SystemTime, String)>>> = OnceLock::new();
    let path = PathBuf::from(path);
    if path.extension().and_then(|e| e.to_str()) != Some("jsonl") {
        return "[]".into();
    }
    let Ok(meta) = std::fs::metadata(&path) else { return "[]".into() };
    let stamp = (meta.len(), meta.modified().unwrap_or(std::time::UNIX_EPOCH));
    let mut kept = KEPT.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner());
    if let Some((len, modified, json)) = kept.get(&path) {
        if (*len, *modified) == stamp {
            return json.clone();
        }
    }
    let json = std::fs::read_to_string(&path).map(|text| serde_json::to_string(&parse(&text)).unwrap_or_else(|_| "[]".into())).unwrap_or_else(|_| "[]".into());
    if kept.len() >= 16 {
        kept.clear();
    }
    kept.insert(path, (stamp.0, stamp.1, json.clone()));
    json
}
