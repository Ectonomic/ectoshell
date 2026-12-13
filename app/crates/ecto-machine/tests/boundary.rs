//! The boundary this crate claims: the terminal knows nothing about Qt or the window.
//!
//! The check reads the crate's real dependency tree from cargo, so a dependency added later is covered without
//! anyone listing it here.

use std::process::Command;

#[test]
fn nothing_under_this_crate_is_a_window_toolkit() {
    let output = Command::new(env!("CARGO"))
        .args(["tree", "--package", env!("CARGO_PKG_NAME"), "--edges", "normal", "--prefix", "none", "--offline"])
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .output()
        .expect("cargo tree runs");
    assert!(output.status.success(), "cargo tree failed: {}", String::from_utf8_lossy(&output.stderr));
    let tree = String::from_utf8_lossy(&output.stdout);
    let names: Vec<&str> = tree.lines().filter_map(|line| line.split_whitespace().next()).collect();
    assert!(names.contains(&env!("CARGO_PKG_NAME")), "the tree should start at this crate:\n{tree}");
    let toolkit: Vec<&&str> = names
        .iter()
        .filter(|name| name.starts_with("cxx") || name.contains("qt") || name.contains("qml") || name.contains("gtk"))
        .collect();
    assert!(toolkit.is_empty(), "this crate must not depend on a window toolkit, found {toolkit:?}");
}
