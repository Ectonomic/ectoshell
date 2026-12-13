#!/usr/bin/python3 -I
# Stands in for a Claude Code session's status line inside the app's own terminal: runs the status line command
# from the terminal's settings the way Claude Code does, with the plan's limits in its data.
#   status.py <percent> <seconds>   a five-hour window that much used, resetting that many seconds from now
#   status.py none                  an account without the five-hour limit: the week alone
import json, os, subprocess, sys, time
command = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))["statusLine"]["command"]
limits = {"seven_day": {"used_percentage": 25, "resets_at": int(time.time()) + 86400}}
if sys.argv[1] != "none":
    limits["five_hour"] = {"used_percentage": float(sys.argv[1]), "resets_at": int(time.time()) + int(sys.argv[2])}
line = {"session_id": "check", "model": {"id": "claude-check", "display_name": "Opus"}, "rate_limits": limits}
subprocess.run(["sh", "-c", command], input=json.dumps(line).encode(), check=True)
