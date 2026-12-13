// Reads what the test page saw, over the panel's DevTools port, and checks it. Needs Node 22 or later.
const port = process.argv[2];
const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
const ws = new WebSocket(list.find(t => t.type === 'page').webSocketDebuggerUrl);
await new Promise(r => ws.addEventListener('open', r, { once: true }));
let id = 0; const waiting = new Map();
ws.addEventListener('message', e => { const m = JSON.parse(e.data); if (m.id && waiting.has(m.id)) { waiting.get(m.id)(m); waiting.delete(m.id); } });
const ev = (expression) => new Promise(r => { const i = ++id; waiting.set(i, m => r(m.result?.result?.value)); ws.send(JSON.stringify({ id: i, method: 'Runtime.evaluate', params: { expression } })); setTimeout(() => r(null), 4000); });
const seen = JSON.parse(await ev("JSON.stringify({log: __log, selection: getSelection().toString(), scrollY: Math.round(scrollY), tall: document.documentElement.scrollHeight, shown: innerHeight})"));
ws.close();

const failures = [];
const check = (ok, what) => { if (!ok) failures.push(what); };
const downs = seen.log.filter(l => l.startsWith('down '));
// The page lies 40 pixels below the panel's top (the browser's toolbar), so panel y 76 is page y 36.
check(downs.slice(0, 3).every(l => l === 'down 80,36 b1 d1'),
      'three separate presses must each be a single click at 80,36, got ' + JSON.stringify(downs.slice(0, 3)));
const drag = seen.log.slice(seen.log.indexOf('down 26,36 b1 d1'));
const dragMoves = drag.filter(l => l.startsWith('move ') && l.includes(' b1 ')).slice(0, 3);
check(JSON.stringify(dragMoves) === JSON.stringify(['move 50,36 b1 d0', 'move 80,36 b1 d0', 'move 110,36 b1 d0']),
      'a drag must reach the page at the places it was made, got ' + JSON.stringify(dragMoves));
check(seen.selection === 'alpha beta ', 'the drag must select "alpha beta ", got ' + JSON.stringify(seen.selection));
// A scroll bar as tall as the page's view moves the page by its own height over the view's, for each pixel dragged.
const expected = Math.round(200 * seen.tall / seen.shown);
check(Math.abs(seen.scrollY - expected) <= expected * 0.08, 'dragging the scroll bar 200 pixels must move the page about ' + expected + ' (a page ' + seen.tall + ' tall in a view ' + seen.shown + ' tall), got ' + seen.scrollY);
if (failures.length) { console.log('FAILED\n - ' + failures.join('\n - ')); process.exit(1); }
console.log('ok: single presses stay single, a drag lands where it was made, the scroll bar drags (page moved ' + seen.scrollY + ')');
