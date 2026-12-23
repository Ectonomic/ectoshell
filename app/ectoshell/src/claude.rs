//! One terminal's Claude Code, as the window sees it. This only carries the `ecto-claude` crate's state to QML
//! and the person's answers back; the listening and the state are that crate's.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        /// Make one beside each terminal and give the terminal its `environment` before the terminal starts: that
        /// is what points a Claude Code started there at this object. `status` is one of none, idle, working,
        /// waiting, done, failed. `request_id` is 0 while nothing waits on the person. `request_kind` is
        /// permission, question, plan or form; `request_questions` is Claude's questions as JSON (a list of
        /// {question, header, choices: [{label, description}], multi}); `request_plan` is the plan in Markdown;
        /// `request_form` is what an MCP server asks for, as JSON ({server, message, fields, url, site, odd},
        /// see `ecto_claude::Form`).
        #[qobject]
        #[qml_element]
        #[qproperty(QString, environment)]
        #[qproperty(QString, status)]
        #[qproperty(f64, since)]
        #[qproperty(QString, prompt)]
        #[qproperty(QString, doing)]
        #[qproperty(i32, tasks_done)]
        #[qproperty(i32, tasks_total)]
        #[qproperty(QString, task)]
        #[qproperty(QString, tasks)]
        #[qproperty(i32, agents_running)]
        #[qproperty(QString, agents)]
        #[qproperty(i32, context)]
        #[qproperty(i32, request_id)]
        #[qproperty(QString, request_kind)]
        #[qproperty(QString, request_questions)]
        #[qproperty(QString, request_plan)]
        #[qproperty(QString, request_form)]
        #[qproperty(QString, request_tool)]
        #[qproperty(QString, request_what)]
        #[qproperty(QString, request_why)]
        #[qproperty(QString, request_lines)]
        #[qproperty(QString, page_pointer)]
        #[qproperty(QString, request_rule)]
        #[qproperty(QString, request_options)]
        #[qproperty(QString, last_message)]
        #[qproperty(QString, name)]
        #[qproperty(QString, sent)]
        #[qproperty(QString, commands)]
        #[qproperty(i32, edits)]
        #[qproperty(QString, pictures)]
        #[qproperty(QString, folder)]
        #[qproperty(QString, mode)]
        /// The model's name as Claude Code shows it, and its effort ("high"); empty while Claude Code has given none.
        #[qproperty(QString, model)]
        #[qproperty(QString, effort)]
        type ClaudeSession = super::ClaudeSessionRust;

        /// The person's answer to the request now showing. `remember` adds the rule Claude Code offered;
        /// `message` goes to Claude as the reason when the answer is no.
        #[qinvokable]
        fn answer(self: Pin<&mut ClaudeSession>, allow: bool, remember: bool, message: &QString);

        /// Yes to the permission now showing, with the offered changes the person ticked: `picked` is JSON, a list
        /// of places in `request_options` (itself JSON, a list of the words for each change Claude Code offers).
        #[qinvokable]
        fn answer_with(self: Pin<&mut ClaudeSession>, picked: &QString);

        /// Send back the form now showing. `values` is JSON: each field's name to what the person set. Returns
        /// what is wrong as JSON, a list of {name, problem}; an empty list means the form was sent.
        #[qinvokable]
        fn answer_form(self: Pin<&mut ClaudeSession>, values: &QString) -> QString;

        /// The person closed the request now showing without choosing anything.
        #[qinvokable]
        fn cancel(self: Pin<&mut ClaudeSession>);

        /// The plan's usage limits: JSON, a list of {name, value, resets, period, models, resetsAt}. Read from
        /// Claude Code's own `/usage` as often as `pace` says, with the five-hour limit as the status line of a
        /// session in this window last gave it. Empty until the first reading, and when Claude Code gives none.
        /// `five_hour_name` is what the five-hour limit goes by in that list, and `read_ms` when `/usage` was last
        /// read (milliseconds since 1970; 0 before the first reading). A limit's `period` is Claude Code's word
        /// for what it runs over ("week", "session"), its `models` the ones it counts ("" for all), and its
        /// `resetsAt` the moment it resets in seconds since 1970 where that is known (0 where only the words are).
        #[qobject]
        #[qml_element]
        #[qproperty(QString, readings)]
        #[qproperty(QString, five_hour_name)]
        #[qproperty(f64, read_ms)]
        type PlanLimits = super::PlanLimitsRust;

        /// What Claude Code's own records on this machine say was used over the last eight days (see
        /// `ecto_claude::usage`): JSON, {step, models: [{id, name, rate}], spent: [[seconds, model, weight], ...]}, oldest
        /// first. A model's `rate` is how dear it is (dollars for a million tokens written). `seconds` is the start of a step of `step` seconds, `model` a place in `models`, and `weight`
        /// the tokens used in it at API prices. Empty ("") until the first reading; read only while watched.
        #[qobject]
        #[qml_element]
        #[qproperty(QString, spent)]
        type PlanUsage = super::PlanUsageRust;

        /// Read the records now and once a minute after (true), or stop reading them (false).
        #[qinvokable]
        fn watch(self: &PlanUsage, on: bool);

        /// How often to read the limits, in seconds; 0 for never. Nothing is read until this has been said once,
        /// so limits switched off in the settings never start a Claude Code run.
        #[qinvokable]
        fn pace(self: &PlanLimits, seconds: i32);

        /// Claude called one of Ectoshell's tools (see `ecto_claude::mcp::TOOLS`). `arguments` is JSON. The window
        /// carries it out and answers with `finish_call`.
        #[qsignal]
        fn tool_called(self: Pin<&mut ClaudeSession>, id: i32, tool: QString, arguments: QString);

        /// The window's answer to a tool call, in words for Claude. `failed` says it could not be done.
        #[qinvokable]
        fn finish_call(self: &ClaudeSession, id: i32, text: &QString, failed: bool);

        /// The files Claude changed, with the lines before and after: JSON, a list of {path, added, removed,
        /// created, deleted, changed_ms, unreadable, more, lines: [{kind, old, new, text, mark_from, mark_to}]}.
        /// `scope` is "turn" or "session". Fetch it again whenever `edits` changes. A file's lines stop at 300;
        /// `more` counts the rest.
        #[qinvokable]
        fn changes(self: &ClaudeSession, scope: &QString) -> QString;

        /// A subagent's own account of its work, from the transcript Claude Code keeps for it (an agent's
        /// `transcript` in `agents`): JSON, a list of {kind ("said" or "tool"), text, tool, what, done, result,
        /// more_lines, failed}. "[]" where there is no transcript to read.
        #[qinvokable]
        fn agent_story(self: &ClaudeSession, transcript: &QString) -> QString;

        /// The pages of the browser that Claude's browser tools may see: this session's Browser tabs, by their
        /// `devToolsId`, as a JSON list. An empty list (the start) shows them no page. The browser holds the Chart
        /// panel's pages, the inspectors and the other sessions' tabs too, and each session has a relay of its own, so a
        /// session's tools never reach another page.
        #[qinvokable]
        fn show_pages(self: &ClaudeSession, dev_tools_ids: &QString);

        /// Claude's browser tools ask for something only the window can do with the Browser's tabs: JSON, {ask: "open",
        /// ticket, url}, {ask: "close", page, next} or {ask: "front", page} (see `ecto_cdp::Ask`; a page is named by its
        /// `devToolsId`). The window answers "open" with `tab_opened`.
        #[qsignal]
        fn tab_asked(self: Pin<&mut ClaudeSession>, ask: QString);

        /// The window made the tab that was asked for with this `ticket`, and has named its page in `show_pages`. An empty
        /// `dev_tools_id` says there is no tab, and `why` in words for Claude.
        #[qinvokable]
        fn tab_opened(self: &ClaudeSession, ticket: i32, dev_tools_id: &QString, why: &QString);

        /// The person's answers to Claude's questions: JSON, a list of [question, answer] pairs.
        #[qinvokable]
        fn answer_questions(self: Pin<&mut ClaudeSession>, answers: &QString);
    }

    impl cxx_qt::Threading for ClaudeSession {}
    impl cxx_qt::Initialize for ClaudeSession {}
    impl cxx_qt::Threading for PlanLimits {}
    impl cxx_qt::Initialize for PlanLimits {}
    impl cxx_qt::Threading for PlanUsage {}
    impl cxx_qt::Initialize for PlanUsage {}
}

