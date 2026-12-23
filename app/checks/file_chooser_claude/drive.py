# Stands in for Claude Code in file_chooser_claude.sh: connects the real Playwright MCP server to the Browser, waits while the
# person presses the page's file button, then presses the same button with the server's own tool and gives the page a file.
import os, re, sys, time
here = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True  # (nothing is written beside the checks)
sys.path.insert(0, here + "/../browser_drive")
from mcp import call, rpc, say, server
def want(name):
    say("WANT", name)
    until = time.time() + 20
    while not os.path.exists(os.getcwd() + "/" + name) and time.time() < until: time.sleep(0.05)
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
listed = rpc("tools/list")["result"]["tools"]
seen = call("browser_tabs", {"action": "list"})
call("browser_tabs", {"action": "select", "index": int(re.search(r"- (\d+):[^\n]*\[No file\]", seen).group(1))})
want("person-pressed")
snapshot = call("browser_snapshot", {})
wanted = next(t for t in listed if t["name"] == "browser_click")["inputSchema"].get("properties", {})
said = call("browser_click", {"element": "Add a file", ("target" if "target" in wanted else "ref"): re.search(r'"Add a file"[^\n]*\[ref=([^\]]+)\]', snapshot).group(1)})
say("CHOOSER", "Claude's" if "File chooser" in said else "nobody's")
open(os.getcwd() + "/claude.txt", "w").write("words\n")
want("claude-pressed")
call("browser_file_upload", {"paths": [os.getcwd() + "/claude.txt"]})
say("TITLE", re.search(r"Page Title: (.*)", call("browser_snapshot", {})).group(1))
time.sleep(3.5)
want("person-again")
server.stdin.close(); server.wait(timeout=10)
say("DRIVE over")
