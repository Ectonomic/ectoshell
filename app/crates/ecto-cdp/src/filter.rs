//! What a DevTools client may see of the browser's pages.
//!
//! One Qt WebEngine browser holds every page of the app: the Browser's tabs, a chart's page, a web inspector, and in a
//! window with several sessions each session's. Claude's tools must see their own session's Browser tabs and nothing
//! else. A [`Filter`] belongs to one browser-level connection (the one whose messages carry no top-level `sessionId`)
//! and holds back what names any other target. It reads the Chrome DevTools Protocol's Target domain:
//! <https://chromedevtools.github.io/devtools-protocol/tot/Target/>.
//!
//! What is not known to belong to a shown page is held back: a page whose id was not given, a frame or a worker whose
//! page is not shown, and a service worker, which names no page at all (it may be another session's).
//!
//! A client can open more browser-level sessions inside its connection (`Target.attachToBrowserTarget`, which Playwright
//! does for a page's own DevTools session). The same rules hold in each: a message's `via` is the browser-level session
//! it came through, "" for the connection itself.
//!
//! A message is read only when it is small. A screenshot or a page's whole text runs to megabytes and is never a
//! Target message, so a message above [`SMALL`] passes unread unless it begins as one that tells of targets, or names a
//! session that is held back.

use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::time::{Duration, Instant};

/// The largest message that is read as JSON.
pub(crate) const SMALL: usize = 256 * 1024;

/// Where the ids of this crate's own requests to the browser begin. A client counts up from 1; the protocol's
/// ids are 32 bit integers, so this range stays clear of a client's ids and fits.
const OWN_IDS: u64 = 1_000_000_000;

/// How long after a client's own press or key the choosers of that page are the client's. A page may open one a moment
/// after the press, from a script.
const CHOOSER: Duration = Duration::from_secs(3);

/// What to do with a message from the browser.
#[derive(Debug, PartialEq)]
pub(crate) enum Down {
    /// Give it to the client as it came.
    Pass,
    /// Give the client nothing.
    Drop,
    /// Give the client this text in its place.
    Replace(String),
}

/// What the browser's message comes to: what the client gets, what the relay says to the browser, and what it says to
/// the client right after.
#[derive(Debug)]
pub(crate) struct Heard {
    pub(crate) down: Down,
    pub(crate) to_browser: Vec<String>,
    pub(crate) to_client: Vec<String>,
}

impl Heard {
    fn only(down: Down) -> Heard {
        Heard { down, to_browser: Vec::new(), to_client: Vec::new() }
    }
}

/// A client's request that waits for an answer: its id and the browser-level session it came through.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Request {
    id: Value,
    via: String,
}

impl Request {
    fn answer(&self, key: &str, value: Value) -> String {
        let mut reply = json!({ "id": self.id, key: value });
        if !self.via.is_empty() {
            reply["sessionId"] = json!(self.via);
        }
        reply.to_string()
    }

    /// The answer to `Target.createTarget`: the new target's id.
    fn opened(&self, target: &str) -> String {
        self.answer("result", json!({ "targetId": target }))
    }

    pub(crate) fn failed(&self, why: &str) -> String {
        self.answer("error", json!({ "code": -32000, "message": why }))
    }
}

/// What to do with a message from the client.
#[derive(Debug, PartialEq)]
pub(crate) enum Up {
    /// Give it to the browser as it came.
    Pass,
    /// Give the browser nothing.
    Drop,
    /// Give the client this answer, and the browser nothing.
    Reply(String),
    /// The client asks for a new page, which the browser refuses to make: the window makes it.
    Open { url: String, request: Request },
    /// The client asks to close a shown page. The browser says yes to this and closes nothing (the window owns the
    /// page), so the window closes it. The client gets `reply` at once, as Chromium answers, and hears that the page is gone when
    /// it goes. `next` is the page a client goes on with: the one that takes the closed page's place in the order they were
    /// told to it, else the last (what Playwright's MCP server does).
    Close { page: String, next: Option<String>, reply: Option<String> },
    /// The client asks for a shown page to come to the front. The browser is given the message too.
    Front { page: String },
}

