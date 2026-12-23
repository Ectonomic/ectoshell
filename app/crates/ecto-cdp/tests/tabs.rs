//! A session with several Browser tabs, from outside: a client sees every page it may and no other target, hears of the
//! ones that come and go while it is connected, and what it asks of the pages (a new one, one to close, one to bring to
//! the front) is asked of the window. The browser is a stand-in that attaches, refuses and answers the way Qt's Chromium was
//! seen to; the client is Node's WebSocket sending what Playwright sends.

mod common;

use common::{info, wait_until, Client, Page, StandIn};
use ecto_cdp::{Ask, Relay};
use serde_json::{json, Value};
use std::sync::{Arc, Mutex};

const MAIN: Page = Page { id: "PAGE-MAIN", session: "SESSION-MAIN" };
const TAB: Page = Page { id: "PAGE-TAB", session: "SESSION-TAB" };
const THIRD: Page = Page { id: "PAGE-THIRD", session: "SESSION-THIRD" };
/// A page of somebody else's: a chart, an inspector, another session's tab.
const OTHER: Page = Page { id: "PAGE-OTHER", session: "SESSION-OTHER" };

fn parsed(messages: &[String]) -> Vec<Value> {
    messages.iter().map(|m| serde_json::from_str(m).unwrap()).collect()
}

/// What Playwright's `connectOverCDP` sends to be told of the pages.
fn playwright(relay: &Relay) -> Client {
    let mut client = Client::connect(relay);
    client.send(json!({"id": 1, "method": "Target.setAutoAttach", "params": {"autoAttach": true, "waitForDebuggerOnStart": true, "flatten": true}}));
    client.settle();
    client
}

/// The pages a client is attached to, as Playwright keeps them: each attach adds one (twice is its "Duplicate target" error),
/// each detach takes one away.
fn pages_of(messages: &[String]) -> Vec<String> {
    let mut pages: Vec<(String, String)> = Vec::new();
    for message in parsed(messages) {
        let params = &message["params"];
        let session = params["sessionId"].as_str().unwrap_or("").to_string();
        match message["method"].as_str() {
            Some("Target.attachedToTarget") if params["targetInfo"]["type"] == "page" => {
                let id = params["targetInfo"]["targetId"].as_str().unwrap().to_string();
                assert!(pages.iter().all(|(_, other)| *other != id), "the client was attached to {id} twice: {messages:?}");
                pages.push((session, id));
            }
            Some("Target.detachedFromTarget") => pages.retain(|(other, _)| *other != session),
            _ => {}
        }
    }
    pages.into_iter().map(|(_, id)| id).collect()
}

fn wait_for_pages(client: &Client, wanted: &[&str]) {
    wait_until(&format!("the client's pages to be {wanted:?}, and not {:?}", pages_of(&client.messages())), || pages_of(&client.messages()) == wanted);
}

fn asks(relay: &Relay) -> Arc<Mutex<Vec<Ask>>> {
    let asked = Arc::new(Mutex::new(Vec::new()));
    let for_watch = Arc::clone(&asked);
    relay.watch_asks(move |ask| for_watch.lock().unwrap().push(ask));
    asked
}

fn answer(messages: &[String], id: u64) -> Option<(usize, Value)> {
    parsed(messages).into_iter().enumerate().find(|(_, m)| m["id"] == id)
}

