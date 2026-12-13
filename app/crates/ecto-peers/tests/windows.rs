//! Windows finding each other through a folder: what they publish, who is listed, and what is left out.

mod common;

use common::*;
use ecto_peers::{start_time_of, Peers};
use serde_json::json;
use std::os::unix::fs::{symlink, PermissionsExt};

fn me() -> (u32, u64) {
    let pid = std::process::id();
    (pid, start_time_of(pid).unwrap())
}

#[test]
fn two_windows_see_each_other_and_each_others_newest_value() {
    let dir = private_dir("two");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    assert_ne!(a.id(), b.id(), "two windows in one process still have their own ids");

    a.publish(&json!({"sessions": 1})).unwrap();
    b.publish(&json!({"sessions": 2})).unwrap();
    let seen_by_a = a.others();
    assert_eq!(seen_by_a.len(), 1, "a window does not list itself");
    assert_eq!(seen_by_a[0].id, b.id());
    assert_eq!(seen_by_a[0].pid, std::process::id());
    assert_eq!(seen_by_a[0].value, json!({"sessions": 2}));

    b.publish(&json!({"sessions": 3})).unwrap();
    let after = a.others();
    assert_eq!(after[0].value, json!({"sessions": 3}), "the newest value replaces the last");
    assert!(after[0].published_at >= seen_by_a[0].published_at);
    assert_eq!(b.others().len(), 1);
    assert_eq!(b.others()[0].id, a.id());
    assert_eq!(b.others()[0].value, json!({"sessions": 1}));
}

#[test]
fn a_window_that_has_started_but_not_published_is_listed_with_no_value() {
    let dir = private_dir("unpublished");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    assert_eq!(a.others()[0].id, b.id());
    assert_eq!(a.others()[0].value, serde_json::Value::Null);
}

#[test]
fn a_file_naming_a_process_that_does_not_exist_is_dropped_and_removed() {
    let dir = private_dir("dead");
    let a = Peers::start(&dir).unwrap();
    write_record(&dir, "deadbeefdeadbeef", dead_pid(), 12345, json!("ghost"));
    std::fs::write(dir.join("deadbeefdeadbeef.sock"), b"").unwrap();
    assert!(a.others().is_empty());
    let left = names_in(&dir);
    assert!(!left.iter().any(|n| n.starts_with("deadbeefdeadbeef")), "left behind: {left:?}");
}

#[test]
fn a_file_naming_a_live_process_with_the_wrong_start_time_is_dropped_and_removed() {
    let dir = private_dir("recycled");
    let a = Peers::start(&dir).unwrap();
    let (pid, start) = me();
    write_record(&dir, "1111111111111111", pid, start, json!("the real one"));
    write_record(&dir, "2222222222222222", pid, start + 1, json!("another program with this id"));
    let seen = a.others();
    assert_eq!(seen.len(), 1, "{seen:?}");
    assert_eq!(seen[0].value, json!("the real one"));
    assert!(!dir.join("2222222222222222.json").exists());
    assert!(dir.join("1111111111111111.json").exists());
}

