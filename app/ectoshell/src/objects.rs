//! Objects written in Rust and used from QML. Each one only carries a Rust crate's facts to the window:
//! `Machine` the machine's readings (`ecto-machine`), `Session` what a session is doing (`ecto-session`), and
//! `Launch` how the app was started.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    #[auto_cxx_name]
    extern "RustQt" {
        /// CPU, RAM, GPU and VRAM in use, as percentages, read every two seconds. `has_card` is false on a
        /// machine that offers no graphics card readings; the window then draws none.
        #[qobject]
        #[qml_element]
        #[qproperty(f64, cpu)]
        #[qproperty(f64, ram)]
        #[qproperty(f64, gpu)]
        #[qproperty(f64, vram)]
        #[qproperty(bool, has_card)]
        #[qproperty(QString, details)]
        type Machine = super::MachineRust;

        /// Read the machine's parts and amounts too, for the hover card over the readings (true), or stop
        /// (false). `details` is then JSON: {cpuName, threads, ramUsed, ramTotal, cardName, cardWarm, vramUsed,
        /// vramTotal, holders: [[name, amount]]}, the amounts in gibibytes and `null` where the machine gives none.
        #[qinvokable]
        fn detail(self: &Machine, on: bool);

        /// Read the machine or leave it be: with every reading switched off in the settings there is nothing to
        /// read for.
        #[qinvokable]
        fn watch(self: &Machine, on: bool);

        /// What one session is doing, read from outside it a few times a second. Set `pid` to the session's
        /// first program (its shell). Empty strings and `push` below zero mean "not known", and draw nothing.
        #[qobject]
        #[qml_element]
        #[qproperty(i32, pid)]
        #[qproperty(QString, program)]
        #[qproperty(bool, at_prompt)]
        #[qproperty(bool, lent)]
        #[qproperty(QString, folder)]
        #[qproperty(QString, path)]
        #[qproperty(QString, branch)]
        #[qproperty(i32, push)]
        #[qproperty(i32, added)]
        #[qproperty(i32, removed)]
        type Session = super::SessionRust;

        /// The program in front on the session's terminal, read this moment (`program` is read a few times a
        /// second, and can name a program that has just ended).
        #[qinvokable]
        fn program_now(self: &Session) -> QString;

        /// How the app was started: what to run, which font, the browser panel's first page, a test script.
        #[qobject]
        #[qml_element]
        #[qproperty(QString, program)]
        #[qproperty(QString, font_file)]
        #[qproperty(QString, render_type)]
        #[qproperty(QString, browser)]
        #[qproperty(QString, script)]
        #[qproperty(QString, panel)]
        #[qproperty(bool, hidden)]
        #[qproperty(QString, settings_file)]
        #[qproperty(QString, scheme)]
        type Launch = super::LaunchRust;

        #[qinvokable]
        fn write_file(self: &Launch, path: &QString, text: &QString) -> bool;

        /// Open a web address in a new window of the person's own browser, which the desktop puts where they are
        /// (the desktop's usual way adds a tab to a window that may be on another virtual desktop). False when it
        /// could not be done this way; the caller then opens the address the usual way.
        #[qinvokable]
        fn open_in_browser_window(self: &Launch, url: &QString) -> bool;

        /// The same for the address of a page shown in the Browser panel, which may be a file: a page is a web
        /// page, so its file goes to the browser as well.
        #[qinvokable]
        fn open_page_in_browser_window(self: &Launch, url: &QString) -> bool;

        /// The name the app gives the desktop for its windows (Wayland's app id), as Qt holds it. A check reads
        /// it to compare with the installed desktop file's name.
        #[qinvokable]
        fn app_id(self: &Launch) -> QString;

        /// The commands the person has run before in a shell of this name ("bash", "zsh", "fish"), oldest first, as
        /// JSON: read from the shell's own history file in their home folder.
        #[qinvokable]
        fn shell_history(self: &Launch, shell: &QString) -> QString;

        /// Save text as a file in the person's downloads folder, under `name` or, when that is taken, the name with
        /// a number. Returns the name it was saved under, or nothing when it could not be saved.
        #[qinvokable]
        fn save_download(self: &Launch, name: &QString, text: &QString) -> QString;

        /// Make a folder (and the ones above it that are missing), for a page printed into a downloads folder that is
        /// not there yet. True when the folder is there afterwards.
        #[qinvokable]
        fn make_folder(self: &Launch, path: &QString) -> bool;

        /// What a file is, for the Media panel: "picture", "video", "other" (a file of another kind), or
        /// "missing". Told by the file's ending.
        #[qinvokable]
        fn file_kind(self: &Launch, path: &QString) -> QString;

        /// What a folder holds, for the app's own file chooser, as JSON: {path, parent, error, entries: [{name, folder,
        /// size, modified, link, usable}]}. Folders come first, then files, each sorted by `sort` ("name", "size" or
        /// "modified"; `descending` turns the order round). `error` is plain words for a folder that could not be
        /// read, else empty. `patterns_json` is a JSON list of globs a file's name must match (empty: every file).
        #[qinvokable]
        fn list_folder(self: &Launch, path: &QString, sort: &QString, descending: bool, hidden: bool, folders_only: bool, patterns_json: &QString) -> QString;

        /// What a path typed in the chooser's bar means, as JSON: {path, kind, parent}. `~` is `home` and a path that
        /// is not absolute starts from `base`; `kind` is "folder", "file" or "missing"; `parent` is empty at the root.
        #[qinvokable]
        fn resolve_path(self: &Launch, text: &QString, base: &QString, home: &QString) -> QString;

        /// What a page's `accept` list (a JSON list of types and endings) lets through, as JSON: {label, patterns}, or
        /// `null` when it names nothing the chooser can filter by.
        #[qinvokable]
        fn accept_filter(self: &Launch, accept_json: &QString) -> QString;

        /// Write the Chart panel's page for one chart and return its address, or nothing when `spec` is not a
        /// JSON object. `spec` is a Vega-Lite description; `tokens` is the window's colors as JSON
        /// ({colors: {name: color}, series: [colors]}).
        #[qinvokable]
        fn write_chart(self: &Launch, spec: &QString, tokens: &QString) -> QString;
    }

    impl cxx_qt::Threading for Machine {}
    impl cxx_qt::Initialize for Machine {}
    impl cxx_qt::Threading for Session {}
    impl cxx_qt::Initialize for Session {}
}

