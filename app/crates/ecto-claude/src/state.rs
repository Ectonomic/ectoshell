//! A session's state, worked out from what Claude Code's hooks say.

use crate::{register_request, Answer, Inner, REQUEST_WAIT};
use serde::Serialize;
use serde_json::{json, Value};
use std::time::{SystemTime, UNIX_EPOCH};

/// What a session is doing, in the mock's four words plus the two quiet states before them.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Status {
    /// No Claude Code has reported in this terminal.
    #[default]
    None,
    /// Claude Code is open and has not been given anything yet.
    Idle,
    Working,
    /// Claude Code is waiting on the person.
    Waiting,
    Done,
    Failed,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Task {
    pub id: String,
    pub subject: String,
    pub done: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Agent {
    pub id: String,
    /// The subagent's type, such as "Explore".
    pub kind: String,
    pub running: bool,
    /// What Claude asked it to do: the few words Claude gave the task, and the whole request.
    pub asked: String,
    pub prompt: String,
    /// When it started and stopped, in milliseconds since 1970 (0 while it runs).
    pub started_ms: u64,
    pub ended_ms: u64,
    /// The tools it has used, oldest first.
    pub steps: Vec<AgentStep>,
    /// Its last words when it stopped: its report to Claude.
    pub report: String,
    /// The file Claude Code keeps its turns in (see `story`), or empty where that is not known.
    pub transcript: String,
}

/// One tool a subagent used.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct AgentStep {
    pub tool: String,
    /// A few words for what the call does.
    pub what: String,
    pub done: bool,
}

/// How many of a subagent's steps are kept, and how many subagents.
pub const AGENT_STEPS_KEPT: usize = 300;
pub const AGENTS_KEPT: usize = 20;

/// A shell command Claude ran, as Claude gave it.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct ShellCommand {
    pub command: String,
    /// Claude's few words for what it does.
    pub description: String,
}

/// A message Claude sent to another of the person's Claude Code sessions (Claude Code's `SendMessage` tool).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct SentMessage {
    /// Who it is for, as Claude addressed it: the other session's name.
    pub to: String,
    pub text: String,
    pub at_ms: u64,
}

/// How many sent messages a session keeps.
pub const MESSAGES_KEPT: usize = 20;

/// A picture Claude read with its Read tool.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct PictureRead {
    pub path: String,
    /// When, in milliseconds since 1970.
    pub at_ms: u64,
}

/// File endings Claude Code's Read tool takes as pictures.
pub const PICTURE_ENDINGS: &[&str] = &["png", "jpg", "jpeg", "gif", "webp"];
/// How many of the latest pictures are remembered.
pub const PICTURES_KEPT: usize = 50;

/// How many of Claude's latest shell commands are remembered.
pub const COMMANDS_KEPT: usize = 40;

/// The kinds of thing Claude Code asks the person.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum RequestKind {
    /// May a tool run?
    #[default]
    Permission,
    /// One to four questions from Claude, each with choices.
    Question,
    /// A plan to approve before Claude leaves plan mode.
    Plan,
    /// A form, or an address to open, that an MCP server asks the person for in the middle of a tool call.
    Form,
}

/// What an MCP server asks the person for.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Form {
    /// The server's name, as the person's Claude Code knows it.
    pub server: String,
    /// The server's own words for what it needs and why.
    pub message: String,
    /// The fields to fill in. Empty when the server asks for an address to be opened instead.
    pub fields: Vec<crate::forms::Field>,
    /// The address the server asks the person to open in their browser, when that is what it asks.
    pub url: String,
    /// The site that address leads to, for the person to read before opening it.
    pub site: String,
    /// The site's name is written in a way that can pass for another.
    pub odd: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Choice {
    pub label: String,
    pub description: String,
}

/// One of Claude's questions.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Question {
    /// The question's full text. Its answer is filed under this text.
    pub question: String,
    /// A word or two naming it, for a row of chips when there are several.
    pub header: String,
    pub choices: Vec<Choice>,
    /// More than one choice may be picked.
    pub multi: bool,
}

