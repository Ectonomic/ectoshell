#!/usr/bin/env bash
# Check: what a person does to the Browser panel's page beyond pressing and typing: its own menu, an input method,
# a drop, and a list to pick from. The page is a file; real events go through the window, which is not shown. It
# fails unless: a press with the secondary button on a link opens the window's own menu with the link's choices and
# Back, Forward and Reload, and Open link opens it; Back there goes back; on a field the menu offers the field's
# choices and Select all takes effect; words composed with an input method reach the field; words and a file
# dropped on the page reach it, and a file as a file; a picture's menu offers the picture; and a drop-down list on
# the page opens the window's own menu (the browser's own pop-up does not appear on Wayland in Qt 6.11; see
# `page_select.sh`) and takes a choice from the keyboard. Nothing is fetched from the network,
# nothing is copied to the desktop's clipboard, and nothing opens outside the app. Needs the release build and
# python3. PANEL_MODE=window runs the same steps with the page in the window's own scene (Qt's own path, as when
# the window is shown). Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
if [ -n "${PANEL_MODE:-}" ]; then
  sed "s|OUT|$work|g; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$here/page_menus/steps.json" > "$work/steps.json"
else
  sed "s|OUT|$work|g" "$here/page_menus/steps.json" > "$work/steps.json"
fi
mkdir -p "$work/home"
echo "Notes to drop on the page." > "$work/notes.txt"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_BROWSER="file://$here/page_menus/page.html" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def keys(name):
    m = facts(name)
    return [i.get("key") for i in m.get("items") or []] if m.get("open") else None
def title(name):
    return facts(name).get("title")
check(keys("link-menu") == ["openLink", "openTab", "outside", "copyLink", "back", "forward", "reload", "print", "pdf", "source", "inspect"],
      f"the secondary button on a link opens the window's menu with the link's choices and the page's, got {keys('link-menu')}")
check(str(facts("opened").get("address", "")).endswith("other.html"), f"Open link opens the link in the panel, got {facts('opened').get('address')!r}")
other = {i.get("key"): i.get("off") for i in facts("other-menu").get("items") or []}
check(other.get("back") is False, f"on the page opened, Back can be chosen, got {other}")
check(keys("other-menu") == ["selectAll", "back", "forward", "reload", "print", "pdf", "source", "inspect"], f"on plain words the menu offers Select all and the page's choices, got {keys('other-menu')}")
check(title("chosen") == "chosen:The other page.", f"Select all from the menu chooses the page's words, got {title('chosen')!r}")
check(keys("chosen-menu") == ["copy", "selectAll", "back", "forward", "reload", "print", "pdf", "source", "inspect"], f"with words chosen the menu offers Copy too, got {keys('chosen-menu')}")
check(str(facts("back").get("address", "")).endswith("page.html"), f"Back goes back, got {facts('back').get('address')!r}")
check(title("typed") == "typed:ab", f"typing reaches the field, got {title('typed')!r}")
check(keys("field-menu") == ["undo", "cut", "copy", "paste", "selectAll", "back", "forward", "reload", "print", "pdf", "source", "inspect"],
      f"on a field the menu offers the field's choices, got {keys('field-menu')}")
check(title("replaced") == "typed:z", f"Select all from the menu takes effect (typing then replaces the words), got {title('replaced')!r}")
check(title("composed") == "typed:z日本", f"words composed with an input method reach the field, got {title('composed')!r}")
check(title("dropped") == "dropped:dropped words|", f"words dropped on the page reach it, got {title('dropped')!r}")
check(title("dropped-file") == "dropped:|notes.txt", f"a file dropped on the page reaches it as a file, got {title('dropped-file')!r}")
check(keys("picture-menu") == ["openPicture", "copyPicture", "back", "forward", "reload", "print", "pdf", "source", "inspect"], f"a picture's menu offers the picture, got {keys('picture-menu')}")
pick = facts("select-menu")
check(pick.get("open") is True and [i.get("name") for i in pick.get("items", [])] == ["One", "Two", "Three"] and pick.get("at") == 0,
      f"a press on a drop-down list opens the window's own menu with its options, the keys on the first, got {pick.get('items')} at {pick.get('at')}")
check(title("picked") == "picked:Two" and facts("select-closed").get("open") is False, f"the menu takes a choice from the keyboard and the page gets it, got {title('picked')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
       and "mime_util_xdg.cc" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the Browser page's own menu is the window's, a link, Back, Select all and a picture's choices work from it, an input method's words and a drop reach the page, and a drop-down list opens the window's menu and takes a choice")
PYEOF