use core::pin::Pin;
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::Arc;
use std::time::Duration;

pub struct MachineRust {
    cpu: f64,
    ram: f64,
    gpu: f64,
    vram: f64,
    has_card: bool,
    details: QString,
    /// Whether the machine is being read (see `watch`), and its parts and amounts with it (see `detail`).
    watching: Arc<std::sync::atomic::AtomicBool>,
    detailing: Arc<std::sync::atomic::AtomicBool>,
}

impl Default for MachineRust {
    fn default() -> Self {
        Self { cpu: 0.0, ram: 0.0, gpu: 0.0, vram: 0.0, has_card: false, details: QString::default(), watching: Arc::new(std::sync::atomic::AtomicBool::new(true)),
               detailing: Arc::new(std::sync::atomic::AtomicBool::new(false)) }
    }
}

impl qobject::Machine {
    pub fn watch(&self, on: bool) {
        self.rust().watching.store(on, Ordering::Relaxed);
    }

    pub fn detail(&self, on: bool) {
        self.rust().detailing.store(on, Ordering::Relaxed);
    }
}

impl cxx_qt::Initialize for qobject::Machine {
    fn initialize(self: Pin<&mut Self>) {
        let qt_thread = self.qt_thread();
        let watching = Arc::clone(&self.rust().watching);
        let detailing = Arc::clone(&self.rust().detailing);
        std::thread::Builder::new()
            .name("machine-readings".into())
            .spawn(move || {
                use std::time::Instant;
                let mut sampler = ecto_machine::Sampler::new();
                let has_card = sampler.has_card();
                sampler.sample(); // the first reading has no CPU share yet
                let mut sampled = Instant::now();
                let mut detailed: Option<Instant> = None;
                loop {
                    // Short steps, so the hover card's amounts come as soon as they are asked for.
                    std::thread::sleep(Duration::from_millis(200));
                    if !detailing.load(Ordering::Relaxed) {
                        detailed = None;
                    } else if detailed.is_none_or(|at| at.elapsed() >= Duration::from_secs(2)) {
                        detailed = Some(Instant::now());
                        let d = sampler.details();
                        let text = serde_json::json!({
                            "cpuName": d.cpu_name, "threads": d.threads, "ramUsed": d.ram_used, "ramTotal": d.ram_total,
                            "cardName": d.card_name, "cardWarm": d.card_warm, "vramUsed": d.vram_used, "vramTotal": d.vram_total,
                            "holders": d.holders.iter().map(|(name, amount)| serde_json::json!([name, amount])).collect::<Vec<_>>(),
                        })
                        .to_string();
                        if qt_thread.queue(move |mut machine| machine.as_mut().set_details(QString::from(&text))).is_err() {
                            break;
                        }
                    }
                    if sampled.elapsed() < Duration::from_secs(2) {
                        continue;
                    }
                    sampled = Instant::now();
                    if !watching.load(Ordering::Relaxed) {
                        continue;
                    }
                    let reading = sampler.sample();
                    // The properties belong to Qt's thread. This stops once the object is gone.
                    let queued = qt_thread.queue(move |mut machine| {
                        machine.as_mut().set_cpu(reading.cpu as f64);
                        machine.as_mut().set_ram(reading.ram as f64);
                        machine.as_mut().set_gpu(reading.gpu.unwrap_or(0.0) as f64);
                        machine.as_mut().set_vram(reading.vram.unwrap_or(0.0) as f64);
                        machine.as_mut().set_has_card(has_card && reading.gpu.is_some());
                    });
                    if queued.is_err() {
                        break;
                    }
                }
            })
            .expect("could not start the readings thread");
    }
}