/// Something Claude Code is asking the person, held open until [`crate::Hub::answer`] is called with its id.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Request {
    pub id: u64,
    pub kind: RequestKind,
    /// Claude's questions, for [`RequestKind::Question`].
    pub questions: Vec<Question>,
    /// The plan as Claude wrote it, in Markdown, for [`RequestKind::Plan`].
    pub plan: String,
    /// What the server asks for, for [`RequestKind::Form`].
    pub form: Option<Form>,
    /// The tool Claude wants to use, such as "Bash".
    pub tool: String,
    /// What it would do: the command for Bash, the file for an edit, otherwise the tool's input in short.
    pub what: String,
    /// Claude's own words for why, when it gave any.
    pub why: String,
    /// For an edit: the lines it would change, with their neighbors (see `changes::proposed`), no more than
    /// `MAX_REQUEST_LINES` of them, and how many more there are.
    pub lines: Vec<crate::diff::Line>,
    pub more_lines: u32,
    /// The rule Claude Code offers to remember, written as people read it (`Bash(npm test)`); empty when it
    /// offers none.
    pub rule: String,
    /// The same rule as Claude Code sent it, handed back unchanged when the person says to remember.
    #[serde(skip)]
    pub suggestion: Option<Value>,
    /// What the person may add to a yes, in words: each is one of the changes Claude Code offered with the
    /// request (remember a rule, allow a folder, change the mode). The answer names them by their place here.
    pub options: Vec<String>,
    /// Those changes as Claude Code sent them, in the same order, handed back unchanged when picked.
    #[serde(skip)]
    pub offered: Vec<Value>,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct SessionState {
    pub status: Status,
    /// When the status last changed, in milliseconds since 1970.
    pub since_ms: u64,
    /// Claude Code's own id for its session.
    pub session_id: String,
    /// The session's name in Claude Code, from its status line: the one the person gave it, else the title Claude
    /// Code wrote for it. Other sessions address their messages to this name. Empty until Claude Code has one.
    pub name: String,
    /// The messages Claude sent to other sessions lately, oldest first.
    pub sent: Vec<SentMessage>,
    /// The model's name as Claude Code shows it ("Opus 5.5"), from its status line. Empty until Claude Code has given one
    /// (the hook that says a session started carries the model's id, which is no name for a person).
    pub model: String,
    /// How hard the model was told to think ("high"), from the status line. Empty for a model with no such levels.
    pub effort: String,
    /// How full the context window is, in percent, when Claude Code has said.
    pub context_percent: Option<u8>,
    pub permission_mode: String,
    pub folder: String,
    /// The person's last prompt.
    pub prompt: String,
    /// What Claude is doing right now, in a few words.
    pub doing: String,
    pub tasks: Vec<Task>,
    pub agents: Vec<Agent>,
    /// Subagents Claude has asked for that have not reported in yet: their type, the task's few words, and the
    /// whole request, in the order asked.
    pub asked_agents: Vec<(String, String, String)>,
    /// The shell commands Claude ran lately, oldest first, from the main session and its subagents.
    pub commands: Vec<ShellCommand>,
    /// The pictures Claude read lately, oldest first.
    pub pictures: Vec<PictureRead>,
    pub request: Option<Request>,
    /// Counts up each time Claude calls one of Ectoshell's tools: time to fetch [`crate::Hub::take_calls`].
    pub calls: u64,
    /// Counts up each time an edit of a file finishes or a turn begins: time to fetch [`crate::Hub::changes`].
    pub edits: u64,
    /// Claude's last words when it stopped, or the error when it failed.
    pub last_message: String,
}

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

impl SessionState {
    fn set_status(&mut self, status: Status) {
        if self.status != status {
            self.status = status;
            self.since_ms = now_ms();
        }
    }
}

fn text(event: &Value, key: &str) -> String {
    event.get(key).and_then(Value::as_str).unwrap_or_default().to_string()
}

