//! Claude Code, heard from outside.
//!
//! Claude Code can post each thing that happens in a session (a prompt sent, a tool about to run, a question
//! that needs the person) to an HTTP address: its documented "hooks". A [`Hub`] is that address: a small listener
//! on this machine only. From what the hooks say it keeps the state of each session, and for the questions that
//! wait on the person it holds Claude Code's request open until the window hands back an answer.
//!
//! A session is told apart by its "slot": a name Ectoshell gives each terminal, carried in the address the hooks
//! post to. [`launcher`] writes the settings file and the small `claude` wrapper that point a terminal's Claude
//! Code at its slot, without touching the person's own Claude Code settings.

pub mod changes;
pub mod diff;
pub mod forms;
pub mod launcher;
pub mod limits;
pub mod mcp;
mod server;
mod state;
pub mod story;
pub mod usage;

pub use state::{Agent, AgentStep, Choice, Form, PictureRead, Question, Request, RequestKind, SentMessage, SessionState, ShellCommand, Status, Task, COMMANDS_KEPT, MESSAGES_KEPT, PICTURES_KEPT, PICTURE_ENDINGS};

use serde_json::{json, Value};
use std::collections::HashMap;
use std::io;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{channel, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

/// The person's answer to something Claude Code asked.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Answer {
    /// Yes: let the tool run, or approve the plan. `remember` also adds the rule Claude Code suggested for a
    /// permission, so the same thing is not asked again.
    Allow { remember: bool },
    /// No: do not run it, keep planning, or leave the question unanswered. `message` is passed to Claude as the
    /// reason, when the person wrote one.
    Deny { message: String },
    /// The answers to Claude's questions: each question's own text with the chosen label (several labels joined
    /// with commas, or the person's own words).
    Choices(Vec<(String, String)>),
    /// Yes to a permission, with some of the changes Claude Code offered beside it (see
    /// [`Request::options`]), named by their places in that list.
    AllowWith(Vec<usize>),
    /// A filled-in form: each field's name with its value, already checked against the form.
    Form(Value),
    /// The person closed the question without choosing anything.
    Cancel,
}

/// A tool Claude called through Ectoshell's MCP server, for the window to carry out.
#[derive(Clone, Debug, PartialEq)]
pub struct ToolCall {
    pub id: u64,
    pub tool: String,
    pub arguments: Value,
}

/// The window's answer to a tool call, in words for Claude.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ToolResult {
    Done(String),
    /// It could not be done; the words say why, so Claude can try another way.
    Failed(String),
}

type ChangeCallback = Box<dyn Fn(&str) + Send + Sync>;

pub(crate) struct Inner {
    pub(crate) port: u16,
    pub(crate) token: String,
    pub(crate) sessions: Mutex<HashMap<String, SessionState>>,
    /// Requests waiting on the person: the request's id, and where to send the answer.
    pub(crate) waiting: Mutex<HashMap<u64, (String, Sender<Answer>)>>,
    /// Each slot's edited files, before and after. Kept apart from the states, which are copied often.
    pub(crate) edits: Mutex<HashMap<String, changes::Log>>,
    /// Tool calls waiting on the window: where to send each answer, and each slot's calls not yet taken.
    pub(crate) calls: Mutex<HashMap<u64, (String, Sender<ToolResult>)>>,
    pub(crate) pending_calls: Mutex<HashMap<String, Vec<ToolCall>>>,
    pub(crate) next_request: AtomicU64,
    /// The account's five-hour limit, as the newest status line of any session gave it.
    pub(crate) five_hour: Mutex<Option<limits::Window>>,
    on_change: Mutex<Option<ChangeCallback>>,
}

impl Inner {
    pub(crate) fn changed(&self, slot: &str) {
        if let Some(callback) = self.on_change.lock().unwrap().as_ref() {
            callback(slot);
        }
    }

    /// Change a slot's state and tell whoever is listening.
    pub(crate) fn update(&self, slot: &str, change: impl FnOnce(&mut SessionState)) {
        {
            let mut sessions = self.sessions.lock().unwrap();
            change(sessions.entry(slot.to_string()).or_default());
        }
        self.changed(slot);
    }
}

/// The listener Claude Code's hooks post to, and the sessions' states.
#[derive(Clone)]
pub struct Hub {
    inner: Arc<Inner>,
}

/// How long a request for permission waits on the person before Claude Code is told nothing, which hands the
/// question back to Claude Code's own prompt in the terminal. Kept under the hooks' own limit of 600 seconds.
pub const REQUEST_WAIT: Duration = Duration::from_secs(570);