pub struct SessionRust {
    pid: i32,
    program: QString,
    /// The session's shell is waiting at its prompt.
    at_prompt: bool,
    /// The program in front has handed the terminal to another one, such as an editor it opened.
    lent: bool,
    folder: QString,
    /// The folder as the system names it, where `folder` is how a person reads it. A new session starts there.
    path: QString,
    branch: QString,
    push: i32,
    added: i32,
    removed: i32,
    /// The pid as the reading thread sees it.
    watched: Arc<AtomicI32>,
}

impl Default for SessionRust {
    fn default() -> Self {
        Self {
            pid: 0,
            program: QString::default(),
            at_prompt: false,
            lent: false,
            folder: QString::default(),
            path: QString::default(),
            branch: QString::default(),
            push: -1,
            added: 0,
            removed: 0,
            watched: Arc::new(AtomicI32::new(0)),
        }
    }
}

impl cxx_qt::Initialize for qobject::Session {
    fn initialize(mut self: Pin<&mut Self>) {
        let watched = Arc::clone(&self.as_ref().rust().watched);
        let for_change = Arc::clone(&watched);
        self.as_mut()
            .on_pid_changed(move |session| for_change.store(*session.pid(), Ordering::Release))
            .release();
        let qt_thread = self.qt_thread();
        std::thread::Builder::new()
            .name("session-facts".into())
            .spawn(move || {
                // What is in front comes from /proc and is read often. The git state starts the git program, so
                // it is read every two seconds, and at once when the folder changes.
                let mut last_front: Option<ecto_session::Front> = None;
                let mut last_git: Option<Option<ecto_session::git::Facts>> = None;
                let mut git_read_at = std::time::Instant::now();
                loop {
                    let pid = watched.load(Ordering::Acquire);
                    if pid > 0 {
                        let front = ecto_session::front(pid);
                        let folder_changed = last_front.as_ref().map(|f| &f.path) != Some(&front.path);
                        if last_front.as_ref() != Some(&front) {
                            last_front = Some(front.clone());
                            let (program, at_prompt, lent) = (front.program.clone(), front.at_prompt, front.lent);
                            let folder = front.path.as_deref().map(ecto_session::display_folder).unwrap_or_default();
                            let path = front.path.as_deref().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
                            let queued = qt_thread.queue(move |mut session| {
                                session.as_mut().set_program(QString::from(&program));
                                session.as_mut().set_at_prompt(at_prompt);
                                session.as_mut().set_lent(lent);
                                session.as_mut().set_folder(QString::from(&folder));
                                session.as_mut().set_path(QString::from(&path));
                            });
                            if queued.is_err() {
                                break;
                            }
                        }
                        if folder_changed || last_git.is_none() || git_read_at.elapsed() >= Duration::from_secs(2) {
                            git_read_at = std::time::Instant::now();
                            let facts = front.path.as_deref().and_then(ecto_session::git::facts);
                            if last_git.as_ref() != Some(&facts) {
                                last_git = Some(facts.clone());
                                let git = facts.unwrap_or_default();
                                let known = last_git.as_ref().is_some_and(|g| g.is_some());
                                let queued = qt_thread.queue(move |mut session| {
                                    session.as_mut().set_branch(QString::from(&git.branch));
                                    session.as_mut().set_push(if known { git.ahead.map_or(-1, |n| n as i32) } else { -1 });
                                    session.as_mut().set_added(git.added as i32);
                                    session.as_mut().set_removed(git.removed as i32);
                                });
                                if queued.is_err() {
                                    break;
                                }
                            }
                        }
                    }
                    // A queue to an object that is gone fails; an idle one is checked the same way.
                    if qt_thread.queue(|_| {}).is_err() {
                        break;
                    }
                    std::thread::sleep(Duration::from_millis(250));
                }
            })
            .expect("could not start the session thread");
    }
}