/// A request this crate made to the browser on its own account, and what to do when it is answered.
enum Own {
    /// `Runtime.runIfWaitingForDebugger` on a held-back target's session. Its answer lets the detach follow.
    Run { session: String },
    /// `Target.detachFromTarget` of a session the client does not have, and the target that session was of.
    Detach { target: String },
    /// `Target.setAutoAttach` sent again for the client (see [`Filter::announce_again`]); its answer is the client's
    /// business only the first time.
    Again,
    /// `Page.setInterceptFileChooserDialog`, put on and taken off again for a client's press.
    Chooser,
}

/// A session the browser opened on a target, for this connection.
struct Session {
    /// The target it is a session of.
    target: String,
    /// The page the target belongs to (a page belongs to itself).
    page: String,
    via: String,
    /// The client was never told of the session, or was told that it ended.
    gone: bool,
    /// The session was opened inside another one (a page's frame or worker), and ends with it.
    inner: bool,
}

#[derive(Default)]
pub(crate) struct Filter {
    /// The page each frame or worker belongs to, by the target's id.
    pages: HashMap<String, String>,
    /// Every session of a target, by id. One the client does not have is kept after it ends: a few bytes for each
    /// target held back, and nothing of it can ever reach the client.
    sessions: HashMap<String, Session>,
    /// The browser-level sessions the client opened inside this connection.
    roots: HashSet<String>,
    /// The pages the client is attached to, in the order it was told of them.
    order: Vec<String>,
    /// The pages the client was told of as created.
    created: HashSet<String>,
    /// The client's `Target.getTargets` requests not answered yet: the session asked through, and the request's id.
    listing: HashSet<(String, String)>,
    /// New pages the window made that the client has not been told of yet, with the request each one answers.
    waiting: Vec<(String, Request)>,
    own: HashMap<String, Own>,
    next_own: u64,
    /// The parameters of the client's own browser-level `Target.setAutoAttach`, once it has sent one, by the session it
    /// was sent through.
    auto_attach: HashMap<String, Value>,
    /// The sessions whose file choosers the client asked to be handed, and until when each is (none: not just now).
    ///
    /// The browser has one switch for a page: with it on, no press opens a chooser, the person's included, and Playwright
    /// puts it on in every page it is told of and leaves it on. So the client's request is kept here, and the switch is
    /// on only from a press or key of the client's own until [`CHOOSER`] after it.
    choosers: HashMap<String, Option<Instant>>,
}

/// The pages a client may see, by their DevTools ids.
pub(crate) type Shown = HashSet<String>;

fn text<'a>(value: &'a Value, key: &str) -> Option<&'a str> {
    value.get(key)?.as_str()
}

/// Whether a message too long to be read begins as one that tells of targets (a page's address can be very long).
fn tells_of_targets(message: &str) -> bool {
    let start = &message.as_bytes()[..message.len().min(200)];
    [&b"\"Target."[..], &b"\"targetInfo"[..]].iter().any(|word| start.windows(word.len()).any(|at| at == *word))
}

impl Filter {
    /// The page a target belongs to, from its `TargetInfo`: a page is its own, a frame or a worker is the page's of its
    /// parent or its opener. Nothing when it names none.
    fn page_of(&mut self, info: &Value) -> Option<String> {
        let id = text(info, "targetId")?;
        if text(info, "type") == Some("page") {
            return Some(id.to_string());
        }
        if let Some(parent) = ["openerId", "parentFrameId"].iter().find_map(|key| text(info, key)) {
            let page = self.pages.get(parent).cloned().unwrap_or_else(|| parent.to_string());
            self.pages.insert(id.to_string(), page);
        }
        self.pages.get(id).cloned()
    }

    fn info_shown(&mut self, shown: &Shown, info: &Value) -> bool {
        text(info, "type") == Some("browser") || self.page_of(info).is_some_and(|page| shown.contains(&page))
    }

    fn id_shown(&self, shown: &Shown, id: &str) -> bool {
        shown.contains(id) || self.pages.get(id).is_some_and(|page| shown.contains(page))
    }

