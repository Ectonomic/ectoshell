//! The hub used from outside, the way Claude Code uses it: real HTTP posts to its port.

use ecto_claude::{launcher, Answer, Hub, RequestKind, Status, EVENTS};
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// Post one hook event; returns the status line's code and the body.
fn post_with(port: u16, token: &str, path: &str, body: &str) -> (u16, Value) {
    let mut stream = TcpStream::connect(("127.0.0.1", port)).unwrap();
    let request = format!(
        "POST {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nAuthorization: Bearer {token}\r\nContent-Length: {}\r\n\r\n{body}",
        body.len()
    );
    stream.write_all(request.as_bytes()).unwrap();
    let mut reply = String::new();
    stream.read_to_string(&mut reply).unwrap();
    let code = reply.split_whitespace().nth(1).unwrap().parse().unwrap();
    let text = reply.split("\r\n\r\n").nth(1).unwrap_or_default();
    (code, serde_json::from_str(text).unwrap_or(Value::Null))
}

fn post(hub: &Hub, slot: &str, event: Value) -> Value {
    let (code, body) = post_with(hub.port(), hub.token(), &format!("/hooks/{slot}"), &event.to_string());
    assert_eq!(code, 200, "the hub took the event");
    body
}

fn wait_until(what: &str, test: impl Fn() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while !test() {
        assert!(Instant::now() < deadline, "timed out waiting for {what}");
        std::thread::sleep(Duration::from_millis(5));
    }
}

#[test]
fn a_turn_is_followed_from_prompt_to_done() {
    let hub = Hub::start().unwrap();
    assert_eq!(hub.state("a").status, Status::None, "a terminal nothing has posted to has no Claude Code");

    post(&hub, "a", json!({"hook_event_name": "SessionStart", "session_id": "s1", "model": "claude-test", "cwd": "/work"}));
    let state = hub.state("a");
    // (The hook gives the model's id. The name a person is shown comes with the status line.)
    assert_eq!((state.status, state.model.as_str(), state.folder.as_str()), (Status::Idle, "", "/work"));

    post(&hub, "a", json!({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "prompt": "fix the build", "permission_mode": "acceptEdits"}));
    let state = hub.state("a");
    assert_eq!((state.status, state.prompt.as_str(), state.permission_mode.as_str()), (Status::Working, "fix the build", "acceptEdits"));

    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "cargo build", "description": "Build the project"}}));
    assert_eq!(hub.state("a").doing, "Build the project");
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Edit", "tool_input": {"file_path": "/work/src/main.rs"}}));
    assert_eq!(hub.state("a").doing, "Edit main.rs");

    post(&hub, "a", json!({"hook_event_name": "TaskCreated", "task_id": "t1", "task_subject": "Build"}));
    post(&hub, "a", json!({"hook_event_name": "TaskCreated", "task_id": "t2", "task_subject": "Test"}));
    post(&hub, "a", json!({"hook_event_name": "TaskCompleted", "task_id": "t1", "task_subject": "Build"}));
    let tasks = hub.state("a").tasks;
    assert_eq!(tasks.iter().map(|t| (t.subject.as_str(), t.done)).collect::<Vec<_>>(), [("Build", true), ("Test", false)]);

    post(&hub, "a", json!({"hook_event_name": "SubagentStart", "agent_id": "g1", "agent_type": "Explore"}));
    // What a subagent does is its own work, not the session's.
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "agent_id": "g1", "tool_name": "Grep", "tool_input": {"pattern": "x"}}));
    assert_eq!(hub.state("a").doing, "Edit main.rs");
    post(&hub, "a", json!({"hook_event_name": "SubagentStop", "agent_id": "g1", "agent_type": "Explore"}));
    let agents = hub.state("a").agents;
    assert_eq!((agents.len(), agents[0].kind.as_str(), agents[0].running), (1, "Explore", false));

    post(&hub, "a", json!({"hook_event_name": "Stop", "last_assistant_message": "The build passes."}));
    let state = hub.state("a");
    assert_eq!((state.status, state.last_message.as_str(), state.doing.as_str()), (Status::Done, "The build passes.", ""));

    post(&hub, "a", json!({"hook_event_name": "UserPromptSubmit", "prompt": "again"}));
    post(&hub, "a", json!({"hook_event_name": "StopFailure", "error": "rate_limit", "error_details": "429 Too Many Requests"}));
    let state = hub.state("a");
    assert_eq!((state.status, state.last_message.as_str()), (Status::Failed, "429 Too Many Requests"));

    post(&hub, "a", json!({"hook_event_name": "SessionEnd", "reason": "other"}));
    assert_eq!(hub.state("a").status, Status::None);
}

