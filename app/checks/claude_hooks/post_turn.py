# Stands in for Claude Code's hooks in a check: posts the events of a turn to the terminal's own hub, using the
# address and token the terminal was given. Run it INSIDE the app's terminal.
import json, os, sys, urllib.request
settings = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))
url = settings["hooks"]["Stop"][0]["hooks"][0]["url"]
def post(event, wait=5):
    request = urllib.request.Request(url, data=json.dumps(event).encode(), headers={"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    return json.load(urllib.request.urlopen(request, timeout=wait))
step = sys.argv[1]
if step == "ask-later":
    # The same request as "ask", a moment after the command starts, so a key can be pressed before it appears.
    import time
    time.sleep(0.6)
    step = "ask"
if step == "work":
    post({"hook_event_name": "UserPromptSubmit", "prompt": "ship the reel"})
    for i, subject in enumerate(["Cut the reel to 15 seconds", "Press it in the browser at 558 wide", "Write the alt text"]):
        post({"hook_event_name": "TaskCreated", "task_id": f"t{i}", "task_subject": subject})
    post({"hook_event_name": "TaskCompleted", "task_id": "t0", "task_subject": "Cut the reel to 15 seconds"})
    post({"hook_event_name": "PreToolUse", "tool_name": "Agent", "tool_input": {"subagent_type": "Explore", "description": "Find where the label is styled",
          "prompt": 'Find where the "15 s" label inside the Play the reel button is styled. Report the file, the line, and anything that would let a longer label wrap.'}})
    # Claude Code keeps the subagent's turns in a file beside the session's own transcript; the stand-in writes one
    # the same way: its words, a tool that has answered and a tool that has not.
    session = os.path.join(os.getcwd(), "session-1.jsonl")
    os.makedirs(os.path.join(os.getcwd(), "session-1", "subagents"), exist_ok=True)
    turn = lambda kind, content: json.dumps({"type": kind, "isSidechain": True, "agentId": "g1", "message": {"role": kind, "content": content}})
    open(os.path.join(os.getcwd(), "session-1", "subagents", "agent-g1.jsonl"), "w").write("\n".join([
        turn("user", "Find where the label is styled."),
        turn("assistant", [{"type": "text", "text": "I'll search the stylesheets for the button."}]),
        turn("assistant", [{"type": "tool_use", "id": "t1", "name": "Grep", "input": {"pattern": "reel-play", "path": "site"}}]),
        turn("user", [{"type": "tool_result", "tool_use_id": "t1", "content": "site/assets/css/site.css:212:.reel-play small {"}]),
        turn("assistant", [{"type": "tool_use", "id": "t2", "name": "Read", "input": {"file_path": "/work/site/assets/css/site.css"}}]),
    ]) + "\n")
    post({"hook_event_name": "SubagentStart", "agent_id": "g1", "agent_type": "Explore", "transcript_path": session})
    post({"hook_event_name": "PreToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Grep", "tool_input": {"pattern": "reel-play", "path": "site"}})
    post({"hook_event_name": "PostToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Grep", "tool_input": {"pattern": "reel-play", "path": "site"}, "tool_response": {}})
    post({"hook_event_name": "PreToolUse", "agent_id": "g1", "agent_type": "Explore", "tool_name": "Read", "tool_input": {"file_path": "/work/site/assets/css/site.css"}})
    post({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "ls", "description": "List the review folder"}})
    print("posted a turn at work")
elif step == "ask":
    reply = post({"hook_event_name": "PermissionRequest", "tool_name": "Bash",
                  "tool_input": {"command": "cargo test --release -p harbor --test renders", "description": "Run the render tests against the release build"},
                  "permission_suggestions": [
                      {"type": "addRules", "rules": [{"toolName": "Bash", "ruleContent": "cargo test:*"}], "behavior": "allow", "destination": "localSettings"},
                      {"type": "addDirectories", "directories": ["/work/site"], "destination": "localSettings"},
                      {"type": "setMode", "mode": "auto", "destination": "session"}]}, wait=60)
    print("ANSWER", json.dumps(reply.get("hookSpecificOutput", {}).get("decision")))
elif step == "ask-edit":
    # Leave to change two lines of a file in this folder, as the Edit tool asks it.
    page = os.path.join(os.getcwd(), "index.html")
    open(page, "w").write("<main>\n  <a class=\"reel-play\">\n    <small>15 s</small>\n  </a>\n  <p>The reel.</p>\n</main>\n")
    reply = post({"hook_event_name": "PermissionRequest", "tool_name": "Edit",
                  "tool_input": {"file_path": page, "old_string": "    <small>15 s</small>\n", "new_string": "    <small>15 seconds</small>\n    <span>Play</span>\n"}}, wait=60)
    print("ANSWER", json.dumps(reply.get("hookSpecificOutput", {}).get("decision")))
elif step == "ask-long":
    # A command too long to read on a rail's row.
    reply = post({"hook_event_name": "PermissionRequest", "tool_name": "Bash",
                  "tool_input": {"command": "for f in site/assets/css/*.css; do " + "sed -i 's/reel-play/reel-button/g' \"$f\"; " * 6 + "done", "description": "Rename the class in every style sheet"}}, wait=60)
    print("ANSWER", json.dumps(reply.get("hookSpecificOutput", {}).get("decision")))
elif step == "ask-mid":
    # A command under the row's old limit (160 characters, three lines) that still does not fit in its three lines.
    command = "rsync -av --delete site/build/ studio@deploy.example:/srv/www/studio-site/ --exclude .git --exclude node_modules --dry-run"
    reply = post({"hook_event_name": "PermissionRequest", "tool_name": "Bash",
                  "tool_input": {"command": command, "description": "Preview the deploy"}}, wait=60)
    print("ANSWER", json.dumps(reply.get("hookSpecificOutput", {}).get("decision")))
elif step == "question":
    reply = post({"hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion", "tool_input": {"questions": [
        {"question": "How should Play the reel open the video?", "header": "Reel", "multiSelect": False, "options": [
            {"label": "Over the page", "description": "A player fills the window on a dark ground. Escape closes it."},
            {"label": "In place", "description": "The picture in the hero becomes the player, and the page does not move."},
            {"label": "In a new tab", "description": "The video file opens by itself."}]},
        {"question": "Which sounds should it keep?", "header": "Sound", "multiSelect": True, "options": [
            {"label": "Music", "description": ""}, {"label": "Voice", "description": ""}]}]}}, wait=60)
    output = reply.get("hookSpecificOutput", {})
    print("QUESTIONS", output.get("permissionDecision"), json.dumps(output.get("updatedInput", {}).get("answers")))
elif step == "plan":
    reply = post({"hook_event_name": "PreToolUse", "tool_name": "ExitPlanMode", "permission_mode": "plan", "tool_input": {
        "plan": "## Open the reel over the page\n\n1. Add a dialog to `site/index.html` that holds the video.\n2. Point Play the reel at the dialog instead of the section's address.\n3. Close it on Escape and on a press outside the video, and stop the video when it closes.\n4. Check it in the browser at 558 and at 1280 wide.\n\n2 files: `site/index.html`, `site/assets/css/site.css`",
        "planFilePath": "/tmp/plan.md"}}, wait=60)
    output = reply.get("hookSpecificOutput", {})
    print("PLAN", output.get("permissionDecision"), output.get("permissionDecisionReason", ""))
elif step == "form":
    # A form an MCP server asks for in the middle of a tool call, as Claude Code's Elicitation hook reports it.
    # The fields' names are out of alphabetical order on purpose: they must show in this order.
    reply = post({"hook_event_name": "Elicitation", "mcp_server_name": "issue-tracker", "mode": "form",
                  "message": "Which project does this bug go in?",
                  "requested_schema": {"type": "object", "required": ["project", "width"], "properties": {
                      "project": {"type": "string", "title": "Project", "oneOf": [{"const": "DOCS", "title": "Documentation"}, {"const": "WEB", "title": "The website"}]},
                      "width": {"type": "integer", "title": "Width", "description": "The window's width when it happened, in pixels.", "minimum": 320, "maximum": 3840},
                      "labels": {"type": "array", "title": "Labels", "maxItems": 2, "items": {"type": "string", "enum": ["bug", "regression", "design"]}},
                      "contact": {"type": "string", "title": "Who to ask", "format": "email"},
                      "always": {"type": "boolean", "title": "Use this project for every bug in this session", "default": False}}}}, wait=60)
    print("FORM", json.dumps(reply.get("hookSpecificOutput"), sort_keys=True))
elif step == "address":
    reply = post({"hook_event_name": "Elicitation", "mcp_server_name": "issue-tracker", "mode": "url",
                  "message": "Sign in to the issue tracker to file this bug.",
                  "url": "https://tracker.example.com/oauth/start?client=ectoshell-check&state=8f2c"}, wait=60)
    print("ADDRESS", json.dumps(reply.get("hookSpecificOutput"), sort_keys=True))
elif step == "named":
    # The status line, with the session's name in Claude Code: the name other sessions address it by.
    import subprocess
    command = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))["statusLine"]["command"]
    line = {"session_id": "check", "session_name": sys.argv[2], "model": {"id": "claude-check", "display_name": "Opus"}}
    subprocess.run(["sh", "-c", command], input=json.dumps(line).encode(), check=True)
    print("named the session")