/// A few words for what a tool call does.
pub fn describe(tool: &str, input: &Value) -> String {
    let field = |key: &str| input.get(key).and_then(Value::as_str).map(str::to_string);
    let what = match tool {
        "Bash" => field("description").or_else(|| field("command")),
        "Read" | "Edit" | "Write" | "MultiEdit" | "NotebookEdit" => field("file_path").map(|path| {
            let name = path.rsplit('/').next().unwrap_or(&path).to_string();
            format!("{tool} {name}")
        }),
        "Grep" | "Glob" => field("pattern").map(|p| format!("{tool} {p}")),
        "WebFetch" => field("url"),
        "WebSearch" => field("query"),
        "Agent" | "Task" => field("description"),
        _ => None,
    };
    let what = what.unwrap_or_else(|| tool.to_string());
    let line = what.lines().next().unwrap_or_default();
    if line.chars().count() > 120 {
        format!("{}…", line.chars().take(119).collect::<String>())
    } else {
        line.to_string()
    }
}

/// How many of an edit's lines the card that asks is handed.
pub const MAX_REQUEST_LINES: usize = 80;

/// What a request would do, for the card: the command itself for Bash, the file for an edit.
fn request_what(tool: &str, input: &Value) -> String {
    let field = |key: &str| input.get(key).and_then(Value::as_str).map(str::to_string);
    match tool {
        "Bash" => field("command"),
        "Read" | "Edit" | "Write" | "MultiEdit" | "NotebookEdit" => field("file_path"),
        "WebFetch" => field("url"),
        _ => None,
    }
    .unwrap_or_else(|| {
        let short = serde_json::to_string(input).unwrap_or_default();
        if short.chars().count() > 400 {
            format!("{}…", short.chars().take(399).collect::<String>())
        } else {
            short
        }
    })
}

/// The first rule Claude Code offers to remember, as people read it and as it was sent.
fn suggested_rule(event: &Value) -> (String, Option<Value>) {
    let Some(entries) = event.get("permission_suggestions").and_then(Value::as_array) else { return (String::new(), None) };
    for entry in entries {
        if entry.get("type").and_then(Value::as_str) != Some("addRules") {
            continue;
        }
        let Some(rule) = entry.get("rules").and_then(Value::as_array).and_then(|rules| rules.first()) else { continue };
        let tool = rule.get("toolName").and_then(Value::as_str).unwrap_or_default();
        let shown = match rule.get("ruleContent").and_then(Value::as_str) {
            Some(content) if !content.is_empty() => format!("{tool}({content})"),
            _ => tool.to_string(),
        };
        return (shown, Some(entry.clone()));
    }
    (String::new(), None)
}

/// The changes Claude Code offers with a request for permission, each with the words a person reads for it. Only
/// the kinds that add to a yes are listed: remembering a rule that allows, allowing a folder, changing the mode.
fn offered_changes(event: &Value) -> (Vec<String>, Vec<Value>) {
    let mut words = Vec::new();
    let mut entries = Vec::new();
    for entry in event.get("permission_suggestions").and_then(Value::as_array).into_iter().flatten() {
        let place = match entry.get("destination").and_then(Value::as_str).unwrap_or_default() {
            "session" => " for this session",
            "userSettings" => " everywhere",
            _ => " from this project",
        };
        let label = match entry.get("type").and_then(Value::as_str).unwrap_or_default() {
            "addRules" if entry.get("behavior").and_then(Value::as_str) == Some("allow") => {
                let rules: Vec<String> = entry
                    .get("rules")
                    .and_then(Value::as_array)
                    .into_iter()
                    .flatten()
                    .map(|rule| {
                        let tool = rule.get("toolName").and_then(Value::as_str).unwrap_or_default();
                        match rule.get("ruleContent").and_then(Value::as_str) {
                            Some(content) if !content.is_empty() => format!("{tool}({content})"),
                            _ => tool.to_string(),
                        }
                    })
                    .collect();
                if rules.is_empty() {
                    continue;
                }
                format!("Don't ask again for {}", rules.join(", "))
            }
            "addDirectories" => {
                let folders: Vec<&str> = entry.get("directories").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).collect();
                if folders.is_empty() {
                    continue;
                }
                format!("Always allow access to {}{place}", folders.join(", "))
            }
            "setMode" => {
                let mode = match entry.get("mode").and_then(Value::as_str).unwrap_or_default() {
                    "acceptEdits" => "accept edits",
                    "auto" => "auto",
                    "plan" => "plan",
                    "dontAsk" => "don't ask",
                    "bypassPermissions" => "bypass permissions",
                    "default" | "manual" => "manual",
                    _ => continue,
                };
                format!("Switch to {mode} mode")
            }
            _ => continue,
        };
        words.push(label);
        entries.push(entry.clone());
    }
    (words, entries)
}