#[test]
fn each_of_two_sessions_sees_all_of_its_own_pages_and_none_of_the_others() {
    let browser = StandIn::start(&[MAIN, OTHER, TAB, THIRD]);
    let (mine, theirs) = (Relay::start(browser.port).unwrap(), Relay::start(browser.port).unwrap());
    mine.show_only(&[MAIN.id, TAB.id]);
    theirs.show_only(&[THIRD.id]);
    for (relay, own, hidden) in [(&mine, vec![MAIN, TAB], vec![THIRD, OTHER]), (&theirs, vec![THIRD], vec![MAIN, TAB, OTHER])] {
        let mut client = playwright(relay);
        client.send(json!({"id": 2, "method": "Target.setDiscoverTargets", "params": {"discover": true}}));
        client.send(json!({"id": 3, "method": "Target.getTargets"}));
        let heard = client.settle();
        assert_eq!(pages_of(&heard), own.iter().map(|page| page.id).collect::<Vec<_>>());
        let listed = answer(&heard, 3).unwrap().1["result"]["targetInfos"].to_string();
        assert!(own.iter().all(|page| listed.contains(page.id)), "{listed}");
        for page in hidden {
            assert!(!heard.iter().any(|m| m.contains(page.id) || m.contains(page.session)), "the client heard of {}: {heard:?}", page.id);
        }
    }
    mine.stop();
    theirs.stop();
}