pub struct LaunchRust {
    program: QString,
    font_file: QString,
    render_type: QString,
    browser: QString,
    script: QString,
    /// "window" draws the browser panel inside the window's own scene; anything else draws it on its own clock.
    panel: QString,
    /// Never show the window at all: the hardest case for a panel that must keep drawing.
    hidden: bool,
    /// The file the person's settings are kept in, as an address (`file://...`). A check gets one of its own.
    settings_file: QString,
    /// "light" or "dark" to hold the window to one (`ECTO_SCHEME`, for a check); empty follows the desktop.
    scheme: QString,
}

/// Where the settings live: the person's config folder (`$XDG_CONFIG_HOME/ectoshell/settings.ini`). A check (a run
/// with a list of steps) never touches the person's own: it gets the file named in `ECTO_SETTINGS_FILE`, or one
/// in the app's own runtime folder that goes with the run.
fn settings_file() -> String {
    use std::path::PathBuf;
    let named = std::env::var_os("ECTO_SETTINGS_FILE").filter(|f| !f.is_empty()).map(PathBuf::from);
    let path = named.unwrap_or_else(|| {
        if std::env::var_os("ECTO_SCRIPT").is_some() {
            return crate::claude::runtime_dir().join("settings.ini");
        }
        let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
        let config = std::env::var_os("XDG_CONFIG_HOME").filter(|c| !c.is_empty()).map(PathBuf::from).unwrap_or_else(|| home.join(".config"));
        config.join("ectoshell").join("settings.ini")
    });
    format!("file://{}", path.display())
}

impl Default for LaunchRust {
    fn default() -> Self {
        let env = |name: &str| std::env::var(name).unwrap_or_default();
        // A test script is a JSON list of steps; it is read here so QML needs no file access of its own.
        let script = match env("ECTO_SCRIPT") {
            path if path.is_empty() => String::new(),
            path => std::fs::read_to_string(&path).unwrap_or_else(|e| {
                eprintln!("could not read the test script {path}: {e}");
                String::new()
            }),
        };
        Self {
            program: QString::from(&env("ECTO_PROGRAM")),
            font_file: QString::from(&env("ECTO_FONT")),
            render_type: QString::from(&env("ECTO_RENDER")),
            browser: QString::from(&env("ECTO_BROWSER")),
            script: QString::from(&script),
            panel: QString::from(&env("ECTO_PANEL")),
            hidden: !env("ECTO_HIDE_WINDOW").is_empty(),
            settings_file: QString::from(&settings_file()),
            scheme: QString::from(&env("ECTO_SCHEME")),
        }
    }
}

impl qobject::Session {
    pub fn program_now(&self) -> QString {
        QString::from(&ecto_session::front(*self.pid()).program)
    }
}

impl qobject::Launch {
    pub fn write_file(&self, path: &QString, text: &QString) -> bool {
        std::fs::write(path.to_string(), text.to_string()).is_ok()
    }

    pub fn open_in_browser_window(&self, url: &QString) -> bool {
        ecto_machine::browser::open_in_new_window(&url.to_string())
    }

    pub fn open_page_in_browser_window(&self, url: &QString) -> bool {
        ecto_machine::browser::open_page_in_new_window(&url.to_string())
    }

    pub fn list_folder(&self, path: &QString, sort: &QString, descending: bool, hidden: bool, folders_only: bool, patterns_json: &QString) -> QString {
        use ecto_machine::files;
        let patterns: Vec<String> = serde_json::from_str(&patterns_json.to_string()).unwrap_or_default();
        let options = files::Options { sort: files::SortKey::from_word(&sort.to_string()), descending, hidden, folders_only, patterns };
        let listing = files::list_folder(std::path::Path::new(&path.to_string()), &options);
        let entries: Vec<serde_json::Value> = listing
            .entries
            .iter()
            .map(|e| {
                serde_json::json!({ "name": e.name, "folder": e.folder, "size": e.size, "modified": e.modified, "link": e.link, "usable": e.usable })
            })
            .collect();
        let parent = files::parent_of(&listing.path).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
        let shown = serde_json::json!({ "path": listing.path.to_string_lossy(), "parent": parent, "error": listing.error.unwrap_or_default(), "entries": entries });
        QString::from(&shown.to_string())
    }

