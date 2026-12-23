//! Who a page's file chooser goes to, from outside. The browser has one switch for a page
//! (`Page.setInterceptFileChooserDialog`): with it on no chooser opens in the window, whoever pressed. Playwright puts it on
//! in every page as it connects and leaves it on, so the person could no longer choose a file anywhere. Through the relay
//! the switch is on around the client's own presses and off again after.

mod common;

use common::{wait_until, Client, Page, StandIn};
use ecto_cdp::Relay;
use serde_json::{json, Value};

const MAIN: Page = Page { id: "PAGE-MAIN", session: "SESSION-MAIN" };
const TAB: Page = Page { id: "PAGE-TAB", session: "SESSION-TAB" };

/// What the browser was told, in order: "on" or "off" for a page's switch, and the kind of each press.
fn told(browser: &StandIn) -> Vec<String> {
    let said = |m: &Value| {
        let of = m["sessionId"].as_str().unwrap_or("").to_string();
        match m["method"].as_str() {
            Some("Page.setInterceptFileChooserDialog") => Some(format!("{} {of}", if m["params"]["enabled"] == true { "on" } else { "off" })),
            Some("Input.dispatchMouseEvent") => Some(format!("{} {of}", m["params"]["type"].as_str().unwrap())),
            Some("switched") => Some("switched".to_string()),
            _ => None,
        }
    };
    browser.received_json().iter().filter_map(said).collect()
}

fn mouse(client: &mut Client, id: u64, kind: &str, session: &str) {
    client.send(json!({"id": id, "method": "Input.dispatchMouseEvent", "params": {"type": kind, "x": 5, "y": 5}, "sessionId": session}));
}

#[test]
fn a_files_chooser_is_the_clients_around_its_own_press_and_the_persons_otherwise() {
    let browser = StandIn::start(&[MAIN, TAB]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id, TAB.id]);
    let mut client = Client::connect(&relay);
    client.send(json!({"id": 1, "method": "Target.setAutoAttach", "params": {"autoAttach": true, "waitForDebuggerOnStart": true, "flatten": true}}));
    client.settle();
    for (id, page) in [(2, MAIN), (3, TAB)] {
        client.send(json!({"id": id, "method": "Page.setInterceptFileChooserDialog", "params": {"enabled": true}, "sessionId": page.session}));
    }
    let answers = client.settle();
    let answered = |id: u64| answers.iter().map(|m| serde_json::from_str::<Value>(m).unwrap()).find(|m| m["id"] == id);
    assert_eq!(answered(2), Some(json!({"id": 2, "result": {}, "sessionId": MAIN.session})), "the client is told yes");
    assert_eq!(answered(3), Some(json!({"id": 3, "result": {}, "sessionId": TAB.session})));
    mouse(&mut client, 4, "mouseMoved", TAB.session);
    client.settle();
    assert_eq!(told(&browser), ["mouseMoved SESSION-TAB"], "with no press of the client's, the choosers stay the person's");

    mouse(&mut client, 5, "mousePressed", TAB.session);
    mouse(&mut client, 6, "mouseReleased", TAB.session);
    client.settle();
    assert_eq!(told(&browser)[1..], ["on SESSION-TAB", "mousePressed SESSION-TAB", "mouseReleased SESSION-TAB"], "on before the press, once, and on that page alone");
    wait_until("the choosers to be the person's again", || told(&browser).last().is_some_and(|last| last == "off SESSION-TAB"));

    mouse(&mut client, 7, "mousePressed", TAB.session);
    let heard = client.settle();
    assert_eq!(told(&browser)[5..], ["on SESSION-TAB", "mousePressed SESSION-TAB"], "and the client's at its next press");
    let strange: Vec<_> = heard.iter().map(|m| serde_json::from_str::<Value>(m).unwrap()).filter(|m| m["id"].as_u64().is_some_and(|id| id >= 1_000_000)).collect();
    assert!(strange.is_empty(), "the client hears no answer to what it did not ask: {strange:?}");
}

#[test]
fn a_client_that_never_asked_for_the_choosers_gets_none() {
    let browser = StandIn::start(&[MAIN]);
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    let mut client = Client::connect(&relay);
    client.send(json!({"id": 1, "method": "Target.setAutoAttach", "params": {"autoAttach": true, "waitForDebuggerOnStart": true, "flatten": true}}));
    client.settle();
    mouse(&mut client, 2, "mousePressed", MAIN.session);
    client.settle();
    assert_eq!(told(&browser), ["mousePressed SESSION-MAIN"]);
}

/// The browser takes a press and the switch from different sides, so a press sent right behind the switch can come first.
#[test]
fn the_press_waits_until_the_browser_says_the_switch_is_on() {
    let browser = StandIn::start(&[MAIN]);
    browser.be_slow();
    let relay = Relay::start(browser.port).unwrap();
    relay.show_only(&[MAIN.id]);
    let mut client = Client::connect(&relay);
    client.send(json!({"id": 1, "method": "Target.setAutoAttach", "params": {"autoAttach": true, "waitForDebuggerOnStart": true, "flatten": true}}));
    client.settle();
    client.send(json!({"id": 2, "method": "Page.setInterceptFileChooserDialog", "params": {"enabled": true}, "sessionId": MAIN.session}));
    mouse(&mut client, 3, "mousePressed", MAIN.session);
    client.settle();
    assert_eq!(told(&browser), ["on SESSION-MAIN", "switched", "mousePressed SESSION-MAIN"]);
}