use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use ecto_claude::{Answer, Hub, SessionState, Status};
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

type Listener = Box<dyn Fn() + Send + Sync>;

/// The app's one hub, and who to tell when a slot's state changes.
struct Shared {
    hub: Hub,
    listeners: Mutex<HashMap<String, Listener>>,
}

fn shared() -> Option<&'static Arc<Shared>> {
    static SHARED: OnceLock<Option<Arc<Shared>>> = OnceLock::new();
    SHARED
        .get_or_init(|| match Hub::start() {
            Ok(hub) => {
                let shared = Arc::new(Shared { hub, listeners: Mutex::new(HashMap::new()) });
                let for_changes = Arc::clone(&shared);
                shared.hub.on_change(move |slot| {
                    if let Some(listener) = for_changes.listeners.lock().unwrap().get(slot) {
                        listener();
                    }
                });
                Some(shared)
            }
            Err(e) => {
                eprintln!("ectoshell: could not listen for Claude Code ({e}); sessions will show no status");
                None
            }
        })
        .as_ref()
}

/// A name for one terminal that no other program can guess or collide with.
fn new_slot() -> String {
    use std::io::Read;
    let mut bytes = [0u8; 8];
    let random = std::fs::File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut bytes));
    if random.is_err() {
        bytes = (std::process::id() as u64 ^ std::time::SystemTime::now().elapsed().map_or(0, |d| d.as_nanos() as u64)).to_le_bytes();
    }
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Where this app's own files for its terminals go: a private folder that goes away with the login session.
pub(crate) fn runtime_dir() -> std::path::PathBuf {
    let base = std::env::var_os("XDG_RUNTIME_DIR").map(std::path::PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join(format!("ectoshell-{}", std::process::id()))
}

/// The folder an Ectoshell that ends normally leaves: none. Only this app's own folder is removed.
pub(crate) fn remove_runtime_dir() {
    let _ = std::fs::remove_dir_all(runtime_dir());
}

/// Remove the folders that Ectoshells which are gone left in the runtime folder (one that was killed never removes
/// its own). A folder is named `ectoshell-<pid>`; it is removed only when that process is not running, or is running
/// but is not an Ectoshell (a number used again by another program). A running Ectoshell's folder is never touched,
/// nor one whose process cannot be read. Returns how many were removed.
pub(crate) fn sweep_runtime_dirs() -> usize {
    let base = runtime_dir();
    let Some(base) = base.parent() else { return 0 };
    sweep_runtime_dirs_in(base, std::process::id(), ectoshell_running)
}

/// The sweep, with where to look, this app's own process and how to tell a running Ectoshell given (checks give their own).
fn sweep_runtime_dirs_in(base: &std::path::Path, own: u32, running: impl Fn(u32) -> Option<bool>) -> usize {
    let Ok(entries) = std::fs::read_dir(base) else { return 0 };
    let mut removed = 0;
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(pid) = name.to_str().and_then(|n| n.strip_prefix("ectoshell-")).filter(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit())).and_then(|n| n.parse::<u32>().ok()) else { continue };
        // (A link or a file of that name is not a folder this app made.)
        if pid == own || !entry.file_type().is_ok_and(|t| t.is_dir()) {
            continue;
        }
        if running(pid) == Some(false) && std::fs::remove_dir_all(entry.path()).is_ok() {
            removed += 1;
        }
    }
    removed
}