/// Take one hook event for a slot. Returns the JSON to answer Claude Code with: empty for a plain note, a
/// decision for a request the person answered.
///
/// `written` is the event as it was sent, for the one thing its parsed form loses: the order of a form's fields.
pub(crate) fn handle(inner: &Inner, slot: &str, event: &Value, written: &str) -> Value {
    let name = text(event, "hook_event_name");
    // Events from inside a subagent describe the subagent's work, not the session's own.
    let in_subagent = event.get("agent_id").is_some() && name != "SubagentStart" && name != "SubagentStop";

    match (name.as_str(), text(event, "tool_name").as_str()) {
        ("PermissionRequest", _) => return permission(inner, slot, event),
        ("PreToolUse", "AskUserQuestion") => return question(inner, slot, event),
        ("PreToolUse", "ExitPlanMode") => return plan(inner, slot, event),
        ("Elicitation", _) => return form(inner, slot, event, written),
        _ => {}
    }

    // Edits: keep the file's text before and after (see changes.rs). Done before the state changes, so that
    // whoever is told about the new count finds the log already up to date.
    let edited = crate::changes::edited_file(&text(event, "tool_name"), event.get("tool_input").unwrap_or(&Value::Null));
    let mut edit_done = false;
    {
        let mut edits = inner.edits.lock().unwrap();
        match (name.as_str(), &edited) {
            ("PreToolUse", Some(path)) => edits.entry(slot.to_string()).or_default().before(path),
            ("PostToolUse", Some(path)) => edit_done = edits.entry(slot.to_string()).or_default().after(path),
            // A shell command names no file: the folder is looked at before and after it (see changes.rs).
            ("PreToolUse", None) if text(event, "tool_name") == "Bash" => edits.entry(slot.to_string()).or_default().before_command(&text(event, "cwd")),
            ("PostToolUse" | "PostToolUseFailure", None) if text(event, "tool_name") == "Bash" => edit_done = edits.entry(slot.to_string()).or_default().after_command(),
            ("UserPromptSubmit", _) => {
                if let Some(log) = edits.get_mut(slot) {
                    log.new_turn();
                    edit_done = true;
                }
            }
            ("SessionEnd", _) => {
                edits.remove(slot);
            }
            _ => {}
        }
    }
    inner.update(slot, |state| {
        if edit_done {
            state.edits += 1;
        }
        let session_id = text(event, "session_id");
        if !session_id.is_empty() {
            state.session_id = session_id;
        }
        let mode = text(event, "permission_mode");
        if !mode.is_empty() {
            state.permission_mode = mode;
        }
        let folder = text(event, "cwd");
        if !folder.is_empty() {
            state.folder = folder;
        }
        if name == "PreToolUse" && text(event, "tool_name") == "Bash" {
            let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
            let command = text(&input, "command");
            if !command.is_empty() {
                state.commands.push(ShellCommand { command, description: text(&input, "description") });
                let extra = state.commands.len().saturating_sub(COMMANDS_KEPT);
                state.commands.drain(..extra);
            }
        }
        if name == "PostToolUse" && text(event, "tool_name") == "SendMessage" {
            let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
            let (to, words) = (text(&input, "to"), text(&input, "message"));
            if !to.is_empty() && !words.is_empty() {
                state.sent.push(SentMessage { to, text: words, at_ms: now_ms() });
                let extra = state.sent.len().saturating_sub(MESSAGES_KEPT);
                state.sent.drain(..extra);
            }
        }
        if name == "PostToolUse" && text(event, "tool_name") == "Read" {
            let path = text(event.get("tool_input").unwrap_or(&Value::Null), "file_path");
            let ending = path.rsplit('.').next().unwrap_or_default().to_ascii_lowercase();
            if path.contains('.') && PICTURE_ENDINGS.contains(&ending.as_str()) {
                state.pictures.retain(|p| p.path != path);
                state.pictures.push(PictureRead { path, at_ms: now_ms() });
                let extra = state.pictures.len().saturating_sub(PICTURES_KEPT);
                state.pictures.drain(..extra);
            }
        }
        match name.as_str() {
            "SessionStart" => {
                state.tasks.clear();
                state.agents.clear();
                state.request = None;
                state.doing.clear();
                state.set_status(Status::Idle);
            }
            "UserPromptSubmit" => {
                state.prompt = text(event, "prompt");
                state.doing.clear();
                state.last_message.clear();
                state.set_status(Status::Working);
            }
            "PreToolUse" | "PostToolUse" if in_subagent => {
                // A tool used inside a subagent: one of its steps.
                let id = text(event, "agent_id");
                let tool = text(event, "tool_name");
                if let Some(agent) = state.agents.iter_mut().find(|a| a.id == id) {
                    if name == "PreToolUse" {
                        let what = describe(&tool, event.get("tool_input").unwrap_or(&Value::Null));
                        agent.steps.push(AgentStep { tool, what, done: false });
                        let extra = agent.steps.len().saturating_sub(AGENT_STEPS_KEPT);
                        agent.steps.drain(..extra);
                    } else if let Some(step) = agent.steps.iter_mut().rev().find(|s| s.tool == tool && !s.done) {
                        step.done = true;
                    }
                }
            }
            "PreToolUse" if !in_subagent => {
                let tool = text(event, "tool_name");
                if tool == "Agent" || tool == "Task" {
                    // Claude is asking for a subagent; its own start arrives next and takes these words.
                    let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
                    state.asked_agents.push((text(&input, "subagent_type"), text(&input, "description"), text(&input, "prompt")));
                }
                state.doing = describe(&tool, event.get("tool_input").unwrap_or(&Value::Null));
                if state.request.is_none() {
                    state.set_status(Status::Working);
                }
            }
            "PostToolUse" if !in_subagent => {
                if state.request.is_none() && state.status == Status::Waiting {
                    state.set_status(Status::Working);
                }
            }
            "Notification" => {
                // Claude Code is asking in the terminal itself (a kind of question the hub holds no card for).
                if text(event, "notification_type") == "permission_prompt" && state.request.is_none() {
                    state.set_status(Status::Waiting);
                }
            }
            "Stop" => {
                state.last_message = text(event, "last_assistant_message");
                state.doing.clear();
                state.request = None;
                state.set_status(Status::Done);
            }
            "StopFailure" => {
                let details = text(event, "error_details");
                state.last_message = if details.is_empty() { text(event, "error") } else { details };
                state.doing.clear();
                state.request = None;
                state.set_status(Status::Failed);
            }
            "TaskCreated" => {
                let id = text(event, "task_id");
                if !state.tasks.iter().any(|t| t.id == id) {
                    state.tasks.push(Task { id, subject: text(event, "task_subject"), done: false });
                }
            }
            "TaskCompleted" => {
                let id = text(event, "task_id");
                match state.tasks.iter_mut().find(|t| t.id == id) {
                    Some(task) => task.done = true,
                    None => state.tasks.push(Task { id, subject: text(event, "task_subject"), done: true }),
                }
            }
            "SubagentStart" => {
                let (id, kind) = (text(event, "agent_id"), text(event, "agent_type"));
                // The words Claude asked with: the oldest request for this type, or the oldest of any.
                let at = state.asked_agents.iter().position(|(asked_kind, _, _)| *asked_kind == kind).or(if state.asked_agents.is_empty() { None } else { Some(0) });
                let (_, asked, prompt) = at.map(|at| state.asked_agents.remove(at)).unwrap_or_default();
                match state.agents.iter_mut().find(|a| a.id == id) {
                    // A subagent that is resumed runs again under its own id.
                    Some(agent) => {
                        agent.running = true;
                        agent.ended_ms = 0;
                    }
                    None => {
                        let transcript = crate::story::transcript_for(&text(event, "transcript_path"), &id).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
                        state.agents.push(Agent { id, kind, running: true, asked, prompt, started_ms: now_ms(), transcript, ..Agent::default() })
                    }
                }
                // The oldest finished ones are let go.
                while state.agents.len() > AGENTS_KEPT {
                    match state.agents.iter().position(|a| !a.running) {
                        Some(at) => drop(state.agents.remove(at)),
                        None => break,
                    }
                }
            }
            "SubagentStop" => {
                let id = text(event, "agent_id");
                if let Some(agent) = state.agents.iter_mut().find(|a| a.id == id) {
                    agent.running = false;
                    agent.ended_ms = now_ms();
                    agent.report = text(event, "last_assistant_message");
                    // Claude Code names the subagent's transcript itself once it stops.
                    let named = text(event, "agent_transcript_path");
                    if !named.is_empty() {
                        agent.transcript = named;
                    }
                    for step in agent.steps.iter_mut() {
                        step.done = true;
                    }
                }
            }
            "SessionEnd" => *state = SessionState::default(),
            _ => {}
        }
    });
    json!({})
}

