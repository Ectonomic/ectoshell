//! The file chooser's listing, from made-up folders: no folder of the person's is read. Ordering, hidden names,
//! links, names that are not text, folders that cannot be read, typed paths and a page's `accept` list.

use ecto_machine::files::{accept_filter, kind_of, list_folder, natural, parent_of, resolve, Entry, Options, SortKey};
use std::cmp::Ordering;
use std::fs;
use std::os::unix::fs::{symlink, PermissionsExt};
use std::path::{Path, PathBuf};

fn folder(name: &str) -> PathBuf {
    let base = std::env::temp_dir().join(format!("ecto-files-test-{}-{name}", std::process::id()));
    let _ = fs::remove_dir_all(&base);
    fs::create_dir_all(&base).unwrap();
    base
}

fn names(entries: &[Entry]) -> Vec<&str> {
    entries.iter().map(|e| e.name.as_str()).collect()
}

fn file(path: &Path, bytes: usize) {
    fs::write(path, vec![b'x'; bytes]).unwrap();
}

#[test]
fn folders_come_first_then_files_by_name_without_regard_to_case() {
    let base = folder("order");
    file(&base.join("b.txt"), 1);
    file(&base.join("A.txt"), 1);
    fs::create_dir(base.join("zeta")).unwrap();
    fs::create_dir(base.join("Alpha")).unwrap();
    let listing = list_folder(&base, &Options::default());
    assert_eq!(listing.error, None);
    assert_eq!(names(&listing.entries), ["Alpha", "zeta", "A.txt", "b.txt"]);
    assert!(listing.entries[0].folder && !listing.entries[2].folder);
}

#[test]
fn numbers_in_names_sort_as_numbers() {
    assert_eq!(natural("file2", "file10"), Ordering::Less);
    assert_eq!(natural("file10", "file2"), Ordering::Greater);
    assert_eq!(natural("File1", "file1"), Ordering::Equal);
    assert_eq!(natural("a", "ab"), Ordering::Less);
    assert_eq!(natural("a007", "a7"), Ordering::Equal);
    let base = folder("natural");
    for n in ["img10.png", "img9.png", "img100.png", "img1.png"] {
        file(&base.join(n), 1);
    }
    assert_eq!(names(&list_folder(&base, &Options::default()).entries), ["img1.png", "img9.png", "img10.png", "img100.png"]);
}

#[test]
fn sorting_by_size_and_by_time_and_back_to_front() {
    let base = folder("keys");
    file(&base.join("small"), 1);
    file(&base.join("big"), 900);
    file(&base.join("middle"), 50);
    fs::create_dir(base.join("dir")).unwrap();
    let mut options = Options { sort: SortKey::Size, ..Options::default() };
    assert_eq!(names(&list_folder(&base, &options).entries), ["dir", "small", "middle", "big"]);
    options.descending = true;
    // Folders stay in front even when the order is turned round.
    assert_eq!(names(&list_folder(&base, &options).entries), ["dir", "big", "middle", "small"]);

    // Times: set by hand, so the order does not depend on how fast the files were made.
    let set = |name: &str, seconds: u64| {
        let when = std::time::UNIX_EPOCH + std::time::Duration::from_secs(seconds);
        fs::File::options().write(true).open(base.join(name)).unwrap().set_modified(when).unwrap();
    };
    set("small", 3000);
    set("big", 1000);
    set("middle", 2000);
    let options = Options { sort: SortKey::Modified, ..Options::default() };
    let listing = list_folder(&base, &options);
    assert_eq!(names(&listing.entries), ["dir", "big", "middle", "small"]);
    assert_eq!(listing.entries[1].modified, Some(1_000_000));
    let options = Options { sort: SortKey::Modified, descending: true, ..Options::default() };
    assert_eq!(names(&list_folder(&base, &options).entries), ["dir", "small", "middle", "big"]);
}

#[test]
fn hidden_names_are_left_out_until_asked_for() {
    let base = folder("hidden");
    file(&base.join(".secret"), 1);
    file(&base.join("plain"), 1);
    fs::create_dir(base.join(".config")).unwrap();
    assert_eq!(names(&list_folder(&base, &Options::default()).entries), ["plain"]);
    let all = list_folder(&base, &Options { hidden: true, ..Options::default() });
    assert_eq!(names(&all.entries), [".config", ".secret", "plain"]);
}

#[test]
fn a_chooser_of_folders_lists_no_file() {
    let base = folder("onlyfolders");
    file(&base.join("a.txt"), 1);
    fs::create_dir(base.join("sub")).unwrap();
    let listing = list_folder(&base, &Options { folders_only: true, ..Options::default() });
    assert_eq!(names(&listing.entries), ["sub"]);
}

