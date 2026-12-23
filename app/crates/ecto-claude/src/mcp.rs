//! Ectoshell as an MCP server: the tools a session's Claude Code uses to show things in the session's column.
//!
//! It speaks the Model Context Protocol's "Streamable HTTP" transport in its plainest form, on the hub's own
//! listener: each message is one POST to `/mcp/<slot>`, and each request is answered with one JSON object. There
//! is no stream from the server, so a GET is answered with 405, as the specification allows.
//!
//! A tool call is not carried out here. It is handed to the window, which owns the panels, and the call waits
//! for the window's answer.

use crate::{Inner, ToolCall, ToolResult};
use serde_json::{json, Value};
use std::sync::mpsc::channel;
use std::sync::atomic::Ordering;
use std::time::Duration;

/// The protocol versions this server speaks, newest first.
pub const VERSIONS: &[&str] = &["2025-11-25", "2025-06-18", "2025-03-26"];

/// How long a tool call waits for the window before Claude is told the window did not answer.
pub const TOOL_WAIT: Duration = Duration::from_secs(30);

/// One tool: its name, what Claude is told about it, and the shape of its input (a JSON Schema).
pub struct Tool {
    pub name: &'static str,
    pub description: &'static str,
    pub schema: fn() -> Value,
}

/// The panels a session's column can show, by the names the tools take.
pub const PANELS: &[&str] = &["processes", "changes", "browser", "media", "chart", "usage"];

/// Every tool the server offers. The window must handle each one; `app/checks/mcp_tools.sh` calls them all.
pub const TOOLS: &[Tool] = &[
    Tool {
        name: "panel_show",
        description: "Bring one of this session's panels to the front of the column beside the terminal, opening the column if it is closed. Panels: processes (the commands this session is running), changes (the files you edited, before and after), browser, media, chart, usage (how much of the plan's limits is used, with a graph of the days). A panel that has nothing to show yet cannot be brought forward.",
        schema: || json!({"type": "object", "properties": {"panel": {"type": "string", "enum": PANELS}}, "required": ["panel"]}),
    },
    Tool {
        name: "media_show",
        description: "Show a picture or a video file to the person in the Media panel beside the terminal. Use it when you have made or found an image or video the person should see, instead of only naming the file. The file must be on this machine.",
        schema: || json!({"type": "object", "properties": {
            "path": {"type": "string", "description": "The file's absolute path."},
            "caption": {"type": "string", "description": "A few words saying what it shows. Optional."}
        }, "required": ["path"]}),
    },
    Tool {
        name: "chart_show",
        description: "Draw a chart for the person in the Chart panel beside the terminal, from a Vega-Lite description. Use it when numbers are easier to see than to read: counts over time, a comparison, a spread. Put the rows inside the description (data.values); the panel loads no outside data. Leave colors, fonts, width and height out unless they matter: the panel sets them to match the window, and shows the rows as a table under the chart. If the description cannot be drawn, the answer says why.",
        schema: || json!({"type": "object", "properties": {
            "title": {"type": "string", "description": "What the chart shows, in a few words, such as \"Commits per week\"."},
            "spec": {"type": "object", "description": "The Vega-Lite description: mark, encoding and data.values at least."}
        }, "required": ["title", "spec"]}),
    },
    Tool {
        name: "browser_open",
        description: "Open a page in the Browser panel beside the terminal, where the person can see and use it. The panel is a real browser that belongs to this session. To act on the page afterwards (read it, click, type, take a screenshot), use the ectoshell-browser tools when they are listed: they drive this same panel. The page opens in the Browser's first tab. The person's other tabs, and tabs a page opened, stay open: browser_tabs lists every tab of this session's Browser, and selects, opens and closes one. The tabs may hold pages the person is signed in to, so close or change one only when the work asks for it.",
        schema: || json!({"type": "object", "properties": {"url": {"type": "string", "description": "The page's address, such as http://127.0.0.1:8080/ or https://example.com/."}}, "required": ["url"]}),
    },
];

const INSTRUCTIONS: &str = "You are running inside Ectoshell, a terminal with a column of panels beside it. The column belongs to this session: what you show there, the person sees next to your work. These tools open and fill its panels. The Browser panel is a real browser: open a page in it with browser_open first, then drive that page with the ectoshell-browser tools if they are listed (they are the Playwright tools, connected to this panel). They see every tab open in this session's Browser, the person's own included: browser_tabs lists them, selecting one brings it to the front of the window, and the other tools then act on that tab.";

fn result(id: &Value, result: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "result": result})
}

fn error(id: &Value, code: i64, message: &str) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}})
}

/// Answer one JSON-RPC message. `None` for a notification or a response, which get no body.
pub(crate) fn handle(inner: &Inner, slot: &str, message: &Value) -> Option<Value> {
    let method = message.get("method").and_then(Value::as_str)?;
    let id = message.get("id")?;
    let params = message.get("params").cloned().unwrap_or(Value::Null);
    Some(match method {
        "initialize" => {
            let asked = params.get("protocolVersion").and_then(Value::as_str).unwrap_or_default();
            let version = VERSIONS.iter().find(|v| **v == asked).unwrap_or(&VERSIONS[0]);
            result(
                id,
                json!({
                    "protocolVersion": version,
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "ectoshell", "title": "Ectoshell", "version": env!("CARGO_PKG_VERSION")},
                    "instructions": INSTRUCTIONS,
                }),
            )
        }
        "ping" => result(id, json!({})),
        "tools/list" => {
            let tools: Vec<Value> = TOOLS.iter().map(|t| json!({"name": t.name, "description": t.description, "inputSchema": (t.schema)()})).collect();
            result(id, json!({"tools": tools}))
        }
        "tools/call" => {
            let name = params.get("name").and_then(Value::as_str).unwrap_or_default();
            if !TOOLS.iter().any(|t| t.name == name) {
                return Some(error(id, -32602, &format!("Unknown tool: {name}")));
            }
            let arguments = params.get("arguments").cloned().unwrap_or_else(|| json!({}));
            let outcome = call(inner, slot, name, arguments);
            let (text, failed) = match outcome {
                ToolResult::Done(text) => (text, false),
                ToolResult::Failed(text) => (text, true),
            };
            result(id, json!({"content": [{"type": "text", "text": text}], "isError": failed}))
        }
        _ => error(id, -32601, &format!("Method not found: {method}")),
    })
}

/// Hand a tool call to the window and wait for its answer.
fn call(inner: &Inner, slot: &str, tool: &str, arguments: Value) -> ToolResult {
    let id = inner.next_request.fetch_add(1, Ordering::Relaxed);
    let (sender, receiver) = channel();
    inner.calls.lock().unwrap().insert(id, (slot.to_string(), sender));
    inner.pending_calls.lock().unwrap().entry(slot.to_string()).or_default().push(ToolCall { id, tool: tool.to_string(), arguments });
    inner.update(slot, |state| state.calls += 1);
    let outcome = receiver.recv_timeout(TOOL_WAIT);
    inner.calls.lock().unwrap().remove(&id);
    outcome.unwrap_or_else(|_| ToolResult::Failed("Ectoshell's window did not answer. Nothing was shown.".into()))
}
