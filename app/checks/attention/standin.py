# Stands in for Claude Code's hooks in attention.sh, inside the app's terminal: posts one event for each word written into the
# file named on its command line, with the address and token the terminal was given, until the word "over".
import json, os, sys, threading, time, urllib.request
settings = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))
url = settings["hooks"]["Stop"][0]["hooks"][0]["url"]
def post(event, wait=5):
    request = urllib.request.Request(url, data=json.dumps({"session_id": "check", **event}).encode(),
                                     headers={"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    try: return json.load(urllib.request.urlopen(request, timeout=wait))
    except Exception: return None
def ask(): post({"hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": {"command": "make test"}}, 60)
EVENTS = {
    "work": lambda: post({"hook_event_name": "UserPromptSubmit", "prompt": "run the tests"}),
    # (The request waits for its answer, so it is asked on the side.)
    "ask": lambda: threading.Thread(target=ask, daemon=True).start(),
    "done": lambda: post({"hook_event_name": "Stop"}),
    "link": lambda: print("STANDIN link", flush=True),
    "failed": lambda: post({"hook_event_name": "StopFailure", "error": "overloaded"}),
}
print("STANDIN up", flush=True)
done = 0
while True:
    words = open(sys.argv[1]).read().split() if os.path.exists(sys.argv[1]) else []
    for word in words[done:]:
        if word == "over":
            print("STANDIN over", flush=True)
            sys.exit(0)
        EVENTS[word]()
    done = len(words)
    time.sleep(0.05)
