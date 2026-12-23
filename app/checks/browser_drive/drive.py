# Stands in for Claude Code in a check of the Browser panel's tools: starts the Playwright MCP server exactly as
# the terminal's MCP file says to (the "ectoshell-browser" entry), speaks MCP to it over its input and output,
# and drives the page in the panel. Run it INSIDE the app's terminal, after a page is open in the panel.
import json, os, re, sys
sys.dont_write_bytecode = True  # (nothing is written beside the checks)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mcp import call, post, record, rpc, say, server, show_chart
show_chart()
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
listed = rpc("tools/list")["result"]["tools"]
tools = [t["name"] for t in listed]
say("TOOLS", len(tools))
# ECTO_DRIVE_LATE names a page to open only now: Playwright has already been used while the panel had no page, as
# when Claude calls a Playwright tool before (or beside) Ectoshell's browser_open. Its later calls must reach the page.
late = os.environ.get("ECTO_DRIVE_LATE")
if late:
    early = rpc("tools/call", {"name": "browser_snapshot", "arguments": {}})
    say("EARLY", "failed" if early.get("result", {}).get("isError") or "error" in early else "done")
    opened = post({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "browser_open", "arguments": {"url": late}}})
    say("OPENED", "failed" if opened.get("result", {}).get("isError", True) else "done")
    import time; time.sleep(3)
# The tabs Playwright's tools see: the Browser panel's page and no other. The server's own list, one line a tab.
tabs = call("browser_tabs", {"action": "list"})
rows = [line for line in tabs.splitlines() if re.match(r"\s*-\s*\d+:", line)]
say("TABS", len(rows))
for row in rows:
    say("TAB", row.strip())
snapshot = call("browser_snapshot", {})
# The page's button, by the reference the snapshot gives it.
found = re.search(r'button "Count me"[^\n]*\[ref=([^\]]+)\]', snapshot)
say("BUTTON", found.group(1) if found else "not-found")
if found:
    # The name of the argument that takes the reference has changed between versions of the server ("ref",
    # then "target"); the server's own description of the tool says which.
    wanted = next(t for t in listed if t["name"] == "browser_click")["inputSchema"].get("properties", {})
    arguments = {"element": "Count me button"}
    arguments["target" if "target" in wanted else "ref"] = found.group(1)
    call("browser_click", arguments)
    after = call("browser_snapshot", {})
    say("AFTER", "pressed 1" if "pressed 1" in after else "unchanged")
shot = rpc("tools/call", {"name": "browser_take_screenshot", "arguments": {}})
kinds = [part.get("type") for part in shot.get("result", {}).get("content", [])]
say("SHOT", "failed" if shot.get("result", {}).get("isError") or "error" in shot else "done", ",".join(kinds))
record.write(json.dumps(shot)[:1500] + "\n=====\n")
server.stdin.close(); server.wait(timeout=10)
say("DRIVE over")
