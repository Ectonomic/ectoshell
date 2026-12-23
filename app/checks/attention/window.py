# A plain window of another program for attention.sh, and a keyboard for the check's own desktop: a Wayland client written
# out here, since nothing else can be counted on to be installed. It shows a gray window named "Another window", and taps the
# letter A on the compositor's virtual keyboard each time a line comes in, so that the compositor has seen a person at work (it
# gives its focus away freely until the first key). It speaks only to the compositor WAYLAND_DISPLAY names, which must be
# the check's own.
import os, select, socket, struct, sys
name = os.environ["WAYLAND_DISPLAY"]
if not name.startswith("ectoshell-check-"): sys.exit("not a check's own desktop: " + name)
wire = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
wire.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], name))
ids = iter(range(3, 1000))
def text(words): raw = words.encode() + b"\0"; return struct.pack("<I", len(raw)) + raw + b"\0" * (-len(raw) % 4)
def send(thing, code, body=b"", fds=()):
    message = struct.pack("<II", thing, (8 + len(body)) << 16 | code) + body
    socket.send_fds(wire, [message], list(fds)) if fds else wire.sendall(message)
u = lambda *numbers: struct.pack("<%dI" % len(numbers), *numbers)
heard = b""
def events(wait):
    global heard
    while select.select([wire], [], [], wait)[0]:
        data = wire.recv(65536)
        if not data: sys.exit("the compositor is gone")
        heard += data
        wait = 0.05
    out = []
    while len(heard) >= 8:
        thing, word = struct.unpack("<II", heard[:8])
        if len(heard) < word >> 16: break
        out.append((thing, word & 0xffff, heard[8:word >> 16])); heard = heard[word >> 16:]
    return out
REGISTRY = 2
send(1, 1, u(REGISTRY))
bound = {}
for thing, code, body in events(2):
    if thing == REGISTRY and code == 0:
        number, size = struct.unpack("<II", body[:8]); kind = body[8:8 + size - 1].decode()
        if kind in ("wl_compositor", "wl_shm", "xdg_wm_base", "org_kde_kwin_fake_input"):
            bound[kind] = next(ids); send(REGISTRY, 0, u(number) + text(kind) + u(4 if kind == "org_kde_kwin_fake_input" else 1, bound[kind]))
compositor, shm, base, keys = (bound[k] for k in ("wl_compositor", "wl_shm", "xdg_wm_base", "org_kde_kwin_fake_input"))
send(keys, 0, text("ectoshell check") + text("a key on the check's own desktop"))
surface, shell, top, pool, picture = (next(ids) for _ in range(5))
send(compositor, 0, u(surface)); send(base, 2, u(shell, surface)); send(shell, 1, u(top))
send(top, 2, text("Another window")); send(top, 3, text("another.window")); send(surface, 6)
memory = os.memfd_create("picture"); os.write(memory, b"\x80\x80\x80\xff" * (400 * 300))
send(shm, 0, u(pool, 400 * 300 * 4), [memory]); send(pool, 0, u(picture, 0, 400, 300, 1600, 1))
KEY_A = 30
while True:
    ready = select.select([wire, sys.stdin], [], [])[0]
    if sys.stdin in ready:
        if not sys.stdin.readline(): break
        for state in (1, 0): send(keys, 10, u(KEY_A, state))
    if wire in ready:
        for thing, code, body in events(0):
            if thing == 1 and code == 0: sys.exit("the compositor refused: " + repr(body))
            if thing == base and code == 0: send(base, 3, body)
            if thing == shell and code == 0:
                send(shell, 4, body); send(surface, 1, u(picture, 0, 0)); send(surface, 2, u(0, 0, 400, 300)); send(surface, 6)
            if thing == top and code == 1: sys.exit(0)
