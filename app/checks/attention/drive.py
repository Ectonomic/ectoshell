# Runs attention.sh on the check's own desktop: opens the two windows, has the stand-in post events, and reads from KWin itself,
# through a script of KWin's, which window is active, which desktop shows and which windows ask for attention. Writes
# readings.json.
import json, os, pathlib, re, subprocess, sys, time
here, work, app = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
count = [0]
def call(path, method, *arguments):
    return subprocess.run(["gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", path, "--method", method, *arguments], capture_output=True, text=True, timeout=10).stdout
def kwin(script):
    """Run a script in KWin and give back what the script passes to `say`."""
    count[0] += 1
    mark = f"READING{count[0]}:"
    file = work / f"script{count[0]}.js"
    file.write_text('function say(what) { print("%s" + JSON.stringify(what)) }\n' % mark + script)
    number = re.search(r"\d+", call("/Scripting", "org.kde.kwin.Scripting.loadScript", str(file), f"check{count[0]}")).group(0)
    call(f"/Scripting/Script{number}", "org.kde.kwin.Script.run")
    until = time.time() + 5
    while time.time() < until:
        found = re.search(re.escape(mark) + "(.*)", (work / "kwin.log").read_text(errors="replace"))
        if found: return json.loads(found.group(1))
        time.sleep(0.05)
    raise SystemExit(f"KWin said nothing to script {count[0]}")
LOOK = """var of = (w) => w === null ? "" : w.caption === "Another window" ? "other" : "ectoshell"
say({ windows: workspace.windowList().filter(w => w.normalWindow).map(of), active: of(workspace.activeWindow), desktop: workspace.desktops.indexOf(workspace.currentDesktop),
      asking: workspace.windowList().filter(w => w.demandsAttention).map(of) })"""
def look(): return kwin(LOOK)
def look_until(good, seconds=8):
    until = time.time() + seconds
    while True:
        seen = look()
        if good(seen) or time.time() > until: return seen
        time.sleep(0.1)
def post(word):
    with open(work / "events", "a") as events: events.write(word + "\n")
def go(to, press=True):
    """The person goes to a window, on its own desktop."""
    kwin("""var w = workspace.windowList().find(w => w.normalWindow && (w.caption === "Another window") === %s)
workspace.currentDesktop = w.desktops[0]; workspace.activeWindow = w; say("")""" % ("true" if to == "other" else "false"))
    seen = look_until(lambda s: s["active"] == to)
    time.sleep(0.4)
    if press: tap()
    return seen
def tap():
    window.stdin.write("\n"); window.stdin.flush(); time.sleep(0.3)
readings = {}
environment = {**os.environ, "HOME": str(work / "home"), "HISTFILE": "", "QT_QPA_PLATFORM": "wayland", "DISPLAY": "", "ECTO_PROGRAM": "bash --norc --noprofile",
               "ECTO_SETTINGS_FILE": str(work / "settings.ini"), "QT_FORCE_STDERR_LOGGING": "1", "ECTO_SCRIPT": str(work / "steps.json"),
               "PATH": f"{work}/bin:{os.environ['PATH']}", "XDG_CURRENT_DESKTOP": "none", "QT_QPA_PLATFORMTHEME": ""}
for name in ("BROWSER", "KDE_FULL_SESSION", "KDE_SESSION_VERSION", "DESKTOP_SESSION", "XDG_ACTIVATION_TOKEN"): environment.pop(name, None)
ectoshell = subprocess.Popen([app], cwd=work / "folder", env=environment, stdout=open(work / "app.log", "w"), stderr=subprocess.STDOUT)
window = None
try:
    look_until(lambda s: "ectoshell" in s["windows"], 20)
    window = subprocess.Popen([sys.executable, "-I", str(here / "window.py")], stdin=subprocess.PIPE, text=True, stderr=open(work / "window.log", "w"))
    readings["open"] = look_until(lambda s: len(s["windows"]) == 2)
    kwin("""workspace.createDesktop(1, "Second")
workspace.windowList().find(w => w.caption === "Another window").desktops = [workspace.desktops[1]]; say("")""")
    time.sleep(3)
    readings["away"] = go("other")
    post("work"); time.sleep(1.5)
    readings["rest"] = look()
    post("ask"); readings["asked"] = look_until(lambda s: s["asking"])
    readings["went"] = go("ectoshell")
    readings["went-after"] = look()
    # With the person at the window nothing is marked, whatever happens in the window's shell.
    post("work"); time.sleep(0.8); post("ask"); time.sleep(1.5)
    readings["asked-there"] = look()
    post("done"); time.sleep(1.5)
    readings["done-there"] = look()
    for word in ("done", "failed"):
        go("other")
        post("work"); time.sleep(0.8)
        readings[f"{word}-before"] = look()
        post(word); readings[word] = look_until(lambda s: s["asking"])
        readings[f"{word}-went"] = go("ectoshell")
    # A link opened from the window leaves KWin with a permission in the app's name; the person is brought to the other window
    # and presses nothing there before Claude finishes.
    post("work"); time.sleep(0.8); post("link")
    until = time.time() + 8
    while not (work / "opened").exists() and time.time() < until: time.sleep(0.1)
    readings["permission"] = (work / "opened").read_text().strip() if (work / "opened").exists() else ""
    go("other", press=False)
    post("done"); readings["link"] = look_until(lambda s: s["asking"], 4)
    go("ectoshell")
    post("over")
    ectoshell.wait(timeout=15)
finally:
    (work / "readings.json").write_text(json.dumps(readings, indent=1))
    for process in (window, ectoshell):
        if process and process.poll() is None: process.terminate()
