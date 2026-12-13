//! The program's own prompt at the bottom of the screen.
//!
//! A window that gives the person its own place to write (a box under the terminal) does not want the program's
//! prompt drawn as well: the shell's `user@host:~$` line, or Claude Code's ruled box with `❯` in it. This finds
//! that prompt in the screen's text, so the view can leave those rows undrawn and the box can carry what they
//! said. It reads rows of text only; what a row looks like is all it knows.
//!
//! The box also types into the program as the person writes (so the program's own helps answer: the shell's
//! Tab, Claude Code's lists of commands and files), and so two more things are read here: what the program's
//! own line holds up to its cursor, and where Claude Code's list under its prompt box starts, which the view
//! draws after all.

/// Whose prompt to look for.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TailKind {
    /// A shell waiting at its prompt: the last line with anything on it.
    Shell,
    /// Claude Code's prompt box: a rule, the `❯` line or lines, a rule, and its footer under that.
    Claude,
    /// Claude Code's own question about a tool ("Do you want to proceed?"), from the rule above it down.
    Asking,
}

/// The rows of the program's prompt, counted from the top of the screen.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Tail {
    pub from: u16,
    /// The last row that holds any of it.
    pub until: u16,
    /// What the prompt says that the window should carry: a shell's prompt words, Claude Code's footer line.
    pub text: String,
    /// Claude Code's own list under its prompt box (commands after a slash, files after an at sign): the first of
    /// its rows, which run to `until`. The view draws these.
    pub list_from: Option<u16>,
    /// The words of that list's rows, top to bottom, for the window to show as the menu of its writing box.
    pub list: Vec<String>,
    /// What the program's own line holds from its start to the cursor, when the cursor is on it. A shell's line
    /// starts with its prompt words. Claude Code's starts after its mark, with the mark put before it when it
    /// is not the usual one (`!ls` is its shell mode, drawn as `! ls`); a new line in it is a new line here,
    /// though a long line Claude Code folded by itself reads as two.
    pub line: Option<String>,
    /// The prompt's rows stay drawn: a prompt the shell marks is left on the screen, where it shows as soon as the
    /// command before it has ended, and the window's box carries its words as well. (Otherwise the rows are left
    /// undrawn and the box stands in for them.)
    pub drawn: bool,
    /// Claude Code's mark for Remote Control, when one stands at the right end of a row under its prompt box.
    pub remote: Option<Remote>,
}

/// Claude Code's mark for Remote Control (a session that can be carried on from a phone or a browser). It stands at
/// the right end of a row under the prompt box: "/rc active", "/rc connecting…", "/rc reconnecting" or "/rc failed"
/// where there is room, and "/rc" alone where there is not, with how things stand told by its color (seen with
/// Claude Code 2.1.328 on November 19, 2026).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Remote {
    /// The row of the screen the mark is on.
    pub row: u16,
    /// How things stand, in Claude Code's own word: "active", "connecting", "reconnecting" or "failed". Empty for
    /// the mark alone: the row's text does not say.
    pub word: String,
}

/// The ways Claude Code writes its mark for Remote Control, the longest first, each with its word.
const REMOTE_MARKS: [(&str, &str); 6] = [
    ("/rc reconnecting", "reconnecting"),
    ("/rc connecting…", "connecting"),
    ("/rc connecting...", "connecting"),
    ("/rc active", "active"),
    ("/rc failed", "failed"),
    ("/rc", ""),
];

/// A row that ends with Claude Code's mark for Remote Control: what stands before the mark, and the mark's word.
/// The mark is the row's last thing, with the row's start or two blanks before it.
pub fn remote_mark(row: &str) -> Option<(&str, &'static str)> {
    let text = row.trim_end();
    REMOTE_MARKS.iter().find_map(|(mark, word)| {
        let before = text.strip_suffix(mark)?;
        (before.trim().is_empty() || before.ends_with("  ")).then_some((before.trim_end(), *word))
    })
}

/// Where the cursor is, for reading the program's line: its row, and how many characters of that row's text
/// come before it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cursor {
    pub row: usize,
    pub chars: usize,
}

/// The marks Claude Code starts its prompt line with: the usual one, and the one for its shell mode.
const MARKS: [char; 2] = ['❯', '!'];

