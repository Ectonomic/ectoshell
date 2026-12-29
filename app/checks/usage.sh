#!/usr/bin/env bash
# Check: the Usage panel. The plan's limits have a panel of their own in the column, with a graph: a bar for each
# day split by model, the line of what is used ending on the plan's own percent, and when the limit would run out
# at this pace. The rail carries no limit readings. The limits come from a stand-in for Claude Code, and the days
# from a folder of records the check writes in Claude Code's own form, dated from the time the check runs at;
# nothing of the person's is read, and their settings are not touched. Shows no window and uses no Claude Code.
# Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
# The records, and the words for the resets: a week that began 32 hours before this hour, and five hours that
# began three hours before it.
python3 -I - "$work" "$here/usage/steps.json" <<'PYEOF'
import json, sys, time, pathlib
work = pathlib.Path(sys.argv[1])
now = time.time()
hour = int(now // 3600) * 3600
week_start = hour - 32 * 3600
week_end, session_end = week_start + 7 * 86400, hour + 2 * 3600
def clock(at):
    t = time.localtime(at)
    return f"{(t.tm_hour % 12) or 12}{'' if t.tm_min == 0 else ':%02d' % t.tm_min}{'am' if t.tm_hour < 12 else 'pm'}"
months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
end = time.localtime(week_end)
# Claude Code 2.1.358 gives the year of a reset ("Jan 3, 2027, 10pm"); earlier ones gave none. The check uses the year.
(work / "env").write_text(f"USAGE_WEEK_RESETS='{months[end.tm_mon - 1]} {end.tm_mday}, {end.tm_year}, {clock(week_end)}'\nUSAGE_SESSION_RESETS='{clock(session_end)}'\n")
def reply(n, model, at, dollars, per_million):
    stamp = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(at))
    return json.dumps({"parentUuid": "p", "type": "assistant", "uuid": f"u{n}", "requestId": f"req_{n}", "timestamp": stamp,
                       "message": {"id": f"msg_{n}", "model": model, "role": "assistant", "content": [{"type": "text", "text": "words"}],
                                   "usage": {"input_tokens": 0, "output_tokens": round(dollars / per_million * 1e6), "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0}}})
FABLE, OPUS, SONNET, OLD = ("claude-fable-5-2", 40), ("claude-opus-5-5", 20), ("claude-sonnet-5-5", 10), ("claude-opus-4-7", 25)
# The first day of the week, hours apart; then the last three hours, which are also the five-hour limit's.
lines = [reply(1, *FABLE[:1], week_start + 2 * 3600, 14.9, FABLE[1]), reply(2, *OPUS[:1], week_start + 9 * 3600, 6.5, OPUS[1]),
         reply(3, *SONNET[:1], week_start + 15 * 3600, 2.4, SONNET[1]),
         reply(4, *FABLE[:1], hour - 2 * 3600 + 600, 3.8, FABLE[1]), reply(5, *OPUS[:1], hour - 3600 + 600, 3.3, OPUS[1]),
         reply(6, *SONNET[:1], hour - 3600 + 1200, 0.1, SONNET[1])]
session = work / "records" / "-home-someone" / "1111.jsonl"
session.parent.mkdir(parents=True)
# Each reply is written three times, as Claude Code writes one for each of its parts.
session.write_text("".join(line + "\n" for line in lines for _ in range(3)))
# A subagent's record: a model too light to take a color of its own. And use from before the week began, which
# belongs to no bar.
sub = work / "records" / "-home-someone" / "1111" / "subagents" / "agent-a1.jsonl"
sub.parent.mkdir(parents=True)
sub.write_text(reply(7, *OLD[:1], week_start + 3 * 3600, 0.05, OLD[1]) + "\n" + reply(8, *FABLE[:1], week_start - 2 * 3600, 30.0, FABLE[1]) + "\n")
steps = pathlib.Path(sys.argv[2]).read_text().replace("CLOCK", str(int(now * 1000))).replace("OUT", str(work))
(work / "steps.json").write_text(steps)
(work / "times.json").write_text(json.dumps({"now": now, "hour": hour, "weekStart": week_start, "weekEnd": week_end, "sessionEnd": session_end}))
PYEOF
. "$work/env"
(cd "$work" && USAGE_WEEK_RESETS="$USAGE_WEEK_RESETS" USAGE_SESSION_RESETS="$USAGE_SESSION_RESETS" ECTO_LIMITS_PROGRAM="$here/usage/limits" \
   ECTO_USAGE_RECORDS="$work/records" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, time, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def near(a, b, by=0.15): return a is not None and abs(a - b) <= by
times = facts("times")
day = lambda at: time.strftime("%A", time.localtime(at))

before = facts("before")
check(before.get("tab") is False and before.get("limits") == [], f"the app starts with no Usage tab, and reads no limits while none is open, got tab {before.get('tab')} {before.get('limits')}")
opened = facts("opened")
check(opened.get("tab") is True and opened.get("limits") == [["5 hour", 41], ["Week", 31], ["Fable", 47]], f"added by the person, the Usage tab shows each limit Claude Code reports, got tab {opened.get('tab')} {opened.get('limits')}")
check(before.get("rail") == {"resources": before.get("rail", {}).get("resources")}, f"the rail carries the machine's readings and no limits, got {before.get('rail')}")
check(before.get("models") is None and before.get("watched") is False, f"the records are not read while no Usage panel shows, got {before.get('models')}")

week = facts("week")
check(week.get("watched") is True and week.get("models") is not None, "the records are read once the Usage panel shows")
check((week.get("picked"), week.get("percent"), week.get("caption")) == ("Week", 31, "of the week used"), f"the week reads 31 percent of the week used, got {(week.get('picked'), week.get('percent'), week.get('caption'))}")
check(str(week.get("when", "")).startswith(f"Resets {day(times['weekEnd'])}, "), f"it says the day it resets, got {week.get('when')!r}")
elapsed = times["now"] - times["weekStart"]
gone = f"{round(elapsed / 604800 * 100)}% of the week gone"
check(week.get("gone") == gone, f"a week that began 32 hours before this hour is {gone}, got {week.get('gone')!r}")
# When the limit runs out at the pace so far, counted from the minute the check runs at.
early = lambda percent: f"{(604800 - elapsed * 100 / percent) / 86400:.1f} days before the reset"
bars = week.get("bars") or []
check(week.get("graph") is True and week.get("slots") == 7 and len(bars) == 7 and week.get("headings") == ["The week so far", "By day"], f"the week is drawn as the week so far and seven days, got {week.get('slots')} {week.get('headings')}")
if len(bars) == 7:
    first = [(p["name"], p["share"]) for p in bars[0]["parts"]]
    check([n for n, _ in first] == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5"] and all(near(s, w) for (_, s), w in zip(first, (14.9, 6.5, 2.4))),
          f"the first day is split by model, each named from its id, in shares of the limit, got {first}")
    check(near(bars[0]["total"], 23.8) and near(bars[1]["total"], 7.2), f"a reply written three times is counted once: the days come to 23.8 and 7.2 percent, got {bars[0]['total']} and {bars[1]['total']}")
    check(near(sum(b["total"] for b in bars), 31.0), f"the days add up to the plan's own percent, and use from before the week is in none of them, got {sum(b['total'] for b in bars)}")
    check(bars[1]["label"] == "Today" and bars[1]["now"] is True and all(not b["parts"] for b in bars[2:]), f"the second day is today and the days to come are empty, got {[b['label'] for b in bars]}")
    colors = [p["color"] for p in bars[0]["parts"]]
    check(len(set(colors)) == 3, f"each model has a color of its own, got {colors}")
    # The models are shades of one green: each is mostly green, and from the base of the bar up (the dearest
    # model first) each is a fainter shade than the one under it on the dark panel.
    rgb = [tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in colors]
    light = [0.2126 * r + 0.7152 * g + 0.0722 * b for r, g, b in rgb]
    check(all(g > r and g > 2 * b for r, g, b in rgb), f"the models are shades of green, got {colors}")
    check(all(a - b >= 25 for a, b in zip(light, light[1:])), f"the dearest model is the strongest shade and each after it is clearly fainter, got {colors}")
    check(all(p["name"] != "Opus 4.7" for b in bars for p in b["parts"]) and "Opus 4.7" not in (week.get("legend") or []), "a model too light for a color of its own is not listed by name")
box = week.get("graphBox") or [0, 0, 1, 1]
ends = week.get("lineEnds") or [None, None, None]
check(near(ends[0], 31.0) and week.get("endLabel") == "31%", f"the line of what is used ends on the plan's own figure, got {ends[0]} labeled {week.get('endLabel')!r}")
check(8 <= week.get("linePoints", 0) <= 40, f"the line is drawn through a point for every two hours of the week so far, not every step of the records, got {week.get('linePoints')}")
if len(bars) == 7:
    tallest = max(p["height"] for p in bars[0]["parts"])
    check(sum(p["height"] for p in bars[0]["parts"]) >= 55 and tallest > max([p["height"] for p in bars[1]["parts"]] or [0]), f"the tallest day fills the days' graph and the others follow it, got {[p['height'] for b in bars[:2] for p in b['parts']]}")
check(ends[1] is not None and abs(ends[1] - (box[0] + box[2] * elapsed / 604800)) <= 2, f"and it ends where the week has got to, got x {ends[1]} of a graph from {box[0]} that is {box[2]} wide")
check(week.get("legend") == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5"], f"the legend names the models drawn, got {week.get('legend')}")
check(week.get("paceHot") is True and "100% by " in week.get("pace", "") and week.get("pace", "").endswith(early(31)), f"31 percent in the week so far runs out {early(31)}, got {week.get('pace')!r}")
check(week.get("read") == "Read just now", f"it says when the limits were read, got {week.get('read')!r}")

tip = (facts("hover").get("tip") or {})
check(tip.get("title", "").startswith(day(times["weekStart"] + 43200) + ", ") and tip.get("title", "").endswith("24% of the week"), f"resting on a day names it with its share, got {tip.get('title')!r}")
check(tip.get("rows") == [["Fable 5.2", "15%"], ["Opus 5.5", "6.5%"], ["Sonnet 5.5", "2.4%"]] and tip.get("inside") is True, f"and lists each model's share, inside the graph, got {tip.get('rows')} inside {tip.get('inside')}")
for name, frame in (("at first", week), ("with the pointer on a day", facts("hover"))):
    ink = frame.get("ink") or {}
    check(ink.get("pace", 0) >= 10 and ink.get("used", 0) >= 20, f"the dashed pace and the line of what is used are in the picture {name}, got {ink} lit pixels")
check(facts("hover-last").get("tip") is None, "a day that has not begun shows nothing under the pointer")

fable = facts("fable")
fbars = fable.get("bars") or [{}] * 7
check((fable.get("percent"), fable.get("caption")) == (47, "of Fable's week used"), f"Fable's limit reads 47 percent of Fable's week, got {(fable.get('percent'), fable.get('caption'))}")
check(fable.get("legend") == ["Fable 5.2"] and near(fbars[0].get("total"), 37.4) and near(fbars[1].get("total"), 9.6), f"its days count Fable's use alone, scaled to its own percent, got {fable.get('legend')} {fbars[0].get('total')} {fbars[1].get('total')}")
check(bars and fbars[0].get("parts") and fbars[0]["parts"][0]["color"] == bars[0]["parts"][0]["color"], "a model keeps its color from one limit to the next")
check(((facts("fable-hover").get("tip") or {}).get("title") or "").endswith("37% of Fable's week"), f"a day under Fable's limit is a share of Fable's week, got {(facts('fable-hover').get('tip') or {}).get('title')!r}")
check(fable.get("pace", "").endswith(early(47)), f"47 percent in the week so far runs out {early(47)}, got {fable.get('pace')!r}")

five = facts("five")
vbars = five.get("bars") or []
drawn = [b for b in vbars if b["parts"]]
check((five.get("percent"), five.get("caption"), five.get("slots"), five.get("heading")) == (41, "of the 5 hours used", 10, "By half hour"), f"a five-hour limit is drawn in ten half hours, got {(five.get('percent'), five.get('caption'), five.get('slots'), five.get('heading'))}")
check(len(drawn) == 2 and near(sum(b["total"] for b in vbars), 41.0), f"with the last three hours' use in two of them, adding up to its own percent, got {[b['total'] for b in vbars]}")
check(sum(1 for b in vbars if b["label"] == "Now") == 1 and five.get("when", "").startswith("Resets at "), f"the half hour it is now is marked, and the reset is a time of day, got {[b['label'] for b in vbars]} {five.get('when')!r}")

narrow = facts("narrow")
ntip = narrow.get("tip")
check(narrow.get("width", 999) <= 361 and narrow.get("legendsInside") is True and narrow.get("graph") is True, f"at the column's least width both graphs' legends stay inside the panel, got width {narrow.get('width')} inside {narrow.get('legendsInside')}")
check(all(b["x"] >= 0 and b["x"] + b["width"] <= narrow.get("width", 0) for b in narrow.get("bars") or []), "and every bar stays inside the panel")

closed = facts("closed")
check(closed.get("tab") is False and closed.get("offeredInSearch") == ["usage"] and closed.get("panel") != "usage", f"closed, the tab goes and the search offers it back, got tab {closed.get('tab')} search {closed.get('offeredInSearch')}")
off = facts("off")
check(off.get("tab") is False and off.get("offeredInSearch") == [] and off.get("limits") == [], f"with the limits switched off in the settings there is no Usage panel to open, got {off.get('tab')} {off.get('offeredInSearch')} {off.get('limits')}")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
failures = [f for f in failures if f]
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the plan's limits have a Usage panel in the column and none of the rail; its graph draws each day by model from Claude Code's own records, counted once and scaled to the plan's percent, with the line of what is used, the pace, a five-hour limit in half hours, and a way back after it is closed")
PYEOF
