//! The files Claude edits, followed through real hook posts and real files on disk.

use ecto_claude::changes::Scope;
use ecto_claude::diff::Kind;
use ecto_claude::Hub;
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::{Path, PathBuf};

fn post(hub: &Hub, event: Value) {
    let body = event.to_string();
    let mut stream = TcpStream::connect(("127.0.0.1", hub.port())).unwrap();
    write!(stream, "POST /hooks/a HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {}\r\nContent-Length: {}\r\n\r\n{body}", hub.token(), body.len()).unwrap();
    let mut reply = String::new();
    stream.read_to_string(&mut reply).unwrap();
    assert!(reply.starts_with("HTTP/1.1 200"), "{reply}");
}

fn fresh_dir(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("ecto-changes-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// One edit as Claude Code's hooks report it: the tool is announced, the file changes, the tool is done.
fn edit(hub: &Hub, tool: &str, path: &Path, new_text: Option<&str>) {
    let input = json!({"file_path": path, "old_string": "x", "new_string": "y", "content": "z"});
    post(hub, json!({"hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": input}));
    match new_text {
        Some(text) => std::fs::write(path, text).unwrap(),
        None => std::fs::remove_file(path).unwrap(),
    }
    post(hub, json!({"hook_event_name": "PostToolUse", "tool_name": tool, "tool_input": input, "tool_response": {}}));
}

#[test]
fn an_edit_and_a_new_file_show_with_their_lines_and_a_turn_starts_the_count_again() {
    let hub = Hub::start().unwrap();
    let dir = fresh_dir("turns");
    let page = dir.join("index.html");
    std::fs::write(&page, "<a>\n<small>15 s</small>\n</a>\n").unwrap();

    post(&hub, json!({"hook_event_name": "UserPromptSubmit", "prompt": "spell it out"}));
    let seen = hub.state("a").edits;
    edit(&hub, "Edit", &page, Some("<a>\n<small>15 seconds</small>\n</a>\n"));
    edit(&hub, "Write", &dir.join("new.css"), Some("a { color: red; }\n"));
    assert!(hub.state("a").edits >= seen + 2, "each finished edit is announced");

    let turn = hub.changes("a", Scope::Turn);
    assert_eq!(turn.len(), 2);
    assert_eq!((turn[0].path.as_str(), turn[0].added, turn[0].removed, turn[0].created), (page.to_str().unwrap(), 1, 1, false));
    let kinds: Vec<(Kind, u32, u32)> = turn[0].lines.iter().map(|l| (l.kind, l.old, l.new)).collect();
    assert_eq!(kinds, [(Kind::Same, 1, 1), (Kind::Del, 2, 0), (Kind::Add, 0, 2), (Kind::Same, 3, 3)]);
    assert!(turn[1].created && turn[1].added == 1 && turn[1].removed == 0 && turn[1].changed_ms > 0);

    // The next turn: one more edit of the same file. This turn shows only that; the session shows it all.
    post(&hub, json!({"hook_event_name": "UserPromptSubmit", "prompt": "and the closing tag"}));
    assert!(hub.changes("a", Scope::Turn).is_empty(), "a new turn starts with nothing changed");
    edit(&hub, "Edit", &page, Some("<a>\n<small>15 seconds</small>\n</b>\n"));
    let turn = hub.changes("a", Scope::Turn);
    assert_eq!(turn.len(), 1);
    assert_eq!((turn[0].added, turn[0].removed), (1, 1));
    assert_eq!(turn[0].lines.iter().find(|l| l.kind == Kind::Add).unwrap().text, "</b>");
    let session = hub.changes("a", Scope::Session);
    assert_eq!(session.len(), 2);
    assert_eq!((session[0].added, session[0].removed), (2, 2));
}

#[test]
fn an_edit_put_back_a_removed_file_and_a_file_that_is_not_text() {
    let hub = Hub::start().unwrap();
    let dir = fresh_dir("edges");
    let file = dir.join("a.txt");
    std::fs::write(&file, "one\n").unwrap();
    edit(&hub, "Edit", &file, Some("two\n"));
    edit(&hub, "Edit", &file, Some("one\n"));
    assert!(hub.changes("a", Scope::Session).is_empty(), "a file put back as it was is not a change");

    edit(&hub, "Write", &file, None);
    let gone = hub.changes("a", Scope::Session);
    assert!(gone.len() == 1 && gone[0].deleted && gone[0].removed == 1);

    let picture = dir.join("p.bin");
    std::fs::write(&picture, [0u8, 159, 146, 150]).unwrap();
    edit(&hub, "Write", &picture, Some("now text\n"));
    let listed = hub.changes("a", Scope::Session);
    let entry = listed.iter().find(|c| c.path.ends_with("p.bin")).unwrap();
    assert!(entry.unreadable && entry.lines.is_empty(), "a file that was not text is listed without lines");

    // A tool that names no file, and a failed edit (announced, never done), change nothing.
    post(&hub, json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "ls"}}));
    post(&hub, json!({"hook_event_name": "PreToolUse", "tool_name": "Edit", "tool_input": {"file_path": dir.join("never.txt")}}));
    assert_eq!(hub.changes("a", Scope::Session).len(), 2);
}

