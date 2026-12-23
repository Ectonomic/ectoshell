//! Finding the program's own prompt in the screen's text, from outside the crate. The screens are written as the
//! real programs draw them (Claude Code 2.1.325's, read from a window on November 16, 2026).

use ecto_term::tail::{find, find_full_screen, Cursor, Tail, TailKind};

fn screen(text: &str) -> Vec<(String, bool)> {
    text.lines().map(|line| (line.to_string(), false)).collect()
}

#[test]
fn a_shells_prompt_is_the_last_line_with_words_from_where_it_starts() {
    let rows = screen("$ ls\nnotes.txt\nguest@host:~/dev$ \n\n");
    assert_eq!(find(TailKind::Shell, &rows, None), Some(Tail { remote: None, drawn: false, from: 2, until: 2, text: "guest@host:~/dev$".into(), list_from: None, list: vec![], line: None }));
    // A prompt too long for one row wraps: its rows are one line.
    let mut rows = screen("done\nguest@host:~/a/very/long/fol\nder$ \n");
    rows[1].1 = true;
    assert_eq!(find(TailKind::Shell, &rows, None), Some(Tail { remote: None, drawn: false, from: 1, until: 2, text: "guest@host:~/a/very/long/folder$".into(), list_from: None, list: vec![], line: None }));
    assert_eq!(find(TailKind::Shell, &screen("\n\n"), None), None, "an empty screen has no prompt");
}

const CLAUDE: &str = "\
● The Chart panel now shows the commits.

✻ Worked for 13s · done 5:21 PM

──────────────────────────────── Ectoshell Test Session ─
❯ 
─────────────────────────────────────────────────────────
  ⏸ manual mode on
";

#[test]
fn claude_codes_prompt_box_is_found_with_its_footer() {
    assert_eq!(find(TailKind::Claude, &screen(CLAUDE), None), Some(Tail { remote: None, drawn: false, from: 4, until: 7, text: "⏸ manual mode on".into(), list_from: None, list: vec![], line: None }));
    // What the person asked earlier is drawn with the same mark, but no rule above it: it is not the box.
    let earlier = "❯ open the page\n\n● Opened.\n";
    assert_eq!(find(TailKind::Claude, &screen(earlier), None), None);
    // A box that is still being drawn (no closing rule yet) is not hidden half way.
    let half = "● Done.\n\n────────────────────────────────\n❯ \n";
    assert_eq!(find(TailKind::Claude, &screen(half), None), None);
    // Words already in the box, on two lines, and a footer of two lines.
    let typed = "● Done.\n────────────────────────────────\n❯ first line\n  second line\n────────────────────────────────\n  ⏵⏵ auto mode on (shift+tab to cycle)\n  2 tasks\n";
    assert_eq!(find(TailKind::Claude, &screen(typed), None), Some(Tail { remote: None, drawn: false, from: 1, until: 6, text: "⏵⏵ auto mode on (shift+tab to cycle)   2 tasks".into(), list_from: None, list: vec![], line: None }));
}

const ASKING: &str = "\
● Bash(printf '\\n' > README.md)
  ⎿  Waiting…

─────────────────────────────────────────────────────────
 Bash command
 Create a README containing one blank line
╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌
 printf '\\n' > README.md
╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌
 Do you want to proceed?
 ❯ 1. Yes
   2. Yes, and always allow access to /home from this project
   3. No

 Esc to cancel · Tab to amend
──────────────────────────────── Ectoshell Test Session ─
";

#[test]
fn claude_codes_own_question_is_found_from_the_rule_above_it() {
    assert_eq!(find(TailKind::Asking, &screen(ASKING), None), Some(Tail { remote: None, drawn: false, from: 3, until: 15, text: String::new(), list_from: None, list: vec![], line: None }));
    // Its numbered answers carry the prompt's mark, but this is not the prompt box.
    assert_eq!(find(TailKind::Claude, &screen(ASKING), None), None);
    assert_eq!(find(TailKind::Asking, &screen(CLAUDE), None), None, "no question on the screen, nothing to hide");
}