#[test]
fn a_target_that_names_no_shown_page_is_held_back_whatever_it_is() {
    let browser = StandIn::start(&[MAIN]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    let mut client = playwright(&relay);
    // A service worker says nothing of whose it is, as Qt's Chromium was seen to send it; and a kind of target nobody has
    // thought of yet; and a frame whose parent is a frame the browser never told of.
    for kind in ["service_worker", "shared_worker", "other", "a-kind-made-up-by-this-test"] {
        let id = format!("STRAY-{kind}");
        browser.emit(&json!({"method": "Target.targetCreated", "params": {"targetInfo": info(&id, kind)}}).to_string());
        browser.emit(&json!({"method": "Target.attachedToTarget", "params": {"sessionId": format!("SESSION-{id}"), "targetInfo": info(&id, kind), "waitingForDebugger": true}}).to_string());
        browser.emit(&json!({"method": "Runtime.consoleAPICalled", "sessionId": format!("SESSION-{id}"), "params": {}}).to_string());
        browser.emit(&json!({"method": "Target.targetDestroyed", "params": {"targetId": id}}).to_string());
    }
    let mut frame = info("STRAY-frame", "iframe");
    frame["parentFrameId"] = json!("A-FRAME-NOBODY-NAMED");
    browser.emit(&json!({"method": "Target.targetCreated", "params": {"targetInfo": frame}}).to_string());
    // A page with an address so long that the message is over the size that is read.
    let mut long = info(OTHER.id, "page");
    long["url"] = json!(format!("data:text/plain,{}", "x".repeat(300_000)));
    browser.emit(&json!({"method": "Target.targetInfoChanged", "params": {"targetInfo": long}}).to_string());
    // And a page opened by the shown page, before the window has made it one of its own.
    let mut popup = info("STRAY-popup", "page");
    popup["openerId"] = json!(MAIN.id);
    browser.emit(&json!({"method": "Target.targetCreated", "params": {"targetInfo": popup}}).to_string());
    let heard = client.settle();
    assert!(!heard.iter().any(|m| m.contains("STRAY") || m.contains(OTHER.id)), "the client heard of a target that is nobody's: {heard:?}");
    // Asking for one by name gets nothing either, seen before or not.
    client.send(json!({"id": 10, "method": "Target.attachToTarget", "params": {"targetId": "STRAY-service_worker", "flatten": true}}));
    client.send(json!({"id": 11, "method": "Target.attachToTarget", "params": {"targetId": "NEVER-SEEN", "flatten": true}}));
    let heard = client.settle();
    assert!([10, 11].iter().all(|id| answer(&heard, *id).unwrap().1.get("error").is_some()), "{heard:?}");
    relay.stop();
}

#[test]
fn a_browser_session_inside_the_connection_sees_no_more_than_the_connection() {
    let browser = StandIn::start(&[MAIN, OTHER]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    let mut client = playwright(&relay);
    client.send(json!({"id": 5, "method": "Target.attachToBrowserTarget"}));
    let heard = client.settle();
    let inside = answer(&heard, 5).unwrap().1["result"]["sessionId"].as_str().unwrap().to_string();
    client.send(json!({"id": 6, "method": "Target.getTargets", "sessionId": inside}));
    client.send(json!({"id": 7, "method": "Target.setAutoAttach", "sessionId": inside, "params": {"autoAttach": true, "waitForDebuggerOnStart": false, "flatten": true}}));
    client.send(json!({"id": 8, "method": "Target.attachToTarget", "sessionId": inside, "params": {"targetId": OTHER.id, "flatten": true}}));
    client.send(json!({"id": 9, "method": "Target.attachToTarget", "sessionId": inside, "params": {"targetId": MAIN.id, "flatten": true}}));
    client.send(json!({"id": 10, "method": "Target.exposeDevToolsProtocol", "params": {"targetId": MAIN.id}}));
    let heard = client.settle();
    assert!(!heard.iter().any(|m| m.contains(OTHER.id) || m.contains(OTHER.session)), "{heard:?}");
    assert!(answer(&heard, 6).unwrap().1.to_string().contains(MAIN.id), "the shown page is listed");
    assert!(heard.iter().any(|m| m.contains(&format!("{}-{inside}", MAIN.session))), "and attached to");
    assert!(answer(&heard, 8).unwrap().1.get("error").is_some());
    assert!(answer(&heard, 9).unwrap().1.get("result").is_some(), "a page's own DevTools session, as Playwright opens one, still works");
    assert!(answer(&heard, 10).unwrap().1.get("error").is_some(), "the whole browser is not handed to a page's scripts");
    assert!(!browser.received().iter().any(|m| m.contains("exposeDevToolsProtocol")));
    // The hidden page was let run and let go through the same session it was attached through.
    wait_until("the hidden page to be let go inside", || {
        browser.received_json().iter().any(|m| m["method"] == "Target.detachFromTarget" && m["sessionId"] == json!(inside))
    });
    relay.stop();
}

#[test]
fn a_tab_opened_while_the_client_is_connected_is_told_to_it_once_the_window_names_it() {
    let browser = StandIn::start(&[MAIN]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    let mut client = playwright(&relay);
    // The browser tells of the page before the window has its id.
    browser.open(TAB);
    client.settle();
    assert!(!client.messages().iter().any(|m| m.contains(TAB.id)), "not before it is named");
    wait_until("the page to be let go", || browser.received().iter().any(|m| m.contains("detachFromTarget")));
    relay.show_only(&[MAIN.id, TAB.id]);
    wait_for_pages(&client, &[MAIN.id, TAB.id]);
    // And when the window names it while it is still being let go, so that asking again finds it attached.
    browser.be_slow();
    browser.open(THIRD);
    wait_until("the page to be told to run", || browser.received().iter().any(|m| m.contains("runIfWaiting") && m.contains(THIRD.session)));
    relay.show_only(&[MAIN.id, TAB.id, THIRD.id]);
    wait_for_pages(&client, &[MAIN.id, TAB.id, THIRD.id]);
    let answers = parsed(&client.messages()).into_iter().filter(|m| m["id"].as_u64().is_some_and(|id| id >= 1_000_000_000)).count();
    assert_eq!(answers, 0, "the answers to the relay's own requests stay here");
    relay.stop();
}

#[test]
fn a_tab_that_closes_is_gone_for_the_client_whoever_says_so_first() {
    let browser = StandIn::start(&[MAIN, TAB, THIRD]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id, TAB.id, THIRD.id]);
    let mut client = playwright(&relay);
    // The window says so, and the browser's own word comes after: the client hears it once, and nothing more of the page.
    relay.show_only(&[MAIN.id, THIRD.id]);
    wait_for_pages(&client, &[MAIN.id, THIRD.id]);
    let before = client.messages().len();
    browser.emit(&json!({"method": "Page.loadEventFired", "params": {}, "sessionId": TAB.session}).to_string());
    browser.close(&TAB);
    let heard = client.settle();
    assert!(!heard[before..].iter().any(|m| m.contains(TAB.id) || m.contains(TAB.session)), "{:?}", &heard[before..]);
    // The browser says so first.
    browser.close(&THIRD);
    wait_for_pages(&client, &[MAIN.id]);
    let before = client.messages().len();
    relay.show_only(&[MAIN.id]);
    client.settle();
    assert!(!client.messages()[before..].iter().any(|m| m.contains(THIRD.id)), "and not again");
    // A command to a page that went is refused here.
    client.send(json!({"id": 20, "method": "Page.reload", "sessionId": TAB.session}));
    assert!(answer(&client.settle(), 20).unwrap().1.get("error").is_some());
    relay.stop();
}

#[test]
fn a_new_page_is_made_by_the_window_and_answered_after_the_client_was_told_of_it() {
    let browser = StandIn::start(&[MAIN, OTHER]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    // With no window to ask, the browser's own refusal comes through.
    let mut client = playwright(&relay);
    client.send(json!({"id": 30, "method": "Target.createTarget", "params": {"url": "about:blank"}}));
    assert_eq!(answer(&client.settle(), 30).unwrap().1["error"]["message"], "Not supported");

    let asked = asks(&relay);
    client.send(json!({"id": 31, "method": "Target.createTarget", "params": {"url": "about:blank"}}));
    client.settle();
    let Some(Ask::Open { ticket, url }) = asked.lock().unwrap().pop() else { panic!("the window was not asked") };
    assert_eq!(url, "about:blank");
    assert!(answer(&client.messages(), 31).is_none(), "no answer before there is a page");
    // The window makes the page; the browser is slow to let go of it, so the answer comes to the relay first.
    browser.be_slow();
    browser.open(TAB);
    wait_until("the page to be told to run", || browser.received().iter().any(|m| m.contains("runIfWaiting") && m.contains(TAB.session)));
    relay.show_only(&[MAIN.id, TAB.id]);
    relay.opened(ticket, Ok(TAB.id));
    client.wait_for("the answer to createTarget", |lines| lines.iter().any(|l| l.contains("\\\"id\\\":31,") || l.contains("\\\"id\\\":31}")));
    let heard = client.messages();
    let (at, reply) = answer(&heard, 31).unwrap();
    assert_eq!(reply["result"]["targetId"], TAB.id);
    let told = parsed(&heard).iter().position(|m| m["method"] == "Target.attachedToTarget" && m["params"]["targetInfo"]["targetId"] == TAB.id).expect("told of the page");
    assert!(told < at, "Playwright looks the page up when the answer comes, so it must know the page by then");

    // The window says it could not, names a page the client may not see, or closes the page again before it was told.
    for (id, outcome) in [(32, Err("The page did not open")), (33, Ok(OTHER.id))] {
        client.send(json!({"id": id, "method": "Target.createTarget", "params": {"url": "about:blank"}}));
        client.settle();
        let Some(Ask::Open { ticket, .. }) = asked.lock().unwrap().pop() else { panic!("the window was not asked") };
        relay.opened(ticket, outcome);
        wait_until("an answer that says no", || answer(&client.messages(), id).is_some_and(|(_, m)| m.get("error").is_some()));
    }
    client.send(json!({"id": 34, "method": "Target.createTarget", "params": {"url": "about:blank"}}));
    client.settle();
    let Some(Ask::Open { ticket, .. }) = asked.lock().unwrap().pop() else { panic!("the window was not asked") };
    relay.show_only(&[MAIN.id, TAB.id, THIRD.id]);
    relay.opened(ticket, Ok(THIRD.id));
    relay.show_only(&[MAIN.id, TAB.id]);
    wait_until("an answer once the page is gone", || answer(&client.messages(), 34).is_some_and(|(_, m)| m.get("error").is_some()));
    assert!(!client.messages().iter().any(|m| m.contains(OTHER.id)));
    relay.stop();
}

#[test]
fn closing_a_page_and_bringing_one_forward_are_asked_of_the_window_for_shown_pages_only() {
    let browser = StandIn::start(&[MAIN, TAB, THIRD, OTHER]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id, TAB.id, THIRD.id]);
    let asked = asks(&relay);
    let mut client = playwright(&relay);
    let close = |page: &str, next: &str| Ask::Close { page: page.into(), next: Some(next.into()) };
    // Playwright closes with the first; a page asked to close itself gets the second.
    client.send(json!({"id": 40, "method": "Target.closeTarget", "params": {"targetId": TAB.id}}));
    client.send(json!({"id": 41, "method": "Page.close", "sessionId": THIRD.session}));
    client.send(json!({"id": 42, "method": "Target.closeTarget", "params": {"targetId": OTHER.id}}));
    client.send(json!({"id": 43, "method": "Page.close", "sessionId": OTHER.session}));
    let heard = client.settle();
    // The page that takes the closed one's place is the one a client goes on with: the next, or the last.
    assert_eq!(*asked.lock().unwrap(), vec![close(TAB.id, THIRD.id), close(THIRD.id, TAB.id)]);
    assert_eq!(answer(&heard, 40).unwrap().1["result"]["success"], true);
    assert!(answer(&heard, 41).unwrap().1.get("result").is_some());
    assert!([42, 43].iter().all(|id| answer(&heard, *id).unwrap().1.get("error").is_some()), "a page that is not shown cannot be closed: {heard:?}");
    assert!(!browser.received().iter().any(|m| m.contains("closeTarget") || m.contains("Page.close")), "the browser closes nothing, so it is not asked");

    asked.lock().unwrap().clear();
    client.send(json!({"id": 50, "method": "Page.bringToFront", "sessionId": TAB.session}));
    client.send(json!({"id": 51, "method": "Target.activateTarget", "params": {"targetId": MAIN.id}}));
    client.send(json!({"id": 52, "method": "Target.activateTarget", "params": {"targetId": OTHER.id}}));
    let heard = client.settle();
    assert_eq!(*asked.lock().unwrap(), vec![Ask::Front { page: TAB.id.into() }, Ask::Front { page: MAIN.id.into() }]);
    assert!([50, 51].iter().all(|id| answer(&heard, *id).unwrap().1.get("result").is_some()), "and the browser answers: {heard:?}");
    assert!(answer(&heard, 52).unwrap().1.get("error").is_some());
    relay.stop();
}

#[test]
fn a_mouse_command_names_the_page_it_was_for() {
    let browser = StandIn::start(&[MAIN, TAB, OTHER]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id, TAB.id]);
    let mut client = playwright(&relay);
    let page_after = |client: &mut Client, session: &str| {
        client.send(json!({"id": 60, "method": "Input.dispatchMouseEvent", "sessionId": session, "params": {"type": "mouseMoved", "x": 1, "y": 2}}));
        client.settle();
        relay.pointer().map(|pointer| (pointer.page, pointer.count))
    };
    assert_eq!(page_after(&mut client, TAB.session), Some((Some(TAB.id.into()), 1)));
    assert_eq!(page_after(&mut client, MAIN.session), Some((Some(MAIN.id.into()), 2)));
    assert_eq!(page_after(&mut client, OTHER.session), Some((Some(MAIN.id.into()), 2)), "a command the relay refuses moves no pointer");
    // A frame of the page in a session of its own is the page's.
    browser.emit(&json!({"method": "Target.attachedToTarget", "sessionId": TAB.session, "params": {"sessionId": "SESSION-FRAME", "targetInfo": info("FRAME", "iframe"), "waitingForDebugger": false}}).to_string());
    client.settle();
    assert_eq!(page_after(&mut client, "SESSION-FRAME"), Some((Some(TAB.id.into()), 3)));
    // And it is hidden with the page.
    relay.show_only(&[MAIN.id]);
    wait_for_pages(&client, &[MAIN.id]);
    let before = client.messages().len();
    browser.emit(&json!({"method": "Page.frameNavigated", "sessionId": "SESSION-FRAME", "params": {}}).to_string());
    assert!(!client.settle()[before..].iter().any(|m| m.contains("SESSION-FRAME")));
    relay.stop();
}