    /// Whether a session is one the client must hear nothing of. A session nothing is known of is not.
    fn session_held(&self, shown: &Shown, session: &str) -> bool {
        self.sessions.get(session).is_some_and(|known| known.gone || !shown.contains(&known.page))
    }

    /// Whether the client has a session of the target, through this browser-level session.
    fn has(&self, via: &str, target: &str) -> bool {
        self.sessions.values().any(|known| !known.gone && !known.inner && known.target == target && known.via == via)
    }

    /// The page a client's message is for, when it is sent to a session of one.
    pub(crate) fn page_of_session(&self, session: &str) -> Option<String> {
        self.sessions.get(session).map(|known| known.page.clone())
    }

    fn own_request(&mut self, what: Own, method: &str, params: Value, session: &str) -> String {
        let id = OWN_IDS + self.next_own;
        self.next_own += 1;
        let mut request = json!({ "id": id, "method": method, "params": params });
        if !session.is_empty() {
            request["sessionId"] = json!(session);
        }
        self.own.insert(id.to_string(), what);
        request.to_string()
    }

    fn let_go(&mut self, session: &str) -> Option<String> {
        let (target, via) = self.sessions.get(session).map(|known| (known.target.clone(), known.via.clone()))?;
        Some(self.own_request(Own::Detach { target }, "Target.detachFromTarget", json!({ "sessionId": session }), &via))
    }

    /// The answer to a request of this crate's own, which the client never hears.
    fn own_answered(&mut self, shown: &Shown, via: &str, what: Own) -> Heard {
        let say = match what {
            Own::Run { session } => self.let_go(&session),
            // The page was shown while it was being let go: the browser had nothing to attach to then, and has now.
            Own::Detach { target } if shown.contains(&target) && !self.has(via, &target) => self.announce_through(via),
            Own::Detach { .. } | Own::Again | Own::Chooser => None,
        };
        Heard { down: Down::Drop, to_browser: say.into_iter().collect(), to_client: Vec::new() }
    }

    /// A message from the browser: what to do with it, and what to say to the browser and the client in answer.
    pub(crate) fn from_browser(&mut self, shown: &Shown, message: &str) -> Heard {
        if message.len() > SMALL && !tells_of_targets(message) {
            let named = self.sessions.iter().any(|(id, known)| {
                (known.gone || !shown.contains(&known.page)) && message.contains(&format!("\"sessionId\":\"{id}\""))
            });
            return Heard::only(if named { Down::Drop } else { Down::Pass });
        }
        let Ok(value) = serde_json::from_str::<Value>(message) else { return Heard::only(Down::Pass) };
        let via = text(&value, "sessionId").unwrap_or("").to_string();

        // A message of a target's session: held back with the target, and the answer to the relay's own request to let
        // the target run.
        if !via.is_empty() && !self.roots.contains(&via) {
            if let Some(what) = value.get("id").and_then(|id| self.own.remove(&id.to_string())) {
                return self.own_answered(shown, "", what);
            }
            if self.session_held(shown, &via) {
                return Heard::only(Down::Drop);
            }
            self.note_inner(&via, &value);
            return Heard::only(Down::Pass);
        }
        if let Some(id) = value.get("id").map(Value::to_string) {
            return self.answered(shown, &via, &id, value);
        }
        match text(&value, "method").and_then(|method| method.strip_prefix("Target.")) {
            Some(method) => self.target_event(shown, &via, method, value.get("params").unwrap_or(&Value::Null)),
            None => Heard::only(Down::Pass),
        }
    }

    /// A frame or a worker attached inside a page's session: its own session is the page's too.
    fn note_inner(&mut self, via: &str, value: &Value) {
        let Some(session) = value.pointer("/params/sessionId").and_then(Value::as_str) else { return };
        match text(value, "method") {
            Some("Target.attachedToTarget") => {
                let Some(page) = self.page_of_session(via) else { return };
                let target = value.pointer("/params/targetInfo/targetId").and_then(Value::as_str).unwrap_or("").to_string();
                self.sessions.insert(session.to_string(), Session { target, page, via: via.to_string(), gone: false, inner: true });
            }
            Some("Target.detachedFromTarget") => {
                self.sessions.remove(session);
            }
            _ => {}
        }
    }