#[test]
fn files_that_cannot_be_trusted_are_skipped_and_the_rest_are_still_listed() {
    let dir = private_dir("skipped");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    b.publish(&json!("fine")).unwrap();
    let (pid, start) = me();
    // Cut short in the middle of the text.
    let whole = std::fs::read_to_string(dir.join(format!("{}.json", b.id()))).unwrap();
    std::fs::write(dir.join("aaaaaaaaaaaaaaaa.json"), &whole[..whole.len() / 2]).unwrap();
    // Not JSON at all, empty, and JSON of the wrong shape.
    std::fs::write(dir.join("bbbbbbbbbbbbbbbb.json"), b"hello there").unwrap();
    std::fs::write(dir.join("cccccccccccccccc.json"), b"").unwrap();
    std::fs::write(dir.join("dddddddddddddddd.json"), b"[1,2,3]").unwrap();
    // A file whose inside names a different window than its name does.
    write_record(&dir, "eeeeeeeeeeeeeeee", pid, start, json!("liar"));
    std::fs::rename(dir.join("eeeeeeeeeeeeeeee.json"), dir.join("ffffffffffffffff.json")).unwrap();
    // A format this crate does not know.
    let future =
        json!({"version": 99, "id": "9999999999999999", "pid": pid, "start": start, "published_at": 1, "value": 1});
    std::fs::write(dir.join("9999999999999999.json"), future.to_string()).unwrap();
    // A link to a good file elsewhere, and a link to nowhere, and a folder with a file's name.
    let outside = private_dir("outside");
    write_record(&outside, "7777777777777777", pid, start, json!("through a link"));
    symlink(outside.join("7777777777777777.json"), dir.join("7777777777777777.json")).unwrap();
    symlink(outside.join("missing.json"), dir.join("8888888888888888.json")).unwrap();
    std::fs::create_dir(dir.join("6666666666666666.json")).unwrap();
    // A file that is not named like a window's at all.
    std::fs::write(dir.join("notes.txt"), b"x").unwrap();

    let seen = a.others();
    assert_eq!(seen.len(), 1, "{seen:?}");
    assert_eq!(seen[0].id, b.id());
    assert_eq!(seen[0].value, json!("fine"));
    assert!(outside.join("7777777777777777.json").exists(), "a link's target is never touched");
    assert!(std::fs::symlink_metadata(dir.join("7777777777777777.json")).unwrap().file_type().is_symlink());
}

#[test]
fn a_file_too_big_to_be_a_window_is_skipped_without_being_read_whole() {
    let dir = private_dir("big");
    let a = Peers::start(&dir).unwrap();
    let (pid, start) = me();
    write_record(&dir, "1212121212121212", pid, start, json!("x".repeat(2 * 1024 * 1024)));
    assert!(a.others().is_empty());
}

#[test]
fn start_makes_a_missing_folder_private_and_files_are_private() {
    let parent = private_dir("make");
    let dir = parent.join("ectoshell");
    let a = Peers::start(&dir).unwrap();
    a.publish(&json!(1)).unwrap();
    let mode = |p: &std::path::Path| std::fs::metadata(p).unwrap().permissions().mode() & 0o777;
    assert_eq!(mode(&dir), 0o700);
    assert_eq!(mode(&dir.join(format!("{}.json", a.id()))), 0o600);
}

#[test]
fn a_folder_that_group_or_others_can_enter_is_refused() {
    for bad in [0o755, 0o750, 0o710, 0o701, 0o770, 0o777, 0o744] {
        let dir = private_dir("open");
        std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(bad)).unwrap();
        let error = Peers::start(&dir).err().unwrap_or_else(|| panic!("mode {bad:o} was accepted"));
        assert_eq!(error.kind(), std::io::ErrorKind::PermissionDenied, "mode {bad:o}: {error}");
        assert!(names_in(&dir).is_empty(), "nothing is written into a folder that was refused");
        std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700)).unwrap();
    }
}

#[test]
fn a_folder_that_is_a_link_or_a_file_is_refused() {
    let real = private_dir("real");
    let holder = private_dir("holder");
    symlink(&real, holder.join("link")).unwrap();
    assert!(Peers::start(holder.join("link")).is_err());
    std::fs::write(holder.join("file"), b"x").unwrap();
    assert!(Peers::start(holder.join("file")).is_err());
    assert!(names_in(&real).is_empty());
}

#[test]
fn a_folder_that_someone_else_owns_is_refused() {
    use std::os::unix::fs::MetadataExt;
    // Root's own folder: this machine's one folder that is certainly someone else's. Only its metadata is read.
    let root = std::path::Path::new("/root");
    let Ok(meta) = std::fs::symlink_metadata(root) else { return };
    let mine = std::fs::metadata(dir_i_made()).unwrap().uid();
    if meta.uid() == mine {
        return;
    }
    let error = Peers::start(root).err().expect("root's folder was accepted");
    assert_eq!(error.kind(), std::io::ErrorKind::PermissionDenied, "{error}");
    assert!(error.to_string().contains("owned by someone else"), "refused for another reason: {error}");
}

