//! Reading a shell's own history file, from outside the crate, with files written here in each shell's shape.

use ecto_session::history::{file_of, parse, read, KEPT};
use std::path::{Path, PathBuf};

fn fresh_home(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("ecto-history-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn bash_history_is_one_command_a_line_with_its_times_left_out() {
    let text = "#1794600000\ncd ~/dev\n#1794600005\ngit status\ngit status\n\n# not a time, a comment someone ran\necho \"#1 fan\"\n";
    assert_eq!(parse("bash", text), ["cd ~/dev", "git status", "# not a time, a comment someone ran", "echo \"#1 fan\""]);
}

#[test]
fn zsh_history_with_times_and_a_command_of_two_lines() {
    let text = ": 1794600000:0;cd ~/dev\n: 1794600009:2;for f in *.png; do\\\n  echo $f; done\nplain line\n: not a time;kept whole\n";
    assert_eq!(parse("zsh", text), ["cd ~/dev", "for f in *.png; do\n  echo $f; done", "plain line", ": not a time;kept whole"]);
}

#[test]
fn fish_history_is_its_cmd_entries_with_its_escapes_undone() {
    let text = "- cmd: cd ~/dev\n  when: 1794600000\n- cmd: echo one\\ntwo\n  when: 1794600001\n  paths:\n    - ~/dev\n- cmd: printf 'a\\\\b'\n  when: 1794600002\n";
    assert_eq!(parse("fish", text), ["cd ~/dev", "echo one\ntwo", "printf 'a\\b'"]);
}

#[test]
fn only_the_newest_commands_are_kept() {
    let text: String = (0..KEPT + 10).map(|n| format!("echo {n}\n")).collect();
    let commands = parse("bash", &text);
    assert_eq!(commands.len(), KEPT);
    assert_eq!((commands[0].as_str(), commands[KEPT - 1].as_str()), ("echo 10", format!("echo {}", KEPT + 9).as_str()));
}

#[test]
fn each_shells_file_is_found_in_the_home_folder_given_and_nowhere_else() {
    let home = fresh_home("files");
    assert_eq!(file_of("bash", &home, None), Some(home.join(".bash_history")));
    assert_eq!(file_of("zsh", &home, None), Some(home.join(".zsh_history")));
    assert_eq!(file_of("fish", &home, None), Some(home.join(".local/share/fish/fish_history")));
    assert_eq!(file_of("bash", &home, Some(Path::new("/elsewhere/history"))), Some(PathBuf::from("/elsewhere/history")));
    assert_eq!(file_of("python3", &home, None), None, "a program that is not a shell has no history to read");

    assert!(read("bash", &home, None).is_empty(), "a shell with no history file yet has no history");
    std::fs::write(home.join(".bash_history"), "ls\nmake test\n").unwrap();
    assert_eq!(read("bash", &home, None), ["ls", "make test"]);
    assert!(read("zsh", &home, None).is_empty(), "one shell's history is not another's");
    let named = home.join("mine");
    std::fs::write(&named, "from the named file\n").unwrap();
    assert_eq!(read("bash", &home, Some(&named)), ["from the named file"]);
    let _ = std::fs::remove_dir_all(&home);
}

#[test]
fn bytes_that_are_not_text_do_not_stop_the_reading() {
    let home = fresh_home("bytes");
    std::fs::write(home.join(".bash_history"), b"echo ok\n\xff\xfe broken\nlast one\n").unwrap();
    let commands = read("bash", &home, None);
    assert_eq!((commands.first().map(String::as_str), commands.last().map(String::as_str), commands.len()), (Some("echo ok"), Some("last one"), 3));
    let _ = std::fs::remove_dir_all(&home);
}