/// Whether a process is a running Ectoshell: Some(false) when no such process runs or it is another program, None when
/// it runs but cannot be read (it is then left alone). Told by the program the process runs (`/proc/<pid>/exe`, which
/// for a program replaced since it started ends in " (deleted)") or by the first word of its command line, either
/// being named as this program is; never by the short name a process can give itself.
fn ectoshell_running(pid: u32) -> Option<bool> {
    let process = std::path::PathBuf::from(format!("/proc/{pid}"));
    if !process.exists() {
        return Some(false);
    }
    let own = std::env::current_exe().ok().and_then(|p| p.file_name().map(|n| n.to_os_string()));
    let named = |path: &str| {
        let file = std::path::Path::new(path.strip_suffix(" (deleted)").unwrap_or(path)).file_name().map(|n| n.to_os_string());
        file.is_some() && (file.as_deref() == Some(std::ffi::OsStr::new("ectoshell")) || file == own)
    };
    let exe = std::fs::read_link(process.join("exe")).ok();
    if exe.as_ref().is_some_and(|e| named(&e.to_string_lossy())) {
        return Some(true);
    }
    let command = std::fs::read(process.join("cmdline")).unwrap_or_default();
    let first = command.split(|&b| b == 0).next().unwrap_or_default();
    if !first.is_empty() && named(&String::from_utf8_lossy(first)) {
        return Some(true);
    }
    // A process whose program and command line cannot be read (one that has ended and not yet been reaped) is left alone.
    if exe.is_none() && command.is_empty() {
        return None;
    }
    Some(false)
}

#[cfg(test)]
mod runtime_tests {
    use super::sweep_runtime_dirs_in;