/// A line of Claude Code's prompt box: its mark within the first three columns, then a blank of any kind or the
/// row's end.
/// Gives where the mark is, in characters.
fn prompt_mark(row: &str) -> Option<(usize, char)> {
    let at = row.chars().take(3).position(|c| c != ' ')?;
    let mut rest = row.chars().skip(at);
    let mark = rest.next().filter(|c| MARKS.contains(c))?;
    // (Claude Code writes a blank that does not break after its mark, not an ordinary one.)
    rest.next().is_none_or(char::is_whitespace).then_some((at, mark))
}

/// How many blanks a row starts with.
fn indent(row: &str) -> usize {
    row.chars().take_while(|c| *c == ' ').count()
}

/// A horizontal rule: a row drawn mostly of `─`, starting and ending with it. Claude Code's upper rule may carry
/// the session's name inside it.
fn is_rule(row: &str) -> bool {
    let row = row.trim();
    let lines = row.chars().filter(|c| *c == '─').count();
    row.starts_with('─') && row.ends_with('─') && lines >= 8 && lines * 2 >= row.chars().count()
}

fn last_with_words(rows: &[(String, bool)]) -> Option<usize> {
    rows.iter().rposition(|(text, _)| !text.trim().is_empty())
}

/// The characters of a row from `begin` to `end`, as far as the row goes.
fn span(row: &str, begin: usize, end: usize) -> String {
    row.chars().skip(begin).take(end.saturating_sub(begin)).collect()
}

/// Where a shell said its prompt is, by the marks it sends (see `blocks`): the row the prompt starts on, and the
/// row and the column where what is typed starts.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Marked {
    pub from: usize,
    pub typed: Option<(usize, usize)>,
}

/// Find the prompt in the screen's rows (each row's text, and whether it wraps onto the next row). With the
/// cursor's place, what the program's own line holds is read too.
pub fn find(kind: TailKind, rows: &[(String, bool)], cursor: Option<Cursor>) -> Option<Tail> {
    find_marked(kind, rows, cursor, None)
}