#[test]
fn patterns_keep_the_files_that_match_and_every_folder() {
    let base = folder("patterns");
    for n in ["a.PNG", "b.jpg", "c.txt", "d.png.bak", "e"] {
        file(&base.join(n), 1);
    }
    fs::create_dir(base.join("pictures.txt")).unwrap();
    let options = Options { patterns: vec!["*.png".into(), "*.JPG".into()], ..Options::default() };
    assert_eq!(names(&list_folder(&base, &options).entries), ["pictures.txt", "a.PNG", "b.jpg"]);
    let options = Options { patterns: vec!["?.txt".into()], ..Options::default() };
    assert_eq!(names(&list_folder(&base, &options).entries), ["pictures.txt", "c.txt"]);
    // A star may match nothing at all.
    file(&base.join("img.png"), 1);
    let options = Options { patterns: vec!["img*.png".into()], ..Options::default() };
    assert_eq!(names(&list_folder(&base, &options).entries), ["pictures.txt", "img.png"]);
}

#[test]
fn a_link_to_a_folder_is_a_folder_and_a_link_to_nowhere_cannot_be_chosen() {
    let base = folder("links");
    fs::create_dir(base.join("real")).unwrap();
    file(&base.join("note.txt"), 7);
    symlink(base.join("real"), base.join("to-folder")).unwrap();
    symlink(base.join("note.txt"), base.join("to-file")).unwrap();
    symlink(base.join("nothing-here"), base.join("broken")).unwrap();
    // A link that leads back to itself.
    symlink(base.join("loop"), base.join("loop")).unwrap();
    let listing = list_folder(&base, &Options::default());
    let find = |name: &str| listing.entries.iter().find(|e| e.name == name).unwrap_or_else(|| panic!("{name} is listed"));
    assert!(find("to-folder").folder && find("to-folder").link && find("to-folder").usable);
    assert!(!find("to-file").folder && find("to-file").link && find("to-file").usable);
    assert_eq!(find("to-file").size, 7, "a link shows the size of what it leads to");
    for name in ["broken", "loop"] {
        assert!(!find(name).folder && find(name).link && !find(name).usable, "{name} leads nowhere");
    }
    assert!(!find("real").link && find("real").usable);
}

#[test]
fn a_name_that_is_not_text_is_listed_and_cannot_be_chosen() {
    use std::ffi::OsStr;
    use std::os::unix::ffi::OsStrExt;
    let base = folder("oddname");
    let odd = base.join(OsStr::from_bytes(b"caf\xe9.txt"));
    if fs::write(&odd, "x").is_err() {
        // A file system that refuses such a name has nothing to list.
        return;
    }
    file(&base.join("café.txt"), 1);
    let listing = list_folder(&base, &Options::default());
    assert_eq!(listing.entries.len(), 2);
    let bad = listing.entries.iter().find(|e| !e.usable).expect("the odd name is listed");
    assert!(bad.name.contains('\u{fffd}') && bad.name.ends_with(".txt"), "its bad byte is shown as a replacement mark: {:?}", bad.name);
    assert!(listing.entries.iter().any(|e| e.usable && e.name == "café.txt"));
}

#[test]
fn a_folder_that_cannot_be_read_says_why() {
    let base = folder("unreadable");
    let shut = base.join("shut");
    fs::create_dir(&shut).unwrap();
    file(&shut.join("inside"), 1);
    fs::set_permissions(&shut, fs::Permissions::from_mode(0o000)).unwrap();
    let listing = list_folder(&shut, &Options::default());
    // (Run as the super user nothing is shut: the test then has nothing to prove.)
    let root = std::process::Command::new("id").arg("-u").output().map(|o| o.stdout == b"0\n").unwrap_or(false);
    fs::set_permissions(&shut, fs::Permissions::from_mode(0o755)).unwrap();
    if root {
        return;
    }
    assert_eq!(listing.entries, []);
    assert_eq!(listing.error.as_deref(), Some("You do not have permission to open this folder."));

    let gone = list_folder(&base.join("not-there"), &Options::default());
    assert_eq!(gone.error.as_deref(), Some("This folder does not exist."));
    let a_file = list_folder(&shut.join("inside"), &Options::default());
    assert_eq!(a_file.error.as_deref(), Some("This is not a folder."));
    let looping = base.join("loop");
    symlink(&looping, &looping).unwrap();
    assert_eq!(list_folder(&looping, &Options::default()).error.as_deref(), Some("This folder is a link that leads back to itself."));
}

#[test]
fn an_empty_folder_is_listed_with_no_error() {
    let base = folder("empty");
    let listing = list_folder(&base, &Options::default());
    assert_eq!((listing.entries.len(), listing.error), (0, None));
}