    #[test]
    fn only_folders_of_ectoshells_that_are_gone_are_removed() {
        let base = std::env::temp_dir().join(format!("ectoshell-sweep-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&base);
        for name in ["ectoshell-10", "ectoshell-11", "ectoshell-12", "ectoshell-13", "ectoshell-check.x", "ectoshell-", "other-14"] {
            std::fs::create_dir_all(base.join(name).join("shell")).unwrap();
        }
        std::fs::write(base.join("ectoshell-15"), "a file").unwrap();
        // 10 is this app, 11 a running Ectoshell, 12 gone, 13 cannot be read, 15 gone but a file.
        let removed = sweep_runtime_dirs_in(&base, 10, |pid| match pid { 11 => Some(true), 13 => None, _ => Some(false) });
        let mut left: Vec<String> = std::fs::read_dir(&base).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        left.sort();
        let _ = std::fs::remove_dir_all(&base);
        assert_eq!(removed, 1);
        assert_eq!(left, ["ectoshell-", "ectoshell-10", "ectoshell-11", "ectoshell-13", "ectoshell-15", "ectoshell-check.x", "other-14"]);
    }
}

pub struct ClaudeSessionRust {
    environment: QString,
    status: QString,
    since: f64,
    prompt: QString,
    doing: QString,
    tasks_done: i32,
    tasks_total: i32,
    task: QString,
    tasks: QString,
    agents_running: i32,
    agents: QString,
    context: i32,
    request_id: i32,
    request_kind: QString,
    request_questions: QString,
    request_plan: QString,
    request_form: QString,
    request_tool: QString,
    request_what: QString,
    request_why: QString,
    /// For an edit: the lines it would change, as JSON, {lines: [{kind, old, new, text, mark_from, mark_to}],
    /// more} with `more` the number of lines left out.
    request_lines: QString,
    request_rule: QString,
    /// Where Claude's own pointer is on the Browser panel's page, from its browser tools' latest mouse command:
    /// JSON, {x, y, pressed, count} in the page's own pixels; empty until Claude's tools have used the mouse.
    page_pointer: QString,
    request_options: QString,
    last_message: QString,
    /// The session's name in Claude Code, and the messages it sent to other sessions: JSON, a list of
    /// {to, text, at_ms}.
    name: QString,
    sent: QString,
    commands: QString,
    edits: i32,
    pictures: QString,
    folder: QString,
    mode: QString,
    model: QString,
    effort: QString,
    slot: String,
    /// The pass-through between this session's Playwright and the Browser panel's Chromium, when it could be
    /// started. It shows the session's Browser tabs and no other page, and stops with the session.
    relay: Option<ecto_cdp::Relay>,
}

/// A relay for one session, on the port Chromium answers DevTools commands on.
fn start_relay() -> Option<ecto_cdp::Relay> {
    let port = crate::devtools_port()?;
    match ecto_cdp::Relay::start(port) {
        Ok(relay) => Some(relay),
        Err(e) => {
            eprintln!("ectoshell: could not start the Browser panel's relay ({e}); Claude will not be able to drive the panel");
            None
        }
    }
}

impl Default for ClaudeSessionRust {
    fn default() -> Self {
        Self {
            environment: QString::default(),
            status: QString::from("none"),
            since: 0.0,
            prompt: QString::default(),
            doing: QString::default(),
            tasks_done: 0,
            tasks_total: 0,
            task: QString::default(),
            tasks: QString::from("[]"),
            agents_running: 0,
            agents: QString::from("[]"),
            context: -1,
            request_id: 0,
            request_kind: QString::default(),
            request_questions: QString::default(),
            request_plan: QString::default(),
            request_form: QString::default(),
            request_tool: QString::default(),
            request_what: QString::default(),
            request_why: QString::default(),
            request_lines: QString::from("{\"lines\":[],\"more\":0}"),
            request_rule: QString::default(),
            page_pointer: QString::default(),
            request_options: QString::from("[]"),
            last_message: QString::default(),
            name: QString::default(),
            sent: QString::from("[]"),
            commands: QString::from("[]"),
            edits: 0,
            pictures: QString::from("[]"),
            folder: QString::default(),
            mode: QString::default(),
            effort: QString::default(),
            model: QString::default(),
            slot: new_slot(),
            relay: None,
        }
    }
}

impl Drop for ClaudeSessionRust {
    fn drop(&mut self) {
        if let Some(relay) = self.relay.take() {
            relay.stop();
        }
        if let Some(shared) = shared() {
            shared.listeners.lock().unwrap().remove(&self.slot);
            shared.hub.forget(&self.slot);
        }
    }
}

fn status_word(status: Status) -> &'static str {
    match status {
        Status::None => "none",
        Status::Idle => "idle",
        Status::Working => "working",
        Status::Waiting => "waiting",
        Status::Done => "done",
        Status::Failed => "failed",
    }
}

fn apply(mut session: Pin<&mut qobject::ClaudeSession>, state: SessionState) {
    let request = state.request.unwrap_or_default();
    session.as_mut().set_status(QString::from(status_word(state.status)));
    session.as_mut().set_since(state.since_ms as f64);
    session.as_mut().set_prompt(QString::from(&state.prompt));
    session.as_mut().set_doing(QString::from(&state.doing));
    session.as_mut().set_tasks_done(state.tasks.iter().filter(|t| t.done).count() as i32);
    session.as_mut().set_tasks_total(state.tasks.len() as i32);
    let current = state.tasks.iter().find(|t| !t.done).map(|t| t.subject.clone()).unwrap_or_default();
    session.as_mut().set_task(QString::from(&current));
    // Every task by name, for the session's hover card: JSON, a list of {id, subject, done}.
    let tasks = serde_json::to_string(&state.tasks).unwrap_or_else(|_| "[]".into());
    if session.tasks().to_string() != tasks {
        session.as_mut().set_tasks(QString::from(&tasks));
    }
    session.as_mut().set_agents_running(state.agents.iter().filter(|a| a.running).count() as i32);
    // The subagents with their steps and reports: JSON, a list in the crate's own field names.
    let agents = serde_json::to_string(&state.agents).unwrap_or_else(|_| "[]".into());
    if session.agents().to_string() != agents {
        session.as_mut().set_agents(QString::from(&agents));
    }
    let kind = match request.kind {
        ecto_claude::RequestKind::Permission => "permission",
        ecto_claude::RequestKind::Question => "question",
        ecto_claude::RequestKind::Plan => "plan",
        ecto_claude::RequestKind::Form => "form",
    };
    session.as_mut().set_request_kind(QString::from(kind));
    let questions = serde_json::to_string(&request.questions).unwrap_or_else(|_| "[]".into());
    session.as_mut().set_request_questions(QString::from(&questions));
    session.as_mut().set_request_plan(QString::from(&request.plan));
    let form = request.form.as_ref().and_then(|form| serde_json::to_string(form).ok()).unwrap_or_default();
    session.as_mut().set_request_form(QString::from(&form));
    session.as_mut().set_request_tool(QString::from(&request.tool));
    session.as_mut().set_request_what(QString::from(&request.what));
    session.as_mut().set_request_why(QString::from(&request.why));
    let lines = serde_json::json!({ "lines": request.lines, "more": request.more_lines }).to_string();
    if session.request_lines().to_string() != lines {
        session.as_mut().set_request_lines(QString::from(&lines));
    }
    session.as_mut().set_request_rule(QString::from(&request.rule));
    let options = serde_json::to_string(&request.options).unwrap_or_else(|_| "[]".into());
    session.as_mut().set_request_options(QString::from(&options));
    session.as_mut().set_last_message(QString::from(&state.last_message));
    session.as_mut().set_name(QString::from(&state.name));
    let sent = serde_json::to_string(&state.sent).unwrap_or_else(|_| "[]".into());
    if session.sent().to_string() != sent {
        session.as_mut().set_sent(QString::from(&sent));
    }
    session.as_mut().set_folder(QString::from(&state.folder));
    session.as_mut().set_edits(state.edits as i32);
    // The pictures Claude read: JSON, a list of {path, at_ms}.
    let pictures = serde_json::to_string(&state.pictures).unwrap_or_else(|_| "[]".into());
    if session.pictures().to_string() != pictures {
        session.as_mut().set_pictures(QString::from(&pictures));
    }
    // Claude's latest shell commands, which name the session's runs (see runs.rs).
    let commands = serde_json::to_string(&state.commands).unwrap_or_else(|_| "[]".into());
    if session.commands().to_string() != commands {
        session.as_mut().set_commands(QString::from(&commands));
    }
    session.as_mut().set_mode(QString::from(&state.permission_mode));
    session.as_mut().set_model(QString::from(&state.model));
    session.as_mut().set_effort(QString::from(&state.effort));
    session.as_mut().set_context(state.context_percent.map(i32::from).unwrap_or(-1));
    // Last, so that whoever watches the id finds the rest of the request already in place.
    session.as_mut().set_request_id(request.id as i32);
    // Tool calls Claude made since the last look: hand each to the window.
    if let Some(shared) = shared() {
        let slot = session.as_ref().rust().slot.clone();
        for call in shared.hub.take_calls(&slot) {
            session.as_mut().tool_called(call.id as i32, QString::from(&call.tool), QString::from(&call.arguments.to_string()));
        }
    }
}

impl cxx_qt::Initialize for qobject::ClaudeSession {
    fn initialize(mut self: Pin<&mut Self>) {
        let Some(shared) = shared() else { return };
        let slot = self.as_ref().rust().slot.clone();
        // The status line program is built beside this one and ships beside it.
        let helper = std::env::current_exe().ok().and_then(|exe| Some(exe.parent()?.join("ectoshell-statusline"))).filter(|p| p.is_file());
        if helper.is_none() {
            eprintln!("ectoshell: ectoshell-statusline was not found beside the app; the model and the context will not be shown");
        }
        // Claude drives the Browser panel with the Playwright MCP server, when the person has it installed.
        let browser_tools = ecto_claude::launcher::find_browser_tools();
        let relay = start_relay();
        if let Some(relay) = &relay {
            // Claude's pointer on the page: each mouse command its browser tools send is told to the window.
            let qt_thread = self.qt_thread();
            relay.watch_pointer(move |pointer| {
                let text = serde_json::json!({ "page": pointer.page, "x": pointer.x, "y": pointer.y, "pressed": pointer.pressed, "count": pointer.count }).to_string();
                let _ = qt_thread.queue(move |session| session.set_page_pointer(QString::from(&text)));
            });
            // A tab to open, to close or to bring forward: the window has the tabs.
            let qt_thread = self.qt_thread();
            relay.watch_asks(move |ask| {
                let text = match ask {
                    ecto_cdp::Ask::Open { ticket, url } => serde_json::json!({ "ask": "open", "ticket": ticket, "url": url }),
                    ecto_cdp::Ask::Close { page, next } => serde_json::json!({ "ask": "close", "page": page, "next": next }),
                    ecto_cdp::Ask::Front { page } => serde_json::json!({ "ask": "front", "page": page }),
                }
                .to_string();
                let _ = qt_thread.queue(move |session| session.tab_asked(QString::from(&text)));
            });
        }
        let endpoint = relay.as_ref().map(|relay| relay.endpoint());
        self.as_mut().rust_mut().relay = relay;
        let browser = browser_tools.as_deref().zip(endpoint.as_deref());
        match ecto_claude::launcher::prepare_with_browser(&shared.hub, &slot, &runtime_dir(), helper.as_deref(), browser) {
            Ok(mut env) => {
                // Where a DevTools client finds the Browser panel, for the person's own tools and for checks.
                if let Some(endpoint) = &endpoint {
                    env.push(("ECTOSHELL_BROWSER".to_string(), endpoint.clone()));
                }
                let lines: Vec<String> = env.into_iter().map(|(name, value)| format!("{name}={value}")).collect();
                self.as_mut().set_environment(QString::from(&lines.join("\n")));
            }
            Err(e) => eprintln!("ectoshell: could not prepare Claude Code's settings for a terminal ({e})"),
        }
        let qt_thread = self.qt_thread();
        let hub = shared.hub.clone();
        let for_listener = slot.clone();
        shared.listeners.lock().unwrap().insert(
            slot,
            Box::new(move || {
                let state = hub.state(&for_listener);
                let _ = qt_thread.queue(move |session| apply(session, state));
            }),
        );
    }
}

impl qobject::ClaudeSession {
    pub fn answer(self: Pin<&mut Self>, allow: bool, remember: bool, message: &QString) {
        let id = *self.request_id();
        let Some(shared) = shared() else { return };
        if id > 0 {
            let answer = if allow { Answer::Allow { remember } } else { Answer::Deny { message: message.to_string() } };
            shared.hub.answer(id as u64, answer);
        }
    }

