//! Which pages a client of the relay may see. The browser holds two pages, A and B, and the relay is told to show
//! one. The client is Node's WebSocket; the browser is a stand-in that speaks the Target domain's messages the way
//! Playwright's `connectOverCDP` uses them (`Target.setAutoAttach` with `waitForDebuggerOnStart`, `Target.getTargets`).

mod common;

use common::{info, wait_until, Client, Page, StandIn};
use ecto_cdp::{ws, Relay};
use serde_json::{json, Value};

const A: Page = Page { id: "PAGE-A", session: "SESSION-A" };
const B: Page = Page { id: "PAGE-B", session: "SESSION-B" };

fn json_of(messages: &[String]) -> Vec<Value> {
    messages.iter().map(|m| serde_json::from_str(m).unwrap()).collect()
}

/// What Playwright sends first: the targets to be told of, and to be attached to.
fn find_pages(client: &mut Client) {
    client.send(json!({"id": 1, "method": "Target.setDiscoverTargets", "params": {"discover": true}}));
    client.send(json!({"id": 2, "method": "Target.setAutoAttach", "params": {"autoAttach": true, "waitForDebuggerOnStart": true, "flatten": true}}));
    client.send(json!({"id": 3, "method": "Target.getTargets"}));
}

fn mentions(messages: &[String], word: &str) -> bool {
    messages.iter().any(|m| m.contains(word))
}

fn methods(messages: &[String]) -> Vec<String> {
    json_of(messages).iter().filter_map(|m| m["method"].as_str().map(str::to_string)).collect()
}

#[test]
fn with_two_pages_and_one_allowed_the_client_is_told_of_one() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    find_pages(&mut client);
    let heard = client.settle();

    // Created, attached and in the list: the allowed page.
    let all = json_of(&heard);
    assert!(all.iter().any(|m| m["method"] == "Target.targetCreated" && m["params"]["targetInfo"]["targetId"] == A.id), "{heard:?}");
    assert!(all.iter().any(|m| m["method"] == "Target.attachedToTarget" && m["params"]["sessionId"] == A.session), "{heard:?}");
    let listing = all.iter().find(|m| m["id"] == 3).expect("an answer to getTargets");
    let ids: Vec<&str> = listing["result"]["targetInfos"].as_array().unwrap().iter().map(|i| i["targetId"].as_str().unwrap()).collect();
    assert_eq!(ids, vec![A.id, "BROWSER"], "the list holds the allowed page and the browser's own target");
    // And never a word of the other.
    assert!(!mentions(&heard, B.id) && !mentions(&heard, B.session), "the client heard of the hidden page: {heard:?}");
    relay.stop();
}

#[test]
fn a_hidden_page_the_browser_attaches_is_let_run_and_detached_by_the_relay() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    find_pages(&mut client);
    // The relay lets the hidden page run, and only then lets it go.
    wait_until("the relay to detach the hidden page", || {
        browser.received_json().iter().any(|m| m["method"] == "Target.detachFromTarget" && m["params"]["sessionId"] == B.session)
    });
    let sent = browser.received_json();
    let run = sent.iter().position(|m| m["method"] == "Runtime.runIfWaitingForDebugger" && m["sessionId"] == B.session).expect("runIfWaitingForDebugger on the hidden session");
    let detach = sent.iter().position(|m| m["method"] == "Target.detachFromTarget").unwrap();
    assert!(run < detach, "the page runs before it is let go");
    for own in [&sent[run], &sent[detach]] {
        assert!(own["id"].as_u64().unwrap() >= 1_000_000_000, "the relay's own requests use ids of their own: {own}");
    }
    assert!(sent.iter().all(|m| m["sessionId"] != A.session), "the allowed page is left alone");

    // The hidden session's own messages, and the answers to the relay's requests, never reach the client.
    browser.emit(&json!({"method": "Page.loadEventFired", "params": {"timestamp": 1}, "sessionId": B.session}).to_string());
    browser.emit(&json!({"method": "Target.detachedFromTarget", "params": {"sessionId": B.session}}).to_string());
    browser.emit(&json!({"method": "Page.loadEventFired", "params": {"timestamp": 2}, "sessionId": A.session}).to_string());
    let heard = client.settle();
    assert!(!mentions(&heard, B.id) && !mentions(&heard, B.session), "{heard:?}");
    assert!(json_of(&heard).iter().all(|m| m["id"].as_u64().is_none_or(|id| id < 1_000_000_000)), "an answer to the relay's own request reached the client: {heard:?}");
    assert!(heard.iter().any(|m| m.contains("loadEventFired") && m.contains(A.session)), "the allowed page's events still come");
    relay.stop();
}

