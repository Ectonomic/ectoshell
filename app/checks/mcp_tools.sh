#!/usr/bin/env bash
# Check: Ectoshell's MCP server and the window behind it. Inside the app's own terminal a stand-in MCP client
# (checks/mcp_tools/client.py) connects to the server the terminal was pointed at, lists the tools and calls
# them; the window must carry each one out and answer. The tools' names come from the server's own list: a tool
# the stand-in never got a "done" from fails the check, so a new tool cannot be added without the window
# handling it and this check calling it. Shows no window and uses no Claude Code. Needs the release build and
# python3; the video part runs when ffmpeg is installed. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|@CLIENT@|$here/mcp_tools/client.py|g; s|OUT|$work|g" "$here/mcp_tools/steps.json" > "$work/steps.json"
mkdir "$work/site"
(cd "$work/site" && XDG_CACHE_HOME="$work/cache" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, re, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    path = work / (name + ".json")
    return json.loads(path.read_text()) if path.exists() else {}
# The terminal's text wraps long lines; join them before reading.
text = (work / "rest.txt").read_text() if (work / "rest.txt").exists() else ""
first = facts("picture")
video = facts("video")
calls = {}
for path in [work / "site" / "calls-first.txt", work / "site" / "calls-rest.txt"]:
    for line in (path.read_text().splitlines() if path.exists() else []):
        m = re.match(r"CALL (\S+) (done|failed) \| (.*)", line)
        if m: calls.setdefault(m.group(1), []).append((m.group(2), m.group(3)))
        if line.startswith("TOOLS "): tools = line.split()[1:]
        if line.startswith("HELLO "): hello = line
        if line.startswith("VIDEO "): made = line.endswith("made")
check("hello" in dir() and hello == "HELLO 2025-06-18 ectoshell", "the server must answer the client's start with the version it asked for")
for tool in (tools if "tools" in dir() else []):
    check(any(state == "done" for state, _ in calls.get(tool, [])), f"the window must carry out {tool}: {calls.get(tool)}")
    check(not any("does not know the tool" in words or "did not answer" in words for _, words in calls.get(tool, [])), f"{tool} went unhandled")
check("tools" in dir() and len(tools) >= 3, "the tools must be listed")
shows = calls.get("panel_show", [])
check(shows[:2] and shows[0][0] == "failed" and "nothing to show" in shows[0][1], "a panel with nothing in it must not be brought forward")
check(len(shows) > 1 and shows[1][0] == "failed" and "no panel named attic" in shows[1][1], "an unknown panel must be refused by name")
medias = calls.get("media_show", [])
check([s for s, _ in medias[:3]] == ["failed", "failed", "done"], f"a missing file and a file that is no picture must be refused, a picture shown: {medias[:3]}")
check(first.get("panel") == "media" and first.get("name") == "reel 6.png" and (first.get("pictureWidth"), first.get("pictureHeight")) == (640, 400), f"the picture must show in the Media panel at its real size, got {first}")
check(0 < first.get("scale", 0) <= 1, "a picture must be fitted to the panel, never enlarged")
if "made" in dir() and made:
    check(video.get("kind") == "video" and video.get("count") == 2, f"the video must join the picture, got {video}")
    check(1500 <= video.get("videoMs", 0) <= 2500 and video.get("playing") is False, f"the video must be loaded at its start and not playing, got {video.get('videoMs')} {video.get('playing')}")
opens = calls.get("browser_open", [])
check([s for s, _ in opens] == ["failed", "done"], f"an address that is not whole must be refused and a whole one opened: {opens}")
check(video.get("browserUrl", "").endswith("/page.html"), "the Browser panel must hold the opened page")
charts = calls.get("chart_show", [])
check([s for s, _ in charts] == ["failed", "failed", "done"], f"a chart that cannot be drawn and one that wants outside rows must be refused with the reason, a good one drawn: {charts}")
check(len(charts) == 3 and "7 rows" in charts[2][1], "the drawn chart's answer must say its rows are shown")
check(len(charts) > 1 and "outside data" in charts[1][1], f"the reason for refusing outside rows must reach Claude: {charts[1:2]}")
check(video.get("panel") == "chart" and (video.get("chart") or {}).get("title") == "Commits per week", "panel_show must bring the Chart panel back in front")
# Qt's Chromium says a few things of its own: its DevTools address, a note about this kind of graphics setup, and
# a complaint about the machine's own file-type cache when it opens a file. None is a fault of the app's.
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip() and "GBM is not supported with the current configuration" not in l and not l.startswith("DevTools listening on ") and "mime_util_xdg.cc" not in l]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print(f"ok: an MCP client lists {len(tools)} tools and the window carries each out (panel_show, media_show with a picture" + (" and a video" if made else ", no ffmpeg so no video") + ", browser_open, chart_show)")
PY