#[test]
fn a_typed_path_means_what_a_file_chooser_bar_means() {
    let home = Path::new("/users/someone");
    let base = Path::new("/srv/project/docs");
    assert_eq!(resolve("~", base, home), home);
    assert_eq!(resolve("~/Pictures", base, home), home.join("Pictures"));
    assert_eq!(resolve("/etc/", base, home), Path::new("/etc"));
    assert_eq!(resolve("images", base, home), base.join("images"));
    assert_eq!(resolve("../src/./lib", base, home), Path::new("/srv/project/src/lib"));
    assert_eq!(resolve("  /tmp/a  ", base, home), Path::new("/tmp/a"));
    assert_eq!(resolve("", base, home), base);
    assert_eq!(resolve("/../../..", base, home), Path::new("/"));
    assert_eq!(resolve("~other", base, home), base.join("~other"), "only ~ and ~/ mean the home folder");
}

#[test]
fn what_a_path_is_and_what_is_above_it() {
    let base = folder("kinds");
    file(&base.join("f"), 1);
    assert_eq!(kind_of(&base), "folder");
    assert_eq!(kind_of(&base.join("f")), "file");
    assert_eq!(kind_of(&base.join("nope")), "missing");
    assert_eq!(parent_of(Path::new("/a/b")), Some(PathBuf::from("/a")));
    assert_eq!(parent_of(Path::new("/")), None);
}

const GLOBS: &str = "# This file was automatically generated\n50:image/png:*.png\n50:image/jpeg:*.jpg\n50:image/jpeg:*.JPEG\n50:image/x-xcf:*.xcf\n50:text/plain:*.txt\n50:video/mp4:*.mp4\n50:application/pdf:*.pdf\n";

fn words(list: &[&str]) -> Vec<String> {
    list.iter().map(|w| w.to_string()).collect()
}

#[test]
fn a_family_of_types_is_read_from_the_desktops_own_database() {
    let filter = accept_filter(&words(&["image/*"]), Some(GLOBS)).unwrap();
    assert_eq!(filter.label, "Images");
    assert_eq!(filter.patterns, ["*.png", "*.jpg", "*.jpeg", "*.xcf"]);
    let one = accept_filter(&words(&["image/jpeg"]), Some(GLOBS)).unwrap();
    assert_eq!(one.patterns, ["*.jpg", "*.jpeg"]);
    assert_eq!(accept_filter(&words(&["video/*"]), Some(GLOBS)).unwrap().label, "Videos");
}

#[test]
fn endings_and_types_mix_and_the_label_names_them() {
    let filter = accept_filter(&words(&[".PDF", "image/png", " .txt "]), Some(GLOBS)).unwrap();
    assert_eq!(filter.patterns, ["*.pdf", "*.png", "*.txt"]);
    assert_eq!(filter.label, ".pdf, .png, .txt");
    let many = accept_filter(&words(&[".a", ".b", ".c", ".d", ".e"]), None).unwrap();
    assert_eq!(many.label, ".a, .b, .c and 2 more");
    // A family and an ending are each named once, as a person would say them.
    let mixed = accept_filter(&words(&["image/*", ".pdf", "image/*"]), Some(GLOBS)).unwrap();
    assert_eq!(mixed.label, "Images, .pdf");
    assert_eq!(mixed.patterns, ["*.png", "*.jpg", "*.jpeg", "*.xcf", "*.pdf"]);
}

#[test]
fn a_machine_with_no_database_still_knows_the_common_types() {
    let filter = accept_filter(&words(&["image/*", "application/pdf"]), None).unwrap();
    assert!(filter.patterns.contains(&"*.png".to_string()) && filter.patterns.contains(&"*.pdf".to_string()));
    assert_eq!(accept_filter(&words(&["audio/*"]), None).unwrap().label, "Audio");
}

#[test]
fn a_database_that_holds_nothing_is_as_good_as_none() {
    let empty = "# This file was automatically generated by the\n# update-mime-database command. DO NOT EDIT!\n";
    let filter = accept_filter(&words(&["image/*"]), Some(empty)).unwrap();
    assert!(filter.patterns.contains(&"*.png".to_string()), "the built-in list stands in: {:?}", filter.patterns);
    // A type the database does know is read from it, not from the built-in list.
    let known = accept_filter(&words(&["image/x-xcf"]), Some(GLOBS)).unwrap();
    assert_eq!(known.patterns, ["*.xcf"]);
}

#[test]
fn a_list_that_says_nothing_is_no_filter() {
    assert_eq!(accept_filter(&[], Some(GLOBS)), None);
    assert_eq!(accept_filter(&words(&["", " "]), Some(GLOBS)), None);
    assert_eq!(accept_filter(&words(&["x-unknown/thing"]), Some(GLOBS)), None);
    assert_eq!(accept_filter(&words(&["."]), None), None);
}