/// What Claude Code hands its status line: the model with its effort, and how full the context window is. It arrives once when
/// a session opens, which is also how a Claude Code that has not been given anything yet is first heard from.
pub(crate) fn status_line(inner: &Inner, slot: &str, line: &Value) {
    let model = line.pointer("/model/display_name").and_then(Value::as_str).unwrap_or_default();
    let percent = line
        .pointer("/context_window/used_percentage")
        .and_then(Value::as_f64)
        .map(|p| p.round().clamp(0.0, 100.0) as u8);
    let session_id = text(line, "session_id");
    let session_name = text(line, "session_name");
    // The plan's limits come only once a session has had a reply. They are the account's, not this session's, so
    // the newest word from any session stands: a five-hour window, or that there is none.
    if let Some(rate_limits) = line.get("rate_limits").filter(|l| l.is_object()) {
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
        *inner.five_hour.lock().unwrap() = crate::limits::window(rate_limits, now);
    }
    let changed = {
        let mut sessions = inner.sessions.lock().unwrap();
        let state = sessions.entry(slot.to_string()).or_default();
        let before = (state.model.clone(), state.effort.clone(), state.context_percent, state.status, state.session_id.clone(), state.name.clone());
        if !session_name.is_empty() {
            state.name = session_name;
        }
        if !model.is_empty() {
            state.model = model.to_string();
            // (With a model that has no levels of effort the field is left out: the one before must not stay beside its name.)
            state.effort = line.pointer("/effort/level").and_then(Value::as_str).unwrap_or_default().to_string();
        }
        // Claude Code gives no percent early in a session and just after compacting; the last one stands.
        if percent.is_some() {
            state.context_percent = percent;
        }
        if !session_id.is_empty() {
            if state.session_id != session_id {
                state.context_percent = percent;
            }
            state.session_id = session_id;
        }
        if state.status == Status::None {
            state.set_status(Status::Idle);
        }
        before != (state.model.clone(), state.effort.clone(), state.context_percent, state.status, state.session_id.clone(), state.name.clone())
    };
    if changed {
        inner.changed(slot);
    }
}