/// The same, with what a shell's marks say of its prompt. A marked prompt is found whatever it looks like, and
/// it stays drawn (`Tail::drawn`): it is on the screen as soon as the command before it has ended, as in any
/// terminal, and the box shows its words before what is typed as well. The rows found are those of the line the
/// command is typed on; the words are all of the prompt up to where the typing starts (each line of it before
/// the last followed by a blank).
pub fn find_marked(kind: TailKind, rows: &[(String, bool)], cursor: Option<Cursor>, marked: Option<Marked>) -> Option<Tail> {
    let cursor = cursor.filter(|c| c.row < rows.len());
    if let (TailKind::Shell, Some(marked)) = (kind, marked.filter(|m| m.from < rows.len())) {
        let line_of = |row: usize, chars: usize| {
            let mut start = row;
            while start > 0 && rows[start - 1].1 {
                start -= 1;
            }
            let mut line: String = rows[start..row].iter().map(|(text, _)| text.as_str()).collect();
            line.push_str(&span(&rows[row].0, 0, chars));
            line
        };
        let typed = marked.typed.filter(|(row, _)| *row < rows.len() && *row >= marked.from);
        // The line the command is typed on, from where it starts (a long line wraps onto more rows).
        let from = match typed {
            Some((row, _)) => {
                let mut start = row;
                while start > marked.from && rows[start - 1].1 {
                    start -= 1;
                }
                start
            }
            None => marked.from,
        };
        let until = last_with_words(rows).unwrap_or(from).max(cursor.map_or(from, |c| c.row)).max(from);
        let text = match typed {
            Some((row, column)) => {
                // The lines of the prompt above that one, then that line's own words.
                let start = from;
                let mut words = String::new();
                for (text, wraps) in &rows[marked.from..start] {
                    words.push_str(if *wraps { text.as_str() } else { text.trim_end() });
                    if !wraps {
                        words.push(' ');
                    }
                }
                words.push_str(&line_of(row, column));
                words
            }
            None => rows[from..=until].iter().map(|(text, _)| text.as_str()).collect(),
        };
        let line = cursor.map(|c| line_of(c.row, c.chars));
        return Some(Tail { from: from as u16, until: until as u16, text: text.trim_end().to_string(), list_from: None, list: Vec::new(), line, drawn: true, remote: None });
    }
    let last = last_with_words(rows)?;
    match kind {
        TailKind::Shell => {
            // The last line with words on it, from where it starts: a long prompt wraps onto more rows.
            let mut from = last;
            while from > 0 && rows[from - 1].1 {
                from -= 1;
            }
            let text: String = rows[from..=last].iter().map(|(text, _)| text.as_str()).collect();
            // The shell's line is the one the cursor is on, from where it starts. (Not always the last with
            // words: some shells list what a Tab could mean under the line.)
            let line = cursor.map(|c| {
                let mut start = c.row;
                while start > 0 && rows[start - 1].1 {
                    start -= 1;
                }
                let mut line: String = rows[start..c.row].iter().map(|(text, _)| text.as_str()).collect();
                line.push_str(&span(&rows[c.row].0, 0, c.chars));
                line
            });
            Some(Tail { from: from as u16, until: last as u16, text: text.trim_end().to_string(), list_from: None, list: Vec::new(), line, drawn: false, remote: None })
        }
        TailKind::Claude => {
            // The lowest marked line with a rule right above it and, under it, the rule that closes the box. (The
            // chosen row of Claude Code's own list also starts with the mark and sits right under a rule, but
            // no rule follows it.)
            let (prompt, close, (mark_at, mark)) = (1..=last).rev().find_map(|y| {
                let mark = prompt_mark(&rows[y].0).filter(|_| is_rule(&rows[y - 1].0))?;
                let close = (y + 1..=last.min(y + 12)).find(|&below| is_rule(&rows[below].0))?;
                Some((y, close, mark))
            })?;
            // Under the box: Claude Code's footer, which the window's box carries, or its list of what the
            // words so far could mean, which is drawn. A list's rows start further in than the footer does,
            // or with the mark of the row chosen.
            let first = (close + 1..=last).find(|&y| !rows[y].0.trim().is_empty());
            // (The footer of Claude Code's shell mode starts with that mode's mark: "! for shell mode".)
            let listed = first.is_some_and(|y| indent(&rows[y].0) >= 4 || prompt_mark(&rows[y].0).is_some_and(|(_, mark)| mark == MARKS[0]));
            // Its mark for Remote Control is told apart from the footer's words: the window shows it in its own
            // place. (Not looked for among a list's rows, which are commands and what is said of them.)
            let mut remote = None;
            let mut footer: Vec<&str> = Vec::new();
            for (y, (text, _)) in rows.iter().enumerate().take(last + 1).skip(close + 1) {
                let mut words = text.trim();
                if !listed && remote.is_none() {
                    if let Some((before, word)) = remote_mark(text) {
                        remote = Some(Remote { row: y as u16, word: word.to_string() });
                        words = before.trim();
                    }
                }
                if !words.is_empty() {
                    footer.push(words);
                }
            }
            let line = cursor.filter(|c| (prompt..close).contains(&c.row)).map(|c| {
                let mut line = if mark == MARKS[0] { String::new() } else { mark.to_string() };
                for y in prompt..=c.row {
                    // The words start two columns in: after the mark and a blank, and under them on later rows.
                    let begin = if y == prompt { mark_at + 2 } else { 2 };
                    if y == c.row {
                        line.push_str(&span(&rows[y].0, begin, c.chars));
                    } else {
                        line.push_str(span(&rows[y].0, begin, usize::MAX).trim_end());
                        if !rows[y].1 {
                            line.push('\n');
                        }
                    }
                }
                line
            });
            let list_from = first.filter(|_| listed);
            Some(Tail {
                from: (prompt - 1) as u16,
                until: last as u16,
                text: if listed { String::new() } else { footer.join("   ") },
                list_from: list_from.map(|y| y as u16),
                list: list_from.map_or_else(Vec::new, |y| rows[y..=last].iter().map(|(text, _)| text.trim_end().to_string()).collect()),
                line,
                drawn: false,
                remote,
            })
        }
        TailKind::Asking => {
            let question = (0..=last).rev().find(|&y| rows[y].0.contains("Do you want to"))?;
            let from = (question.saturating_sub(30)..question).rev().find(|&y| is_rule(&rows[y].0))?;
            Some(Tail { from: from as u16, until: last as u16, text: String::new(), list_from: None, list: Vec::new(), line: None, drawn: false, remote: None })
        }
    }
}