    /// The browser's answer to a request made at its own level.
    fn answered(&mut self, shown: &Shown, via: &str, id: &str, mut value: Value) -> Heard {
        if let Some(what) = self.own.remove(id) {
            return self.own_answered(shown, via, what);
        }
        if !self.listing.remove(&(via.to_string(), id.to_string())) {
            return Heard::only(Down::Pass);
        }
        let Some(infos) = value.pointer_mut("/result/targetInfos").and_then(Value::as_array_mut) else {
            return Heard::only(Down::Pass);
        };
        let before = infos.len();
        let kept: Vec<Value> = std::mem::take(infos).into_iter().filter(|info| self.info_shown(shown, info)).collect();
        let changed = kept.len() != before;
        *infos = kept;
        Heard::only(if changed { Down::Replace(value.to_string()) } else { Down::Pass })
    }

    /// An event of the Target domain at the browser's own level.
    fn target_event(&mut self, shown: &Shown, via: &str, method: &str, params: &Value) -> Heard {
        let info = params.get("targetInfo");
        let target = text(params, "targetId").or_else(|| info.and_then(|info| text(info, "targetId"))).map(str::to_string);
        let session = text(params, "sessionId").map(str::to_string);
        let target_held = match (info, &target) {
            (Some(info), _) => !self.info_shown(shown, info),
            (None, Some(id)) => !self.id_shown(shown, id),
            (None, None) => false,
        };
        let mut heard = Heard::only(Down::Pass);
        let mut held = target_held;
        match (method, &session, &target) {
            ("attachedToTarget", Some(session), Some(target)) => {
                if info.is_some_and(|info| text(info, "type") == Some("browser")) {
                    self.roots.insert(session.clone());
                    return heard;
                }
                let page = self.pages.get(target).unwrap_or(target).clone();
                let is_page = page == *target;
                self.sessions.insert(session.clone(), Session { target: target.clone(), page, via: via.to_string(), gone: held, inner: false });
                if held {
                    // Playwright asks the browser to attach to every page and to wait there for it. A target held back
                    // is let run and let go by this crate itself, or it would wait for a client that never hears of it.
                    let run = Own::Run { session: session.clone() };
                    heard.to_browser.push(self.own_request(run, "Runtime.runIfWaitingForDebugger", json!({}), session));
                } else {
                    if is_page && !self.order.contains(target) {
                        self.order.push(target.clone());
                    }
                    // The client knows the page now, so the request that asked for it can be answered.
                    let (answered, waiting) = std::mem::take(&mut self.waiting).into_iter().partition(|(id, request)| id == target && request.via == via);
                    self.waiting = waiting;
                    heard.to_client.extend(answered.iter().map(|(id, request): &(String, Request)| request.opened(id)));
                }
            }
            ("detachedFromTarget", Some(session), _) => {
                if self.roots.remove(session) {
                    self.auto_attach.remove(session);
                    return heard;
                }
                if let Some(known) = self.sessions.get(session) {
                    held = known.gone || !shown.contains(&known.page);
                    if !held {
                        let known = self.sessions.remove(session).unwrap();
                        if !self.sessions.values().any(|other| !other.gone && other.target == known.target) {
                            self.order.retain(|id| *id != known.target);
                        }
                    }
                }
            }
            (_, Some(session), _) => held |= self.session_held(shown, session),
            ("targetCreated", None, Some(target)) if !held => {
                self.created.insert(target.clone());
            }
            ("targetDestroyed", None, Some(target)) => {
                self.pages.remove(target);
                held |= !self.created.remove(target) && !shown.contains(target);
            }
            _ => {}
        }
        if held {
            heard.down = Down::Drop;
        }
        heard
    }

