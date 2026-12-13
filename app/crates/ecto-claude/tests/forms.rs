//! Forms an MCP server asks the person for, from outside: real HTTP posts shaped like Claude Code's `Elicitation`
//! hook, answered through the hub the way the window answers.

use ecto_claude::forms::{self, FieldKind};
use ecto_claude::{Answer, Hub, RequestKind, Status};
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// Post a hook event as written, and return the reply once the hub gives one.
fn asks(hub: &Hub, slot: &str, body: String) -> JoinHandle<Value> {
    let (port, token, path) = (hub.port(), hub.token().to_string(), format!("/hooks/{slot}"));
    std::thread::spawn(move || {
        let mut stream = TcpStream::connect(("127.0.0.1", port)).unwrap();
        let request = format!(
            "POST {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nAuthorization: Bearer {token}\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
        stream.write_all(request.as_bytes()).unwrap();
        let mut reply = String::new();
        stream.read_to_string(&mut reply).unwrap();
        assert!(reply.starts_with("HTTP/1.1 200"), "the hub took the event: {reply}");
        serde_json::from_str(reply.split("\r\n\r\n").nth(1).unwrap_or_default()).unwrap_or(Value::Null)
    })
}

fn wait_until(what: &str, test: impl Fn() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while !test() {
        assert!(Instant::now() < deadline, "timed out waiting for {what}");
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// A form with one field of every kind the protocol allows, its names written out of alphabetical order.
const FORM: &str = r#"{"hook_event_name": "Elicitation", "mcp_server_name": "issue-tracker", "mode": "form",
  "message": "Which project does this bug go in? {It was found in \"site\".}",
  "requested_schema": {"type": "object", "required": ["project", "width"],
    "properties": {
      "project": {"type": "string", "title": "Project", "oneOf": [{"const": "DOCS", "title": "Documentation"}, {"const": "WEB", "title": "The website"}]},
      "width": {"type": "integer", "title": "Width", "description": "In pixels.", "minimum": 320, "maximum": 3840, "default": 1280},
      "labels": {"type": "array", "minItems": 1, "maxItems": 2, "items": {"type": "string", "enum": ["bug", "regression", "design"]}},
      "contact": {"type": "string", "format": "email"},
      "always": {"type": "boolean", "title": "Do the same from now on", "default": false},
      "note": {"type": "string", "maxLength": 20}
    }}}"#;

#[test]
fn a_form_shows_in_the_servers_order_and_its_answer_goes_back_checked() {
    let hub = Hub::start().unwrap();
    let asking = asks(&hub, "a", FORM.to_string());
    wait_until("the form to show", || hub.state("a").request.is_some());
    let state = hub.state("a");
    let request = state.request.unwrap();
    assert_eq!((state.status, request.kind), (Status::Waiting, RequestKind::Form));
    let form = request.form.unwrap();
    assert_eq!(form.server, "issue-tracker");
    assert_eq!(form.message, "Which project does this bug go in? {It was found in \"site\".}");
    let shape: Vec<(&str, FieldKind, bool)> = form.fields.iter().map(|f| (f.name.as_str(), f.kind, f.required)).collect();
    assert_eq!(
        shape,
        [
            ("project", FieldKind::Pick, true),
            ("width", FieldKind::Integer, true),
            ("labels", FieldKind::Many, false),
            ("contact", FieldKind::Text, false),
            ("always", FieldKind::Check, false),
            ("note", FieldKind::Text, false),
        ],
        "the fields come in the order the server wrote them, not by name"
    );
    assert_eq!((form.fields[0].picks[1].value.as_str(), form.fields[0].picks[1].title.as_str()), ("WEB", "The website"));
    assert_eq!((form.fields[1].title.as_str(), form.fields[1].description.as_str(), &form.fields[1].start), ("Width", "In pixels.", &json!(1280)));
    assert_eq!(form.fields[2].title, "labels", "a field with no title goes by its name");

    // Wrong values send nothing: the request keeps waiting, and each problem names its field.
    let problems = hub
        .answer_form(request.id, &json!({"width": "12.5", "labels": ["bug", "regression", "design"], "contact": "nobody", "note": "this note is far too long to send"}))
        .unwrap_err();
    let named: Vec<(&str, &str)> = problems.iter().map(|p| (p.name.as_str(), p.problem.as_str())).collect();
    assert_eq!(
        named,
        [
            ("project", "This one is needed."),
            ("width", "A whole number, with no fraction."),
            ("labels", "Pick at most 2."),
            ("contact", "This is not an email address."),
            ("note", "At most 20 characters."),
        ]
    );
    assert!(hub.state("a").request.is_some(), "a form with a problem is still waiting");
    assert_eq!(hub.answer_form(request.id, &json!({"project": "OTHER", "width": 100})).unwrap_err().len(), 2);

    // Right values go back under the fields' names, typed as the form asked; what was left empty is left out.
    assert_eq!(hub.answer_form(request.id, &json!({"project": "WEB", "width": " 1280 ", "labels": ["bug"], "contact": "", "always": true})), Ok(true));
    let reply = asking.join().unwrap();
    assert_eq!(
        reply["hookSpecificOutput"],
        json!({"hookEventName": "Elicitation", "action": "accept", "content": {"project": "WEB", "width": 1280, "labels": ["bug"], "always": true}})
    );
    let state = hub.state("a");
    assert_eq!((state.status, state.request.is_none()), (Status::Working, true));
    assert_eq!(hub.answer_form(request.id, &json!({})), Ok(false), "a form is answered once");
}

#[test]
fn declining_and_closing_a_form_are_told_apart() {
    let hub = Hub::start().unwrap();
    for (answer, action) in [(Answer::Deny { message: String::new() }, "decline"), (Answer::Cancel, "cancel")] {
        let asking = asks(&hub, "a", FORM.to_string());
        wait_until("the form to show", || hub.state("a").request.is_some());
        assert!(hub.answer(hub.state("a").request.unwrap().id, answer));
        let reply = asking.join().unwrap();
        assert_eq!(reply["hookSpecificOutput"], json!({"hookEventName": "Elicitation", "action": action}));
    }
}

#[test]
fn an_address_to_open_shows_its_site_and_is_never_opened_for_the_person() {
    let hub = Hub::start().unwrap();
    let event = |url: &str| json!({"hook_event_name": "Elicitation", "mcp_server_name": "files", "mode": "url", "message": "Sign in to continue.", "url": url}).to_string();

    let asking = asks(&hub, "a", event("https://auth.example.com/login?next=%2Fhome"));
    wait_until("the address to show", || hub.state("a").request.is_some());
    let request = hub.state("a").request.unwrap();
    let form = request.form.unwrap();
    assert_eq!((request.kind, form.url.as_str(), form.site.as_str(), form.odd), (RequestKind::Form, "https://auth.example.com/login?next=%2Fhome", "auth.example.com", false));
    assert!(form.fields.is_empty());
    // The person chose to open it: the server is told so, with nothing else.
    hub.answer(request.id, Answer::Allow { remember: false });
    assert_eq!(asking.join().unwrap()["hookSpecificOutput"], json!({"hookEventName": "Elicitation", "action": "accept"}));

    // A site's name that can pass for another is marked.
    assert_eq!(forms::site("https://xn--pple-43d.com/id"), Some(("xn--pple-43d.com".into(), true)));
    assert_eq!(forms::site("https://example.com@evil.test/"), Some(("evil.test".into(), true)));
    assert_eq!(forms::site("http://127.0.0.1:8080/callback"), Some(("127.0.0.1".into(), false)));

    // Anything but a plain web address is not offered at all: it is left to Claude Code's own dialog.
    for address in ["file:///etc/passwd", "javascript:alert(1)", "https://", "https://exa mple.com/"] {
        assert_eq!(forms::site(address), None, "{address}");
        let reply = asks(&hub, "a", event(address)).join().unwrap();
        assert_eq!(reply, json!({}), "{address} gets no answer from the hub");
        assert!(hub.state("a").request.is_none());
    }
}

#[test]
fn a_form_outside_the_protocols_shapes_is_left_to_claude_codes_own_dialog() {
    let hub = Hub::start().unwrap();
    for properties in [
        json!({"address": {"type": "object", "properties": {"city": {"type": "string"}}}}),
        json!({"sizes": {"type": "array", "items": {"type": "number"}}}),
        json!({"level": {"type": "string", "enum": [1, 2, 3]}}),
        json!({}),
    ] {
        let event = json!({"hook_event_name": "Elicitation", "mcp_server_name": "x", "message": "?", "requested_schema": {"type": "object", "properties": properties}});
        assert_eq!(asks(&hub, "a", event.to_string()).join().unwrap(), json!({}));
        assert!(hub.state("a").request.is_none(), "nothing is shown that could only be half drawn");
    }
}

#[test]
fn the_written_order_of_names_survives_strings_that_look_like_json() {
    let text = r#" {"a": "x\"}{", "skip": [{"properties": {"no": 1}}, "]"], "outer": {"properties": {"zeta": {"properties": {"deep": 1}}, "alpha": [1, 2], "mid\"dle": null, "é": true}}, "properties": {"late": 1}}"#;
    assert_eq!(forms::written_order(text, &["outer", "properties"]), ["zeta", "alpha", "mid\"dle", "é"]);
    assert_eq!(forms::written_order(text, &["properties"]), ["late"]);
    assert_eq!(forms::written_order(text, &[]), ["a", "skip", "outer", "properties"]);
    assert!(forms::written_order(text, &["outer", "missing"]).is_empty());
    assert!(forms::written_order(r#"{"outer": {"properties": {"cut": "#, &["outer", "properties"]).is_empty(), "a text cut short gives no order, and no panic");
    assert!(forms::written_order("[1, 2]", &["a"]).is_empty());
}

#[test]
fn the_settings_give_a_form_as_long_as_a_person_needs() {
    let hub = Hub::start().unwrap();
    let settings = hub.settings("a");
    assert_eq!(settings["hooks"]["Elicitation"][0]["hooks"][0]["timeout"], 600);
}