#[test]
fn two_terminals_are_kept_apart() {
    let hub = Hub::start().unwrap();
    post(&hub, "left", json!({"hook_event_name": "UserPromptSubmit", "prompt": "one"}));
    post(&hub, "right", json!({"hook_event_name": "Stop", "last_assistant_message": "two"}));
    assert_eq!((hub.state("left").status, hub.state("right").status), (Status::Working, Status::Done));
    hub.forget("left");
    assert_eq!(hub.state("left").status, Status::None);
    assert_eq!(hub.state("right").status, Status::Done);
}

fn permission_event() -> Value {
    json!({
        "hook_event_name": "PermissionRequest",
        "tool_name": "Bash",
        "tool_input": {"command": "git push origin main", "description": "Push the branch"},
        "permission_suggestions": [
            {"type": "addRules", "rules": [{"toolName": "Bash", "ruleContent": "git push origin main"}], "behavior": "allow", "destination": "localSettings"}
        ]
    })
}

/// Post a request for permission from another thread, as Claude Code does: the post stays open until answered.
fn ask(hub: &Hub, slot: &'static str) -> std::thread::JoinHandle<Value> {
    let hub = hub.clone();
    std::thread::spawn(move || post(&hub, slot, permission_event()))
}

#[test]
fn a_request_waits_for_the_person_and_carries_the_answer_back() {
    let hub = Hub::start().unwrap();
    post(&hub, "a", json!({"hook_event_name": "UserPromptSubmit", "prompt": "push it"}));

    let asking = ask(&hub, "a");
    wait_until("the request to show", || hub.state("a").request.is_some());
    let state = hub.state("a");
    let request = state.request.clone().unwrap();
    assert_eq!(state.status, Status::Waiting);
    assert_eq!((request.tool.as_str(), request.what.as_str(), request.why.as_str()), ("Bash", "git push origin main", "Push the branch"));
    assert_eq!(request.rule, "Bash(git push origin main)");
    assert!(!asking.is_finished(), "Claude Code is still waiting on the person");

    assert!(hub.answer(request.id, Answer::Allow { remember: true }));
    let reply = asking.join().unwrap();
    let decision = &reply["hookSpecificOutput"]["decision"];
    assert_eq!(reply["hookSpecificOutput"]["hookEventName"], "PermissionRequest");
    assert_eq!(decision["behavior"], "allow");
    assert_eq!(decision["updatedPermissions"][0]["rules"][0]["ruleContent"], "git push origin main", "the suggested rule goes back unchanged");
    let state = hub.state("a");
    assert_eq!((state.status, state.request), (Status::Working, None));
    assert!(!hub.answer(request.id, Answer::Allow { remember: false }), "a request is answered once");

    // Allowed once: no rule is added.
    let asking = ask(&hub, "a");
    wait_until("the second request", || hub.state("a").request.is_some());
    hub.answer(hub.state("a").request.unwrap().id, Answer::Allow { remember: false });
    let reply = asking.join().unwrap();
    assert_eq!(reply["hookSpecificOutput"]["decision"], json!({"behavior": "allow"}));

    // Denied, with the person's words for Claude.
    let asking = ask(&hub, "a");
    wait_until("the third request", || hub.state("a").request.is_some());
    hub.answer(hub.state("a").request.unwrap().id, Answer::Deny { message: "not on a Friday".into() });
    let reply = asking.join().unwrap();
    assert_eq!(reply["hookSpecificOutput"]["decision"], json!({"behavior": "deny", "message": "not on a Friday"}));
}