/// A request for permission: show it, wait for the person, and answer Claude Code.
fn permission(inner: &Inner, slot: &str, event: &Value) -> Value {
    let tool = text(event, "tool_name");
    let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
    let (rule, suggestion) = suggested_rule(event);
    let (options, offered) = offered_changes(event);
    let (id, receiver) = register_request(inner, slot);
    let proposed = crate::changes::proposed(&tool, &input);
    let request = Request {
        id,
        kind: RequestKind::Permission,
        questions: Vec::new(),
        plan: String::new(),
        form: None,
        what: request_what(&tool, &input),
        why: input.get("description").and_then(Value::as_str).unwrap_or_default().to_string(),
        more_lines: proposed.len().saturating_sub(MAX_REQUEST_LINES) as u32,
        lines: proposed.into_iter().take(MAX_REQUEST_LINES).collect(),
        tool,
        rule,
        suggestion: suggestion.clone(),
        options,
        offered: offered.clone(),
    };
    let decision = match show_and_wait(inner, slot, request, id, receiver) {
        None | Some(Answer::Choices(_) | Answer::Form(_) | Answer::Cancel) => return json!({}),
        Some(Answer::Allow { remember }) => match (remember, suggestion) {
            (true, Some(entry)) => json!({ "behavior": "allow", "updatedPermissions": [entry] }),
            _ => json!({ "behavior": "allow" }),
        },
        // Yes, with the offered changes the person ticked.
        Some(Answer::AllowWith(picked)) => {
            let changes: Vec<Value> = picked.iter().filter_map(|&at| offered.get(at).cloned()).collect();
            if changes.is_empty() { json!({ "behavior": "allow" }) } else { json!({ "behavior": "allow", "updatedPermissions": changes }) }
        }
        Some(Answer::Deny { message }) if message.is_empty() => json!({ "behavior": "deny" }),
        Some(Answer::Deny { message }) => json!({ "behavior": "deny", "message": message }),
    };
    json!({ "hookSpecificOutput": { "hookEventName": "PermissionRequest", "decision": decision } })
}