/// A folder this test made, whose owner is therefore the user the test runs as.
fn dir_i_made() -> std::path::PathBuf {
    private_dir("mine")
}

#[test]
fn many_publishes_leave_one_file_and_no_temporary_files() {
    let dir = private_dir("many");
    let a = Peers::start(&dir).unwrap();
    for n in 0..300 {
        a.publish(&json!({"n": n})).unwrap();
    }
    let json_files: Vec<String> = names_in(&dir).into_iter().filter(|n| n.ends_with(".json")).collect();
    assert_eq!(json_files, vec![format!("{}.json", a.id())]);
    assert!(!names_in(&dir).iter().any(|n| n.contains("tmp")), "{:?}", names_in(&dir));
}

#[test]
fn a_reader_never_sees_half_a_publish() {
    let dir = private_dir("whole");
    let writer = Peers::start(&dir).unwrap();
    let reader = Peers::start(&dir).unwrap();
    let id = writer.id().to_string();
    writer.publish(&json!({"fill": "a".repeat(200_000)})).unwrap();
    assert_eq!(reader.others().len(), 1);
    let stop = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
    let flag = stop.clone();
    let thread = std::thread::spawn(move || {
        let mut n = 0u32;
        while !flag.load(std::sync::atomic::Ordering::SeqCst) {
            let fill = if n.is_multiple_of(2) { "a" } else { "b" };
            writer.publish(&json!({"fill": fill.repeat(200_000)})).unwrap();
            n += 1;
        }
        n
    });
    for _ in 0..300 {
        let seen = reader.others();
        assert_eq!(seen.len(), 1, "the writer vanished from the list during a publish");
        assert_eq!(seen[0].id, id);
        let text = seen[0].value["fill"].as_str().unwrap();
        assert_eq!(text.len(), 200_000);
        assert!(text.bytes().all(|b| b == text.as_bytes()[0]), "a mix of two publishes");
    }
    stop.store(true, std::sync::atomic::Ordering::SeqCst);
    assert!(thread.join().unwrap() > 2, "the writer should have published many times meanwhile");
}

#[test]
fn a_value_over_a_megabyte_is_refused_and_the_last_value_stays() {
    let dir = private_dir("huge");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    a.publish(&json!("small")).unwrap();
    let error = a.publish(&json!("x".repeat(1024 * 1024 + 1))).unwrap_err();
    assert_eq!(error.kind(), std::io::ErrorKind::InvalidInput);
    assert_eq!(b.others()[0].value, json!("small"));
}

#[test]
fn publishing_the_same_value_again_changes_nothing() {
    let dir = private_dir("same");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    a.publish(&json!({"x": 1})).unwrap();
    let first = b.others()[0].clone();
    std::thread::sleep(std::time::Duration::from_millis(30));
    a.publish(&json!({"x": 1})).unwrap();
    assert_eq!(b.others()[0], first);
}

#[test]
fn dropping_a_window_removes_its_file() {
    let dir = private_dir("drop");
    let a = Peers::start(&dir).unwrap();
    let b = Peers::start(&dir).unwrap();
    b.publish(&json!(1)).unwrap();
    assert_eq!(a.others().len(), 1);
    drop(b);
    assert!(a.others().is_empty());
    assert_eq!(names_in(&dir).iter().filter(|n| n.ends_with(".json")).count(), 1);
    drop(a);
    assert!(names_in(&dir).is_empty(), "{:?}", names_in(&dir));
}

#[test]
fn a_window_can_be_held_by_one_thread_and_used_from_others() {
    fn send_and_sync<T: Send + Sync>() {}
    send_and_sync::<Peers>();
    send_and_sync::<ecto_peers::Window>();
}
