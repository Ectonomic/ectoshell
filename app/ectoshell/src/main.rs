//! Ectoshell: a terminal for working with Claude Code.

mod claude;
mod notices;
mod objects;
mod peers;
mod qt_keys;
mod runs;
mod term_bridge;

use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QString, QUrl};

/// What the app calls itself to the desktop. On Wayland this is the window's app id, and KDE finds the window's
/// icon and menu entry by looking for a desktop file of this name (`packaging/ectoshell.desktop` is installed as
/// `<this>.desktop`). Change it and that file's name together; `tools/stranger_check.sh` fails if they differ.
pub const APP_ID: &str = "ectoshell";

/// The port the Browser panel's Chromium answers DevTools commands on, on this machine's own address. Chromium
/// reads it from `QTWEBENGINE_REMOTE_DEBUGGING` as it starts, so it is chosen before the application object is
/// made. When the person (or a check) has set that variable, theirs is used.
pub fn devtools_port() -> Option<u16> {
    static PORT: std::sync::OnceLock<Option<u16>> = std::sync::OnceLock::new();
    *PORT.get_or_init(|| {
        if let Ok(set) = std::env::var("QTWEBENGINE_REMOTE_DEBUGGING") {
            return set.rsplit(':').next().and_then(|port| port.trim().parse().ok());
        }
        // A port that is free now: bound, read, and let go for Chromium to take.
        let port = std::net::TcpListener::bind(("127.0.0.1", 0)).and_then(|l| l.local_addr()).map(|a| a.port()).ok()?;
        std::env::set_var("QTWEBENGINE_REMOTE_DEBUGGING", format!("127.0.0.1:{port}"));
        Some(port)
    })
}

fn main() {
    // What Ectoshells that were killed left behind goes first.
    claude::sweep_runtime_dirs();
    devtools_port();
    term_bridge::ffi::pre_app_init();
    let mut app = QGuiApplication::new();
    QGuiApplication::set_desktop_file_name(&QString::from(APP_ID));
    if term_bridge::ffi::load_fonts() == 0 {
        eprintln!("ectoshell: no fonts were found inside the program; the window falls back to the system's");
    }
    term_bridge::ffi::inspector_setup();
    if !term_bridge::ffi::set_window_icon() {
        eprintln!("ectoshell: the window's icon could not be read (Qt's SVG icon plugin may be missing); the desktop will show its own stand-in");
    }
    let mut engine = QQmlApplicationEngine::new();
    if let Some(engine) = engine.as_mut() {
        engine.load(&QUrl::from("qrc:/qt/qml/Ectoshell/qml/Main.qml"));
    }
    let code = app.as_mut().map(|app| app.exec()).unwrap_or(1);
    // Take the window down before the application object, in that order, so the browser's threads are stopped
    // by Qt and not cut off by the process ending.
    drop(engine);
    drop(app);
    claude::remove_runtime_dir();
    std::process::exit(code);
}
