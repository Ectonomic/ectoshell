use cxx_qt_build::{CxxQtBuilder, QmlFile, QmlModule};

fn main() {
    // Every QML file in qml/ belongs to the module. One that starts with `pragma Singleton` is a singleton.
    let mut files: Vec<String> = std::fs::read_dir("qml")
        .expect("the qml folder")
        .filter_map(|entry| entry.ok())
        .map(|entry| entry.path())
        .filter(|path| path.extension().is_some_and(|e| e == "qml"))
        .map(|path| path.to_string_lossy().into_owned())
        .collect();
    files.sort();
    println!("cargo::rerun-if-changed=qml");
    // The icon ships inside the program: a new drawing must rebuild it.
    println!("cargo::rerun-if-changed=icons");
    let module = files.iter().fold(QmlModule::new("Ectoshell"), |module, file| {
        let singleton = std::fs::read_to_string(file).is_ok_and(|text| text.trim_start().starts_with("pragma Singleton"));
        module.qml_file(QmlFile::from(file.as_str()).singleton(singleton))
    });

    // KDE's window-system library, for handing the window's shadow to the desktop (LGPL 2.1 or later).
    let kde = pkg_config("KF6WindowSystem");
    for flag in kde.libs.split_whitespace() {
        if let Some(dir) = flag.strip_prefix("-L") {
            println!("cargo::rustc-link-search=native={dir}");
        } else if let Some(lib) = flag.strip_prefix("-l") {
            println!("cargo::rustc-link-lib={lib}");
        }
    }
    let kde_includes: Vec<String> =
        kde.cflags.split_whitespace().filter_map(|flag| flag.strip_prefix("-I")).map(str::to_string).collect();

    let builder = CxxQtBuilder::new_qml_module(module)
        .qt_module("Quick")
        .qt_module("Network")
        // Qt's message-bus module, for asking the desktop to print (cpp/print_service.h). Qt Gui already loads it.
        .qt_module("DBus")
        // Qt's media module (LGPL 3), already loaded by the window's QML for video; linked here so a video's first
        // frame can be read outside the scene and kept as a file (cpp/video_stills.h).
        .qt_module("Multimedia")
        .files(["src/term_bridge.rs", "src/objects.rs", "src/claude.rs", "src/runs.rs", "src/peers.rs", "src/notices.rs"])
        .include_dir("cpp")
        .cpp_files([
            "cpp/terminal_view.cpp",
            "cpp/terminal_view.h",
            "cpp/offscreen_panel.cpp",
            "cpp/offscreen_panel.h",
            "cpp/window_shadow.cpp",
            "cpp/window_shadow.h",
            "cpp/press_outside.cpp",
            "cpp/press_outside.h",
            "cpp/host_input.cpp",
            "cpp/host_input.h",
            "cpp/popup_placement.cpp",
            "cpp/popup_placement.h",
            "cpp/keyboard_focus.cpp",
            "cpp/keyboard_focus.h",
            "cpp/window_attention.cpp",
            "cpp/window_attention.h",
            "cpp/print_service.cpp",
            "cpp/print_service.h",
            "cpp/video_stills.cpp",
            "cpp/video_stills.h",
        ])
        // Geist and Geist Mono (SIL Open Font License 1.1, see fonts/LICENSES.md) ship inside the program.
        // The app's icon, the mark in a terminal's box, as the window's own icon (copies of design/mark/ectoshell-app.svg and ectoshell-app-small.svg; tools/check_package.sh fails if
        // the two differ).
        .qrc_resources(["fonts/Geist-Variable-latin.woff2", "fonts/GeistMono-Variable-latin.woff2", "icons/ectoshell.svg", "icons/ectoshell-small.svg"])
        ;
    // SAFETY: only include folders are added to the C++ compiler's flags.
    let builder = unsafe {
        builder.cc_builder(|cc| {
            for dir in &kde_includes {
                cc.include(dir);
            }
        })
    };
    builder.build();
}

struct Flags {
    cflags: String,
    libs: String,
}

/// Ask pkg-config where a library's headers are and how to link it.
fn pkg_config(name: &str) -> Flags {
    let ask = |what: &str| {
        let output = std::process::Command::new("pkg-config")
            .args([what, name])
            .output()
            .unwrap_or_else(|e| panic!("pkg-config did not run: {e}"));
        assert!(output.status.success(), "pkg-config does not know {name}; its development package is needed");
        String::from_utf8_lossy(&output.stdout).trim().to_string()
    };
    Flags { cflags: ask("--cflags"), libs: ask("--libs") }
}