    pub fn answer_with(self: Pin<&mut Self>, picked: &QString) {
        let id = *self.request_id();
        let Some(shared) = shared() else { return };
        let picked: Vec<usize> = serde_json::from_str(&picked.to_string()).unwrap_or_default();
        if id > 0 {
            shared.hub.answer(id as u64, Answer::AllowWith(picked));
        }
    }

    pub fn answer_form(self: Pin<&mut Self>, values: &QString) -> QString {
        let id = *self.request_id();
        let Some(shared) = shared() else { return QString::from("[]") };
        let values: serde_json::Value = serde_json::from_str(&values.to_string()).unwrap_or_default();
        match shared.hub.answer_form(id.max(0) as u64, &values) {
            Ok(_) => QString::from("[]"),
            Err(problems) => QString::from(&serde_json::to_string(&problems).unwrap_or_else(|_| "[]".into())),
        }
    }

    pub fn cancel(self: Pin<&mut Self>) {
        let id = *self.request_id();
        let Some(shared) = shared() else { return };
        if id > 0 {
            shared.hub.answer(id as u64, Answer::Cancel);
        }
    }

    pub fn finish_call(&self, id: i32, text: &QString, failed: bool) {
        let Some(shared) = shared() else { return };
        let text = text.to_string();
        let result = if failed { ecto_claude::ToolResult::Failed(text) } else { ecto_claude::ToolResult::Done(text) };
        shared.hub.finish_call(id as u64, result);
    }