    pub fn resolve_path(&self, text: &QString, base: &QString, home: &QString) -> QString {
        use ecto_machine::files;
        let path = files::resolve(&text.to_string(), std::path::Path::new(&base.to_string()), std::path::Path::new(&home.to_string()));
        let parent = files::parent_of(&path).map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
        let shown = serde_json::json!({ "path": path.to_string_lossy(), "kind": files::kind_of(&path), "parent": parent });
        QString::from(&shown.to_string())
    }

    pub fn accept_filter(&self, accept_json: &QString) -> QString {
        let accept: Vec<String> = serde_json::from_str(&accept_json.to_string()).unwrap_or_default();
        // The desktop's own list of which names belong to which type, where this machine has one.
        let mut folders: Vec<std::path::PathBuf> = Vec::new();
        if let Some(home) = std::env::var_os("XDG_DATA_HOME").filter(|d| !d.is_empty()) {
            folders.push(home.into());
        }
        let dirs = std::env::var("XDG_DATA_DIRS").ok().filter(|d| !d.is_empty()).unwrap_or_else(|| "/usr/local/share:/usr/share".into());
        folders.extend(dirs.split(':').filter(|d| !d.is_empty()).map(std::path::PathBuf::from));
        // (Every folder's list counts, as the desktop's own database joins them: the person's own may hold a few more
        // names, or none.)
        let found: Vec<String> = folders.iter().filter_map(|d| std::fs::read_to_string(d.join("mime/globs2")).ok()).collect();
        let globs = if found.is_empty() { None } else { Some(found.join("\n")) };
        match ecto_machine::files::accept_filter(&accept, globs.as_deref()) {
            Some(filter) => QString::from(&serde_json::json!({ "label": filter.label, "patterns": filter.patterns }).to_string()),
            None => QString::from("null"),
        }
    }

    pub fn app_id(&self) -> QString {
        cxx_qt_lib::QGuiApplication::desktop_file_name()
    }

    pub fn write_chart(&self, spec: &QString, tokens: &QString) -> QString {
        // The page and what it loads, all inside the program: the page's frame, Vega-Lite and Vega (BSD
        // 3-Clause, see chart/vendor/README.md), and the window's two fonts.
        const PAGE: &str = include_str!("../chart/chart.html");
        const FILES: &[(&str, &[u8])] = &[
            ("vega.min.js", include_bytes!("../chart/vendor/vega.min.js")),
            ("vega-lite.min.js", include_bytes!("../chart/vendor/vega-lite.min.js")),
            ("Geist.woff2", include_bytes!("../fonts/Geist-Variable-latin.woff2")),
            ("GeistMono.woff2", include_bytes!("../fonts/GeistMono-Variable-latin.woff2")),
        ];
        static COUNT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
        // Text set inside a page's script must not be able to end the script or break a line of it.
        let inline = |text: &str| -> Option<String> {
            let value: serde_json::Value = serde_json::from_str(text).ok()?;
            value.is_object().then(|| value.to_string().replace("</", "<\\/").replace('\u{2028}', "\\u2028").replace('\u{2029}', "\\u2029"))
        };
        let (Some(spec), Some(tokens)) = (inline(&spec.to_string()), inline(&tokens.to_string())) else {
            return QString::default();
        };
        let dir = crate::claude::runtime_dir().join("chart");
        let made = (|| -> std::io::Result<std::path::PathBuf> {
            use std::os::unix::fs::DirBuilderExt;
            std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&dir)?;
            for (name, bytes) in FILES {
                if !dir.join(name).is_file() {
                    std::fs::write(dir.join(name), bytes)?;
                }
            }
            let page = dir.join(format!("chart-{}.html", COUNT.fetch_add(1, Ordering::Relaxed) + 1));
            std::fs::write(&page, PAGE.replacen("/*SPEC*/null", &spec, 1).replacen("/*TOKENS*/null", &tokens, 1))?;
            Ok(page)
        })();
        match made {
            Ok(page) => QString::from(&format!("file://{}", page.display())),
            Err(e) => {
                eprintln!("ectoshell: could not write the chart's page ({e})");
                QString::default()
            }
        }
    }

    pub fn shell_history(&self, shell: &QString) -> QString {
        let Some(home) = std::env::var_os("HOME").filter(|h| !h.is_empty()).map(std::path::PathBuf::from) else { return QString::from("[]") };
        // The person's own choice of file, where they exported one.
        let named = std::env::var_os("HISTFILE").filter(|f| !f.is_empty()).map(std::path::PathBuf::from);
        let commands = ecto_session::history::read(&shell.to_string(), &home, named.as_deref());
        QString::from(&serde_json::to_string(&commands).unwrap_or_else(|_| "[]".into()))
    }

    pub fn save_download(&self, name: &QString, text: &QString) -> QString {
        match save_download(&name.to_string(), &text.to_string()) {
            Some(saved) => QString::from(&saved),
            None => QString::default(),
        }
    }

    pub fn make_folder(&self, path: &QString) -> bool {
        let path = path.to_string();
        // Only a full path: a relative one would be made wherever the program happens to be.
        std::path::Path::new(&path).is_absolute() && std::fs::create_dir_all(&path).is_ok()
    }

    pub fn file_kind(&self, path: &QString) -> QString {
        const PICTURES: &[&str] = &["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "avif"];
        const VIDEOS: &[&str] = &["mp4", "webm", "mkv", "mov", "m4v", "avi", "ogv"];
        let path = path.to_string();
        let file = std::path::Path::new(&path);
        let ending = file.extension().and_then(|e| e.to_str()).unwrap_or_default().to_ascii_lowercase();
        let kind = if !file.is_absolute() || !file.is_file() {
            "missing"
        } else if PICTURES.contains(&ending.as_str()) {
            "picture"
        } else if VIDEOS.contains(&ending.as_str()) {
            "video"
        } else {
            "other"
        };
        QString::from(kind)
    }
}

