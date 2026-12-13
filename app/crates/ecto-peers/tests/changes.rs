//! A window hearing that another appeared, changed or went.

mod common;

use common::*;
use ecto_peers::{start_time_of, Peers};
use serde_json::json;
use std::sync::mpsc::{channel, Receiver};
use std::time::Duration;

const QUICK: Duration = Duration::from_millis(30);
const WAIT: Duration = Duration::from_secs(5);

/// A window that reports each change it hears on the channel.
fn listening(dir: &std::path::Path) -> (Peers, Receiver<()>) {
    let window = Peers::start_polling(dir, QUICK).unwrap();
    let (sender, receiver) = channel();
    let sender = std::sync::Mutex::new(sender);
    window.on_change(move || {
        let _ = sender.lock().unwrap().send(());
    });
    (window, receiver)
}

fn one_change(receiver: &Receiver<()>, what: &str) {
    receiver.recv_timeout(WAIT).unwrap_or_else(|_| panic!("no change was heard for: {what}"));
}

/// Nothing more is heard for a while: some twenty polls.
fn quiet(receiver: &Receiver<()>, what: &str) {
    assert!(receiver.recv_timeout(Duration::from_millis(600)).is_err(), "an extra change was heard: {what}");
}

#[test]
fn a_window_appearing_changing_and_going_are_each_heard_once() {
    let dir = private_dir("changes");
    let (a, heard) = listening(&dir);
    quiet(&heard, "before anything happens");

    let b = Peers::start_polling(&dir, QUICK).unwrap();
    one_change(&heard, "b appears");
    assert_eq!(a.others().len(), 1, "what a hears is already in its list");
    quiet(&heard, "after b appeared");

    b.publish(&json!({"sessions": 1})).unwrap();
    one_change(&heard, "b publishes");
    assert_eq!(a.others()[0].value, json!({"sessions": 1}));
    quiet(&heard, "after b published");

    b.publish(&json!({"sessions": 2})).unwrap();
    one_change(&heard, "b publishes again");
    quiet(&heard, "after b published again");

    drop(b);
    one_change(&heard, "b goes");
    assert!(a.others().is_empty());
    quiet(&heard, "after b went");
}

#[test]
fn nothing_is_heard_when_nothing_changed() {
    let dir = private_dir("nothing");
    let (a, heard) = listening(&dir);
    let b = Peers::start_polling(&dir, QUICK).unwrap();
    b.publish(&json!(1)).unwrap();
    std::thread::sleep(Duration::from_millis(300));
    while heard.try_recv().is_ok() {}
    // The same value again, this window's own publishes, and plain listing change nothing for a.
    b.publish(&json!(1)).unwrap();
    a.publish(&json!("mine")).unwrap();
    a.publish(&json!("mine again")).unwrap();
    let _ = a.others();
    quiet(&heard, "own publishes and the same value");
    drop(b);
}

#[test]
fn a_window_that_was_already_there_is_not_news_but_a_new_one_is() {
    let dir = private_dir("already");
    let early = Peers::start_polling(&dir, QUICK).unwrap();
    early.publish(&json!(1)).unwrap();
    let (a, heard) = listening(&dir);
    quiet(&heard, "a window that was there before a started");
    let late = Peers::start_polling(&dir, QUICK).unwrap();
    one_change(&heard, "a later window");
    drop((a, late));
}

#[test]
fn a_window_from_another_process_is_heard_and_a_dead_one_is_not() {
    let dir = private_dir("hand");
    let (a, heard) = listening(&dir);
    let (pid, start) = (std::process::id(), start_time_of(std::process::id()).unwrap());
    write_record(&dir, "9a9a9a9a9a9a9a9a", dead_pid(), 5, json!("dead"));
    quiet(&heard, "a file of a dead process");
    write_record(&dir, "1b1b1b1b1b1b1b1b", pid, start, json!("alive"));
    one_change(&heard, "a file of a live process");
    assert_eq!(a.others().len(), 1);
    std::fs::remove_file(dir.join("1b1b1b1b1b1b1b1b.json")).unwrap();
    one_change(&heard, "its file removed");
}

#[test]
fn a_callback_that_panics_does_not_end_the_listening() {
    let dir = private_dir("panics");
    let a = Peers::start_polling(&dir, QUICK).unwrap();
    let (sender, heard) = channel();
    let sender = std::sync::Mutex::new(sender);
    let calls = std::sync::atomic::AtomicUsize::new(0);
    a.on_change(move || {
        let n = calls.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        let _ = sender.lock().unwrap().send(n);
        if n == 0 {
            panic!("the callback failed on purpose");
        }
    });
    let b = Peers::start_polling(&dir, QUICK).unwrap();
    assert_eq!(heard.recv_timeout(WAIT).unwrap(), 0);
    b.publish(&json!(1)).unwrap();
    assert_eq!(heard.recv_timeout(WAIT).unwrap(), 1, "the second change is still heard");
}

#[test]
fn a_new_callback_replaces_the_old_one() {
    let dir = private_dir("replace");
    let (a, first) = listening(&dir);
    let (sender, second) = channel();
    let sender = std::sync::Mutex::new(sender);
    a.on_change(move || {
        let _ = sender.lock().unwrap().send(());
    });
    let _b = Peers::start_polling(&dir, QUICK).unwrap();
    one_change(&second, "the new callback");
    quiet(&first, "the old callback");
}

#[test]
fn the_default_polling_hears_changes_within_a_couple_of_seconds() {
    let dir = private_dir("default");
    let a = Peers::start(&dir).unwrap();
    let (sender, heard) = channel();
    let sender = std::sync::Mutex::new(sender);
    a.on_change(move || {
        let _ = sender.lock().unwrap().send(());
    });
    let started = std::time::Instant::now();
    let _b = Peers::start(&dir).unwrap();
    heard.recv_timeout(Duration::from_secs(3)).expect("no change heard at the default rate");
    assert!(started.elapsed() >= Duration::from_millis(10));
}

#[test]
fn a_window_dropped_hears_nothing_more_and_the_others_carry_on() {
    let dir = private_dir("dropped");
    let (a, heard) = listening(&dir);
    let (b, _) = listening(&dir);
    one_change(&heard, "b appears");
    drop(a);
    b.publish(&json!(1)).unwrap();
    std::thread::sleep(Duration::from_millis(200));
    assert!(heard.try_recv().is_err(), "a dropped window's callback was called");
    assert!(b.others().is_empty());
}