#[test]
fn a_post_without_the_token_changes_nothing() {
    let hub = Hub::start().unwrap();
    let event = json!({"hook_event_name": "UserPromptSubmit", "prompt": "spoofed"}).to_string();
    assert_eq!(post_with(hub.port(), "wrong", "/hooks/a", &event).0, 401);
    assert_eq!(post_with(hub.port(), "", "/hooks/a", &event).0, 401);
    assert_eq!(hub.state("a").status, Status::None);
    // The right token, but not a slot's address.
    assert_eq!(post_with(hub.port(), hub.token(), "/hooks/../etc", &event).0, 404);
    assert_eq!(post_with(hub.port(), hub.token(), "/other", &event).0, 404);
    assert_eq!(post_with(hub.port(), hub.token(), "/hooks/a", "not json").0, 400);
    assert_eq!(hub.state("a").status, Status::None);
}

#[test]
fn changes_are_announced() {
    let hub = Hub::start().unwrap();
    let seen = Arc::new(AtomicUsize::new(0));
    let count = Arc::clone(&seen);
    hub.on_change(move |slot| {
        assert_eq!(slot, "a");
        count.fetch_add(1, Ordering::SeqCst);
    });
    post(&hub, "a", json!({"hook_event_name": "UserPromptSubmit", "prompt": "x"}));
    post(&hub, "a", json!({"hook_event_name": "Stop"}));
    assert_eq!(seen.load(Ordering::SeqCst), 2);
}

#[test]
fn the_settings_name_every_event_and_never_the_token() {
    let hub = Hub::start().unwrap();
    let settings = hub.settings("slot-1");
    let text = settings.to_string();
    assert!(!text.contains(hub.token()), "the token must not be written into a settings file");
    for event in EVENTS {
        let handler = &settings["hooks"][event][0]["hooks"][0];
        assert_eq!(handler["type"], "http", "{event}");
        assert_eq!(handler["url"], format!("http://127.0.0.1:{}/hooks/slot-1", hub.port()), "{event}");
        assert_eq!(handler["allowedEnvVars"][0], "ECTOSHELL_TOKEN", "{event}");
    }
    assert_eq!(settings["hooks"].as_object().unwrap().len(), EVENTS.len());
}