/// The name Claude sees the Browser panel's tools under.
pub const BROWSER_SERVER: &str = "ectoshell-browser";

/// The hook events the hub listens to. Each needs an entry in the settings file, so this list is the one place
/// both the settings and the tests take them from.
///
/// `SessionStart` is not here: Claude Code runs only command hooks for it, never HTTP ones, so a session is first
/// heard from at its first prompt.
pub const EVENTS: &[&str] = &[
    "UserPromptSubmit",
    "PreToolUse",
    "PostToolUse",
    // A tool call that failed: a shell command that ended badly may still have changed files (see changes.rs).
    "PostToolUseFailure",
    "PermissionRequest",
    "Notification",
    "Stop",
    "StopFailure",
    "TaskCreated",
    "TaskCompleted",
    "SubagentStart",
    "SubagentStop",
    "SessionEnd",
    "Elicitation",
];

/// The events that wait on the person, whose hooks are given the longest time Claude Code allows.
pub const WAITING_EVENTS: &[&str] = &["PermissionRequest", "PreToolUse", "Elicitation"];

impl Hub {
    /// Start listening on a free port of this machine's own address (127.0.0.1), which nothing off the machine
    /// can reach. Posts must also carry the hub's token.
    pub fn start() -> io::Result<Hub> {
        let (listener, port) = server::bind()?;
        let inner = Arc::new(Inner {
            port,
            token: server::new_token()?,
            sessions: Mutex::new(HashMap::new()),
            waiting: Mutex::new(HashMap::new()),
            edits: Mutex::new(HashMap::new()),
            calls: Mutex::new(HashMap::new()),
            pending_calls: Mutex::new(HashMap::new()),
            next_request: AtomicU64::new(1),
            five_hour: Mutex::new(None),
            on_change: Mutex::new(None),
        });
        server::serve(listener, Arc::clone(&inner))?;
        Ok(Hub { inner })
    }

    pub fn port(&self) -> u16 {
        self.inner.port
    }

    /// The secret every post must carry. It goes to a session through an environment variable, never on a
    /// command line or in a settings file.
    pub fn token(&self) -> &str {
        &self.inner.token
    }

    /// Call `callback` with a slot's name whenever that slot's state changes. It runs on the hub's threads.
    pub fn on_change(&self, callback: impl Fn(&str) + Send + Sync + 'static) {
        *self.inner.on_change.lock().unwrap() = Some(Box::new(callback));
    }

    /// A slot's state now. A slot nothing has posted to has the default state: no Claude Code.
    /// The account's five-hour limit, as the newest status line of any session here gave it. None for an account
    /// without one, and before any session has had a reply. See `limits::merged` for showing it.
    pub fn five_hour(&self) -> Option<limits::Window> {
        *self.inner.five_hour.lock().unwrap()
    }

    pub fn state(&self, slot: &str) -> SessionState {
        self.inner.sessions.lock().unwrap().get(slot).cloned().unwrap_or_default()
    }

    /// Hand the person's answer to the request with this id. Returns false when the request is no longer waiting
    /// (it was answered in the terminal, or timed out).
    pub fn answer(&self, request: u64, answer: Answer) -> bool {
        let Some((_, sender)) = self.inner.waiting.lock().unwrap().remove(&request) else { return false };
        sender.send(answer).is_ok()
    }

    /// Hand back a form the person filled in: `values` is an object, each field's name to what the person
    /// set. It is checked against the form first; when something is wrong nothing is sent, the request keeps
    /// waiting, and the problems come back for the window to show beside their fields. `Ok(false)` when the
    /// request is no longer waiting, or is not a form.
    pub fn answer_form(&self, request: u64, values: &Value) -> Result<bool, Vec<forms::Problem>> {
        let fields = {
            let sessions = self.inner.sessions.lock().unwrap();
            let form = sessions.values().filter_map(|s| s.request.as_ref()).find(|r| r.id == request).and_then(|r| r.form.as_ref());
            match form {
                Some(form) => form.fields.clone(),
                None => return Ok(false),
            }
        };
        let content = forms::filled(&fields, values)?;
        Ok(self.answer(request, Answer::Form(content)))
    }

    /// The files a slot's Claude Code changed, in this turn or in the whole session, with the lines before and
    /// after. [`SessionState::edits`] counts up each time there is something new to fetch.
    pub fn changes(&self, slot: &str, scope: changes::Scope) -> Vec<changes::FileChange> {
        self.inner.edits.lock().unwrap().get(slot).map(|log| log.changes(scope)).unwrap_or_default()
    }

