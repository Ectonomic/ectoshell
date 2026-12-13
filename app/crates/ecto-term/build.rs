use std::{env, path::PathBuf};

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let out = PathBuf::from(env::var("OUT_DIR").unwrap());

    // libghostty-vt, built by tools/build-libghostty.sh into vendor/prefix (or wherever LIBGHOSTTY_VT_PREFIX says).
    println!("cargo::rerun-if-env-changed=LIBGHOSTTY_VT_PREFIX");
    let prefix = env::var("LIBGHOSTTY_VT_PREFIX")
        .map(PathBuf::from)
        .unwrap_or_else(|_| manifest.join("../../../vendor/prefix"));
    let include = prefix.join("include");
    let header = include.join("ghostty/vt.h");
    assert!(
        header.exists(),
        "libghostty-vt is not built: run tools/build-libghostty.sh first ({} is missing)",
        header.display()
    );
    println!("cargo::rerun-if-changed={}", header.display());
    println!("cargo::rustc-link-search=native={}", prefix.join("lib").display());
    println!("cargo::rustc-link-lib=static=ghostty-vt");

    bindgen::Builder::default()
        .header(header.to_str().unwrap())
        .clang_arg(format!("-I{}", include.display()))
        .clang_arg("-DGHOSTTY_STATIC")
        .allowlist_function("ghostty_.*")
        .allowlist_type("Ghostty.*")
        .allowlist_var("GHOSTTY_.*")
        .default_enum_style(bindgen::EnumVariation::Consts)
        .prepend_enum_name(false)
        .layout_tests(false)
        .generate()
        .expect("bindgen failed on ghostty/vt.h")
        .write_to_file(out.join("ghostty_vt.rs"))
        .unwrap();
}