#[test]
fn the_launcher_starts_the_real_claude_with_the_slots_settings() {
    let hub = Hub::start().unwrap();
    let dir = std::env::temp_dir().join(format!("ecto-claude-test-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    // A stand-in for the real claude, later on PATH: it prints what it was started with.
    let real = dir.join("real");
    std::fs::create_dir_all(&real).unwrap();
    std::fs::write(real.join("claude"), "#!/bin/sh\necho \"real claude: $*\"\n").unwrap();
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(real.join("claude"), std::fs::Permissions::from_mode(0o755)).unwrap();

    let env = launcher::prepare(&hub, "s1", &dir.join("slot"), None).unwrap();
    let value = |name: &str| env.iter().find(|(k, _)| k == name).map(|(_, v)| v.clone()).unwrap();
    let settings_path = value("ECTOSHELL_SETTINGS");
    let on_disk: Value = serde_json::from_str(&std::fs::read_to_string(&settings_path).unwrap()).unwrap();
    assert_eq!(on_disk, hub.settings("s1"));
    assert_eq!(std::fs::metadata(&settings_path).unwrap().permissions().mode() & 0o777, 0o600);
    assert_eq!(value("ECTOSHELL_TOKEN"), hub.token());

    let wrapper_dir = value("PATH").split(':').next().unwrap().to_string();
    let run = |settings: &str| {
        let output = std::process::Command::new("claude")
            .args(["--resume", "abc"])
            .env("PATH", format!("{wrapper_dir}:{}:/usr/bin:/bin", real.display()))
            .env("ECTOSHELL_SETTINGS", settings)
            .env("ECTOSHELL_MCP", value("ECTOSHELL_MCP"))
            .output()
            .unwrap();
        String::from_utf8_lossy(&output.stdout).trim().to_string()
    };
    let mcp_path = value("ECTOSHELL_MCP");
    let mcp: Value = serde_json::from_str(&std::fs::read_to_string(&mcp_path).unwrap()).unwrap();
    assert_eq!(mcp, hub.mcp_config("s1"));
    assert!(!std::fs::read_to_string(&mcp_path).unwrap().contains(hub.token()), "the token is not written into the file");
    assert_eq!(run(&settings_path), format!("real claude: --settings {settings_path} --mcp-config {mcp_path} --resume abc"));
    // Without a readable settings file the wrapper changes nothing.
    assert_eq!(run("/nonexistent"), "real claude: --resume abc");
    let _ = std::fs::remove_dir_all(&dir);
}

/// Post an event from another thread and hand back its reply once the person has answered.
fn asks(hub: &Hub, slot: &'static str, event: Value) -> std::thread::JoinHandle<Value> {
    let hub = hub.clone();
    std::thread::spawn(move || post(&hub, slot, event))
}

#[test]
fn claudes_questions_are_answered_inside_the_tools_own_input() {
    let hub = Hub::start().unwrap();
    let input = json!({"questions": [
        {"question": "Which cut of the reel?", "header": "Reel", "multiSelect": false,
         "options": [{"label": "15 seconds", "description": "The short one"}, {"label": "30 seconds", "description": "The full one"}]},
        {"question": "Which sounds?", "header": "Sound", "multiSelect": true,
         "options": [{"label": "Music", "description": ""}, {"label": "Voice", "description": ""}]}
    ]});
    let event = json!({"hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion", "tool_input": input});

    let asking = asks(&hub, "a", event.clone());
    wait_until("the questions to show", || hub.state("a").request.is_some());
    let state = hub.state("a");
    let request = state.request.unwrap();
    assert_eq!((state.status, request.kind), (Status::Waiting, RequestKind::Question));
    assert_eq!(request.questions.len(), 2);
    assert_eq!((request.questions[0].header.as_str(), request.questions[0].choices[1].label.as_str()), ("Reel", "30 seconds"));
    assert!(request.questions[1].multi && !request.questions[0].multi);

    hub.answer(request.id, Answer::Choices(vec![("Which cut of the reel?".into(), "15 seconds".into()), ("Which sounds?".into(), "Music, Voice".into())]));
    let reply = asking.join().unwrap();
    let output = &reply["hookSpecificOutput"];
    assert_eq!((output["hookEventName"].as_str(), output["permissionDecision"].as_str()), (Some("PreToolUse"), Some("allow")));
    assert_eq!(output["updatedInput"]["answers"], json!({"Which cut of the reel?": "15 seconds", "Which sounds?": "Music, Voice"}));
    assert_eq!(output["updatedInput"]["questions"], input["questions"], "the questions go back unchanged beside the answers");
    assert_eq!(hub.state("a").status, Status::Working);

    // Choosing not to answer tells Claude so.
    let asking = asks(&hub, "a", event);
    wait_until("the questions again", || hub.state("a").request.is_some());
    hub.answer(hub.state("a").request.unwrap().id, Answer::Deny { message: String::new() });
    let reply = asking.join().unwrap();
    assert_eq!(reply["hookSpecificOutput"]["permissionDecision"], "deny");
    assert!(reply["hookSpecificOutput"]["permissionDecisionReason"].as_str().unwrap().contains("not to answer"));
}

#[test]
fn a_plan_is_approved_or_sent_back() {
    let hub = Hub::start().unwrap();
    let input = json!({"plan": "## Ship the reel\n1. Cut it\n2. Press it", "planFilePath": "/tmp/plan.md"});
    let event = json!({"hook_event_name": "PreToolUse", "tool_name": "ExitPlanMode", "tool_input": input, "permission_mode": "plan"});

    let asking = asks(&hub, "a", event.clone());
    wait_until("the plan to show", || hub.state("a").request.is_some());
    let request = hub.state("a").request.unwrap();
    assert_eq!(request.kind, RequestKind::Plan);
    assert!(request.plan.starts_with("## Ship the reel"));
    hub.answer(request.id, Answer::Allow { remember: false });
    let reply = asking.join().unwrap();
    assert_eq!(reply["hookSpecificOutput"]["permissionDecision"], "allow");
    assert_eq!(reply["hookSpecificOutput"]["updatedInput"], input);

    let asking = asks(&hub, "a", event);
    wait_until("the plan again", || hub.state("a").request.is_some());
    hub.answer(hub.state("a").request.unwrap().id, Answer::Deny { message: "cut it to 10 seconds first".into() });
    let reply = asking.join().unwrap();
    assert_eq!(reply["hookSpecificOutput"]["permissionDecision"], "deny");
    assert_eq!(reply["hookSpecificOutput"]["permissionDecisionReason"], "cut it to 10 seconds first");
}

#[test]
fn an_ordinary_tool_is_not_held_up() {
    let hub = Hub::start().unwrap();
    let began = Instant::now();
    let reply = post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "ls"}}));
    assert_eq!(reply, json!({}));
    assert!(began.elapsed() < Duration::from_secs(1));
    assert!(hub.state("a").request.is_none());
}

