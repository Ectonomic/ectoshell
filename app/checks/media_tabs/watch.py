"""The watch of media_tabs.sh: the window must answer within a limit the whole time the steps run.

Usage: watch.py <heartbeat file> <app pid> <limit seconds> <seconds in all> <report file>

The app's test driver writes the heartbeat file every 200 milliseconds from the window's own thread (the `heartbeat`
step). When the file has not changed for longer than the limit while the app runs, the window has stopped answering:
the watch writes what it saw (the step under way, and the window thread's stack when gdb is there to read it), ends the
app it was given and fails. It fails as well when the app runs past the time in all. It succeeds when the app ends by
itself."""
import json
import os
import shutil
import signal
import subprocess
import sys
import time

beat, pid, limit, total, report = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
start = time.monotonic()


def alive():
    try:
        with open("/proc/%d/stat" % pid) as stat:
            return stat.read().split(") ")[-1][0] != "Z"
    except OSError:
        return False


def last_beat():
    try:
        with open(beat) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def fail(why):
    seen = {"why": why, "beat": last_beat(), "seconds": round(time.monotonic() - start, 1)}
    if shutil.which("gdb"):
        stack = subprocess.run(["gdb", "-q", "-batch", "-nx", "-p", str(pid), "-ex", "set debuginfod enabled off",
                                "-ex", "thread apply all bt 8"], capture_output=True, text=True, timeout=120).stdout
        seen["stacks"] = stack
    with open(report, "w") as f:
        json.dump(seen, f, indent=1)
    if alive():
        os.kill(pid, signal.SIGKILL)
    sys.exit(1)


while alive():
    now = time.monotonic()
    if now - start > total:
        fail("the steps did not end within %d seconds" % total)
    if os.path.exists(beat):
        age = time.time() - os.stat(beat).st_mtime
        if age > limit:
            fail("the window did not answer for %.1f seconds" % age)
    elif now - start > 60:
        fail("the steps never started")
    time.sleep(0.1)
sys.exit(0)