#[test]
fn with_nothing_allowed_the_client_sees_no_page() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    // Not told anything: the start.
    let mut client = Client::connect(&relay);
    find_pages(&mut client);
    let heard = client.settle();
    assert!(!mentions(&heard, A.id) && !mentions(&heard, B.id) && !mentions(&heard, "SESSION-"), "{heard:?}");
    assert!(!mentions(&heard, "\\\"page\\\""), "{heard:?}");
    let listing = json_of(&heard).into_iter().find(|m| m["id"] == 3).unwrap();
    assert_eq!(listing["result"]["targetInfos"].as_array().unwrap().len(), 1, "only the browser's own target is left: {listing}");
    // Taking the permission back is the same as never giving it.
    relay.show_only(Some(A.id));
    relay.show_only(None);
    browser.emit(&json!({"method": "Target.targetInfoChanged", "params": {"targetInfo": info(A.id, "page")}}).to_string());
    assert!(!mentions(&client.settle(), A.id));
    relay.stop();
}

#[test]
fn changing_the_allowed_page_takes_effect_for_the_next_events() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    let changed = |page: &Page| json!({"method": "Target.targetInfoChanged", "params": {"targetInfo": info(page.id, "page")}}).to_string();

    browser.emit(&changed(&A));
    browser.emit(&changed(&B));
    let heard = client.settle();
    assert_eq!((mentions(&heard, A.id), mentions(&heard, B.id)), (true, false), "first only A: {heard:?}");

    relay.show_only(Some(B.id));
    let before = heard.len();
    browser.emit(&changed(&A));
    browser.emit(&changed(&B));
    let heard = client.settle();
    let new = &heard[before..];
    assert_eq!((mentions(new, A.id), mentions(new, B.id)), (false, true), "then only B: {new:?}");

    relay.show_only(None);
    let before = heard.len();
    browser.emit(&changed(&A));
    browser.emit(&changed(&B));
    let new = client.settle()[before..].to_vec();
    assert!(!mentions(&new, A.id) && !mentions(&new, B.id), "then neither: {new:?}");
    relay.stop();
}

#[test]
fn messages_for_the_allowed_page_pass_byte_for_byte() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    // Odd spacing and key order, a message of the Target domain that is passed on, and a long one that is not read.
    let events = [
        r#"{"method":"Page.frameNavigated",   "sessionId":"SESSION-A","params":{"a":[1, 2 ,3]}}"#.to_string(),
        r#"{ "params":{"targetInfo":{"type":"page", "title":"x é", "targetId":"PAGE-A"}},"method":"Target.targetInfoChanged" }"#.to_string(),
        format!(r#"{{"id":77,"result":{{"data":"{}"}},"sessionId":"SESSION-A"}}"#, "x".repeat(400_000)),
    ];
    for event in &events {
        browser.emit(event);
    }
    let heard = client.settle();
    for event in &events {
        assert!(heard.contains(event), "an event of the allowed page changed on the way (first 80 bytes: {})", &event[..80]);
    }
    // And the other way.
    let commands = [
        r#"{ "id": 5,"method":"Page.enable" ,  "sessionId":"SESSION-A", "params":{} }"#.to_string(),
        format!(r#"{{"id":6,"method":"Runtime.evaluate","sessionId":"SESSION-A","params":{{"expression":"{}"}}}}"#, "y".repeat(400_000)),
    ];
    for command in &commands {
        client.send_raw(command);
    }
    client.settle();
    wait_until("the commands to arrive", || commands.iter().all(|c| browser.received().contains(c)));
    relay.stop();
}

#[test]
fn the_http_list_holds_only_the_allowed_page() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    let ids = |path: &str| -> Vec<String> {
        let (first, body) = ws::http_get(relay.port(), path).unwrap();
        assert!(first.contains("200"), "{path}: {first}");
        let list: Vec<Value> = serde_json::from_slice(&body).unwrap();
        list.iter().map(|entry| entry["id"].as_str().unwrap().to_string()).collect()
    };
    let none: Vec<String> = Vec::new();
    for path in ["/json/list", "/json", "/json/list/"] {
        assert_eq!(ids(path), none, "{path} with nothing allowed");
    }
    relay.show_only(Some(A.id));
    for path in ["/json/list", "/json", "/json/list/", "/json/list?x=1"] {
        assert_eq!(ids(path), vec![A.id.to_string()], "{path} with A allowed");
    }
    let (_, body) = ws::http_get(relay.port(), "/json/list").unwrap();
    assert!(String::from_utf8_lossy(&body).contains(&format!("127.0.0.1:{}/devtools/page/{}", relay.port(), A.id)), "the page's address names the relay");
    relay.show_only(Some(B.id));
    assert_eq!(ids("/json/list"), vec![B.id.to_string()]);
    // The version page is not a list of pages.
    let (_, body) = ws::http_get(relay.port(), "/json/version").unwrap();
    assert!(String::from_utf8_lossy(&body).contains("Stand-in"));
    // Activating or closing a page that is not shown, over HTTP, is refused; the shown one is passed on.
    assert!(ws::http_get(relay.port(), &format!("/json/activate/{}", A.id)).unwrap().0.contains("404"));
    assert!(ws::http_get(relay.port(), &format!("/json/close/{}", A.id)).unwrap().0.contains("404"));
    assert!(ws::http_get(relay.port(), &format!("/json/activate/{}", B.id)).unwrap().0.contains("200"));
    // So is a socket opened straight to a page that is not shown.
    assert!(ws::connect(relay.port(), &format!("/devtools/page/{}", A.id)).is_err());
    assert!(ws::connect(relay.port(), &format!("/devtools/page/{}", B.id)).is_ok());
    relay.stop();
}

