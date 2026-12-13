//! Ectoshell's MCP server used from outside, the way an MCP client uses it: JSON-RPC messages posted over HTTP.

use ecto_claude::mcp::{TOOLS, VERSIONS};
use ecto_claude::{Hub, ToolResult};
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::time::{Duration, Instant};

/// One HTTP exchange with the hub; returns the status code and the body.
fn http(hub: &Hub, method: &str, path: &str, token: &str, extra: &str, body: &str) -> (u16, String) {
    let mut stream = TcpStream::connect(("127.0.0.1", hub.port())).unwrap();
    write!(
        stream,
        "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1\r\nAccept: application/json, text/event-stream\r\nContent-Type: application/json\r\nAuthorization: Bearer {token}\r\n{extra}Content-Length: {}\r\n\r\n{body}",
        body.len()
    )
    .unwrap();
    let mut reply = String::new();
    stream.read_to_string(&mut reply).unwrap();
    let code = reply.split_whitespace().nth(1).unwrap().parse().unwrap();
    (code, reply.split("\r\n\r\n").nth(1).unwrap_or_default().to_string())
}

fn rpc(hub: &Hub, message: Value) -> Value {
    let (code, body) = http(hub, "POST", "/mcp/a", hub.token(), "", &message.to_string());
    assert_eq!(code, 200, "{body}");
    serde_json::from_str(&body).unwrap()
}

#[test]
fn a_client_starts_lists_the_tools_and_is_refused_what_the_specification_says_to_refuse() {
    let hub = Hub::start().unwrap();
    let hello = rpc(&hub, json!({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": VERSIONS[1], "capabilities": {}, "clientInfo": {"name": "test", "version": "0"}}}));
    assert_eq!(hello["result"]["protocolVersion"], VERSIONS[1], "a version the server speaks is echoed");
    assert_eq!(hello["result"]["serverInfo"]["name"], "ectoshell");
    assert!(hello["result"]["capabilities"]["tools"].is_object());
    let newer = rpc(&hub, json!({"jsonrpc": "2.0", "id": 2, "method": "initialize", "params": {"protocolVersion": "2099-01-01"}}));
    assert_eq!(newer["result"]["protocolVersion"], VERSIONS[0], "an unknown version gets the server's newest");

    // A notification gets 202 and no body; a GET gets 405 (no stream is offered).
    assert_eq!(http(&hub, "POST", "/mcp/a", hub.token(), "", r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#), (202, String::new()));
    assert_eq!(http(&hub, "GET", "/mcp/a", hub.token(), "", "").0, 405);
    // The wrong token, and a request that says it comes from a web page.
    assert_eq!(http(&hub, "POST", "/mcp/a", "wrong", "", "{}").0, 401);
    assert_eq!(http(&hub, "POST", "/mcp/a", hub.token(), "Origin: https://example.com\r\n", "{}").0, 403);

    let list = rpc(&hub, json!({"jsonrpc": "2.0", "id": 3, "method": "tools/list"}));
    let tools = list["result"]["tools"].as_array().unwrap();
    assert_eq!(tools.len(), TOOLS.len());
    for tool in tools {
        assert!(tool["name"].as_str().is_some_and(|n| !n.is_empty()) && tool["description"].as_str().is_some_and(|d| d.len() > 20));
        assert_eq!(tool["inputSchema"]["type"], "object", "{}", tool["name"]);
    }
    assert_eq!(rpc(&hub, json!({"jsonrpc": "2.0", "id": 4, "method": "ping"}))["result"], json!({}));
    assert_eq!(rpc(&hub, json!({"jsonrpc": "2.0", "id": 5, "method": "resources/list"}))["error"]["code"], -32601);
    assert_eq!(rpc(&hub, json!({"jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": {"name": "no_such_tool"}}))["error"]["code"], -32602);
}

#[test]
fn a_tool_call_waits_for_the_window_and_carries_its_answer_back() {
    let hub = Hub::start().unwrap();
    for (answer, failed) in [(ToolResult::Done("Shown.".into()), false), (ToolResult::Failed("No such file.".into()), true)] {
        let before = hub.state("a").calls;
        let for_call = hub.clone();
        let calling = std::thread::spawn(move || {
            rpc(&for_call, json!({"jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": {"name": TOOLS[0].name, "arguments": {"panel": "processes"}}}))
        });
        let deadline = Instant::now() + Duration::from_secs(5);
        while hub.state("a").calls == before {
            assert!(Instant::now() < deadline, "the call was not announced");
            std::thread::sleep(Duration::from_millis(5));
        }
        let calls = hub.take_calls("a");
        assert_eq!(calls.len(), 1);
        assert_eq!((calls[0].tool.as_str(), &calls[0].arguments), (TOOLS[0].name, &json!({"panel": "processes"})));
        assert!(hub.take_calls("a").is_empty(), "a call is taken once");
        assert!(hub.finish_call(calls[0].id, answer.clone()));
        let reply = calling.join().unwrap();
        let text = match answer {
            ToolResult::Done(text) | ToolResult::Failed(text) => text,
        };
        assert_eq!(reply["result"], json!({"content": [{"type": "text", "text": text}], "isError": failed}));
        assert!(!hub.finish_call(calls[0].id, ToolResult::Done(String::new())), "a call is answered once");
    }
}