    /// The tool calls a slot's Claude has made that the window has not taken yet. [`SessionState::calls`]
    /// counts up each time there is one. Each must be answered with [`Hub::finish_call`].
    pub fn take_calls(&self, slot: &str) -> Vec<ToolCall> {
        self.inner.pending_calls.lock().unwrap().remove(slot).unwrap_or_default()
    }

    /// Hand the window's answer to a tool call back to Claude. Returns false when the call no longer waits.
    pub fn finish_call(&self, call: u64, result: ToolResult) -> bool {
        let Some((_, sender)) = self.inner.calls.lock().unwrap().remove(&call) else { return false };
        sender.send(result).is_ok()
    }

    /// The MCP servers file that points a Claude Code at this hub's slot (the shape Claude Code's `--mcp-config`
    /// takes). The token is not in the text; Claude Code puts `ECTOSHELL_TOKEN` in when it connects.
    pub fn mcp_config(&self, slot: &str) -> Value {
        json!({ "mcpServers": { "ectoshell": {
            "type": "http",
            "url": format!("http://127.0.0.1:{}/mcp/{}", self.inner.port, slot),
            "headers": { "Authorization": "Bearer ${ECTOSHELL_TOKEN}" },
        } } })
    }

    /// The same file with a second server: the Playwright MCP server (`program`, the person's own install)
    /// connected to the Browser panel at `endpoint`, so Claude can drive the panel's page with the tools it
    /// already knows. The server is named [`BROWSER_SERVER`].
    pub fn mcp_config_with_browser(&self, slot: &str, program: &std::path::Path, endpoint: &str) -> Value {
        let mut config = self.mcp_config(slot);
        config["mcpServers"][BROWSER_SERVER] = json!({
            "type": "stdio",
            "command": program.display().to_string(),
            "args": ["--cdp-endpoint", endpoint],
        });
        config
    }

    /// Forget a slot: its terminal has closed. Anything waiting on the person in it is let go.
    pub fn forget(&self, slot: &str) {
        self.inner.pending_calls.lock().unwrap().remove(slot);
        self.inner.calls.lock().unwrap().retain(|_, (owner, _)| owner != slot);
        self.inner.edits.lock().unwrap().remove(slot);
        self.inner.sessions.lock().unwrap().remove(slot);
        self.inner.waiting.lock().unwrap().retain(|_, (owner, _)| owner != slot);
    }

    /// The settings that point a Claude Code at this hub's slot: one HTTP hook for each event in [`EVENTS`]. The
    /// token is not in the text; Claude Code reads it from the `ECTOSHELL_TOKEN` variable when it posts.
    pub fn settings(&self, slot: &str) -> Value {
        let url = format!("http://127.0.0.1:{}/hooks/{}", self.inner.port, slot);
        let handler = |timeout: u64| {
            json!({
                "type": "http",
                "url": url,
                "timeout": timeout,
                "headers": { "Authorization": "Bearer $ECTOSHELL_TOKEN" },
                "allowedEnvVars": ["ECTOSHELL_TOKEN"],
            })
        };
        let mut hooks = serde_json::Map::new();
        for event in EVENTS {
            // A request for permission waits on a person; everything else is a quick note. So does a tool about
            // to run, when the tool is one of Claude's questions or a plan to approve, and so does a form.
            let timeout = if WAITING_EVENTS.contains(event) { 600 } else { 5 };
            hooks.insert(event.to_string(), json!([{ "hooks": [handler(timeout)] }]));
        }
        json!({ "hooks": hooks })
    }

    /// The same settings with a status line command added: `helper` is the `ectoshell-statusline` program, which
    /// passes what Claude Code tells its status line (the model, how full the context window is) to this hub
    /// and then runs the person's own status line command.
    pub fn settings_with_status_line(&self, slot: &str, helper: &std::path::Path) -> Value {
        let mut settings = self.settings(slot);
        // The command runs in a shell, so the path is quoted for one.
        let quoted = format!("'{}'", helper.display().to_string().replace('\'', "'\\''"));
        settings["statusLine"] = json!({ "type": "command", "command": format!("{quoted} {} {slot}", self.inner.port) });
        settings
    }
}

pub(crate) fn register_request(inner: &Inner, slot: &str) -> (u64, std::sync::mpsc::Receiver<Answer>) {
    let id = inner.next_request.fetch_add(1, Ordering::Relaxed);
    let (sender, receiver) = channel();
    inner.waiting.lock().unwrap().insert(id, (slot.to_string(), sender));
    (id, receiver)
}
