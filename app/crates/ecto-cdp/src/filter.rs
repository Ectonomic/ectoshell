//! What a DevTools client may see of the browser's pages.
//!
//! One Qt WebEngine browser holds every page of the app: the Browser panel's, a chart's, and in a window with
//! several sessions each session's. Claude's tools must see their own session's Browser page and nothing else. A
//! [`Filter`] belongs to one browser-level connection (the one whose messages carry no top-level `sessionId`) and
//! holds back what names any other page. It reads the Chrome DevTools Protocol's Target domain:
//! <https://chromedevtools.github.io/devtools-protocol/tot/Target/>.
//!
//! A message is read only when it is small. A screenshot or a page's whole text runs to megabytes and is never a
//! Target message, so a message above [`SMALL`] passes unread unless it names a session that is held back.

use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};

/// The largest message that is read as JSON.
pub(crate) const SMALL: usize = 256 * 1024;

/// Where the ids of this crate's own requests to the browser begin. A client counts up from 1; the protocol's
/// ids are 32 bit integers, so this range stays clear of a client's ids and fits.
const OWN_IDS: u64 = 1_000_000_000;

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

/// What to do with a message from the client.
#[derive(Debug, PartialEq)]
pub(crate) enum Up {
    /// Give it to the browser as it came.
    Pass,
    /// Give the browser nothing.
    Drop,
    /// Give the client this answer, and the browser nothing.
    Reply(String),
}

/// A request this crate made to the browser on its own account, and what to do when it is answered.
enum Own {
    /// `Runtime.runIfWaitingForDebugger` on a held-back page's session. Its answer lets the detach follow.
    Run(String),
    Detach,
    /// `Target.setAutoAttach` sent again for the client (see [`Filter::announce_again`]); its answer is the client's
    /// business only the first time.
    Again,
}

#[derive(Default)]
pub(crate) struct Filter {
    /// Every target seen to be a page, by id.
    pages: HashSet<String>,
    /// Targets that belong to a held-back page (its frames and workers), by id.
    children: HashSet<String>,
    /// Sessions of held-back targets that the browser attached to the client's auto-attach. A session's id is
    /// kept after it ends: a few bytes for each page held back, and nothing of it can ever reach the client.
    sessions: HashSet<String>,
    /// The ids of the client's `Target.getTargets` requests not answered yet.
    listing: HashSet<String>,
    own: HashMap<String, Own>,
    next_own: u64,
    /// The parameters of the client's own browser-level `Target.setAutoAttach`, once it has sent one.
    auto_attach: Option<Value>,
}

fn text<'a>(value: &'a Value, key: &str) -> Option<&'a str> {
    value.get(key)?.as_str()
}

impl Filter {
    fn page_held_back(&self, shown: Option<&str>, id: &str) -> bool {
        (self.pages.contains(id) && shown != Some(id)) || self.children.contains(id)
    }

    /// Whether a target is held back, given its `TargetInfo`. A page is held back unless it is the one shown; a
    /// frame or a worker is held back when its parent or its opener is.
    fn info_held_back(&mut self, shown: Option<&str>, info: &Value) -> bool {
        let Some(id) = text(info, "targetId") else { return false };
        if text(info, "type") == Some("page") {
            self.pages.insert(id.to_string());
            return shown != Some(id);
        }
        for key in ["openerId", "parentFrameId"] {
            if let Some(parent) = text(info, key) {
                if self.page_held_back(shown, parent) {
                    self.children.insert(id.to_string());
                    return true;
                }
            }
        }
        self.children.contains(id)
    }

    fn own_request(&mut self, what: Own, method: &str, params: Value, session: Option<&str>) -> String {
        let id = OWN_IDS + self.next_own;
        self.next_own += 1;
        let mut request = json!({ "id": id, "method": method, "params": params });
        if let Some(session) = session {
            request["sessionId"] = json!(session);
        }
        self.own.insert(id.to_string(), what);
        request.to_string()
    }

