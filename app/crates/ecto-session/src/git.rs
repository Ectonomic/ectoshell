//! A folder's git state, asked of the `git` program itself.

use std::path::Path;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Facts {
    /// The branch's name, or the commit's short id when no branch is checked out.
    pub branch: String,
    /// How many commits the branch has that its own upstream does not. `None` when the branch has no upstream.
    pub ahead: Option<u32>,
    /// Lines added and removed in the folder's files since the last commit.
    pub added: u32,
    pub removed: u32,
}

/// Run git in `dir` and return what it printed, or `None` when it failed or took more than two seconds.
fn git(dir: &Path, args: &[&str]) -> Option<String> {
    let mut child = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        // Reading must never get in the way of a git command the person or Claude is running in the same folder.
        .env("GIT_OPTIONAL_LOCKS", "0")
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let deadline = Instant::now() + Duration::from_secs(2);
    loop {
        match child.try_wait().ok()? {
            Some(status) => {
                let mut out = String::new();
                use std::io::Read;
                child.stdout.take()?.read_to_string(&mut out).ok()?;
                return status.success().then(|| out.trim().to_string());
            }
            None if Instant::now() > deadline => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
            None => std::thread::sleep(Duration::from_millis(5)),
        }
    }
}

/// `git diff --shortstat` prints " 3 files changed, 10 insertions(+), 2 deletions(-)", leaving out a part that is zero.
pub fn parse_shortstat(text: &str) -> (u32, u32) {
    let number_before = |word: &str| -> u32 {
        text.split(',')
            .find(|part| part.contains(word))
            .and_then(|part| part.split_whitespace().next()?.parse().ok())
            .unwrap_or(0)
    };
    (number_before("insertion"), number_before("deletion"))
}

/// The folder's git state, or `None` when the folder is not inside a repository.
pub fn facts(dir: &Path) -> Option<Facts> {
    if git(dir, &["rev-parse", "--is-inside-work-tree"])? != "true" {
        return None;
    }
    let mut branch = git(dir, &["rev-parse", "--abbrev-ref", "HEAD"]).unwrap_or_default();
    if branch.is_empty() || branch == "HEAD" {
        // No branch checked out, or a repository with no commit yet.
        branch = git(dir, &["rev-parse", "--short", "HEAD"])
            .or_else(|| git(dir, &["symbolic-ref", "--short", "HEAD"]))
            .unwrap_or_default();
    }
    let ahead = git(dir, &["rev-list", "--count", "@{upstream}..HEAD"]).and_then(|n| n.parse().ok());
    let (added, removed) = git(dir, &["diff", "--shortstat", "HEAD"]).map(|s| parse_shortstat(&s)).unwrap_or((0, 0));
    Some(Facts { branch, ahead, added, removed })
}