/// Show a request in the slot's state and wait for the person. `None` when nobody answered in time, which hands
/// the question back to Claude Code's own drawing in the terminal.
fn show_and_wait(inner: &Inner, slot: &str, request: Request, id: u64, receiver: std::sync::mpsc::Receiver<Answer>) -> Option<Answer> {
    inner.update(slot, |state| {
        state.request = Some(request);
        state.set_status(Status::Waiting);
    });
    let answer = receiver.recv_timeout(REQUEST_WAIT).ok();
    inner.waiting.lock().unwrap().remove(&id);
    inner.update(slot, |state| {
        if state.request.as_ref().is_some_and(|r| r.id == id) {
            state.request = None;
            // Unanswered, the question goes back to Claude Code's own prompt, so it still waits on the person.
            if answer.is_some() {
                state.set_status(Status::Working);
            }
        }
    });
    answer
}

fn tool_decision(decision: &str, reason: Option<&str>, input: Option<Value>) -> Value {
    let mut output = json!({ "hookEventName": "PreToolUse", "permissionDecision": decision });
    if let Some(reason) = reason {
        output["permissionDecisionReason"] = json!(reason);
    }
    if let Some(input) = input {
        output["updatedInput"] = input;
    }
    json!({ "hookSpecificOutput": output })
}