/// The screen as rows of the terminal's full width, the way the terminal hands them over.
fn wide(text: &str) -> Vec<(String, bool)> {
    text.lines().map(|line| (format!("{line:<70}"), false)).collect()
}

fn at(row: usize, chars: usize) -> Option<Cursor> {
    Some(Cursor { row, chars })
}

/// Claude Code 2.1.326 with "/cl" typed at its prompt: its own list of commands under the prompt box, the chosen
/// row starting with the prompt's mark, right under the closing rule.
const LISTED: &str = "▝▜██████▀  Haiku 5.5 · Claude Ultra
──────────────────────────────────────────────────────────────────────
❯ /cl
──────────────────────────────────────────────────────────────────────
  ❯ /clear                      Start a new session with empty
                                context; previous session stays on …
    /claude-api                 Build and debug apps that use the C…
    ↓ 39 more";

#[test]
fn claude_codes_own_list_is_found_under_its_prompt_box_and_not_taken_for_the_prompt() {
    let found = find(TailKind::Claude, &wide(LISTED), at(2, 5)).unwrap();
    assert_eq!((found.from, found.until), (1, 7), "the box is the real prompt's, not the chosen row of the list");
    assert_eq!(found.list_from, Some(4));
    assert_eq!(found.list.len(), 4, "the list's rows are handed over as words, for the window's own menu");
    assert_eq!(found.list[0].trim_start(), "❯ /clear                      Start a new session with empty");
    assert_eq!(found.list[3].trim(), "↓ 39 more");
    assert_eq!(found.text, "", "a list is not a footer for the box to carry");
    assert_eq!(found.line.as_deref(), Some("/cl"));
    // Files after an at sign: no row is chosen yet, and every row starts four columns in.
    let files = "──────────────────────────────────────────────────────────────────────
❯ see @
──────────────────────────────────────────────────────────────────────
    + src/
    + README.md";
    let found = find(TailKind::Claude, &wide(files), at(1, 7)).unwrap();
    assert_eq!((found.list_from, found.line.as_deref()), (Some(3), Some("see @")));
    // The footer is no list: it starts two columns in.
    let footer = "──────────────────────────────────────────────────────────────────────
❯ hello
──────────────────────────────────────────────────────────────────────
  ⏵⏵ auto mode on (shift+tab to cycle)            ◐ medium · /effort";
    let found = find(TailKind::Claude, &wide(footer), at(1, 7)).unwrap();
    assert_eq!(found.list_from, None);
    assert_eq!(found.text, "⏵⏵ auto mode on (shift+tab to cycle)            ◐ medium · /effort");
}

