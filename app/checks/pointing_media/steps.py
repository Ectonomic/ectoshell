# Writes the steps of the pointing check for the Media and Chart panels (pointing_media.sh runs it). The driver's
# steps are listed at the top of app/ectoshell/qml/TestDriver.qml. Usage: steps.py <work folder> <stand-in claude> <client>
import json, sys
work, standin, client = sys.argv[1:4]
out = []
def step(**s): out.append(s)

# Where the pictures are pointed at, as shares of the picture's own frame, each with a turn and a zoom. The place
# is where Qt draws that share of the picture (the panel asks Qt's own transform), so a fault in the pointing's own
# turning, zooming or dragging shows as the wrong share in the words.
# The shares sit in the middle of a pixel of the 1000 by 600 picture, so the pixel named does not depend on rounding.
PICTURE = [
    # (name, turns, zoom, drag, [u, v], note)
    ("fit", 0, 0, None, [0.6205, 0.40083], "The label is cut off here."),
    ("quarter", 1, 2, [300, 600], [0.4005, 0.55083], "This edge is soft."),
    ("half", 2, 0, None, [0.8005, 0.30083], ""),
    ("three", 3, 0, None, [0.1505, 0.85083], "Crop here."),
]
# The video, 320 by 180: the same.
VIDEO = ([0.3016, 0.7028], "Hold on this frame half a second longer.")
step(wait=2000)
step(draft=f"python3 -I {client}"); step(send=True)
step(waitFor="CLIENT over", timeout=40000); step(wait=800)
step(showPanel="media", wait=800)
# With a plain shell in the terminal there is nobody to point things out to.
step(media={"pointing": True}, wait=200)
step(mediaPointFacts=f"{work}/nobody-media.json")
step(showPanel="chart", wait=2500)
step(chart={"pointing": True}, wait=200)
step(chartFacts=f"{work}/nobody-chart.json")
step(draft=f"{standin} {work}/heard.txt"); step(send=True)
step(waitFor="stand-in claude is up", timeout=8000); step(wait=1500)

step(showPanel="media", wait=800)
step(media={"pointing": True}, wait=300)
step(mediaPointFacts=f"{work}/media-on.json")
for name, turns, zoom, drag, spot, note in PICTURE:
    step(media={"turns": turns, "zoom": zoom}, wait=700)
    if drag: step(media={"drag": drag}, wait=500)
    step(mediaPress=spot, wait=900)
    step(mediaPointFacts=f"{work}/{name}.json")
    step(grab=f"{work}/media-{name}.png")
    if name == "quarter":
        # The mark stays on its spot of the picture when the picture is dragged.
        step(media={"drag": [320, 620]}, wait=700)
        step(mediaPointFacts=f"{work}/quarter-dragged.json")
    step(media={"note": note}, wait=600)
    step(mediaPointFacts=f"{work}/{name}-sent.json")
    if name == "fit":
        step(grab=f"{work}/media-fit-sent.png")
# A press beside the picture marks nothing, and lets go of what was marked.
step(media={"turns": 0, "zoom": 0}, wait=600)
step(mediaPress=[0.5, 0.5], wait=700)
step(mediaPress=[60, 8, "stage"], wait=700)
step(mediaPointFacts=f"{work}/beside.json")
# Escape lets go of the mark, and then of pointing.
step(mediaPress=[0.2, 0.2], wait=700)
step(media={"escape": True}, wait=300)
step(mediaPointFacts=f"{work}/escape-1.json")
step(media={"escape": True}, wait=300)
step(mediaPointFacts=f"{work}/escape-2.json")
step(media={"pointing": True}, wait=300)
# Another picture or video lets go of the mark.
step(mediaPress=[0.2, 0.2], wait=700)
step(media={"at": 0}, wait=1500)
step(mediaPointFacts=f"{work}/other.json")
# A video: paused at 1.5 seconds, pointed at, with its moment.
step(media={"seek": 1500}, wait=800)
step(mediaPress=VIDEO[0], wait=900)
step(mediaPointFacts=f"{work}/video.json")
step(grab=f"{work}/media-video.png")
step(media={"note": VIDEO[1]}, wait=600)
step(mediaPointFacts=f"{work}/video-sent.json")
step(media={"at": 1, "pointing": False}, wait=600)

# The chart: a bar is pointed at, a press on nothing marks nothing.
step(showPanel="chart", wait=1500)
step(chart={"pointing": True}, wait=300)
step(chart={"listMarks": True}, wait=800)
step(chartFacts=f"{work}/chart-on.json")
step(chart={"pressMark": [4, 0.5, 0.5]}, wait=1200)
step(chartFacts=f"{work}/chart-bar.json")
step(grab=f"{work}/chart-pointed.png")
step(chart={"note": "What landed this week?"}, wait=700)
step(chartFacts=f"{work}/chart-sent.json")
step(grab=f"{work}/chart-sent.png")
step(chart={"pressMark": [1, 0.5, 0.5]}, wait=1000)
step(chartFacts=f"{work}/chart-second.json")
step(chart={"note": ""}, wait=600)
step(chart={"pressMark": [0, 0.5, -3]}, wait=1000)
step(chartFacts=f"{work}/chart-empty.json")
step(chart={"pressMark": [4, 0.5, 1, 14]}, wait=1000)
step(chartFacts=f"{work}/chart-axis.json")
step(chart={"pressMark": [2, 0.5, 0.5]}, wait=1000)
step(chart={"escape": True}, wait=400)
step(chartFacts=f"{work}/chart-escape-1.json")
step(chart={"escape": True}, wait=500)
step(chartFacts=f"{work}/chart-escape-2.json")
step(chart={"pointing": True}, wait=300)
step(chart={"pressMark": [3, 0.5, 0.5]}, wait=1000)
step(chart={"another": True}, wait=2500)
step(chartFacts=f"{work}/chart-another.json")

# With Claude Code gone from the terminal, pointing is switched off and not offered.
step(media={"pointing": True}, wait=200)
step(chart={"pointing": True}, wait=200)
step(text="\u0004", wait=3500)
step(mediaPointFacts=f"{work}/gone-media.json")
step(chartFacts=f"{work}/gone-chart.json")
step(quit=True)
open(f"{work}/scenarios.json", "w").write(json.dumps({"picture": PICTURE, "video": VIDEO}))
print(json.dumps(out, indent=1))