/// Claude's questions (the `AskUserQuestion` tool): show them, and hand the answers back inside the tool's own
/// input, which is how Claude Code's documentation says a hook answers them.
fn question(inner: &Inner, slot: &str, event: &Value) -> Value {
    let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
    let questions: Vec<Question> = input
        .get("questions")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .map(|q| Question {
                    question: text(q, "question"),
                    header: text(q, "header"),
                    choices: q
                        .get("options")
                        .and_then(Value::as_array)
                        .map(|options| {
                            options.iter().map(|o| Choice { label: text(o, "label"), description: text(o, "description") }).collect()
                        })
                        .unwrap_or_default(),
                    multi: q.get("multiSelect").and_then(Value::as_bool).unwrap_or(false),
                })
                .collect()
        })
        .unwrap_or_default();
    if questions.is_empty() {
        return json!({});
    }
    let (id, receiver) = register_request(inner, slot);
    let request = Request { id, kind: RequestKind::Question, questions, tool: "AskUserQuestion".into(), ..Request::default() };
    match show_and_wait(inner, slot, request, id, receiver) {
        Some(Answer::Choices(answers)) => {
            let mut filled = input;
            let map: serde_json::Map<String, Value> = answers.into_iter().map(|(q, a)| (q, Value::String(a))).collect();
            filled["answers"] = Value::Object(map);
            tool_decision("allow", None, Some(filled))
        }
        Some(Answer::Deny { message }) => {
            let reason = if message.is_empty() { "The person chose not to answer these questions.".to_string() } else { message };
            tool_decision("deny", Some(&reason), None)
        }
        Some(Answer::Allow { .. } | Answer::AllowWith(_) | Answer::Form(_) | Answer::Cancel) | None => json!({}),
    }
}

/// A plan to approve (the `ExitPlanMode` tool).
fn plan(inner: &Inner, slot: &str, event: &Value) -> Value {
    let input = event.get("tool_input").cloned().unwrap_or(Value::Null);
    let (id, receiver) = register_request(inner, slot);
    let request = Request { id, kind: RequestKind::Plan, plan: text(&input, "plan"), tool: "ExitPlanMode".into(), ..Request::default() };
    match show_and_wait(inner, slot, request, id, receiver) {
        Some(Answer::Allow { .. }) => tool_decision("allow", None, Some(input)),
        Some(Answer::Deny { message }) => {
            let reason = if message.is_empty() { "The person wants you to keep planning.".to_string() } else { message };
            tool_decision("deny", Some(&reason), None)
        }
        Some(Answer::AllowWith(_)) => tool_decision("allow", None, Some(input)),
        Some(Answer::Choices(_) | Answer::Form(_) | Answer::Cancel) | None => json!({}),
    }
}

/// A form or an address an MCP server asks the person for (the `Elicitation` hook): show it, and answer for the
/// person so Claude Code draws no dialog of its own. Anything this cannot show in full is left to that dialog.
fn form(inner: &Inner, slot: &str, event: &Value, written: &str) -> Value {
    let mut asked = Form { server: text(event, "mcp_server_name"), message: text(event, "message"), ..Form::default() };
    if text(event, "mode") == "url" {
        asked.url = text(event, "url");
        match crate::forms::site(&asked.url) {
            Some((site, odd)) => (asked.site, asked.odd) = (site, odd),
            None => return json!({}),
        }
    } else {
        let order = crate::forms::written_order(written, &["requested_schema", "properties"]);
        match event.get("requested_schema").and_then(|schema| crate::forms::fields(schema, &order)) {
            Some(fields) => asked.fields = fields,
            None => return json!({}),
        }
    }
    let (id, receiver) = register_request(inner, slot);
    let request = Request { id, kind: RequestKind::Form, tool: asked.server.clone(), form: Some(asked), ..Request::default() };
    let output = |action: &str| json!({ "hookSpecificOutput": { "hookEventName": "Elicitation", "action": action } });
    match show_and_wait(inner, slot, request, id, receiver) {
        Some(Answer::Form(content)) => {
            let mut reply = output("accept");
            reply["hookSpecificOutput"]["content"] = content;
            reply
        }
        // For an address: the person chose to open it, and the window has opened it in their own browser.
        Some(Answer::Allow { .. } | Answer::AllowWith(_)) => output("accept"),
        Some(Answer::Deny { .. }) => output("decline"),
        Some(Answer::Cancel) => output("cancel"),
        Some(Answer::Choices(_)) | None => json!({}),
    }
}
