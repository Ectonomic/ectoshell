//! Where the windows meet by default. This file holds one test because it changes the process's environment.

use ecto_peers::default_dir;
use std::path::PathBuf;

#[test]
fn the_default_folder_is_inside_the_runtime_folder_and_never_the_temp_folder() {
    std::env::set_var("XDG_RUNTIME_DIR", "/run/user/4242");
    assert_eq!(default_dir(), Some(PathBuf::from("/run/user/4242/ectoshell")));

    std::env::set_var("XDG_RUNTIME_DIR", "");
    assert_eq!(default_dir(), None, "an empty variable is no variable");

    std::env::remove_var("XDG_RUNTIME_DIR");
    assert_eq!(default_dir(), None, "there is no fallback to /tmp");

    // A relative path is not a runtime folder either: it would mean a different place in every working folder.
    std::env::set_var("XDG_RUNTIME_DIR", "run/user");
    assert_eq!(default_dir(), None);
}
