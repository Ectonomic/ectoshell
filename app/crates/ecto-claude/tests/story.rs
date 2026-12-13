//! A subagent's story, read from the transcript Claude Code keeps for it.

use ecto_claude::story::{parse, read_json, transcript_for, PARTS_KEPT, RESULT_LINES};
use serde_json::json;

fn line(kind: &str, content: serde_json::Value) -> String {
    json!({ "type": kind, "isSidechain": true, "agentId": "a1", "message": { "role": kind, "content": content } }).to_string()
}

#[test]
fn the_transcript_is_beside_the_sessions_own_under_the_subagents_id() {
    let at = transcript_for("/home/someone/.claude/projects/-work/1234-abcd.jsonl", "a7f3").unwrap();
    assert_eq!(at.to_string_lossy(), "/home/someone/.claude/projects/-work/1234-abcd/subagents/agent-a7f3.jsonl");
    // An id that is not a plain name could point anywhere, and a session file that is not one gives no place.
    assert!(transcript_for("/x/1234.jsonl", "../../etc/passwd").is_none());
    assert!(transcript_for("/x/1234.jsonl", "").is_none());
    assert!(transcript_for("/x/1234.txt", "a7f3").is_none());
}

#[test]
fn words_and_tools_come_in_order_and_a_result_joins_its_own_call() {
    let transcript = [
        line("user", json!("Find where the label is styled.")),
        line("assistant", json!([{ "type": "thinking", "thinking": "hm" }, { "type": "text", "text": "I'll look in the stylesheets." }])),
        line("assistant", json!([{ "type": "tool_use", "id": "t1", "name": "Grep", "input": { "pattern": "\\.label" } },
                                 { "type": "tool_use", "id": "t2", "name": "Read", "input": { "file_path": "/site/css/site.css" } }])),
        line("user", json!([{ "type": "tool_result", "tool_use_id": "t2", "content": [{ "type": "text", "text": "a\nb" }] }])),
        line("user", json!([{ "type": "tool_result", "tool_use_id": "t1", "content": "No such file", "is_error": true }])),
        "not json at all".to_string(),
        line("assistant", json!([{ "type": "text", "text": "It is in site.css." }, { "type": "tool_use", "id": "t3", "name": "Bash", "input": { "command": "ls" } }])),
    ]
    .join("\n");
    let story = parse(&transcript);
    let told: Vec<(&str, &str, &str, bool, bool)> = story.iter().map(|p| (p.kind.as_str(), if p.kind == "said" { p.text.as_str() } else { p.what.as_str() }, p.result.as_str(), p.done, p.failed)).collect();
    assert_eq!(
        told,
        vec![
            ("said", "I'll look in the stylesheets.", "", false, false),
            ("tool", "Grep \\.label", "No such file", true, true),
            ("tool", "Read site.css", "a\nb", true, false),
            ("said", "It is in site.css.", "", false, false),
            ("tool", "ls", "", false, false),
        ]
    );
}

#[test]
fn a_long_result_keeps_its_first_lines_and_says_how_many_it_left_out_and_a_long_story_keeps_its_newest_parts() {
    let long: String = (0..40).map(|n| format!("line {n}\n")).collect();
    let transcript = [
        line("assistant", json!([{ "type": "tool_use", "id": "t1", "name": "Bash", "input": { "command": "seq" } }])),
        line("user", json!([{ "type": "tool_result", "tool_use_id": "t1", "content": long }])),
    ]
    .join("\n");
    let story = parse(&transcript);
    assert_eq!(story[0].result.lines().count(), RESULT_LINES);
    assert_eq!(story[0].more_lines, 40 - RESULT_LINES);

    let many: String = (0..PARTS_KEPT + 25).map(|n| line("assistant", json!([{ "type": "text", "text": format!("word {n}") }])) + "\n").collect();
    let story = parse(&many);
    assert_eq!(story.len(), PARTS_KEPT);
    assert_eq!(story.last().unwrap().text, format!("word {}", PARTS_KEPT + 24));
}

#[test]
fn a_file_is_read_again_once_it_has_grown_and_a_missing_one_is_an_empty_story() {
    let dir = std::env::temp_dir().join(format!("ecto-story-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let file = dir.join("agent-a1.jsonl");
    assert_eq!(read_json(&file.to_string_lossy()), "[]");
    std::fs::write(&file, line("assistant", json!([{ "type": "text", "text": "One." }])) + "\n").unwrap();
    assert!(read_json(&file.to_string_lossy()).contains("One."));
    let grown = std::fs::read_to_string(&file).unwrap() + &line("assistant", json!([{ "type": "text", "text": "Two." }])) + "\n";
    std::fs::write(&file, grown).unwrap();
    let story = read_json(&file.to_string_lossy());
    assert!(story.contains("One.") && story.contains("Two."));
    // Only a transcript is read: any other file's name gives nothing.
    let other = dir.join("notes.txt");
    std::fs::write(&other, "secret").unwrap();
    assert_eq!(read_json(&other.to_string_lossy()), "[]");
    std::fs::remove_dir_all(&dir).unwrap();
}