/// The person's downloads folder: where their desktop says it is (`user-dirs.dirs`, the XDG user folders file),
/// else `Downloads` in their home folder. A check names its own in `ECTO_DOWNLOADS`.
fn downloads_folder() -> Option<std::path::PathBuf> {
    use std::path::PathBuf;
    if let Some(folder) = std::env::var_os("ECTO_DOWNLOADS").filter(|f| !f.is_empty()) {
        return Some(folder.into());
    }
    let home = PathBuf::from(std::env::var_os("HOME").filter(|h| !h.is_empty())?);
    let config = std::env::var_os("XDG_CONFIG_HOME").filter(|c| !c.is_empty()).map(PathBuf::from).unwrap_or_else(|| home.join(".config"));
    let named = std::fs::read_to_string(config.join("user-dirs.dirs")).ok().and_then(|text| {
        let line = text.lines().find_map(|line| line.trim().strip_prefix("XDG_DOWNLOAD_DIR="))?;
        let value = line.trim().trim_matches('"');
        match value.strip_prefix("$HOME/") {
            Some(rest) => Some(home.join(rest)),
            None if value.starts_with('/') => Some(PathBuf::from(value)),
            None => None,
        }
    });
    Some(named.unwrap_or_else(|| home.join("Downloads")))
}

/// Save text in the downloads folder under a name no file there has yet. Returns the name used.
fn save_download(name: &str, text: &str) -> Option<String> {
    use std::io::Write;
    let folder = downloads_folder()?;
    std::fs::create_dir_all(&folder).ok()?;
    // The name is one file name: nothing in it may lead out of the folder.
    let clean: String = name.chars().map(|c| if c == '/' || c == '\0' || c.is_control() { ' ' } else { c }).collect();
    let clean = clean.trim().trim_start_matches('.').to_string();
    let (stem, ending) = match clean.rsplit_once('.') {
        Some((stem, ending)) if !stem.is_empty() => (stem.to_string(), format!(".{ending}")),
        _ => (if clean.is_empty() { "Chart".to_string() } else { clean.clone() }, String::new()),
    };
    for number in 1..1000 {
        let file_name = if number == 1 { format!("{stem}{ending}") } else { format!("{stem} {number}{ending}") };
        // Made only if no file has the name, so nothing of the person's is written over.
        match std::fs::OpenOptions::new().write(true).create_new(true).open(folder.join(&file_name)) {
            Ok(mut file) => return file.write_all(text.as_bytes()).ok().map(|_| file_name),
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(_) => return None,
        }
    }
    None
}
