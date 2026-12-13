//! One window asking another for something, and getting one answer.

mod common;

use common::*;
use ecto_peers::Peers;
use serde_json::{json, Value};
use std::io::{ErrorKind, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::time::{Duration, Instant};

const MEGABYTE: usize = 1024 * 1024;
const WAIT: Duration = Duration::from_secs(5);

/// Two windows in one folder; the second answers with what it was asked, wrapped.
fn pair(label: &str) -> (std::path::PathBuf, Peers, Peers) {
    let dir = private_dir(label);
    let asker = Peers::start(&dir).unwrap();
    let answerer = Peers::start(&dir).unwrap();
    answerer.on_request(|request| json!({"you asked": request}));
    (dir, asker, answerer)
}

#[test]
fn a_request_gets_its_answer() {
    let (_dir, asker, answerer) = pair("answer");
    let request = json!({"kind": "answer", "text": "yes, ünïcode \u{1F600}", "n": [1, 2, {"deep": null}]});
    let answer = asker.send(answerer.id(), &request, WAIT).unwrap();
    assert_eq!(answer, json!({"you asked": request}));
    // And the other way, once that window has a handler too.
    asker.on_request(|_| json!("back"));
    assert_eq!(answerer.send(asker.id(), &json!(1), WAIT).unwrap(), json!("back"));
}

#[test]
fn many_requests_at_once_each_get_their_own_answer() {
    let (_dir, asker, answerer) = pair("many");
    let asker = std::sync::Arc::new(asker);
    let to = answerer.id().to_string();
    let threads: Vec<_> = (0..20)
        .map(|n| {
            let asker = asker.clone();
            let to = to.clone();
            std::thread::spawn(move || asker.send(&to, &json!(n), WAIT).unwrap())
        })
        .collect();
    for (n, thread) in threads.into_iter().enumerate() {
        assert_eq!(thread.join().unwrap(), json!({"you asked": n}));
    }
}

#[test]
fn a_window_with_no_handler_says_so() {
    let dir = private_dir("nohandler");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    let error = a.send(b.id(), &json!(1), WAIT).unwrap_err();
    assert!(error.to_string().contains("takes no requests"), "{error}");
    b.on_request(|_| json!("now I do"));
    assert_eq!(a.send(b.id(), &json!(1), WAIT).unwrap(), json!("now I do"));
}

#[test]
fn a_request_to_a_window_that_has_gone_fails_within_its_time_limit() {
    let (_dir, asker, answerer) = pair("gone");
    let to = answerer.id().to_string();
    drop(answerer);
    let started = Instant::now();
    let error = asker.send(&to, &json!(1), Duration::from_millis(800)).unwrap_err();
    assert!(started.elapsed() < Duration::from_millis(1500), "took {:?}", started.elapsed());
    assert_eq!(error.kind(), ErrorKind::NotFound, "{error}");
    let error = asker.send("0123456789abcdef", &json!(1), WAIT).unwrap_err();
    assert_eq!(error.kind(), ErrorKind::NotFound, "no such window: {error}");
}

#[test]
fn a_socket_left_by_a_process_that_died_is_not_found_either() {
    let dir = private_dir("stale");
    let asker = Peers::start(&dir).unwrap();
    let folder = std::fs::File::open(&dir).unwrap();
    // A socket file with nothing listening behind it: what a killed process leaves.
    drop(UnixListener::bind(socket_in(&folder, "5555555555555555.sock")).unwrap());
    assert!(dir.join("5555555555555555.sock").exists());
    let started = Instant::now();
    let error = asker.send("5555555555555555", &json!(1), WAIT).unwrap_err();
    assert!(started.elapsed() < Duration::from_secs(2));
    assert_eq!(error.kind(), ErrorKind::NotFound, "{error}");
}

#[test]
fn a_name_that_could_reach_another_folder_is_refused() {
    let (dir, asker, _answerer) = pair("names");
    let outside = private_dir("outside-names");
    let folder = std::fs::File::open(&outside).unwrap();
    let _decoy = UnixListener::bind(socket_in(&folder, "decoy.sock")).unwrap();
    let relative = format!("../{}/decoy", outside.file_name().unwrap().to_string_lossy());
    for to in [relative.as_str(), "../x", "a/b", "", ".", "..", "x.sock/../y", &"a".repeat(300), "with space"] {
        let error = asker.send(to, &json!(1), WAIT).unwrap_err();
        assert_eq!(error.kind(), ErrorKind::InvalidInput, "{to:?}: {error}");
    }
    assert!(dir.exists());
}

#[test]
fn a_handler_that_never_answers_does_not_hang_the_asker_or_the_listener() {
    let dir = private_dir("hang");
    let asker = Peers::start(&dir).unwrap();
    let answerer = Peers::start(&dir).unwrap();
    let (release, wait_for_release) = std::sync::mpsc::channel::<()>();
    let wait_for_release = std::sync::Mutex::new(wait_for_release);
    answerer.on_request(move |request| {
        if request == "hang" {
            let _ = wait_for_release.lock().unwrap().recv();
        }
        json!("answered")
    });
    let started = Instant::now();
    let error = asker.send(answerer.id(), &json!("hang"), Duration::from_millis(400)).unwrap_err();
    assert_eq!(error.kind(), ErrorKind::TimedOut, "{error}");
    assert!(started.elapsed() < Duration::from_secs(2), "took {:?}", started.elapsed());
    // The listener is still there for the next window that asks.
    assert_eq!(asker.send(answerer.id(), &json!("hello"), WAIT).unwrap(), json!("answered"));
    drop(release);
}

#[test]
fn a_handler_that_panics_leaves_the_listener_answering() {
    let dir = private_dir("panic");
    let asker = Peers::start(&dir).unwrap();
    let answerer = Peers::start(&dir).unwrap();
    answerer.on_request(|request| {
        if request == "boom" {
            panic!("the handler failed on purpose");
        }
        json!("fine")
    });
    let error = asker.send(answerer.id(), &json!("boom"), WAIT).unwrap_err();
    assert!(error.to_string().contains("handler failed"), "{error}");
    for _ in 0..3 {
        assert_eq!(asker.send(answerer.id(), &json!("next"), WAIT).unwrap(), json!("fine"));
    }
    // And a handler that panics many times over never uses up the room for handlers.
    for _ in 0..20 {
        assert!(asker.send(answerer.id(), &json!("boom"), WAIT).is_err());
    }
    assert_eq!(asker.send(answerer.id(), &json!("last"), WAIT).unwrap(), json!("fine"));
}

/// A string whose JSON text is exactly `bytes` long.
fn text_of_json_size(bytes: usize) -> Value {
    Value::String("a".repeat(bytes - 2))
}

#[test]
fn a_request_of_exactly_a_megabyte_is_taken_and_one_byte_more_is_refused() {
    let (_dir, asker, answerer) = pair("limit");
    let fits = text_of_json_size(MEGABYTE);
    assert_eq!(serde_json::to_vec(&fits).unwrap().len(), MEGABYTE);
    answerer.on_request(|request| request.clone());
    assert_eq!(asker.send(answerer.id(), &fits, WAIT).unwrap(), fits);
    let error = asker.send(answerer.id(), &text_of_json_size(MEGABYTE + 1), WAIT).unwrap_err();
    assert_eq!(error.kind(), ErrorKind::InvalidInput, "{error}");
}

#[test]
fn an_oversized_request_that_reaches_the_listener_is_refused_and_the_listener_lives() {
    let (dir, asker, answerer) = pair("oversized");
    // A program that does not use this crate's own sending, and sends two megabytes.
    let folder = std::fs::File::open(&dir).unwrap();
    let mut raw = UnixStream::connect(socket_in(&folder, &format!("{}.sock", answerer.id()))).unwrap();
    raw.set_read_timeout(Some(WAIT)).unwrap();
    raw.set_write_timeout(Some(WAIT)).unwrap();
    let chunk = vec![b'a'; 64 * 1024];
    for _ in 0..32 {
        if raw.write_all(&chunk).is_err() {
            break; // The listener may stop reading as soon as it has seen enough.
        }
    }
    let mut reply = String::new();
    let _ = raw.read_to_string(&mut reply);
    assert!(reply.contains("error") && reply.contains("too large"), "reply: {reply:?}");
    assert_eq!(asker.send(answerer.id(), &json!("still here"), WAIT).unwrap(), json!({"you asked": "still here"}));
}

#[test]
fn an_answer_over_a_megabyte_becomes_an_error_and_the_listener_lives() {
    let dir = private_dir("bigAnswer");
    let asker = Peers::start(&dir).unwrap();
    let answerer = Peers::start(&dir).unwrap();
    answerer.on_request(|request| if request == "big" { text_of_json_size(MEGABYTE + 1) } else { json!("ok") });
    let error = asker.send(answerer.id(), &json!("big"), WAIT).unwrap_err();
    assert!(error.to_string().contains("too large"), "{error}");
    assert_eq!(asker.send(answerer.id(), &json!("small"), WAIT).unwrap(), json!("ok"));
}

#[test]
fn something_that_is_not_json_gets_an_error_and_the_listener_lives() {
    let (dir, asker, answerer) = pair("notjson");
    let folder = std::fs::File::open(&dir).unwrap();
    let mut raw = UnixStream::connect(socket_in(&folder, &format!("{}.sock", answerer.id()))).unwrap();
    raw.set_read_timeout(Some(WAIT)).unwrap();
    raw.write_all(b"this is not json\n").unwrap();
    let mut reply = String::new();
    raw.read_to_string(&mut reply).unwrap();
    assert!(reply.contains("error"), "reply: {reply:?}");
    assert_eq!(asker.send(answerer.id(), &json!(1), WAIT).unwrap(), json!({"you asked": 1}));
}

#[test]
fn a_connection_that_says_nothing_is_closed_and_does_not_block_others() {
    let (dir, asker, answerer) = pair("silent");
    let folder = std::fs::File::open(&dir).unwrap();
    let path = socket_in(&folder, &format!("{}.sock", answerer.id()));
    let mut silent = UnixStream::connect(&path).unwrap();
    let mut half = UnixStream::connect(&path).unwrap();
    half.write_all(b"{\"never\": \"ends").unwrap();
    assert_eq!(asker.send(answerer.id(), &json!(1), WAIT).unwrap(), json!({"you asked": 1}));
    // The listener gives up on them within its own time limit.
    silent.set_read_timeout(Some(Duration::from_secs(20))).unwrap();
    let started = Instant::now();
    let mut buffer = [0u8; 256];
    let read = silent.read(&mut buffer);
    assert!(matches!(read, Ok(0)), "the listener should close the connection: {read:?}");
    assert!(started.elapsed() < Duration::from_secs(15), "took {:?}", started.elapsed());
}

#[test]
fn connecting_to_a_listener_that_never_accepts_times_out() {
    let dir = private_dir("backlog");
    let asker = Peers::start(&dir).unwrap();
    let folder = std::fs::File::open(&dir).unwrap();
    let _never_accepts = UnixListener::bind(socket_in(&folder, "4444444444444444.sock")).unwrap();
    // Fill the room the system keeps for connections waiting to be accepted (`somaxconn` of them; the standard
    // library listens with that many); the next connect then blocks. Each filler is a thread, since a connect that
    // blocks cannot be made without one.
    let path = socket_in(&folder, "4444444444444444.sock");
    let room: usize = std::fs::read_to_string("/proc/sys/net/core/somaxconn")
        .ok()
        .and_then(|n| n.trim().parse().ok())
        .unwrap_or(4096);
    let filler: Vec<_> = (0..room + 20)
        .map(|_| {
            let path = path.clone();
            std::thread::Builder::new().stack_size(128 * 1024).spawn(move || UnixStream::connect(path)).unwrap()
        })
        .collect();
    std::thread::sleep(Duration::from_millis(1500));
    // The test means nothing unless connecting really does block now: some of the connections must be stuck. A
    // machine that allows too few open files cannot fill the queue; the test says so and gives up.
    let stuck = filler.iter().filter(|thread| !thread.is_finished()).count();
    if stuck == 0 {
        eprintln!("skipped: this machine's limit on open files is too low to fill the {room} places in the queue");
        return;
    }
    let mut held = Vec::new();
    let started = Instant::now();
    let error = asker.send("4444444444444444", &json!(1), Duration::from_millis(600)).unwrap_err();
    assert_eq!(error.kind(), ErrorKind::TimedOut, "{error}");
    assert!(started.elapsed() < Duration::from_secs(3), "took {:?}", started.elapsed());
    drop(_never_accepts);
    for thread in filler {
        if let Ok(Ok(stream)) = thread.join() {
            held.push(stream);
        }
    }
}

#[test]
fn a_listener_that_takes_the_request_and_never_answers_times_out() {
    let dir = private_dir("mute");
    let asker = Peers::start(&dir).unwrap();
    let folder = std::fs::File::open(&dir).unwrap();
    let listener = UnixListener::bind(socket_in(&folder, "3333333333333333.sock")).unwrap();
    let thread = std::thread::spawn(move || {
        let (stream, _) = listener.accept().unwrap();
        std::thread::sleep(Duration::from_secs(2));
        drop(stream);
    });
    let started = Instant::now();
    let error = asker.send("3333333333333333", &json!(1), Duration::from_millis(400)).unwrap_err();
    assert_eq!(error.kind(), ErrorKind::TimedOut, "{error}");
    assert!(started.elapsed() < Duration::from_millis(1500), "took {:?}", started.elapsed());
    thread.join().unwrap();
}

#[test]
fn a_reply_that_is_not_an_answer_is_an_error_not_a_value() {
    let dir = private_dir("garbage");
    let asker = Peers::start(&dir).unwrap();
    let folder = std::fs::File::open(&dir).unwrap();
    let listener = UnixListener::bind(socket_in(&folder, "2222222222222222.sock")).unwrap();
    let thread = std::thread::spawn(move || {
        for reply in ["not json\n", "[1,2]\n", "{\"other\": 1}\n", ""] {
            let (mut stream, _) = listener.accept().unwrap();
            let mut line = Vec::new();
            let mut byte = [0u8; 1];
            while stream.read(&mut byte).unwrap_or(0) == 1 && byte[0] != b'\n' {
                line.push(byte[0]);
            }
            let _ = stream.write_all(reply.as_bytes());
        }
    });
    for _ in 0..4 {
        assert!(asker.send("2222222222222222", &json!(1), WAIT).is_err());
    }
    thread.join().unwrap();
}

#[test]
fn a_window_has_a_file_and_a_private_socket_and_drop_removes_both() {
    let dir = private_dir("files");
    let a = Peers::start(&dir).unwrap();
    let id = a.id().to_string();
    a.publish(&json!(1)).unwrap();
    assert_eq!(names_in(&dir), vec![format!("{id}.json"), format!("{id}.sock")]);
    let mode = std::fs::metadata(dir.join(format!("{id}.sock"))).unwrap().permissions().mode() & 0o777;
    assert_eq!(mode, 0o600);
    // Many publishes still leave one file and one socket.
    for n in 0..50 {
        a.publish(&json!(n)).unwrap();
    }
    assert_eq!(names_in(&dir).len(), 2);
    drop(a);
    assert!(names_in(&dir).is_empty(), "{:?}", names_in(&dir));
}

#[test]
fn a_dead_windows_socket_goes_with_its_file() {
    let dir = private_dir("deadsocket");
    let a = Peers::start(&dir).unwrap();
    write_record(&dir, "deadbeefdeadbeef", dead_pid(), 1, json!(null));
    let folder = std::fs::File::open(&dir).unwrap();
    drop(UnixListener::bind(socket_in(&folder, "deadbeefdeadbeef.sock")).unwrap());
    assert!(a.others().is_empty());
    assert_eq!(names_in(&dir).len(), 2, "{:?}", names_in(&dir)); // a's own file and socket only
}

#[test]
fn a_folder_with_a_long_path_still_gets_sockets() {
    // Socket paths are limited to 107 bytes. The folder is addressed through its open handle, so its path is not.
    let mut dir = private_dir("long");
    for _ in 0..6 {
        dir = dir.join("a_folder_name_of_some_length_to_pass_the_limit");
        std::fs::create_dir(&dir).unwrap();
        std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700)).unwrap();
    }
    assert!(dir.as_os_str().len() > 300);
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    b.on_request(|_| json!("long way"));
    assert_eq!(a.send(b.id(), &json!(1), WAIT).unwrap(), json!("long way"));
}