#[test]
fn the_programs_own_line_is_read_up_to_its_cursor() {
    // What Claude Code suggests in gray after the cursor is not what was typed: an empty line's hint, and the
    // words a command takes.
    let hint = "──────────────────────────────────────────────────────────────────────
❯ Try \"refactor <filepath>\"
──────────────────────────────────────────────────────────────────────
  ⏵⏵ auto mode on (shift+tab to cycle)";
    assert_eq!(find(TailKind::Claude, &wide(hint), at(1, 2)).unwrap().line.as_deref(), Some(""));
    let taken = hint.replace("❯ Try \"refactor <filepath>\"", "❯ /model  [model]");
    assert_eq!(find(TailKind::Claude, &wide(&taken), at(1, 9)).unwrap().line.as_deref(), Some("/model "));
    // Several lines: later ones start under the first one's words. A blank the person typed last is kept.
    let lines = "──────────────────────────────────────────────────────────────────────
❯ hello there
  second
──────────────────────────────────────────────────────────────────────
  ⏵⏵ auto mode on (shift+tab to cycle)";
    assert_eq!(find(TailKind::Claude, &wide(lines), at(2, 8)).unwrap().line.as_deref(), Some("hello there\nsecond"));
    assert_eq!(find(TailKind::Claude, &wide(lines), at(2, 9)).unwrap().line.as_deref(), Some("hello there\nsecond "));
    assert_eq!(find(TailKind::Claude, &wide(lines), at(1, 7)).unwrap().line.as_deref(), Some("hello"));
    // Claude Code's shell mode has its own mark, and the line starts with it as the person typed it.
    let shell = lines.replace("❯ hello there\n  second", "! ls -la");
    let found = find(TailKind::Claude, &wide(&shell), at(1, 8)).unwrap();
    assert_eq!((found.from, found.line.as_deref()), (0, Some("!ls -la")));
    // That mode's footer starts with its mark, and is a footer all the same.
    let footed = shell.replace("  ⏵⏵ auto mode on (shift+tab to cycle)", "  ! for shell mode");
    let found = find(TailKind::Claude, &wide(&footed), at(1, 8)).unwrap();
    assert_eq!((found.list_from, found.text.as_str()), (None, "! for shell mode"));
    // The real Claude Code (2.1.326) writes a blank that does not break after its mark.
    let real = hint.replace("❯ Try", "❯\u{a0}Try");
    let found = find(TailKind::Claude, &wide(&real), at(1, 2)).unwrap();
    assert_eq!((found.from, found.line.as_deref()), (0, Some("")));
    // A cursor that is not on the prompt's lines says nothing of them, and no cursor says nothing.
    assert_eq!(find(TailKind::Claude, &wide(lines), at(4, 3)).unwrap().line, None);
    assert_eq!(find(TailKind::Claude, &wide(lines), None).unwrap().line, None);

    // A shell: the line the cursor is on, from where it starts, prompt words and all.
    let mut rows = wide("guest@host:~/dev$ ls READ");
    assert_eq!(find(TailKind::Shell, &rows, at(0, 25)).unwrap().line.as_deref(), Some("guest@host:~/dev$ ls READ"));
    assert_eq!(find(TailKind::Shell, &rows, at(0, 18)).unwrap().line.as_deref(), Some("guest@host:~/dev$ "));
    // A line that wraps is one line; a shell that lists what a Tab could mean under the line does not move it.
    rows = vec![("guest@host:~/a/very/long/fold".to_string(), true), ("er$ git ch".to_string() + &" ".repeat(19), false), ("checkout  cherry  cherry-pick".to_string(), false)];
    let found = find(TailKind::Shell, &rows, at(1, 10)).unwrap();
    assert_eq!(found.line.as_deref(), Some("guest@host:~/a/very/long/folder$ git ch"));
}

#[test]
fn a_prompt_the_shell_marks_gives_the_box_its_words_and_the_line_the_command_is_typed_on() {
    use ecto_term::tail::{find_marked, Marked};
    // A prompt of two lines whose second is empty: the folder on a line, and the command typed under it.
    let rows = screen("one\ntwo\n~/dev/site  git:(main)\n\n\n");
    let waiting = Some(Cursor { row: 3, chars: 0 });
    let found = find_marked(TailKind::Shell, &rows, waiting, Some(Marked { from: 2, typed: Some((3, 0)) }));
    assert_eq!(
        found,
        Some(Tail { remote: None, from: 3, until: 3, text: "~/dev/site  git:(main)".into(), list_from: None, list: vec![], line: Some(String::new()), drawn: true }),
        "the line under the folder's is the box's, the folder's line stays on the screen, and the prompt's words are the folder's line"
    );
    // Without the marks only the folder's line would be found, and the empty line under it left on the screen.
    assert_eq!(find_marked(TailKind::Shell, &rows, waiting, None).map(|t| (t.from, t.until, t.text)), Some((2, 2, "~/dev/site  git:(main)".to_string())));
    // With words typed under it (a Tab being answered) the prompt is the same rows and the same words.
    let rows = screen("one\ntwo\n~/dev/site  git:(main)\ngit sta\n\n");
    let found = find_marked(TailKind::Shell, &rows, Some(Cursor { row: 3, chars: 7 }), Some(Marked { from: 2, typed: Some((3, 0)) })).unwrap();
    assert_eq!((found.from, found.until, found.text.as_str(), found.line.as_deref()), (3, 3, "~/dev/site  git:(main)", Some("git sta")));
    // A marked prompt of one line (Ectoshell's own: the folder, then the command beside it) carries its words up to
    // where the typing starts, and stays drawn.
    let rows = screen("done\ncheck$ ls -l\n\n");
    let found = find_marked(TailKind::Shell, &rows, Some(Cursor { row: 1, chars: 12 }), Some(Marked { from: 1, typed: Some((1, 7)) })).unwrap();
    assert_eq!((found.from, found.until, found.text.as_str(), found.line.as_deref(), found.drawn), (1, 1, "check$", Some("check$ ls -l"), true));
    // Marks that point past the screen are not believed.
    assert_eq!(find_marked(TailKind::Shell, &rows, None, Some(Marked { from: 9, typed: None })).map(|t| t.from), Some(1));
    // Claude Code's prompt is found by its own look, whatever a shell marked before it started.
    assert_eq!(find_marked(TailKind::Claude, &screen(CLAUDE), None, Some(Marked { from: 0, typed: None })), find(TailKind::Claude, &screen(CLAUDE), None));
}

