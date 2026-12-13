pragma Singleton
import QtQuick

// What the Browser panel puts in every page so a drop-down list (a `<select>`) is drawn by the app's own menu.
//
// Why: in Qt 6.11 the browser's own pop-up for a drop-down list does not appear, or closes at once, on a Wayland
// window (Fedora bugs 2404424 and 2483236, QTBUG-142823 and QTBUG-147154). So the page's list is never allowed to
// open. A script in the page's own frames (`watcher`) catches the press or the key that would open it, keeps the
// browser from opening it, and tells the panel what the list holds and where it is. The panel opens the menu
// (see BrowserPage.qml), and what is chosen is put into the page by `finish`.
//
// Both run in an isolated world of the browser (Qt's application world): the page's own scripts cannot read them,
// change them or call them. The page's own scripts can print to the console, so the way the watcher tells the panel
// is a console message that starts with a random token made for each Browser panel; the panel takes a message for its
// own only with that token on it, and the page never learns the token.
//
// Not done: a list inside a frame from another origin is left to the browser (the watcher cannot see where the frame
// stands in the top page), so it still opens the browser's own pop-up there.
QtObject {
    // What every message of the watcher starts with.
    function lead(token) {
        return "ectoshell-select " + token + " "
    }
    // The mark the watcher sets on the list it asked for and `finish` finds again.
    readonly property string mark: "data-ectoshell-waiting"

    // The script for a panel's pages: injected as the document is created, in every frame.
    function watcher(token) {
        return source.replace("%%TOKEN%%", token).replace("%%MARK%%", mark)
    }
    // The script that puts a choice into the page: `index` is the option's number in its list, or -1 for the list
    // being closed with nothing chosen, and `serial` the number the watcher gave the list it asked for (a list
    // asked for since is not the one this is about, and is left alone). It finds the list that is marked with it in
    // the page or in a frame of its own origin, clears the mark, sets the choice (and tells the page as a person's choice does: `input`, then `change`, both
    // bubbling, and only when the choice is another one) and gives the list the keyboard.
    function finish(index, serial) {
        return "(" + finishSource + ")(" + Number(index) + ", " + JSON.stringify(String(serial)) + ")"
    }

    readonly property string finishSource: `function (index, serial) {
  var mark = "%%MARK%%";
  function find(win, depth) {
    var found = win.document.querySelector("select[" + mark + "=" + JSON.stringify(serial) + "]");
    if (found) return found;
    if (depth > 8) return null;
    var frames = win.document.querySelectorAll("iframe, frame");
    for (var i = 0; i < frames.length; i++) {
      var inner = null;
      try { inner = frames[i].contentWindow; inner.document; } catch (e) { continue; }
      if (!inner) continue;
      found = find(inner, depth + 1);
      if (found) return found;
    }
    return null;
  }
  var list = find(window, 0);
  if (!list) return false;
  list.removeAttribute(mark);
  var view = list.ownerDocument.defaultView;
  if (index >= 0 && index < list.options.length && !list.options[index].disabled && list.selectedIndex !== index) {
    list.selectedIndex = index;
    list.dispatchEvent(new view.Event("input", { bubbles: true }));
    list.dispatchEvent(new view.Event("change", { bubbles: true }));
  }
  list.focus({ preventScroll: true });
  return true;
}`.replace("%%MARK%%", mark)

    readonly property string source: `(function () {
  var lead = "ectoshell-select %%TOKEN%% ";
  var mark = "%%MARK%%";
  // A list that opens as a drop-down: not a box of rows, not switched off, and not one the page draws itself.
  function drops(el) {
    if (!el || el.localName !== "select" || el.multiple || el.size > 1 || el.disabled) return false;
    try { return getComputedStyle(el).appearance !== "base-select"; } catch (e) { return true; }
  }
  // Where this frame's top left is in the top page's viewport, or null in a frame from another origin.
  function corner() {
    var x = 0, y = 0, win = window;
    while (win !== win.top) {
      var frame = null;
      try { frame = win.frameElement; } catch (e) { return null; }
      if (!frame) return null;
      var box = frame.getBoundingClientRect();
      var style = frame.ownerDocument.defaultView.getComputedStyle(frame);
      x += box.left + frame.clientLeft + (parseFloat(style.paddingLeft) || 0);
      y += box.top + frame.clientTop + (parseFloat(style.paddingTop) || 0);
      win = win.parent;
    }
    return { x: x, y: y };
  }
  // The options in order, an optgroup's label as a heading before its own options.
  function listed(list) {
    var rows = [];
    function option(o, inset, off) {
      if (!o.hidden) rows.push({ i: o.index, label: o.label, off: o.disabled || off, inset: inset });
    }
    for (var c = list.firstElementChild; c; c = c.nextElementSibling) {
      if (c.localName === "option") {
        option(c, false, false);
      } else if (c.localName === "optgroup" && !c.hidden) {
        rows.push({ heading: c.label });
        for (var o = c.firstElementChild; o; o = o.nextElementSibling)
          if (o.localName === "option") option(o, true, c.disabled);
      }
    }
    return rows;
  }
  // Tell the panel about a list. False when it is left to the browser.
  function ask(list) {
    var at = corner();
    if (!at) return false;
    var rows = listed(list);
    if (!rows.some(function (r) { return r.heading === undefined; })) return false;
    var old = document.querySelectorAll("[" + mark + "]");
    for (var i = 0; i < old.length; i++) old[i].removeAttribute(mark);
    var serial = String(Math.random()).slice(2) + String(Math.random()).slice(2);
    list.setAttribute(mark, serial);
    list.focus({ preventScroll: true });
    var box = list.getBoundingClientRect();
    console.log(lead + JSON.stringify({ serial: serial, x: at.x + box.left, y: at.y + box.top, w: box.width, h: box.height, selected: list.selectedIndex, options: rows }));
    return true;
  }
  window.addEventListener("mousedown", function (e) {
    if (!e.isTrusted || e.button !== 0) return;
    var list = e.target && e.target.closest ? e.target.closest("select") : null;
    if (drops(list) && ask(list)) e.preventDefault();
  }, true);
  window.addEventListener("keydown", function (e) {
    if (!e.isTrusted || e.ctrlKey || e.metaKey || e.shiftKey) return;
    var list = document.activeElement;
    if (!drops(list)) return;
    var opens = e.altKey ? (e.key === "ArrowDown" || e.key === "ArrowUp") : (e.key === " " || e.key === "Enter" || e.key === "F4");
    if (!opens) return;
    if (e.repeat && list.hasAttribute(mark)) e.preventDefault();
    else if (!e.repeat && ask(list)) e.preventDefault();
  }, true);
})();`
}