    /// A page is no longer shown: what the client is told, so that it lets go of the page, and what the browser is. The
    /// client hears what it would hear from the browser had the page closed, whether or not the page still lives.
    pub(crate) fn hide(&mut self, page: &str) -> (Vec<String>, Vec<String>) {
        let (mut to_client, mut to_browser) = (Vec::new(), Vec::new());
        let ended: Vec<String> = self.sessions.iter().filter(|(_, known)| !known.gone && known.page == page).map(|(id, _)| id.clone()).collect();
        for session in ended {
            let known = self.sessions.get_mut(&session).unwrap();
            known.gone = true;
            if known.inner {
                continue;
            }
            let mut event = json!({ "method": "Target.detachedFromTarget", "params": { "sessionId": session, "targetId": known.target } });
            if !known.via.is_empty() {
                event["sessionId"] = json!(known.via);
            }
            to_client.push(event.to_string());
            to_browser.extend(self.let_go(&session));
        }
        if self.created.remove(page) {
            to_client.push(json!({ "method": "Target.targetDestroyed", "params": { "targetId": page } }).to_string());
        }
        self.order.retain(|id| id != page);
        let (ended, waiting) = std::mem::take(&mut self.waiting).into_iter().partition(|(id, _)| id == page);
        self.waiting = waiting;
        to_client.extend(ended.iter().map(|(_, request): &(String, Request)| request.failed("The new tab was closed")));
        (to_client, to_browser)
    }

    /// The window made the page a client asked for. The answer, when the client can be given it now; otherwise it is
    /// given right after the client has been told of the page, because Playwright looks the page up by the id the
    /// answer names the moment it comes.
    pub(crate) fn opened(&mut self, page: &str, request: Request) -> Option<String> {
        if self.has(&request.via, page) || !self.auto_attach.contains_key(&request.via) {
            return Some(request.opened(page));
        }
        self.waiting.push((page.to_string(), request));
        None
    }

    /// The commands that make the browser tell the client of a page now shown, when that page was held back as it
    /// appeared: the client's own `Target.setAutoAttach` once more. The browser attaches to every page it is not
    /// attached to for this connection, and the page held back before was let go (detached), so it is attached
    /// again and, being shown now, passes. None when the client never asked to be attached to pages.
    pub(crate) fn announce_again(&mut self) -> Vec<String> {
        let asked: Vec<String> = self.auto_attach.keys().cloned().collect();
        asked.iter().filter_map(|via| self.announce_through(via)).collect()
    }

    fn announce_through(&mut self, via: &str) -> Option<String> {
        let params = self.auto_attach.get(via)?.clone();
        Some(self.own_request(Own::Again, "Target.setAutoAttach", params, via))
    }

    /// The page a client goes on with when `page` closes.
    fn next_after(&self, page: &str) -> Option<String> {
        let at = self.order.iter().position(|id| id == page)?;
        let left: Vec<&String> = self.order.iter().filter(|id| *id != page).collect();
        left.get(at).or(left.last()).map(|id| id.to_string())
    }

    /// The client presses or types in a page: what to tell the browser before the press, so that a file chooser it opens is
    /// the client's. Nothing for any other message, for a page whose choosers the client did not ask for, or while they are
    /// the client's already. The second part says when to call [`Filter::choosers_back`].
    pub(crate) fn before_input(&mut self, message: &str, now: Instant) -> (Vec<String>, Option<Instant>) {
        if self.choosers.is_empty() || !message.contains("\"Input.dispatch") {
            return Default::default();
        }
        let Ok(value) = serde_json::from_str::<Value>(message) else { return Default::default() };
        let kind = value.pointer("/params/type").and_then(Value::as_str).unwrap_or("");
        let Some(session) = text(&value, "sessionId") else { return Default::default() };
        if !["mousePressed", "mouseReleased", "keyDown", "rawKeyDown", "touchStart", "touchEnd"].contains(&kind) {
            return Default::default();
        }
        // The page's frames have sessions of their own, and a chooser is told of in its frame's.
        let page = self.page_of_session(session);
        let of_page: Vec<String> = self.choosers.keys().filter(|other| *other == session || (page.is_some() && self.page_of_session(other) == page)).cloned().collect();
        let until = now + CHOOSER;
        let mut say = Vec::new();
        for session in of_page {
            if self.choosers.insert(session.clone(), Some(until)).flatten().is_none() {
                say.push(self.own_request(Own::Chooser, "Page.setInterceptFileChooserDialog", json!({ "enabled": true }), &session));
            }
        }
        let first = (!say.is_empty()).then_some(until);
        (say, first)
    }

