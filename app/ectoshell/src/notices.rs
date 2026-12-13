//! Notices on the desktop, sent when a shell starts waiting on the person while the window is not the one in
//! front (the mock's notice). A notice carries the request's own answers, and one that is answered in the window
//! is taken back.
//!
//! The desktop is told through the `notify-send` program (libnotify), which prints the notice's number and then
//! the answer pressed; a notice is taken back by asking the desktop's notification service to close that number,
//! through `gdbus`. Where `notify-send` is not installed nothing is sent. A check (a run with a list of steps)
//! sends nothing to the person's desktop: it names a stand-in program in `ECTO_NOTICE_PROGRAM`, which is run the
//! same way and asked to close with `--close <number>`.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        #[qobject]
        #[qml_element]
        type Notices = super::NoticesRust;

        /// Send a notice. `key` names it for `close` and `chosen`. With `answers` it carries Allow and Deny;
        /// every notice carries a way to the shell.
        #[qinvokable]
        fn send(self: &Notices, key: &QString, title: &QString, body: &QString, answers: bool);

        /// Take a notice back: what it asked was answered, or seen, elsewhere.
        #[qinvokable]
        fn close(self: &Notices, key: &QString);

        /// The person pressed an answer on a notice: "allow", "deny", or "show" for the way to the shell.
        #[qsignal]
        fn chosen(self: Pin<&mut Notices>, key: QString, action: QString);
    }

    impl cxx_qt::Threading for Notices {}
}

use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::collections::HashMap;
use std::io::{BufRead, BufReader};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};

/// The program that tells the desktop, when no other is named.
const NOTIFY_SEND: &str = "notify-send";

struct Shared {
    /// The program to send with; none in a check that names none.
    program: Option<String>,
    /// The notices showing.
    showing: Mutex<HashMap<String, Showing>>,
}

/// One notice showing: its number once the desktop has given it, and the program run that waits on it.
#[derive(Default)]
struct Showing {
    id: Option<String>,
    run: Option<Arc<Mutex<Child>>>,
}

/// Take a notice back: the desktop closes it, and the run that waited on it is ended if it has not ended itself.
fn end(program: &str, showing: Showing) {
    if let Some(id) = &showing.id {
        take_back(program, id);
    }
    if let Some(run) = showing.run {
        std::thread::sleep(std::time::Duration::from_millis(300));
        let _ = run.lock().unwrap().kill();
    }
}

pub struct NoticesRust {
    shared: Arc<Shared>,
}

impl Default for NoticesRust {
    fn default() -> Self {
        let program = match (std::env::var("ECTO_NOTICE_PROGRAM"), std::env::var_os("ECTO_SCRIPT")) {
            (Ok(program), _) => Some(program),
            (Err(_), Some(_)) => None,
            (Err(_), None) => Some(NOTIFY_SEND.to_string()),
        };
        Self { shared: Arc::new(Shared { program, showing: Mutex::new(HashMap::new()) }) }
    }
}

/// Ask the desktop to close a notice by its number.
fn take_back(program: &str, id: &str) {
    let mut command = if program == NOTIFY_SEND {
        let mut gdbus = Command::new("gdbus");
        gdbus.args(["call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications"]);
        gdbus.args(["--method", "org.freedesktop.Notifications.CloseNotification", id]);
        gdbus
    } else {
        let mut stand_in = Command::new(program);
        stand_in.args(["--close", id]);
        stand_in
    };
    let _ = command.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).status();
}

impl qobject::Notices {
    fn send(&self, key: &QString, title: &QString, body: &QString, answers: bool) {
        let shared = Arc::clone(&self.rust().shared);
        let Some(program) = shared.program.clone() else { return };
        let (key, title) = (key.to_string(), title.to_string());
        // The desktop reads a notice's words as marked-up text.
        let body = body.to_string().replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
        shared.showing.lock().unwrap().insert(key.clone(), Showing::default());
        let qt_thread = self.qt_thread();
        let (shared_here, key_here) = (Arc::clone(&shared), key.clone());
        let sent = std::thread::Builder::new().name("notice".into()).spawn(move || {
            let mut command = Command::new(&program);
            // It stays until it is answered or taken back: the shell is waiting.
            command.args(["--app-name=Ectoshell", "--icon=ectoshell", "--hint=string:desktop-entry:ectoshell", "--expire-time=0", "--print-id"]);
            if answers {
                command.args(["--action=allow=Allow", "--action=deny=Deny"]);
            }
            // A press on the notice itself, and its own button, go to the shell.
            command.args(["--action=default=Go to the shell", "--action=show=Go to the shell"]);
            command.arg(&title).arg(&body).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null());
            let Ok(mut child) = command.spawn() else {
                shared.showing.lock().unwrap().remove(&key);
                return;
            };
            let mut lines = BufReader::new(child.stdout.take().expect("the program's output is piped")).lines();
            let run = Arc::new(Mutex::new(child));
            match shared.showing.lock().unwrap().get_mut(&key) {
                Some(showing) => showing.run = Some(Arc::clone(&run)),
                // Taken back before the program had started.
                None => {
                    let _ = run.lock().unwrap().kill();
                }
            }
            // First the notice's number, then, if one is pressed, the answer.
            if let Some(Ok(id)) = lines.next() {
                let id = id.trim().to_string();
                let still = match shared.showing.lock().unwrap().get_mut(&key) {
                    Some(showing) => {
                        showing.id = Some(id.clone());
                        true
                    }
                    None => false,
                };
                if !still {
                    // Taken back before the desktop had given it a number.
                    take_back(&program, &id);
                    let _ = run.lock().unwrap().kill();
                } else if let Some(Ok(action)) = lines.next() {
                    let action = match action.trim() {
                        "allow" => "allow",
                        "deny" => "deny",
                        _ => "show",
                    };
                    if shared.showing.lock().unwrap().remove(&key).is_some() {
                        let key = key.clone();
                        let _ = qt_thread.queue(move |object| object.chosen(QString::from(&key), QString::from(action)));
                    }
                }
            }
            // The run is waited for without holding it, so a notice taken back meanwhile can end it.
            loop {
                match run.lock().unwrap().try_wait() {
                    Ok(None) => {}
                    _ => break,
                }
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            shared.showing.lock().unwrap().remove(&key);
        });
        if sent.is_err() {
            shared_here.showing.lock().unwrap().remove(&key_here);
        }
    }

    fn close(&self, key: &QString) {
        let shared = &self.rust().shared;
        let Some(program) = shared.program.clone() else { return };
        // (One with no number yet is taken back by its own thread, once the number comes.)
        if let Some(showing) = shared.showing.lock().unwrap().remove(&key.to_string()) {
            let _ = std::thread::Builder::new().name("notice-close".into()).spawn(move || end(&program, showing));
        }
    }
}
