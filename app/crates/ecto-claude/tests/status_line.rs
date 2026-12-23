//! Claude Code's status line, passed on by the `ectoshell-statusline` program: the real program is run the way
//! Claude Code runs a status line command (the session's JSON on its input, its output shown to the person).

use ecto_claude::{launcher, Hub, Status};
use serde_json::{json, Value};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const HELPER: &str = env!("CARGO_BIN_EXE_ectoshell-statusline");

fn fresh_dir(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("ecto-statusline-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// Run the status line command from a slot's settings file, as Claude Code would: in a shell, with `input`.
fn run_status_line(env: &[(String, String)], home: &Path, input: &Value) -> String {
    let value = |name: &str| env.iter().find(|(k, _)| k == name).map(|(_, v)| v.clone()).unwrap();
    let settings: Value = serde_json::from_str(&std::fs::read_to_string(value("ECTOSHELL_SETTINGS")).unwrap()).unwrap();
    let command = settings["statusLine"]["command"].as_str().expect("the settings carry a status line command");
    assert_eq!(settings["statusLine"]["type"], "command");
    let mut child = Command::new("sh")
        .arg("-c")
        .arg(command)
        .env("ECTOSHELL_TOKEN", value("ECTOSHELL_TOKEN"))
        .env("HOME", home)
        .env_remove("CLAUDE_CONFIG_DIR")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(input.to_string().as_bytes()).unwrap();
    let output = child.wait_with_output().unwrap();
    String::from_utf8_lossy(&output.stdout).into_owned()
}

#[test]
fn the_model_and_the_context_reach_the_hub_and_a_new_session_shows_as_idle() {
    let hub = Hub::start().unwrap();
    // A folder with a space and a quote in its name: the command is run by a shell.
    let dir = fresh_dir("it's a slot");
    let env = launcher::prepare(&hub, "s1", &dir, Some(Path::new(HELPER))).unwrap();
    let home = fresh_dir("home-empty");

    let shown = run_status_line(&env, &home, &json!({"session_id": "abc", "model": {"id": "claude-x", "display_name": "Opus"}, "context_window": {"used_percentage": null}}));
    assert_eq!(shown, "", "with no status line of the person's own, nothing is shown");
    let state = hub.state("s1");
    assert_eq!((state.status, state.model.as_str(), state.context_percent), (Status::Idle, "Opus", None));

    run_status_line(&env, &home, &json!({"session_id": "abc", "model": {"display_name": "Opus"}, "context_window": {"used_percentage": 83.6}}));
    assert_eq!(hub.state("s1").context_percent, Some(84));
    // Just after compacting Claude Code gives no percent; the last one stands.
    run_status_line(&env, &home, &json!({"session_id": "abc", "model": {"display_name": "Opus"}, "context_window": {"used_percentage": null}}));
    assert_eq!(hub.state("s1").context_percent, Some(84));
    // Another session in the same terminal starts from nothing.
    run_status_line(&env, &home, &json!({"session_id": "def", "model": {"display_name": "Sonnet"}, "context_window": {}}));
    let state = hub.state("s1");
    assert_eq!((state.model.as_str(), state.context_percent), ("Sonnet", None));
}

#[test]
fn the_effort_comes_with_the_model_and_goes_with_it() {
    let hub = Hub::start().unwrap();
    let env = launcher::prepare(&hub, "s1", &fresh_dir("effort"), Some(Path::new(HELPER))).unwrap();
    let home = fresh_dir("home-effort");
    let said = |input: Value| {
        run_status_line(&env, &home, &input);
        let state = hub.state("s1");
        (state.model, state.effort)
    };
    let names = |model: &str, effort: &str| (model.to_string(), effort.to_string());
    assert_eq!(said(json!({"session_id": "abc", "model": {"display_name": "Cedar 9"}, "effort": {"level": "medium"}})), names("Cedar 9", "medium"));
    assert_eq!(said(json!({"session_id": "abc", "model": {"display_name": "Cedar 9"}, "effort": {"level": "high"}})), names("Cedar 9", "high"));
    // A model with no levels of effort: Claude Code leaves the field out.
    assert_eq!(said(json!({"session_id": "abc", "model": {"display_name": "Moss 2"}})), names("Moss 2", ""));
    // A status line that names no model says nothing of either.
    assert_eq!(said(json!({"session_id": "abc"})), names("Moss 2", ""));
}

#[test]
fn the_accounts_five_hour_limit_reaches_the_hub_from_any_session_and_the_newest_word_stands() {
    let hub = Hub::start().unwrap();
    let home = fresh_dir("home-limits");
    let one = launcher::prepare(&hub, "s1", &fresh_dir("limits-one"), Some(Path::new(HELPER))).unwrap();
    let two = launcher::prepare(&hub, "s2", &fresh_dir("limits-two"), Some(Path::new(HELPER))).unwrap();
    let line = |rate_limits: Value| json!({"session_id": "abc", "model": {"display_name": "Opus"}, "rate_limits": rate_limits});

    // Before a session's first reply the status line says nothing of limits.
    run_status_line(&one, &home, &json!({"session_id": "abc", "model": {"display_name": "Opus"}}));
    assert_eq!(hub.five_hour(), None);
    run_status_line(&one, &home, &line(json!({"five_hour": {"used_percentage": 23.5, "resets_at": 4102444800u64}, "seven_day": {"used_percentage": 41.2, "resets_at": 4102444800u64}})));
    assert_eq!(hub.five_hour().map(|w| (w.percent, w.resets_at)), Some((24, 4102444800)));
    // It is the account's: another session's newer word replaces it, and a line without limits changes nothing.
    run_status_line(&two, &home, &line(json!({"five_hour": {"used_percentage": 30, "resets_at": 4102444800u64}})));
    run_status_line(&one, &home, &json!({"session_id": "abc", "model": {"display_name": "Opus"}}));
    assert_eq!(hub.five_hour().map(|w| w.percent), Some(30));
    // Claude Code drops the window when it runs out, and never sends one for an account without the limit.
    run_status_line(&one, &home, &line(json!({"seven_day": {"used_percentage": 25, "resets_at": 4102444800u64}})));
    assert_eq!(hub.five_hour(), None);
}

#[test]
fn the_persons_own_status_line_still_shows() {
    let hub = Hub::start().unwrap();
    let env = launcher::prepare(&hub, "s2", &fresh_dir("slot2"), Some(Path::new(HELPER))).unwrap();
    let home = fresh_dir("home-own");
    std::fs::create_dir_all(home.join(".claude")).unwrap();
    // Their command reads the same input Claude Code gave.
    let own = r#"python3 -c 'import json,sys; print("mine:", json.load(sys.stdin)["model"]["display_name"])'"#;
    std::fs::write(home.join(".claude/settings.json"), json!({"statusLine": {"type": "command", "command": own}}).to_string()).unwrap();

    let input = json!({"session_id": "abc", "model": {"display_name": "Opus"}, "context_window": {"used_percentage": 12}});
    assert_eq!(run_status_line(&env, &home, &input).trim(), "mine: Opus");
    assert_eq!(hub.state("s2").context_percent, Some(12));

    // A project's own status line comes before the person's.
    let project = fresh_dir("project");
    std::fs::create_dir_all(project.join(".claude")).unwrap();
    std::fs::write(project.join(".claude/settings.json"), json!({"statusLine": {"type": "command", "command": "cat >/dev/null; echo project"}}).to_string()).unwrap();
    let mut with_project = input.clone();
    with_project["workspace"] = json!({"project_dir": project});
    assert_eq!(run_status_line(&env, &home, &with_project).trim(), "project");
}

#[test]
fn a_status_post_needs_the_token_and_ectoshell_being_gone_does_not_break_the_line() {
    let hub = Hub::start().unwrap();
    let mut env = launcher::prepare(&hub, "s3", &fresh_dir("slot3"), Some(Path::new(HELPER))).unwrap();
    let home = fresh_dir("home-token");
    std::fs::create_dir_all(home.join(".claude")).unwrap();
    std::fs::write(home.join(".claude/settings.json"), json!({"statusLine": {"type": "command", "command": "cat >/dev/null; echo still here"}}).to_string()).unwrap();
    for (name, value) in env.iter_mut() {
        if name == "ECTOSHELL_TOKEN" {
            *value = "wrong".into();
        }
    }
    let shown = run_status_line(&env, &home, &json!({"model": {"display_name": "Opus"}}));
    assert_eq!(shown.trim(), "still here");
    assert_eq!(hub.state("s3").status, Status::None, "a post with the wrong token changes nothing");
}
