//! The reader of Claude Code's own records, against records written here: folders of JSON lines shaped as
//! Claude Code 2.1 writes them. Nothing of the person's is read.

use ecto_claude::usage::{name, seconds, weight, Records, STEP};
use serde_json::json;
use std::io::Write;
use std::path::{Path, PathBuf};

fn folder(test: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("ectoshell-usage-{}-{test}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(dir.join("-home-someone/1111")).unwrap();
    dir
}

/// A reply's line: a million tokens written by `model` at `stamp`, unless `usage` says otherwise.
fn reply(id: &str, request: &str, model: &str, stamp: &str, usage: serde_json::Value) -> String {
    json!({"parentUuid": "p", "isSidechain": false, "type": "assistant", "uuid": format!("u-{id}"), "requestId": request, "timestamp": stamp,
           "message": {"id": id, "model": model, "role": "assistant", "content": [{"type": "text", "text": "the word \"usage\" in what was said"}], "usage": usage}})
    .to_string()
}

fn out(tokens: u64) -> serde_json::Value {
    json!({"input_tokens": 0, "output_tokens": tokens, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0})
}

fn add(path: &Path, lines: &[String]) {
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    let mut file = std::fs::OpenOptions::new().create(true).append(true).open(path).unwrap();
    for line in lines {
        writeln!(file, "{line}").unwrap();
    }
}

fn held(records: &Records) -> Vec<(i64, String, f64)> {
    records.spent().map(|(step, model, weight)| (step, model.to_string(), (weight * 1000.0).round() / 1000.0)).collect()
}

const NOON: i64 = 1_794_657_600; // 2026-11-14 12:00:00 UTC

#[test]
fn a_time_is_read_as_claude_code_writes_it() {
    assert_eq!(seconds("2026-11-14T12:00:00.000Z"), Some(NOON));
    assert_eq!(seconds("1970-01-01T00:00:00Z"), Some(0));
    assert_eq!(seconds("2024-02-29T23:59:59.999Z"), Some(1_709_251_199));
    assert_eq!(seconds("soon"), None);
    assert_eq!(seconds("2026-13-14T12:00:00Z"), None);
}

#[test]
fn a_reply_written_for_each_of_its_parts_is_counted_once() {
    let dir = folder("once");
    let file = dir.join("-home-someone/1111.jsonl");
    let one = reply("msg_1", "req_1", "claude-opus-5-5", "2026-11-14T12:04:49.040Z", out(1_000_000));
    add(&file, &[one.clone(), one.clone(), one.clone()]);
    // The same reply copied into the file of the session that was resumed, and a second reply.
    add(&dir.join("-home-someone/2222.jsonl"), &[one, reply("msg_2", "req_2", "claude-opus-5-5", "2026-11-14T12:05:10.000Z", out(500_000))]);
    let mut records = Records::new();
    assert!(records.read(&dir, NOON - 3600));
    assert_eq!(held(&records), [(NOON, "claude-opus-5-5".to_string(), 30.0)]);
    // A reply whose count grew while it arrived stands at the larger count.
    add(&file, &[reply("msg_3", "req_3", "claude-opus-5-5", "2026-11-14T12:20:00.000Z", out(100_000)), reply("msg_3", "req_3", "claude-opus-5-5", "2026-11-14T12:20:00.000Z", out(250_000))]);
    assert!(records.read(&dir, NOON - 3600));
    assert_eq!(held(&records), [(NOON, "claude-opus-5-5".to_string(), 30.0), (NOON + 2 * STEP, "claude-opus-5-5".to_string(), 5.0)]);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn only_replies_are_counted_and_a_subagents_are_among_them() {
    let dir = folder("replies");
    let said = json!({"type": "user", "timestamp": "2026-11-14T12:00:01.000Z", "message": {"role": "user", "content": "what does \"usage\" mean to an \"assistant\"?", "usage": out(9_000_000)}}).to_string();
    let made_up = reply("msg_s", "req_s", "<synthetic>", "2026-11-14T12:00:02.000Z", out(0));
    add(&dir.join("-home-someone/1111.jsonl"), &[said, made_up, "not json at all \"usage\" \"assistant\"".to_string(), reply("msg_1", "req_1", "claude-sonnet-5-5", "2026-11-14T12:00:03.000Z", out(1_000_000))]);
    add(&dir.join("-home-someone/1111/subagents/agent-a1.jsonl"), &[reply("msg_9", "req_9", "claude-haiku-5-5", "2026-11-14T12:00:04.000Z", out(2_000_000))]);
    // Not a record: another kind of file, however new.
    add(&dir.join("-home-someone/notes.txt"), &[reply("msg_7", "req_7", "claude-sonnet-5-5", "2026-11-14T12:00:05.000Z", out(1_000_000))]);
    let mut records = Records::new();
    records.read(&dir, NOON - 3600);
    assert_eq!(held(&records), [(NOON, "claude-sonnet-5-5".to_string(), 10.0), (NOON, "claude-haiku-5-5".to_string(), 1.0)]);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn a_reading_takes_only_what_was_written_since_the_last() {
    let dir = folder("since");
    let file = dir.join("-home-someone/1111.jsonl");
    add(&file, &[reply("msg_1", "req_1", "claude-opus-5-5", "2026-11-14T12:00:00.000Z", out(1_000_000))]);
    let mut records = Records::new();
    assert!(records.read(&dir, NOON - 3600));
    assert!(!records.read(&dir, NOON - 3600), "nothing was written, so nothing changed");
    // A line still being written waits for its end.
    let next = reply("msg_2", "req_2", "claude-opus-5-5", "2026-11-14T12:00:30.000Z", out(1_000_000));
    let (start, end) = next.split_at(next.len() / 2);
    std::fs::OpenOptions::new().append(true).open(&file).unwrap().write_all(start.as_bytes()).unwrap();
    assert!(!records.read(&dir, NOON - 3600));
    assert_eq!(held(&records), [(NOON, "claude-opus-5-5".to_string(), 20.0)]);
    std::fs::OpenOptions::new().append(true).open(&file).unwrap().write_all(format!("{end}\n").as_bytes()).unwrap();
    assert!(records.read(&dir, NOON - 3600));
    assert_eq!(held(&records), [(NOON, "claude-opus-5-5".to_string(), 40.0)]);
    // A file written over from its start is read again, and what it repeats is not counted twice.
    std::fs::write(&file, format!("{}\n", reply("msg_1", "req_1", "claude-opus-5-5", "2026-11-14T12:00:00.000Z", out(1_000_000)))).unwrap();
    records.read(&dir, NOON - 3600);
    assert_eq!(held(&records), [(NOON, "claude-opus-5-5".to_string(), 40.0)]);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn what_is_older_than_asked_for_is_left_out_and_then_forgotten() {
    let dir = folder("older");
    add(&dir.join("-home-someone/1111.jsonl"), &[
        reply("msg_1", "req_1", "claude-opus-5-5", "2026-11-14T10:00:00.000Z", out(1_000_000)),
        reply("msg_2", "req_2", "claude-opus-5-5", "2026-11-14T12:00:00.000Z", out(1_000_000)),
        reply("msg_3", "req_3", "claude-opus-5-5", "2026-11-14T13:00:00.000Z", out(1_000_000)),
    ]);
    let mut records = Records::new();
    records.read(&dir, NOON - 60);
    assert_eq!(held(&records).iter().map(|(step, ..)| *step).collect::<Vec<_>>(), [NOON, NOON + 3600]);
    assert!(records.read(&dir, NOON + 1800), "the hour that fell out of the time asked for is forgotten");
    assert_eq!(held(&records).iter().map(|(step, ..)| *step).collect::<Vec<_>>(), [NOON + 3600]);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn tokens_are_weighed_at_the_models_own_prices() {
    let usage = json!({"input_tokens": 1_000_000, "output_tokens": 1_000_000, "cache_read_input_tokens": 1_000_000, "cache_creation_input_tokens": 2_000_000,
                       "cache_creation": {"ephemeral_5m_input_tokens": 1_000_000, "ephemeral_1h_input_tokens": 1_000_000}});
    // Read 8, written 40, read from the cache 0.20, kept five minutes 8 x 1.25, kept an hour 8 x 2.
    assert!((weight("claude-fable-5-2", &usage) - (8.0 + 40.0 + 0.2 + 10.0 + 16.0)).abs() < 1e-9);
    // A model's own row comes before its family's, and a family's row stands for a member not named.
    assert!((weight("claude-sonnet-5-5", &out(1_000_000)) - 10.0).abs() < 1e-9);
    assert!((weight("claude-sonnet-4-6", &out(1_000_000)) - 15.0).abs() < 1e-9);
    assert!((weight("claude-opus-9", &out(1_000_000)) - 25.0).abs() < 1e-9);
    // Older records count the cache's tokens once; they are weighed as kept five minutes.
    assert!((weight("claude-opus-5-5", &json!({"cache_creation_input_tokens": 1_000_000})) - 5.0).abs() < 1e-9);
    // A model of a family this code has never heard of is counted, at the dearest price.
    assert!((weight("claude-somethingnew-1", &out(1_000_000)) - 50.0).abs() < 1e-9);
}

#[test]
fn models_are_put_in_order_by_how_dear_they_are() {
    use ecto_claude::usage::rate;
    let dearest_first = ["claude-fable-5-1", "claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"];
    assert!(dearest_first.windows(2).all(|pair| rate(pair[0]) > rate(pair[1])), "each model is dearer than the next");
}

#[test]
fn a_model_is_named_from_its_id() {
    assert_eq!(name("claude-fable-5-2"), "Fable 5.2");
    assert_eq!(name("claude-opus-5-5"), "Opus 5.5");
    assert_eq!(name("claude-haiku-4-5-20251001"), "Haiku 4.5");
    assert_eq!(name("claude-3-5-sonnet-20241022"), "Sonnet 3.5");
    assert_eq!(name("claude-somethingnew-1"), "Somethingnew 1");
    assert_eq!(name("<synthetic>"), "<synthetic>");
}