    pub fn agent_story(&self, transcript: &QString) -> QString {
        QString::from(&ecto_claude::story::read_json(&transcript.to_string()))
    }

    pub fn changes(&self, scope: &QString) -> QString {
        const SHOWN_LINES: usize = 300;
        let Some(shared) = shared() else { return QString::from("[]") };
        let scope = if scope.to_string() == "session" { ecto_claude::changes::Scope::Session } else { ecto_claude::changes::Scope::Turn };
        let list: Vec<serde_json::Value> = shared
            .hub
            .changes(&self.rust().slot, scope)
            .into_iter()
            .map(|mut file| {
                let more = file.lines.len().saturating_sub(SHOWN_LINES);
                file.lines.truncate(SHOWN_LINES);
                let mut value = serde_json::to_value(&file).unwrap_or_default();
                value["more"] = serde_json::json!(more);
                value
            })
            .collect();
        QString::from(&serde_json::Value::Array(list).to_string())
    }

    pub fn show_pages(&self, dev_tools_ids: &QString) {
        let pages: Vec<String> = serde_json::from_str(&dev_tools_ids.to_string()).unwrap_or_default();
        if let Some(relay) = &self.rust().relay {
            relay.show_only(&pages.iter().map(String::as_str).collect::<Vec<_>>());
        }
    }