elif step == "message":
    # Claude sent another session a message, as the hook on Claude Code's SendMessage tool reports it.
    post({"hook_event_name": "PostToolUse", "tool_name": "SendMessage",
          "tool_input": {"to": sys.argv[2], "message": "The reel is cut to 15 seconds. Pull main before you render."}, "tool_response": {}})
    print("posted a sent message")
elif step == "status":
    # Run the status line command from this terminal's settings the way Claude Code does: in a shell, with the
    # session's description on its input.
    import subprocess
    command = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))["statusLine"]["command"]
    line = {"session_id": "check", "model": {"id": "claude-check", "display_name": "Opus"}, "context_window": {"used_percentage": 86.2}}
    subprocess.run(["sh", "-c", command], input=json.dumps(line).encode(), check=True)
    print("ran the status line")
elif step == "edit":
    # Two edits as Claude Code's hooks report them: the tool is announced, the file changes, the tool is done.
    os.makedirs("site/assets/css", exist_ok=True)
    page = ["        <div>", '          <button class="btn ghost reel-play" type="button" data-reel="replay">',
            '            <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M5 3.2v9.6l8-4.8z" fill="currentColor"/></svg>',
            "            <span>Play the reel</span><small>15 s</small>", "          </button>", "        </div>", "        <p>after</p>", "        <p>more</p>"]
    css = [".reel-play svg { width: 13px; height: 13px; flex: none; color: var(--lime); }",
           ".reel-play small { color: var(--subtle); font-size: 12px; font-weight: 500; }", "", ".reel-controls {", "}"]
    def edit(tool, path, before, after):
        if before is not None:
            open(path, "w").write("\n".join(before) + "\n")
        full = os.path.abspath(path)
        post({"hook_event_name": "PreToolUse", "tool_name": tool, "cwd": os.getcwd(), "tool_input": {"file_path": full}})
        open(path, "w").write("\n".join(after) + "\n")
        post({"hook_event_name": "PostToolUse", "tool_name": tool, "cwd": os.getcwd(), "tool_input": {"file_path": full}, "tool_response": {}})
    post({"hook_event_name": "UserPromptSubmit", "prompt": "spell out seconds", "cwd": os.getcwd()})
    edit("Edit", "site/index.html", page, [l.replace("15 s<", "15 seconds<") for l in page])
    edit("Edit", "site/assets/css/site.css", css, [l.replace("font-weight: 500; }", "font-weight: 500; white-space: nowrap; }") for l in css])
    edit("Write", "site/notes.txt", None, ["a new file"])
    print("posted three edits")
elif step == "done":
    post({"hook_event_name": "Stop", "last_assistant_message": "Done."})
    print("posted the end of the turn")