#[test]
fn claudes_shell_commands_are_remembered_up_to_a_limit() {
    let hub = Hub::start().unwrap();
    for i in 0..ecto_claude::COMMANDS_KEPT + 3 {
        post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": format!("echo {i}"), "description": "Say a number"}}));
    }
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Read", "tool_input": {"file_path": "/x"}}));
    let commands = hub.state("a").commands;
    assert_eq!(commands.len(), ecto_claude::COMMANDS_KEPT);
    assert_eq!((commands[0].command.as_str(), commands[0].description.as_str()), ("echo 3", "Say a number"));
    assert_eq!(commands.last().unwrap().command, format!("echo {}", ecto_claude::COMMANDS_KEPT + 2));
}

#[test]
fn pictures_claude_reads_are_remembered_and_other_files_are_not() {
    let hub = Hub::start().unwrap();
    let read = |path: &str| post(&hub, "a", json!({"hook_event_name": "PostToolUse", "tool_name": "Read", "tool_input": {"file_path": path}, "tool_response": {}}));
    read("/work/review/reel-1.PNG");
    read("/work/src/main.rs");
    read("/work/review/reel-6.jpg");
    read("/work/review/reel-1.PNG");
    post(&hub, "a", json!({"hook_event_name": "PostToolUse", "tool_name": "Write", "tool_input": {"file_path": "/work/x.png"}, "tool_response": {}}));
    let paths: Vec<String> = hub.state("a").pictures.into_iter().map(|p| p.path).collect();
    assert_eq!(paths, ["/work/review/reel-6.jpg", "/work/review/reel-1.PNG"], "each picture once, the latest read last");
}

