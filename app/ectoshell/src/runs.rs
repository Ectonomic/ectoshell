//! A session's runs (the commands under its terminal), as the window sees them. The reading is the
//! `ecto-session` crate's; this carries its list to QML once a second and a "stop" back.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        /// Set `pid` to the terminal's first program. `commands` takes Claude's latest shell commands (JSON, a
        /// list of {command, description}), which name the runs Claude Code started. `list` is the runs as JSON,
        /// oldest first: {id, command, what, byClaude, startedMs, endedMs (0 while it runs), under: [names],
        /// tail: [lines]}. `running` counts the ones still going.
        #[qobject]
        #[qml_element]
        #[qproperty(i32, pid)]
        #[qproperty(QString, commands)]
        #[qproperty(QString, list)]
        #[qproperty(i32, running)]
        type Runs = super::RunsRust;

        /// Ask a run and everything under it to end.
        #[qinvokable]
        fn stop(self: &Runs, id: &QString) -> bool;
    }

    impl cxx_qt::Threading for Runs {}
    impl cxx_qt::Initialize for Runs {}
}

use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use ecto_session::runs::{names_command, Entry, Run, Tracker};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering};
use std::sync::{Arc, Mutex};

#[derive(Default)]
struct Shared {
    pid: AtomicI32,
    /// Claude's latest shell commands: the command and Claude's words for it.
    commands: Mutex<Vec<(String, String)>>,
    /// The runs still going, for `stop`.
    live: Mutex<Vec<Run>>,
    gone: AtomicBool,
}

pub struct RunsRust {
    pid: i32,
    commands: QString,
    list: QString,
    running: i32,
    shared: Arc<Shared>,
}

impl Default for RunsRust {
    fn default() -> Self {
        Self { pid: 0, commands: QString::from("[]"), list: QString::from("[]"), running: 0, shared: Arc::new(Shared::default()) }
    }
}

impl Drop for RunsRust {
    fn drop(&mut self) {
        self.shared.gone.store(true, Ordering::Release);
    }
}

fn id_of(run: &Run) -> String {
    format!("{}:{}", run.pid, run.start_ticks)
}

fn now_ms() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

/// The words shown for a run: Claude's own command and description when the run is one of Claude's and its
/// command line holds that command; the command line itself otherwise.
fn words(entry: &Entry, commands: &[(String, String)]) -> (String, String) {
    if entry.run.by_claude {
        if let Some((command, what)) = commands.iter().rev().find(|(command, _)| names_command(&entry.run.command_line, command)) {
            return (command.clone(), what.clone());
        }
    }
    (entry.run.command_line.clone(), String::new())
}

impl cxx_qt::Initialize for qobject::Runs {
    fn initialize(mut self: Pin<&mut Self>) {
        let shared = Arc::clone(&self.as_ref().rust().shared);
        let for_pid = Arc::clone(&shared);
        self.as_mut().on_pid_changed(move |runs| for_pid.pid.store(*runs.pid(), Ordering::Release)).release();
        let for_commands = Arc::clone(&shared);
        self.as_mut()
            .on_commands_changed(move |runs| {
                let parsed: Vec<serde_json::Value> = serde_json::from_str(&runs.commands().to_string()).unwrap_or_default();
                let text = |value: &serde_json::Value, key: &str| value.get(key).and_then(|v| v.as_str()).unwrap_or_default().to_string();
                *for_commands.commands.lock().unwrap() = parsed.iter().map(|c| (text(c, "command"), text(c, "description"))).collect();
            })
            .release();
        let qt_thread = self.qt_thread();
        std::thread::Builder::new()
            .name("session-runs".into())
            .spawn(move || {
                let mut tracker = Tracker::default();
                // A run's words are settled when it is first seen with a match: Claude's list of commands rolls on.
                let mut settled: HashMap<String, (String, String)> = HashMap::new();
                let mut last = String::new();
                while !shared.gone.load(Ordering::Acquire) {
                    let pid = shared.pid.load(Ordering::Acquire);
                    if pid > 0 {
                        tracker.update(pid, now_ms());
                        let commands = shared.commands.lock().unwrap().clone();
                        let mut live = Vec::new();
                        let list: Vec<serde_json::Value> = tracker
                            .entries()
                            .iter()
                            .map(|entry| {
                                let id = id_of(&entry.run);
                                if entry.ended_ms.is_none() {
                                    live.push(entry.run.clone());
                                }
                                let (command, what) = match settled.get(&id) {
                                    Some(words) => words.clone(),
                                    None => {
                                        let found = words(entry, &commands);
                                        if !found.1.is_empty() || !entry.run.by_claude {
                                            settled.insert(id.clone(), found.clone());
                                        }
                                        found
                                    }
                                };
                                serde_json::json!({
                                    "id": id, "command": command, "what": what, "byClaude": entry.run.by_claude,
                                    "startedMs": entry.run.started_ms, "endedMs": entry.ended_ms.unwrap_or(0),
                                    "under": entry.run.under, "tail": entry.tail,
                                })
                            })
                            .collect();
                        let running = live.len() as i32;
                        *shared.live.lock().unwrap() = live;
                        let text = serde_json::Value::Array(list).to_string();
                        if text != last {
                            last = text.clone();
                            let queued = qt_thread.queue(move |mut runs| {
                                runs.as_mut().set_list(QString::from(&text));
                                runs.as_mut().set_running(running);
                            });
                            if queued.is_err() {
                                break;
                            }
                        }
                    }
                    // A second, or less: a run ending wakes the thread, so its end is noted when it happened.
                    tracker.wait(std::time::Duration::from_millis(1000));
                }
            })
            .expect("could not start the runs thread");
    }
}

impl qobject::Runs {
    pub fn stop(&self, id: &QString) -> bool {
        let id = id.to_string();
        let run = self.rust().shared.live.lock().unwrap().iter().find(|run| id_of(run) == id).cloned();
        run.is_some_and(|run| ecto_session::runs::stop(&run) > 0)
    }
}