#[test]
fn claude_codes_mark_for_remote_control_is_told_apart_from_its_footer() {
    use ecto_term::tail::{remote_mark, Remote};
    // In a narrow terminal the mark is "/rc" alone at the right end of the footer's row (Claude Code 2.1.328).
    let narrow = "● Done.\n────────────────────────────────\n❯ \n────────────────────────────────\n  ⏵⏵ auto mode on (shift+tab to cycle)                           /rc\n";
    let found = find(TailKind::Claude, &screen(narrow), None).expect("the prompt box");
    assert_eq!(found.text, "⏵⏵ auto mode on (shift+tab to cycle)", "the mark is not part of the footer's words");
    assert_eq!(found.remote, Some(Remote { row: 4, word: String::new() }), "the mark alone says nothing in words");
    // With room it carries Claude Code's word, and it can stand on a row of its own under the footer.
    for (mark, word) in [("/rc active", "active"), ("/rc connecting…", "connecting"), ("/rc reconnecting", "reconnecting"), ("/rc failed", "failed")] {
        let wide = format!("● Done.\n────────────────\n❯ \n────────────────\n  ⏸ manual mode on              ● high · /effort\n                                  {mark}\n");
        let found = find(TailKind::Claude, &screen(&wide), None).expect("the prompt box");
        assert_eq!(found.remote, Some(Remote { row: 5, word: word.to_string() }));
        assert_eq!(found.text, "⏸ manual mode on              ● high · /effort");
    }
    // No mark, no word: a footer that only speaks of the command is not the mark, and neither is a list's row.
    assert_eq!(find(TailKind::Claude, &screen(CLAUDE), None).and_then(|tail| tail.remote), None);
    assert_eq!(remote_mark("  run /rc"), None);
    assert_eq!(remote_mark("  type /remote-control or /rc"), None);
    let listed = "● Done.\n────────────────\n❯ /r\n────────────────\n  ❯ /remote-control      Carry on from your phone  /rc\n    /resume              Take up an old session\n";
    let found = find(TailKind::Claude, &screen(listed), None).expect("the prompt box");
    assert_eq!(found.remote, None);
}

/// Claude Code 2.1.353 in its full-screen mode (seen on December 19, 2026), with a slash typed: the list lies above the box.
const FULL_SCREEN: &str = "● Here is the code:

    /etc/hosts is the file to look at

  ❯ /model                      Switch model (currently Sonnet 5.5)
    /mobile                     Show QR code to download the Claude
                                mobile app
──────────────────────────────────────────────────────────────────────
❯ /mo
──────────────────────────────────────────────────────────────────────

  ⏵⏵ auto mode on (shift+tab to cycle)";