#[test]
fn a_client_that_guesses_a_hidden_page_gets_nothing_of_it() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    find_pages(&mut client);
    client.settle();
    client.send(json!({"id": 10, "method": "Target.attachToTarget", "params": {"targetId": B.id, "flatten": true}}));
    client.send(json!({"id": 11, "method": "Target.closeTarget", "params": {"targetId": B.id}}));
    client.send(json!({"id": 12, "method": "Page.navigate", "sessionId": B.session, "params": {"url": "about:blank"}}));
    client.send(json!({"id": 13, "method": "Target.attachToTarget", "params": {"targetId": A.id, "flatten": true}}));
    let heard = json_of(&client.settle());
    for id in [10, 11, 12] {
        let answer = heard.iter().find(|m| m["id"] == id).unwrap_or_else(|| panic!("no answer to {id}"));
        assert!(answer.get("error").is_some(), "{answer}");
    }
    assert!(heard.iter().find(|m| m["id"] == 13).unwrap().get("result").is_some(), "the allowed page can still be attached to");
    let sent = browser.received_json();
    assert!(!sent.iter().any(|m| [10, 11, 12].contains(&m["id"].as_u64().unwrap_or(0))), "the browser was asked: {sent:?}");
    relay.stop();
}

#[test]
fn the_frames_and_workers_of_a_hidden_page_are_hidden_with_it() {
    let browser = StandIn::start(&[A, B]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(Some(A.id));
    let mut client = Client::connect(&relay);
    let created = |id: &str, kind: &str, parent: &str| {
        let mut target = info(id, kind);
        target["parentFrameId"] = json!(parent);
        json!({"method": "Target.targetCreated", "params": {"targetInfo": target}}).to_string()
    };
    // Pages are told of first, as the browser tells them, so the relay knows whose children these are.
    for page in [A, B] {
        browser.emit(&json!({"method": "Target.targetCreated", "params": {"targetInfo": info(page.id, "page")}}).to_string());
    }
    browser.emit(&created("FRAME-OF-A", "iframe", A.id));
    browser.emit(&created("FRAME-OF-B", "iframe", B.id));
    browser.emit(&created("FRAME-IN-FRAME-OF-B", "iframe", "FRAME-OF-B"));
    browser.emit(&json!({"method": "Target.targetDestroyed", "params": {"targetId": "FRAME-OF-B"}}).to_string());
    let heard = client.settle();
    assert!(mentions(&heard, "FRAME-OF-A"), "{heard:?}");
    assert!(!mentions(&heard, "FRAME-OF-B") && !mentions(&heard, "FRAME-IN-FRAME-OF-B") && !mentions(&heard, B.id), "{heard:?}");
    assert_eq!(methods(&heard).iter().filter(|m| *m == "Target.targetDestroyed").count(), 0);
    relay.stop();
}
