//! The plan's usage limits, read from Claude Code's own `/usage` text.
//!
//! Claude Code prints lines such as "Current week (all models): 8% used · resets Nov 22, 10pm". Each line that
//! reads that way is a limit, when it stands at the left edge in the limits section (the lines before the first
//! section after them: Claude Code 2.1.358 follows them with "What's contributing to your usage?" and lists of
//! its own). The names are taken from the text, never from a list kept here, so a plan with a limit this code
//! has never seen (another model's) shows up by itself. After the percent, the parts are set apart by " · ":
//! the reset is the one that begins "resets", and any other (2.1.358 adds "day 2 of 7") is passed over.
//!
//! The one limit named here is the rolling five-hour limit, which not every account has. Claude Code's text calls
//! it "Current session"; its status line gives it too, as `rate_limits.five_hour`, with every reply and at no
//! cost (https://code.claude.com/docs/en/statusline). Both are shown under one name, the newer reading winning.

use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

/// What the five-hour limit goes by in the window.
pub const FIVE_HOUR: &str = "5 hour";
/// Claude Code's word for what the five-hour limit runs over.
pub const SESSION: &str = "session";

/// The five-hour limit as a Claude Code session's status line gave it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Window {
    pub percent: u8,
    /// When the window resets, and when this reading was heard: seconds since 1970.
    pub resets_at: i64,
    pub seen_at: i64,
}

/// The five-hour window in a status line's `rate_limits`, when it carries one. An account without that limit, and
/// one whose window has run out, carry none.
pub fn window(rate_limits: &serde_json::Value, now: i64) -> Option<Window> {
    let five = rate_limits.get("five_hour")?;
    let percent = five.get("used_percentage")?.as_f64()?.round().clamp(0.0, 100.0) as u8;
    let resets_at = five.get("resets_at").and_then(|at| at.as_i64().or_else(|| at.as_f64().map(|s| s as i64)))?;
    Some(Window { percent, resets_at, seen_at: now })
}

/// The limits to show: those of the usage text (read at `usage_at`), with the five-hour limit a status line gave
/// put first in place of the text's own when it is the newer of the two. A window past its reset is not shown:
/// nothing has been used of the one that follows it.
pub fn merged(usage: &[Limit], usage_at: i64, five: Option<Window>, now: i64) -> Vec<Limit> {
    let mut limits = usage.to_vec();
    let Some(five) = five.filter(|w| w.resets_at > now) else {
        return limits;
    };
    let from_text = limits.iter().position(|l| l.name == FIVE_HOUR);
    if from_text.is_some() && usage_at >= five.seen_at {
        return limits;
    }
    if let Some(at) = from_text {
        limits.remove(at);
    }
    limits.insert(0, Limit { name: FIVE_HOUR.to_string(), percent: five.percent, resets: String::new(), period: SESSION.to_string(), models: String::new(), resets_at: five.resets_at });
    limits
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Limit {
    /// A short name for the limit, from Claude Code's words ("Week", "Fable"), or `FIVE_HOUR`.
    pub name: String,
    pub percent: u8,
    /// When it resets, in Claude Code's own words; empty when it did not say.
    pub resets: String,
    /// What the limit runs over, in Claude Code's word: "week", or `SESSION` for the five hours.
    pub period: String,
    /// The models it counts, in Claude Code's word ("Fable"); empty when it counts them all.
    pub models: String,
    /// When it resets, in seconds since 1970, where a status line gave that; 0 where only the words are known.
    pub resets_at: i64,
}

fn capitalize(word: &str) -> String {
    let mut chars = word.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
        None => String::new(),
    }
}

/// One line of the text, when it states a limit.
fn parse_line(line: &str) -> Option<Limit> {
    // A limit stands at the left edge. An indented line belongs to a list under a heading.
    let rest = line.trim_end().strip_prefix("Current ")?;
    let (what, after) = rest.split_once(':')?;
    let after = after.trim();
    let (number, tail) = after.split_once('%')?;
    let percent: u8 = number.trim().parse().ok().filter(|p| *p <= 100)?;
    if !tail.trim_start().starts_with("used") {
        return None;
    }
    // "week (all models)" is the week's own limit; "week (Fable)" is Fable's; "session" is the five-hour limit.
    let (name, period, models) = match what.split_once('(') {
        Some((period, inner)) => {
            let inner = inner.trim_end_matches(')').trim();
            let period = period.trim();
            if inner.eq_ignore_ascii_case("all models") {
                (capitalize(period), period, "")
            } else {
                (inner.to_string(), period, inner)
            }
        }
        None if what.trim().eq_ignore_ascii_case(SESSION) => (FIVE_HOUR.to_string(), SESSION, ""),
        None => (capitalize(what.trim()), what.trim(), ""),
    };
    // The parts after "used" are set apart by "·"; the reset is the part that begins "resets", wherever it stands.
    let resets = tail
        .split('·')
        .find_map(|part| part.trim().strip_prefix("resets"))
        .map(|when| when.trim().to_string())
        .unwrap_or_default();
    (!name.is_empty()).then_some(Limit { name, percent, resets, period: period.to_lowercase(), models: models.to_string(), resets_at: 0 })
}

/// Every limit stated in Claude Code's `/usage` text, in the order it gave them. The limits are the lines of the
/// first section that holds any; once a line that is no limit follows them (a heading, such as 2.1.358's "What's
/// contributing to your usage?"), what comes after is another section, and a line there that looks like a limit
/// is not one.
pub fn parse(text: &str) -> Vec<Limit> {
    let mut limits = Vec::new();
    for line in text.lines().filter(|line| !line.trim().is_empty()) {
        match parse_line(line) {
            Some(limit) => limits.push(limit),
            None if !limits.is_empty() => break,
            None => {}
        }
    }
    limits
}

/// Ask Claude Code for the plan's usage. This starts a short Claude Code run that asks no model anything and
/// keeps no session. `None` when Claude Code is not installed, is not signed in, or does not answer in time.
pub fn read(claude: &str) -> Option<Vec<Limit>> {
    let mut child = Command::new(claude)
        .args(["-p", "--no-session-persistence", "/usage"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let deadline = Instant::now() + Duration::from_secs(45);
    loop {
        match child.try_wait().ok()? {
            Some(_) => break,
            None if Instant::now() > deadline => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
            None => std::thread::sleep(Duration::from_millis(100)),
        }
    }
    let mut text = String::new();
    std::io::Read::read_to_string(&mut child.stdout.take()?, &mut text).ok()?;
    let limits = parse(&text);
    (!limits.is_empty()).then_some(limits)
}