/// Run git in a folder of the test's own, with a name to commit under and no settings of the person's.
fn git(dir: &Path, args: &[&str]) {
    let done = std::process::Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(["-c", "user.name=Check", "-c", "user.email=check@example.test", "-c", "commit.gpgsign=false"])
        .args(args)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_SYSTEM", "/dev/null")
        .output()
        .unwrap();
    assert!(done.status.success(), "git {args:?}: {}", String::from_utf8_lossy(&done.stderr));
}

#[test]
fn files_a_shell_command_changes_in_a_folder_git_keeps_show_as_changes() {
    let hub = Hub::start().unwrap();
    let dir = fresh_dir("command");
    git(&dir, &["init", "-q"]);
    std::fs::write(dir.join(".gitignore"), "built/\n").unwrap();
    std::fs::write(dir.join("site.css"), ".reel-play { color: red; }\n.other { top: 0; }\n").unwrap();
    std::fs::write(dir.join("gone.txt"), "to be removed\n").unwrap();
    std::fs::write(dir.join("draft.txt"), "first\n").unwrap();
    git(&dir, &["add", "-A"]);
    git(&dir, &["commit", "-q", "-m", "start"]);
    // A file that already differs from the commit before the command runs: its lines before are these.
    std::fs::write(dir.join("draft.txt"), "first\nsecond, written by hand\n").unwrap();

    post(&hub, json!({"hook_event_name": "UserPromptSubmit", "prompt": "rename the class"}));
    let command = json!({"command": "sed -i s/reel-play/reel-button/ site.css", "description": "Rename the class"});
    post(&hub, json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "cwd": dir, "tool_input": command}));
    assert!(hub.changes("a", Scope::Turn).is_empty(), "nothing has changed before the command runs");
    // What the command does: one file's line, a new file, a removed one, the already changed one again, and
    // build output git is told to ignore.
    std::fs::write(dir.join("site.css"), ".reel-button { color: red; }\n.other { top: 0; }\n").unwrap();
    std::fs::write(dir.join("notes.md"), "renamed\n").unwrap();
    std::fs::remove_file(dir.join("gone.txt")).unwrap();
    std::fs::write(dir.join("draft.txt"), "first\nsecond, written by hand\nthird, by the command\n").unwrap();
    std::fs::create_dir_all(dir.join("built")).unwrap();
    std::fs::write(dir.join("built/out.bin"), "output\n").unwrap();
    let seen = hub.state("a").edits;
    post(&hub, json!({"hook_event_name": "PostToolUse", "tool_name": "Bash", "cwd": dir, "tool_input": command, "tool_response": {}}));
    assert!(hub.state("a").edits > seen, "the window is told the changes are in");

    let turn = hub.changes("a", Scope::Turn);
    let by = |name: &str| turn.iter().find(|f| f.path == dir.join(name).to_string_lossy()).unwrap_or_else(|| panic!("{name} is not listed in {:?}", turn.iter().map(|f| &f.path).collect::<Vec<_>>()));
    assert_eq!(turn.len(), 4, "the four files the command changed, and not what git ignores: {:?}", turn.iter().map(|f| &f.path).collect::<Vec<_>>());
    assert_eq!((by("site.css").added, by("site.css").removed), (1, 1), "a line changed against git's own copy");
    assert!(by("notes.md").created && by("notes.md").added == 1, "a new file");
    assert!(by("gone.txt").deleted && by("gone.txt").removed == 1, "a removed file");
    assert_eq!((by("draft.txt").added, by("draft.txt").removed), (1, 0), "a file changed by hand before the command shows only the command's line");

    // A command that changes nothing records nothing, and outside a folder git keeps nothing is looked for.
    post(&hub, json!({"hook_event_name": "UserPromptSubmit", "prompt": "look"}));
    post(&hub, json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "cwd": dir, "tool_input": {"command": "ls"}}));
    post(&hub, json!({"hook_event_name": "PostToolUse", "tool_name": "Bash", "cwd": dir, "tool_input": {"command": "ls"}, "tool_response": {}}));
    assert!(hub.changes("a", Scope::Turn).is_empty(), "a command that changes no file adds no change");
    let plain = fresh_dir("command-plain");
    std::fs::write(plain.join("a.txt"), "one\n").unwrap();
    post(&hub, json!({"hook_event_name": "PreToolUse", "tool_name": "Bash", "cwd": plain, "tool_input": {"command": "true"}}));
    std::fs::write(plain.join("a.txt"), "two\n").unwrap();
    post(&hub, json!({"hook_event_name": "PostToolUse", "tool_name": "Bash", "cwd": plain, "tool_input": {"command": "true"}, "tool_response": {}}));
    assert!(hub.changes("a", Scope::Turn).is_empty(), "a folder git does not keep is not watched");
    assert_eq!(hub.changes("a", Scope::Session).len(), 4, "the session still holds the first command's changes");
}