#[test]
fn a_subagents_task_steps_and_report_are_followed() {
    let hub = Hub::start().unwrap();
    post(&hub, "a", json!({"hook_event_name": "UserPromptSubmit", "prompt": "fix the label"}));
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "tool_name": "Agent", "tool_input": {"subagent_type": "Explore", "description": "Find where the label is styled", "prompt": "Find where the 15 s label is styled. Report the file and the line."}}));
    post(&hub, "a", json!({"hook_event_name": "SubagentStart", "agent_id": "g1", "agent_type": "Explore"}));
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Grep", "tool_input": {"pattern": "reel-play", "path": "site"}}));
    post(&hub, "a", json!({"hook_event_name": "PostToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Grep", "tool_input": {"pattern": "reel-play"}, "tool_response": {}}));
    post(&hub, "a", json!({"hook_event_name": "PreToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Read", "tool_input": {"file_path": "/work/site/site.css"}}));

    let state = hub.state("a");
    let agent = &state.agents[0];
    assert_eq!((agent.kind.as_str(), agent.asked.as_str(), agent.running), ("Explore", "Find where the label is styled", true));
    assert!(agent.prompt.starts_with("Find where the 15 s label") && agent.started_ms > 0 && agent.ended_ms == 0);
    let steps: Vec<(&str, bool)> = agent.steps.iter().map(|s| (s.tool.as_str(), s.done)).collect();
    assert_eq!(steps, [("Grep", true), ("Read", false)]);
    assert!(agent.steps[1].what.contains("site.css"), "a step says what it does: {}", agent.steps[1].what);
    assert!(!state.doing.contains("site.css"), "a subagent's tool is not what the session itself is doing");

    post(&hub, "a", json!({"hook_event_name": "SubagentStop", "agent_id": "g1", "agent_type": "Explore", "last_assistant_message": "site.css line 441 styles the label."}));
    let agent = &hub.state("a").agents[0];
    assert!(!agent.running && agent.ended_ms >= agent.started_ms && agent.steps.iter().all(|s| s.done));
    assert_eq!(agent.report, "site.css line 441 styles the label.");

    // A subagent whose asking was never seen still shows, by its type.
    post(&hub, "a", json!({"hook_event_name": "SubagentStart", "agent_id": "g2", "agent_type": "general-purpose"}));
    let state = hub.state("a");
    assert_eq!((state.agents.len(), state.agents[1].asked.as_str(), state.agents[1].kind.as_str()), (2, "", "general-purpose"));
}

#[test]
fn a_sessions_name_and_the_messages_it_sends_to_other_sessions_are_kept() {
    let hub = Hub::start().unwrap();
    let status = |line: Value| post_with(hub.port(), hub.token(), "/status/a", &line.to_string()).0;
    assert_eq!(status(json!({"session_id": "s1", "session_name": "Studio site", "model": {"display_name": "Opus"}})), 200);
    assert_eq!(hub.state("a").name, "Studio site");
    // A status line that carries no name leaves the last one standing.
    assert_eq!(status(json!({"session_id": "s1", "model": {"display_name": "Opus"}})), 200);
    assert_eq!(hub.state("a").name, "Studio site");

    let send = |input: Value| post(&hub, "a", json!({"hook_event_name": "PostToolUse", "tool_name": "SendMessage", "tool_input": input, "tool_response": {}}));
    send(json!({"to": "Harbor", "message": "The reel is cut to 15 seconds.\nYou can pull it now."}));
    // Asking to be told when another session goes idle sends no words, so it is not a message.
    send(json!({"to": "Harbor", "notify_when_idle": true}));
    let sent = hub.state("a").sent;
    assert_eq!(sent.len(), 1);
    assert_eq!((sent[0].to.as_str(), sent[0].text.as_str()), ("Harbor", "The reel is cut to 15 seconds.\nYou can pull it now."));
    assert!(sent[0].at_ms > 0);

    for n in 0..ecto_claude::MESSAGES_KEPT + 5 {
        send(json!({"to": "Mailroom", "message": format!("note {n}")}));
    }
    let sent = hub.state("a").sent;
    assert_eq!(sent.len(), ecto_claude::MESSAGES_KEPT, "only the latest are kept");
    assert_eq!(sent.last().unwrap().text, format!("note {}", ecto_claude::MESSAGES_KEPT + 4));
}
