//! A shell's commands as blocks: where each one's prompt, typed words and output are, and how it ended.
//!
//! A shell says so itself, with the marks most terminals read (OSC 133, first FinalTerm's): `A` where a prompt
//! starts, `B` where the typed command starts, `C` where the command's output starts, and `D;<code>` when the
//! command has ended, with its exit code. A shell sends them only when it is set up to (see the window crate's
//! shell setup files); a shell that sends none simply has no blocks.
//!
//! The marks carry no place. A mark's place is where the cursor is when the mark goes by, so the bytes are fed to
//! the terminal up to each mark and the cursor is read there (the reader does that; this module finds the marks).

/// One of a shell's marks.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mark {
    /// A prompt starts here.
    Prompt,
    /// The prompt is over: what follows is typed by the person.
    Typed,
    /// The command was taken: what follows is its output.
    Output,
    /// The command ended, with this exit code when the shell gave one.
    Done(Option<i32>),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum State {
    #[default]
    Ground,
    /// After an escape character.
    Escape,
    /// Inside an operating system command, collecting its words.
    Command,
    /// Inside one, after an escape character: a backslash ends the command.
    CommandEscape,
}

/// Finds the marks in a program's output, however the output is cut into pieces.
#[derive(Debug, Default)]
pub struct Scanner {
    state: State,
    body: Vec<u8>,
}

/// A mark's words are short; a longer command is some other one, and is not kept.
const LONGEST: usize = 64;

impl Scanner {
    /// Take the next bytes. Gives each mark found, with how many of these bytes come before the end of its
    /// sequence: the cursor is where the mark is once that many have been fed to the terminal.
    pub fn feed(&mut self, bytes: &[u8]) -> Vec<(usize, Mark)> {
        let mut found = Vec::new();
        for (at, &byte) in bytes.iter().enumerate() {
            self.state = match (self.state, byte) {
                (State::Ground, 0x1b) | (State::Escape, 0x1b) => State::Escape,
                (State::Escape, b']') => {
                    self.body.clear();
                    State::Command
                }
                (State::Command, 0x07) | (State::CommandEscape, b'\\') => {
                    if let Some(mark) = mark_of(&self.body) {
                        found.push((at + 1, mark));
                    }
                    State::Ground
                }
                (State::Command, 0x1b) => State::CommandEscape,
                (State::Command, _) => {
                    if self.body.len() <= LONGEST {
                        self.body.push(byte);
                    }
                    State::Command
                }
                // An escape inside a command that is not its end starts something else.
                (State::CommandEscape, b']') => {
                    self.body.clear();
                    State::Command
                }
                (State::CommandEscape, 0x1b) => State::Escape,
                _ => State::Ground,
            };
        }
        found
    }
}

fn mark_of(body: &[u8]) -> Option<Mark> {
    let rest = body.strip_prefix(b"133;")?;
    if body.len() > LONGEST {
        return None;
    }
    let (kind, more) = rest.split_first()?;
    // A mark's letter stands alone or is followed by its own fields.
    if !matches!(more.first(), None | Some(b';')) {
        return None;
    }
    match kind {
        b'A' => Some(Mark::Prompt),
        b'B' => Some(Mark::Typed),
        b'C' => Some(Mark::Output),
        b'D' => {
            let code = more.get(1..).and_then(|fields| fields.split(|b| *b == b';').next()).and_then(|first| std::str::from_utf8(first).ok()).and_then(|text| text.parse().ok());
            Some(Mark::Done(code))
        }
        _ => None,
    }
}

/// How a block's command stands.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ended {
    /// Still running.
    Not,
    /// With this exit code; `None` when the shell gave none.
    With(Option<i32>),
}

/// One command's rows, as the view shows them: the rows count from the top of the view, and may lie above it
/// (below zero) or below it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Block {
    pub id: u32,
    /// The first row of the block (its prompt) and its last.
    pub first: i32,
    pub last: i32,
    /// The first row of the command's output.
    pub output: i32,
    pub ended: Ended,
    /// How long the command ran, or has run so far, in milliseconds.
    pub ms: u64,
    /// Whether the typed command's place is known, so its words can be read (see `Term::block_command`).
    pub command_known: bool,
}

impl Block {
    /// The command ended with an exit code other than zero.
    pub fn failed(&self) -> bool {
        matches!(self.ended, Ended::With(Some(code)) if code != 0)
    }
}