    pub fn tab_opened(&self, ticket: i32, dev_tools_id: &QString, why: &QString) {
        let (page, why) = (dev_tools_id.to_string(), why.to_string());
        if let Some(relay) = &self.rust().relay {
            relay.opened(ticket as u64, if page.is_empty() { Err(&why) } else { Ok(&page) });
        }
    }

    pub fn answer_questions(self: Pin<&mut Self>, answers: &QString) {
        let id = *self.request_id();
        let Some(shared) = shared() else { return };
        let pairs: Vec<(String, String)> = serde_json::from_str(&answers.to_string()).unwrap_or_default();
        if id > 0 && !pairs.is_empty() {
            shared.hub.answer(id as u64, Answer::Choices(pairs));
        }
    }
}

pub struct PlanLimitsRust {
    readings: QString,
    five_hour_name: QString,
    read_ms: f64,
    /// Seconds between readings: -1 until the window has said, 0 for never.
    pace: Arc<std::sync::atomic::AtomicI32>,
}

impl Default for PlanLimitsRust {
    fn default() -> Self {
        Self { readings: QString::from("[]"), five_hour_name: QString::from(ecto_claude::limits::FIVE_HOUR), read_ms: 0.0, pace: Arc::new(std::sync::atomic::AtomicI32::new(-1)) }
    }
}

impl qobject::PlanLimits {
    pub fn pace(&self, seconds: i32) {
        self.rust().pace.store(seconds.max(0), std::sync::atomic::Ordering::Relaxed);
    }
}

impl cxx_qt::Initialize for qobject::PlanLimits {
    fn initialize(self: Pin<&mut Self>) {
        // A check (a run with a list of steps) reads no usage: every reading starts a Claude Code run on the
        // person's plan. A check that wants readings names a stand-in program in `ECTO_LIMITS_PROGRAM`. The
        // five-hour limit a session's status line gives costs no run, and is always heard.
        let program = match (std::env::var("ECTO_LIMITS_PROGRAM"), std::env::var_os("ECTO_SCRIPT")) {
            (Ok(program), _) => Some(program),
            (Err(_), Some(_)) => None,
            (Err(_), None) => Some("claude".to_string()),
        };
        let qt_thread = self.qt_thread();
        let pace = Arc::clone(&self.rust().pace);
        std::thread::Builder::new()
            .name("plan-limits".into())
            .spawn(move || {
                use std::sync::atomic::Ordering;
                use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
                let now = || SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
                let mut usage = Vec::new();
                let mut usage_at = 0;
                // The pace the usage was last read at, and when: a new pace reads at once and counts from then.
                let mut read_with: Option<(i32, Instant)> = None;
                let mut published = String::from("[]");
                loop {
                    // Not before the window has said how often, and not at all while the limits are switched
                    // off; switched back on, they are read at once.
                    let every = pace.load(Ordering::Relaxed);
                    match &program {
                        Some(program) if every > 0 => {
                            if read_with.is_none_or(|(with, at)| with != every || at.elapsed().as_secs() >= every as u64) {
                                // Each reading starts a short Claude Code run of its own, so it is taken rarely.
                                usage = ecto_claude::limits::read(program).unwrap_or_default();
                                usage_at = now();
                                read_with = Some((every, Instant::now()));
                                let read_ms = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0.0, |d| d.as_millis() as f64);
                                if qt_thread.queue(move |mut object| object.as_mut().set_read_ms(read_ms)).is_err() {
                                    break;
                                }
                            }
                        }
                        _ => read_with = None,
                    }
                    let five_hour = shared().and_then(|shared| shared.hub.five_hour());
                    let list: Vec<serde_json::Value> = ecto_claude::limits::merged(&usage, usage_at, five_hour, now())
                        .iter()
                        .map(|l| serde_json::json!({ "name": l.name, "value": l.percent, "resets": l.resets, "period": l.period, "models": l.models, "resetsAt": l.resets_at }))
                        .collect();
                    let text = serde_json::Value::Array(list).to_string();
                    if text != published {
                        published.clone_from(&text);
                        if qt_thread.queue(move |mut object| object.as_mut().set_readings(QString::from(&text))).is_err() {
                            break;
                        }
                    }
                    // Short steps, so a change in the settings and a session's newest status line are heard.
                    std::thread::sleep(Duration::from_millis(300));
                }
            })
            .expect("could not start the limits thread");
    }
}