    /// Whether the browser has yet to answer a switch of a page's choosers.
    pub(crate) fn chooser_unanswered(&self) -> bool {
        self.own.values().any(|what| matches!(what, Own::Chooser))
    }

    /// The choosers that are nobody's any more: what to tell the browser so that they are the person's again, and when to
    /// ask next (none: no page's choosers are the client's now).
    pub(crate) fn choosers_back(&mut self, now: Instant) -> (Vec<String>, Option<Instant>) {
        let over: Vec<String> = self.choosers.iter().filter(|(_, until)| until.is_some_and(|until| until <= now)).map(|(session, _)| session.clone()).collect();
        let mut say = Vec::new();
        for session in over {
            self.choosers.insert(session.clone(), None);
            say.push(self.own_request(Own::Chooser, "Page.setInterceptFileChooserDialog", json!({ "enabled": false }), &session));
        }
        (say, self.choosers.values().flatten().min().copied())
    }

    /// A message from the client.
    pub(crate) fn from_client(&mut self, shown: &Shown, message: &str) -> Up {
        if message.len() > SMALL {
            return Up::Pass;
        }
        let Ok(value) = serde_json::from_str::<Value>(message) else { return Up::Pass };
        let reply = |key: &str, what: Value| {
            let mut reply = json!({ "id": value.get("id")?, key: what });
            if let Some(session) = value.get("sessionId") {
                reply["sessionId"] = session.clone();
            }
            Some(reply.to_string())
        };
        let refuse = |code: i64, why: &str| reply("error", json!({ "code": code, "message": why })).map_or(Up::Drop, Up::Reply);
        let method = text(&value, "method").unwrap_or("");
        let via = text(&value, "sessionId").unwrap_or("").to_string();
        if !via.is_empty() && !self.roots.contains(&via) {
            // A command to a held-back target's session. The client was never told of it, so only a guess gets here.
            if self.session_held(shown, &via) {
                return refuse(-32001, "Session with given id not found.");
            }
            if method == "Page.setInterceptFileChooserDialog" {
                if value.pointer("/params/enabled").and_then(Value::as_bool) == Some(true) {
                    self.choosers.entry(via).or_default();
                } else if let Some(Some(_)) = self.choosers.remove(&via) {
                    // (It is on just now: the browser is told too.)
                    return Up::Pass;
                }
                return reply("result", json!({})).map_or(Up::Drop, Up::Reply);
            }
            let page = self.sessions.get(&via).filter(|known| !known.inner && known.target == known.page).map(|known| known.page.clone());
            return match (method, page) {
                ("Page.bringToFront", Some(page)) => Up::Front { page },
                ("Page.close", Some(page)) => Up::Close { next: self.next_after(&page), page, reply: reply("result", json!({})) },
                _ => Up::Pass,
            };
        }
        let Some(method) = method.strip_prefix("Target.") else { return Up::Pass };
        let id = value.get("id").cloned().unwrap_or(Value::Null);
        let params = value.get("params").unwrap_or(&Value::Null);
        match method {
            "setAutoAttach" => {
                self.auto_attach.insert(via, params.clone());
                return Up::Pass;
            }
            "getTargets" => {
                self.listing.insert((via, id.to_string()));
                return Up::Pass;
            }
            "createTarget" => {
                return Up::Open { url: text(params, "url").unwrap_or("").to_string(), request: Request { id, via } };
            }
            // This hands the whole browser, every page in it, to a page's own scripts.
            "exposeDevToolsProtocol" => return refuse(-32000, "Not allowed"),
            _ => {}
        }
        if let Some(target) = text(params, "targetId") {
            if !self.id_shown(shown, target) {
                return refuse(-32602, "No target with given id found");
            }
            if shown.contains(target) {
                let page = target.to_string();
                match method {
                    "activateTarget" => return Up::Front { page },
                    "closeTarget" => return Up::Close { next: self.next_after(&page), page, reply: reply("result", json!({ "success": true })) },
                    _ => {}
                }
            }
        }
        if text(params, "sessionId").is_some_and(|session| self.session_held(shown, session)) {
            return refuse(-32001, "Session with given id not found.");
        }
        Up::Pass
    }
}