#[test]
fn the_lines_an_edit_would_change_are_worked_out_before_it_is_made() {
    use ecto_claude::changes::proposed;
    let dir = fresh_dir("proposed");
    let page = dir.join("index.html");
    std::fs::write(&page, "<a>\n<small>15 s</small>\n</a>\n<a>\n<small>15 s</small>\n</a>\n").unwrap();
    let kinds = |lines: &[ecto_claude::diff::Line]| lines.iter().map(|l| format!("{:?}", l.kind).to_lowercase()).collect::<Vec<_>>();
    // One place, as the Edit tool changes it; the file itself is left alone.
    let one = proposed("Edit", &json!({"file_path": page, "old_string": "15 s", "new_string": "15 seconds"}));
    assert_eq!(kinds(&one).iter().filter(|k| *k == "add").count(), 1, "{one:?}");
    assert_eq!(kinds(&one).iter().filter(|k| *k == "del").count(), 1);
    assert_eq!(std::fs::read_to_string(&page).unwrap().matches("15 s<").count(), 2, "asking changes nothing");
    // Every place.
    let all = proposed("Edit", &json!({"file_path": page, "old_string": "15 s", "new_string": "15 seconds", "replace_all": true}));
    assert_eq!(kinds(&all).iter().filter(|k| *k == "add").count(), 2);
    // Several edits, one after the other.
    let many = proposed("MultiEdit", &json!({"file_path": page, "edits": [{"old_string": "<a>", "new_string": "<b>"}, {"old_string": "15 s", "new_string": "20 s"}]}));
    assert_eq!(kinds(&many).iter().filter(|k| *k == "add").count(), 2);
    // A new file is all new lines; a file written over shows what goes.
    let new = proposed("Write", &json!({"file_path": dir.join("new.css"), "content": "a { color: red; }\nb { top: 0; }\n"}));
    assert_eq!(kinds(&new), ["add", "add"]);
    let over = proposed("Write", &json!({"file_path": page, "content": "<a>\n</a>\n"}));
    assert!(kinds(&over).iter().filter(|k| *k == "del").count() >= 4);
    // Words that are not in the file, a tool that names no file, and a file that is not text: no lines.
    assert!(proposed("Edit", &json!({"file_path": page, "old_string": "not there", "new_string": "x"})).is_empty());
    assert!(proposed("Bash", &json!({"command": "ls"})).is_empty());
    std::fs::write(dir.join("picture.bin"), [0xff_u8, 0xfe, 0x00, 0x80]).unwrap();
    assert!(proposed("Write", &json!({"file_path": dir.join("picture.bin"), "content": "x"})).is_empty());
}