pub struct PlanUsageRust {
    spent: QString,
    watched: Arc<std::sync::atomic::AtomicBool>,
}

impl Default for PlanUsageRust {
    fn default() -> Self {
        Self { spent: QString::default(), watched: Arc::new(std::sync::atomic::AtomicBool::new(false)) }
    }
}

impl qobject::PlanUsage {
    pub fn watch(&self, on: bool) {
        self.rust().watched.store(on, std::sync::atomic::Ordering::Relaxed);
    }
}

impl cxx_qt::Initialize for qobject::PlanUsage {
    fn initialize(self: Pin<&mut Self>) {
        // A check (a run with a list of steps) reads none of the person's records. A check that wants use to
        // draw names a folder of records of its own in `ECTO_USAGE_RECORDS`.
        let root = match (std::env::var_os("ECTO_USAGE_RECORDS"), std::env::var_os("ECTO_SCRIPT")) {
            (Some(folder), _) => Some(std::path::PathBuf::from(folder)),
            (None, Some(_)) => None,
            (None, None) => ecto_claude::usage::records_dir(),
        };
        let Some(root) = root else { return };
        let qt_thread = self.qt_thread();
        let watched = Arc::clone(&self.rust().watched);
        std::thread::Builder::new()
            .name("plan-usage".into())
            .spawn(move || {
                use std::sync::atomic::Ordering;
                use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
                // Eight days: a week's limit, and the day before it for a week that has just begun.
                const KEPT: i64 = 8 * 86_400;
                let mut records = ecto_claude::usage::Records::new();
                let mut read_at: Option<Instant> = None;
                let mut published = String::new();
                loop {
                    if !watched.load(Ordering::Relaxed) {
                        // Nothing is looking: the next look reads at once.
                        read_at = None;
                    } else if read_at.is_none_or(|at| at.elapsed() >= Duration::from_secs(60)) {
                        let now = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
                        records.read(&root, now - KEPT);
                        read_at = Some(Instant::now());
                        let mut models: Vec<&str> = Vec::new();
                        let mut spent = Vec::new();
                        for (step, model, weight) in records.spent() {
                            let place = models.iter().position(|known| *known == model).unwrap_or_else(|| {
                                models.push(model);
                                models.len() - 1
                            });
                            spent.push(serde_json::json!([step, place, weight]));
                        }
                        let models: Vec<serde_json::Value> = models.iter().map(|id| serde_json::json!({ "id": id, "name": ecto_claude::usage::name(id), "rate": ecto_claude::usage::rate(id) })).collect();
                        let text = serde_json::json!({ "step": ecto_claude::usage::STEP, "models": models, "spent": spent }).to_string();
                        if text != published {
                            published.clone_from(&text);
                            if qt_thread.queue(move |mut object| object.as_mut().set_spent(QString::from(&text))).is_err() {
                                break;
                            }
                        }
                    }
                    std::thread::sleep(Duration::from_millis(300));
                }
            })
            .expect("could not start the usage thread");
    }
}
