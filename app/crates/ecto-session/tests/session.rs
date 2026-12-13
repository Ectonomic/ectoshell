//! The session crate used from outside: real programs, real folders, a real git repository made for the test.

use ecto_session::{display_folder, folder, foreground, git, snapshot};
use std::path::Path;
use std::process::{Command, Stdio};

fn run(dir: &Path, program: &str, args: &[&str]) {
    let status = Command::new(program)
        .current_dir(dir)
        .args(args)
        .env("GIT_AUTHOR_NAME", "Test")
        .env("GIT_AUTHOR_EMAIL", "test@example.invalid")
        .env("GIT_COMMITTER_NAME", "Test")
        .env("GIT_COMMITTER_EMAIL", "test@example.invalid")
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        .env("GIT_CONFIG_SYSTEM", "/dev/null")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .unwrap_or_else(|e| panic!("{program} did not start: {e}"));
    assert!(status.success(), "{program} {args:?} failed in {}", dir.display());
}

/// A new, empty folder for one test, removed when the value is dropped.
struct Scratch(std::path::PathBuf);
impl Scratch {
    fn new(name: &str) -> Scratch {
        let dir = std::env::temp_dir().join(format!("ecto-session-test-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        Scratch(dir.canonicalize().unwrap())
    }
}
impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

#[test]
fn a_folder_outside_git_has_no_facts() {
    let scratch = Scratch::new("plain");
    assert_eq!(git::facts(&scratch.0), None);
}

#[test]
fn branch_commits_waiting_and_changed_lines() {
    let scratch = Scratch::new("repo");
    let (work, remote) = (scratch.0.join("work"), scratch.0.join("remote.git"));
    std::fs::create_dir_all(&work).unwrap();
    run(&scratch.0, "git", &["init", "--quiet", "--bare", "remote.git"]);
    run(&work, "git", &["init", "--quiet", "--initial-branch", "trunk"]);
    std::fs::write(work.join("a.txt"), "one\ntwo\nthree\n").unwrap();
    run(&work, "git", &["add", "a.txt"]);
    run(&work, "git", &["commit", "--quiet", "-m", "first"]);

    // No upstream yet: the branch is known, the count is not.
    let facts = git::facts(&work).expect("a repository");
    assert_eq!(facts.branch, "trunk");
    assert_eq!(facts.ahead, None);
    assert_eq!((facts.added, facts.removed), (0, 0));

    run(&work, "git", &["remote", "add", "origin", remote.to_str().unwrap()]);
    run(&work, "git", &["push", "--quiet", "--set-upstream", "origin", "trunk"]);
    assert_eq!(git::facts(&work).unwrap().ahead, Some(0));

    for n in 0..2 {
        std::fs::write(work.join("b.txt"), format!("commit {n}\n")).unwrap();
        run(&work, "git", &["add", "b.txt"]);
        run(&work, "git", &["commit", "--quiet", "-m", "more"]);
    }
    assert_eq!(git::facts(&work).unwrap().ahead, Some(2), "two commits are waiting for push");

    // Change one line and add two: the working folder against the last commit.
    std::fs::write(work.join("a.txt"), "one\nTWO\nthree\nfour\nfive\n").unwrap();
    let facts = git::facts(&work).unwrap();
    assert_eq!((facts.added, facts.removed), (3, 1));

    // A folder inside the repository gives the same answer.
    std::fs::create_dir_all(work.join("deep/er")).unwrap();
    assert_eq!(git::facts(&work.join("deep/er")).unwrap().branch, "trunk");
}

#[test]
fn shortstat_lines_are_read() {
    assert_eq!(git::parse_shortstat(" 3 files changed, 10 insertions(+), 2 deletions(-)"), (10, 2));
    assert_eq!(git::parse_shortstat(" 1 file changed, 1 insertion(+)"), (1, 0));
    assert_eq!(git::parse_shortstat(" 1 file changed, 4 deletions(-)"), (0, 4));
    assert_eq!(git::parse_shortstat(""), (0, 0));
}

#[test]
fn the_home_folder_is_written_with_a_tilde() {
    let home = std::env::var("HOME").unwrap();
    assert_eq!(display_folder(Path::new(&home)), "~");
    assert_eq!(display_folder(Path::new(&format!("{home}/dev/thing"))), "~/dev/thing");
    assert_eq!(display_folder(Path::new("/usr/share")), "/usr/share");
    assert_eq!(display_folder(Path::new(&format!("{home}-other"))), format!("{home}-other"));
}

#[test]
fn a_programs_folder_is_read_from_outside() {
    let scratch = Scratch::new("cwd");
    let mut child = Command::new("sleep").arg("5").current_dir(&scratch.0).spawn().unwrap();
    assert_eq!(folder(child.id() as i32).as_deref(), Some(scratch.0.as_path()));
    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn a_program_without_a_terminal_has_nothing_in_front() {
    // The test runner's own children have no terminal of their own in front when run without one; either way
    // the call must answer, not hang or panic.
    let mut child = Command::new("sleep").arg("5").stdin(Stdio::null()).spawn().unwrap();
    let _ = foreground(child.id() as i32);
    let _ = snapshot(child.id() as i32);
    child.kill().unwrap();
    child.wait().unwrap();
}