    /// A message from the browser: what to do with it, and what to say to the browser in answer.
    pub(crate) fn from_browser(&mut self, shown: Option<&str>, message: &str) -> (Down, Vec<String>) {
        if message.len() > SMALL {
            let named = self.sessions.iter().any(|session| message.contains(&format!("\"sessionId\":\"{session}\"")));
            return (if named { Down::Drop } else { Down::Pass }, Vec::new());
        }
        let Ok(mut value) = serde_json::from_str::<Value>(message) else { return (Down::Pass, Vec::new()) };

        // A message of a session: held back with the session's page, and the answer to the relay's own
        // request to let that page run.
        if let Some(session) = text(&value, "sessionId") {
            if !self.sessions.contains(session) {
                return (Down::Pass, Vec::new());
            }
            let mut say = Vec::new();
            if let Some(Own::Run(session)) = value.get("id").and_then(|id| self.own.remove(&id.to_string())) {
                say.push(self.own_request(Own::Detach, "Target.detachFromTarget", json!({ "sessionId": session }), None));
            }
            return (Down::Drop, say);
        }

        // An answer.
        if let Some(id) = value.get("id").map(Value::to_string) {
            match self.own.remove(&id) {
                // The session was gone before the answer came; the detach is still due, and fails harmlessly.
                Some(Own::Run(session)) => {
                    let detach = self.own_request(Own::Detach, "Target.detachFromTarget", json!({ "sessionId": session }), None);
                    return (Down::Drop, vec![detach]);
                }
                Some(Own::Detach) | Some(Own::Again) => return (Down::Drop, Vec::new()),
                None => {}
            }
            if !self.listing.remove(&id) {
                return (Down::Pass, Vec::new());
            }
            let Some(infos) = value.pointer_mut("/result/targetInfos").and_then(Value::as_array_mut) else {
                return (Down::Pass, Vec::new());
            };
            let before = infos.len();
            let mut kept = Vec::new();
            for info in std::mem::take(infos) {
                if !self.info_held_back(shown, &info) {
                    kept.push(info);
                }
            }
            let changed = kept.len() != before;
            *value.pointer_mut("/result/targetInfos").unwrap() = Value::Array(kept);
            return (if changed { Down::Replace(value.to_string()) } else { Down::Pass }, Vec::new());
        }

        // An event of the Target domain.
        let Some(method) = text(&value, "method").and_then(|method| method.strip_prefix("Target.")) else {
            return (Down::Pass, Vec::new());
        };
        let params = value.get("params").cloned().unwrap_or(Value::Null);
        let info_held = match params.get("targetInfo") {
            Some(info) => self.info_held_back(shown, info),
            None => false,
        };
        let target = text(&params, "targetId");
        let target_held = target.is_some_and(|id| self.page_held_back(shown, id));
        let session = text(&params, "sessionId");
        let session_held = session.is_some_and(|session| self.sessions.contains(session));
        let mut say = Vec::new();
        match method {
            "attachedToTarget" if info_held => {
                // Playwright asks the browser to attach to every page and to wait there for it. A page held back
                // is let run and let go by this crate itself, or it would wait for a client that never hears of it.
                if let Some(session) = session {
                    self.sessions.insert(session.to_string());
                    say.push(self.own_request(Own::Run(session.to_string()), "Runtime.runIfWaitingForDebugger", json!({}), Some(session)));
                }
            }
            "targetDestroyed" => {
                if let Some(id) = target {
                    self.pages.remove(id);
                    self.children.remove(id);
                }
            }
            _ => {}
        }
        let held = info_held || target_held || session_held;
        (if held { Down::Drop } else { Down::Pass }, say)
    }

    /// The command that makes the browser tell the client of the page now shown, when that page was held back as
    /// it appeared: the client's own `Target.setAutoAttach` once more. The browser attaches to every page it is not
    /// attached to for this connection, and the page held back before was let go (detached), so it is attached
    /// again and, being shown now, passes. Nothing when the client never asked to be attached to pages.
    pub(crate) fn announce_again(&mut self) -> Option<String> {
        let params = self.auto_attach.clone()?;
        Some(self.own_request(Own::Again, "Target.setAutoAttach", params, None))
    }

    /// A message from the client.
    pub(crate) fn from_client(&mut self, shown: Option<&str>, message: &str) -> Up {
        if message.len() > SMALL {
            return Up::Pass;
        }
        let Ok(value) = serde_json::from_str::<Value>(message) else { return Up::Pass };
        let answer = |code: i64, what: &str| {
            let Some(id) = value.get("id") else { return Up::Drop };
            let mut reply = json!({ "id": id, "error": { "code": code, "message": what } });
            if let Some(session) = value.get("sessionId") {
                reply["sessionId"] = session.clone();
            }
            Up::Reply(reply.to_string())
        };
        // A command to a held-back page's session. The client was never told of it, so only a guess gets here.
        if text(&value, "sessionId").is_some_and(|session| self.sessions.contains(session)) {
            return answer(-32001, "Session with given id not found.");
        }
        let Some(method) = text(&value, "method").filter(|method| method.starts_with("Target.")) else { return Up::Pass };
        if method == "Target.setAutoAttach" && value.get("sessionId").is_none() {
            self.auto_attach = value.get("params").cloned();
        }
        if method == "Target.getTargets" {
            if let Some(id) = value.get("id") {
                self.listing.insert(id.to_string());
            }
            return Up::Pass;
        }
        let params = value.get("params").unwrap_or(&Value::Null);
        if text(params, "targetId").is_some_and(|id| self.page_held_back(shown, id)) {
            return answer(-32602, "No target with given id found");
        }
        if text(params, "sessionId").is_some_and(|session| self.sessions.contains(session)) {
            return answer(-32001, "Session with given id not found.");
        }
        Up::Pass
    }
}
