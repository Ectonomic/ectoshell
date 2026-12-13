//! A session's runs, read from outside: a made-up session of real processes. A stand-in shell starts a plain
//! command and a stand-in Claude Code; the stand-in Claude Code starts a command the way the real one does (in a
//! terminal session of its own, its output in a file) and a helper the way it keeps its tool servers.

use ecto_session::runs::{names_command, runs, stop, tail, Tracker, LISTED_AFTER_MS};
use std::io::{BufRead, BufReader};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_millis() as u64
}

struct Session {
    shell: Child,
    dir: PathBuf,
}

impl Drop for Session {
    fn drop(&mut self) {
        // Everything the test started: asked to end through the same path the app uses, then the shell itself.
        for run in runs(self.shell.id() as i32) {
            stop(&run);
        }
        // The stand-in shell leads a process group of its own (see `session`), which also holds the stand-in
        // Claude Code and its helper: end the whole group, so nothing of the test's lives on.
        unsafe { libc::kill(-(self.shell.id() as i32), libc::SIGKILL) };
        let _ = self.shell.wait();
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

/// Start the made-up session and wait until all of it is running.
fn session(name: &str) -> Session {
    let dir = std::env::temp_dir().join(format!("ecto-runs-test-{}-{name}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    // The stand-in Claude Code. The kernel names a script after its file, so this one is called "claude".
    let claude = dir.join("claude");
    std::fs::write(
        &claude,
        r#"#!/usr/bin/python3 -I
import subprocess, sys, time
out = open(sys.argv[1], "w")
# A command: its own terminal session, its output in a file, and a program under it.
subprocess.Popen(["/bin/sh", "-c", "echo 'wrote one.png'; echo; echo 'wrote two.png'; sleep 301 & wait"], start_new_session=True, stdout=out, stderr=out)
# A helper, kept in this program's own session.
subprocess.Popen(["sleep", "302"])
print("ready", flush=True)
time.sleep(300)
"#,
    )
    .unwrap();
    std::fs::set_permissions(&claude, std::fs::Permissions::from_mode(0o755)).unwrap();
    let script = format!("sleep 303 & '{}' '{}' & wait", claude.display(), dir.join("out.txt").display());
    let mut shell = Command::new("/bin/sh").arg("-c").arg(script).stdout(Stdio::piped()).process_group(0).spawn().unwrap();
    let mut line = String::new();
    BufReader::new(shell.stdout.take().unwrap()).read_line(&mut line).unwrap();
    assert_eq!(line.trim(), "ready");
    std::thread::sleep(Duration::from_millis(150));
    Session { shell, dir }
}

#[test]
fn a_sessions_runs_are_the_shells_commands_and_claude_codes_commands_but_not_its_helpers() {
    let session = session("list");
    let list = runs(session.shell.id() as i32);
    let lines: Vec<(&str, bool)> = list.iter().map(|run| (run.command_line.as_str(), run.by_claude)).collect();
    assert_eq!(lines.len(), 2, "the shell's own command and Claude Code's command, nothing else: {lines:?}");
    let own = list.iter().find(|run| !run.by_claude).unwrap();
    assert_eq!(own.command_line, "sleep 303");
    assert_eq!(own.output, None, "its output goes to no file");
    let claudes = list.iter().find(|run| run.by_claude).unwrap();
    assert!(claudes.command_line.contains("wrote one.png"));
    assert_eq!(claudes.under, ["sleep"], "the program under Claude Code's command");
    assert_eq!(claudes.output.as_deref(), Some(session.dir.join("out.txt").as_path()));
    assert!(now_ms().abs_diff(claudes.started_ms) < 5000, "the start is a real time, {} against {}", claudes.started_ms, now_ms());
    assert_eq!(tail(claudes.output.as_deref().unwrap(), 2), ["wrote one.png", "wrote two.png"]);
}

#[test]
fn a_run_is_listed_after_a_second_and_kept_when_it_finishes() {
    let session = session("track");
    let shell = session.shell.id() as i32;
    let mut tracker = Tracker::default();
    let first = runs(shell).iter().map(|run| run.started_ms).min().unwrap();
    assert!(!tracker.update(shell, first + LISTED_AFTER_MS - 1) && tracker.entries().is_empty(), "too young to list");
    assert!(tracker.update(shell, now_ms() + LISTED_AFTER_MS));
    assert_eq!(tracker.entries().len(), 2);
    assert!(!tracker.update(shell, now_ms() + LISTED_AFTER_MS), "nothing changed");
    let claudes = tracker.entries().iter().find(|e| e.run.by_claude).unwrap().clone();
    assert_eq!(claudes.tail, ["wrote one.png", "wrote two.png"]);

    // Stopping it ends the command and the program under it.
    assert_eq!(stop(&claudes.run), 2);
    let deadline = std::time::Instant::now() + Duration::from_secs(5);
    while runs(shell).iter().any(|run| run.by_claude) {
        assert!(std::time::Instant::now() < deadline, "the stopped run did not end");
        std::thread::sleep(Duration::from_millis(20));
    }
    let ended_at = now_ms() + LISTED_AFTER_MS;
    assert!(tracker.update(shell, ended_at));
    let entries = tracker.entries();
    assert_eq!(entries.len(), 2, "a finished run stays on the list");
    assert_eq!(entries.iter().find(|e| e.run.by_claude).unwrap().ended_ms, Some(ended_at));
    assert_eq!(entries.iter().find(|e| !e.run.by_claude).unwrap().ended_ms, None);
}

#[test]
fn stop_signals_nothing_when_the_pid_is_another_process_now() {
    let session = session("identity");
    let mut run = runs(session.shell.id() as i32).into_iter().find(|run| !run.by_claude).unwrap();
    run.start_ticks += 1;
    assert_eq!(stop(&run), 0);
    std::thread::sleep(Duration::from_millis(100));
    assert!(runs(session.shell.id() as i32).iter().any(|r| r.pid == run.pid), "the process still runs");
}

#[test]
fn a_wrapped_command_line_is_matched_to_its_command() {
    let wrapped = r#"/bin/bash -c source snap.sh && eval 'echo '\''hi'\'' && sleep 5' < /dev/null && pwd -P"#;
    assert!(names_command(wrapped, "echo 'hi' && sleep 5"));
    assert!(names_command("python3 -m http.server 8993", "python3 -m http.server 8993"));
    assert!(!names_command(wrapped, "sleep 50"));
    assert!(!names_command(wrapped, "  "));
}

/// A made-up shell that runs `sleep 2.1` and then `sleep 4.1` one after the other (their ends fall a tenth of a second
/// after the second the tracker looks at, so a tracker that only looks every second is nine tenths late), and a tracker that looks the way the app
/// does (look, then wait for a second or for a run to end). Returns (what the clock said before the shell started, the
/// runs as the tracker listed them: command, start, end).
fn timed_runs() -> (u64, Vec<(String, u64, u64)>) {
    let before = now_ms();
    // (The shell's last word is `:` so that it does not start the last command in its own place.)
    let mut shell = Command::new("/bin/sh").arg("-c").arg("sleep 2.1; sleep 4.1; :").process_group(0).spawn().unwrap();
    let pid = shell.id() as i32;
    let mut tracker = Tracker::default();
    let deadline = std::time::Instant::now() + Duration::from_secs(30);
    loop {
        tracker.update(pid, now_ms());
        let done = tracker.entries().len() == 2 && tracker.entries().iter().all(|e| e.ended_ms.is_some());
        if done || std::time::Instant::now() > deadline {
            break;
        }
        tracker.wait(Duration::from_millis(1000));
    }
    let _ = shell.wait();
    unsafe { libc::kill(-pid, libc::SIGKILL) };
    (before, tracker.entries().iter().map(|e| (e.run.command_line.clone(), e.run.started_ms, e.ended_ms.unwrap_or(0))).collect())
}

#[test]
fn a_run_took_as_long_as_its_command_ran() {
    let (_, list) = timed_runs();
    assert_eq!(list.len(), 2, "both commands are listed and ended: {list:?}");
    for (command, seconds) in [("sleep 2.1", 2100u64), ("sleep 4.1", 4100u64)] {
        let (_, started, ended) = list.iter().find(|(c, ..)| c == command).unwrap_or_else(|| panic!("{command} is not listed: {list:?}"));
        let took = ended.saturating_sub(*started);
        assert!(took.abs_diff(seconds) <= 500, "{command} ran for {seconds} ms and the list says it took {took} ms");
    }
}

#[test]
fn a_run_starts_when_its_process_did() {
    let (before, list) = timed_runs();
    let (_, started, _) = list.iter().find(|(c, ..)| c == "sleep 2.1").expect("sleep 2.1 is listed");
    // The first command starts a moment after the shell does (it is a program the shell has to find and start).
    assert!(*started + 50 >= before && *started <= before + 500, "the shell was started at {before} and its first command at {started}");
}

#[test]
fn a_run_that_lives_a_little_over_a_second_is_listed() {
    // The tracker looks again when the run is old enough to list, and not only at the next turn of its period: a command
    // of a second and six tenths, with the first look at seven tenths and the next a second after, would otherwise end
    // before the look that lists it.
    let mut shell = Command::new("/bin/sh").arg("-c").arg("sleep 1.6; :").process_group(0).spawn().unwrap();
    let pid = shell.id() as i32;
    std::thread::sleep(Duration::from_millis(700));
    let mut tracker = Tracker::default();
    let deadline = std::time::Instant::now() + Duration::from_secs(10);
    while std::time::Instant::now() < deadline {
        tracker.update(pid, now_ms());
        if tracker.entries().iter().any(|e| e.ended_ms.is_some()) {
            break;
        }
        tracker.wait(Duration::from_millis(1000));
    }
    let _ = shell.wait();
    unsafe { libc::kill(-pid, libc::SIGKILL) };
    let list: Vec<_> = tracker.entries().iter().map(|e| (e.run.command_line.clone(), e.ended_ms.map(|end| end.saturating_sub(e.run.started_ms)))).collect();
    assert_eq!(list.len(), 1, "the command of 1.6 seconds is listed once it has ended: {list:?}");
    assert!(list[0].1.is_some_and(|took| took.abs_diff(1600) <= 500), "and it took 1.6 seconds: {list:?}");
}
