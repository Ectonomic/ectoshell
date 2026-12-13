//! A dropped window leaves no thread behind. This file holds one test because it counts the whole process's threads.

mod common;

use common::*;
use ecto_peers::Peers;
use serde_json::json;
use std::time::{Duration, Instant};

fn threads() -> usize {
    std::fs::read_dir("/proc/self/task").unwrap().count()
}

#[test]
fn dropping_windows_ends_their_threads() {
    let dir = private_dir("threads");
    let before = threads();
    let windows: Vec<Peers> = (0..4).map(|_| Peers::start_polling(&dir, Duration::from_millis(20)).unwrap()).collect();
    for window in &windows {
        window.on_request(|request| request.clone());
        window.on_change(|| {});
        window.publish(&json!(1)).unwrap();
    }
    windows[0].send(windows[1].id(), &json!("hi"), Duration::from_secs(5)).unwrap();
    assert!(threads() > before + 4, "the windows should be using threads: {} before, {} now", before, threads());
    drop(windows);
    let until = Instant::now() + Duration::from_secs(5);
    while threads() > before && Instant::now() < until {
        std::thread::sleep(Duration::from_millis(20));
    }
    assert_eq!(threads(), before, "threads were left behind");
    assert!(names_in(&dir).is_empty());
}
