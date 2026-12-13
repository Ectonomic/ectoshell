//! The other Ectoshell windows of this person on this machine, as the window sees them. This only carries the
//! `ecto-peers` crate to QML: what this window's session tells of itself goes out, and what the other windows'
//! sessions tell comes in. The window uses it for one thing: a message one session's Claude sent another shows
//! on the row of the session it was sent to. No window asks another for anything.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        /// `me` is this window's own name among the windows; empty when the windows cannot find each other (no
        /// private runtime folder, or a check that asked for none). `others` is every other window, as JSON: a
        /// list of {window, value}, each `value` being what that window last published.
        #[qobject]
        #[qml_element]
        #[qproperty(QString, me)]
        #[qproperty(QString, others)]
        type Windows = super::WindowsRust;

        /// Tell the other windows what this one's sessions are doing. `value` is JSON, replaced whole each time.
        #[qinvokable]
        fn publish(self: &Windows, value: &QString);
    }

    impl cxx_qt::Threading for Windows {}
    impl cxx_qt::Initialize for Windows {}
}

use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use ecto_peers::Peers;
use std::sync::Arc;

pub struct WindowsRust {
    me: QString,
    others: QString,
    peers: Option<Arc<Peers>>,
}

impl Default for WindowsRust {
    fn default() -> Self {
        Self { me: QString::default(), others: QString::from("[]"), peers: None }
    }
}

/// The folder the windows meet in. A check (a run with a list of steps) meets nobody unless it names a folder of
/// its own in `ECTO_PEERS_DIR`: otherwise every check would list the person's real windows, and they it.
fn meeting_folder() -> Option<std::path::PathBuf> {
    match (std::env::var_os("ECTO_PEERS_DIR"), std::env::var_os("ECTO_SCRIPT")) {
        (Some(folder), _) if !folder.is_empty() => Some(folder.into()),
        (_, Some(_)) => None,
        _ => ecto_peers::default_dir(),
    }
}

fn listed(peers: &Peers) -> String {
    let list: Vec<serde_json::Value> = peers.others().into_iter().map(|w| serde_json::json!({ "window": w.id, "value": w.value })).collect();
    serde_json::Value::Array(list).to_string()
}

impl cxx_qt::Initialize for qobject::Windows {
    fn initialize(mut self: Pin<&mut Self>) {
        let Some(folder) = meeting_folder() else { return };
        let peers = match Peers::start(&folder) {
            Ok(peers) => Arc::new(peers),
            Err(error) => {
                eprintln!("ectoshell: other windows will not be listed: {error}");
                return;
            }
        };
        self.as_mut().set_me(QString::from(peers.id()));
        self.as_mut().set_others(QString::from(&listed(&peers)));

        let qt_thread = self.qt_thread();
        let for_changes = Arc::downgrade(&peers);
        peers.on_change(move || {
            let Some(peers) = for_changes.upgrade() else { return };
            let text = listed(&peers);
            let _ = qt_thread.queue(move |mut windows| {
                if windows.others().to_string() != text {
                    windows.as_mut().set_others(QString::from(&text));
                }
            });
        });
        self.as_mut().rust_mut().peers = Some(peers);
    }
}

impl qobject::Windows {
    pub fn publish(&self, value: &QString) {
        let Some(peers) = &self.rust().peers else { return };
        if let Ok(value) = serde_json::from_str::<serde_json::Value>(&value.to_string()) {
            if let Err(error) = peers.publish(&value) {
                eprintln!("ectoshell: could not tell the other windows about this one's sessions: {error}");
            }
        }
    }
}