#[test]
fn claude_codes_full_screen_mode_has_the_same_box_with_its_list_above() {
    let found = find_full_screen(TailKind::Claude, &wide(FULL_SCREEN), at(8, 5)).unwrap();
    assert_eq!((found.from, found.until, found.list_from), (7, 11, Some(4)), "the list ends where the conversation goes on");
    assert_eq!(found.list.iter().map(|row| row.trim()).collect::<Vec<_>>().len(), 3);
    assert_eq!(found.text, "⏵⏵ auto mode on (shift+tab to cycle)", "the footer is under the box as ever, and the box carries it");
    assert_eq!(found.line.as_deref(), Some("/mo"));
    // Files carry a mark before their names.
    let files = FULL_SCREEN.replace("❯ /mo\n", "❯ see @no\n").replace("  ❯ /model  ", "    + notes.txt").replace("    /mobile  ", "    + nodes.md ");
    assert_eq!(find_full_screen(TailKind::Claude, &wide(&files), at(8, 9)).unwrap().list_from, Some(4));
}

#[test]
fn what_claude_said_above_the_box_is_not_taken_for_a_list() {
    // Words that list nothing: what stands above the box is the conversation, whatever it looks like.
    let words = FULL_SCREEN.replace("❯ /mo\n", "❯ hello\n");
    assert_eq!(find_full_screen(TailKind::Claude, &wide(&words), at(8, 7)).unwrap().list_from, None);
    let done = FULL_SCREEN.replace("❯ /mo\n", "❯ /model opus\n");
    assert_eq!(find_full_screen(TailKind::Claude, &wide(&done), at(8, 13)).unwrap().list_from, None);
    // Words that would list, with nothing above but code and Claude Code's hint at the right.
    let code = "    let path = home;
    return path
                                                  ◐ medium · /effort
──────────────────────────────────────────────────────────────────────
❯ /zzz
──────────────────────────────────────────────────────────────────────
  ⏸ manual mode on";
    assert_eq!(find_full_screen(TailKind::Claude, &wide(code), at(4, 6)).unwrap().list_from, None);
    assert_eq!(find_full_screen(TailKind::Claude, &wide(&code.replace("/zzz", "@zzz")), at(4, 6)).unwrap().list_from, None);
}

#[test]
fn a_full_screen_program_has_no_shell_prompt() {
    assert_eq!(find_full_screen(TailKind::Shell, &screen("notes\nguest@host:~$"), None), None);
}

/// A Claude Code that has ended leaves its box on the screen, and the next one, started with `--resume` in the same shell, may
/// draw its list of sessions under it without clearing the screen (2.1.353 and 2.1.354, seen on December 21, 2026).
const LEFT_BEHIND: &str = "✻ Crunched for 0s · done 9:02 PM

──────────────────────────────────────────────────────────────────────
❯ /exit
──────────────────────────────────────────────────────────────────────
  ❯ /exit                       Exit the CLI
    /context                    Show what fills the context

Resume this session with:
claude --resume 3c41b73d-7f0c-401d-ab92-8cb5d7a2c2a3
guest@host:~$ claude --resume

──────────────────────────────────────────────────────────────────────
  Resume session

  ⌕ type to search
    proj

  ❯ first session words
    3 seconds ago · HEAD · 237.1KB

  space to preview · enter to resume · esc to close";

#[test]
fn a_box_left_by_a_claude_code_that_has_ended_is_not_the_prompt() {
    let rows = wide(LEFT_BEHIND);
    assert_eq!(find(TailKind::Claude, &rows, at(17, 17)), None, "the list of sessions under the old box is not the box's list");
    // Without what was drawn under it, the same box is the prompt, list and all.
    let box_only: String = LEFT_BEHIND.lines().take(7).collect::<Vec<_>>().join("\n");
    assert_eq!(find(TailKind::Claude, &wide(&box_only), at(3, 7)).map(|tail| (tail.from, tail.list_from)), Some((2, Some(5))));
    // A row of the list that the terminal wrapped goes on at the edge of the next row, and is still the list's.
    let mut wrapped = wide(&box_only);
    wrapped[5].1 = true;
    wrapped.insert(6, (" far".to_string(), false));
    assert_eq!(find(TailKind::Claude, &wrapped, at(3, 7)).map(|tail| tail.list_from), Some(Some(5)));
}
