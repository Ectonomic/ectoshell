<p align="center">
  <img src="design/mark/ectoshell-app.svg" width="96" alt="">
</p>

<h1 align="center">Ectoshell</h1>

<p align="center"><b>The terminal where Claude Code shows its work.</b></p>

<p align="center">
  <img src="assets/readme/hero.gif" alt="Claude Code running in Ectoshell: a prompt typed into the writing box, Claude's request to edit a file answered from a card in the box, and the edit shown in the Changes panel">
</p>

Type `claude` the way you always do. When Claude wants to run a command or edit a file, the question arrives as a
card in the box you write in, with the exact lines it would change on top. The page it is testing opens in a browser
beside the terminal, and you watch it press the buttons. The screenshot it took, the chart it drew, the files it
edited and the subagents it sent off each land in a panel next to the conversation, where you can read them, check
them and keep going.

Ectoshell is a terminal for Linux, built with Qt on [libghostty](https://ghostty.org), Ghostty's terminal engine. It
has no AI of its own and calls no cloud service. Everything it shows comes from Claude Code itself: its documented
hooks and status line, an MCP server inside the app, what Claude Code draws in the terminal, and the session records
Claude Code keeps on your machine. While the Usage panel is open, it runs `claude -p /usage` now and then to read
your plan's limits. Your own Claude Code settings are left exactly as they are.

**Get it:** download the [latest release](https://github.com/ectonomic/ectoshell/releases/latest), unpack it and run
`./install.sh`. Ectoshell is then in your application menu. See [Install](#install) and
[Requirements](#requirements).

> **Status:** early, and used every day on KDE Plasma 6 on Wayland. Other desktops are not tested yet.
> See [Known limits](#known-limits).

## Contents

- [What it does](#what-it-does)
- [How it works with Claude Code](#how-it-works-with-claude-code)
- [Keys](#keys)
- [Settings](#settings)
- [Requirements](#requirements)
- [Build from source](#build-from-source)
- [Install](#install)
- [How the code is laid out](#how-the-code-is-laid-out)
- [Tests and checks](#tests-and-checks)
- [Known limits](#known-limits)
- [License](#license)

## What it does

### Claude's questions become cards

When Claude Code asks to run a command, edit a file or follow a plan, Ectoshell draws the question as a card in the
writing box, in place of Claude Code's text menu. The command or the change sits on top, an edit shows the exact lines
before the file is touched, and there is room underneath to tell Claude what to do instead.

You can answer from wherever you are. A shell that is waiting says so on its row in the Shells list and on its hover
card, and when the window is behind another, the desktop shows a notice with Allow and Deny. Whichever answer arrives first is the one that counts.
Two guards keep every answer deliberate: a command too long to read whole on a row or a card offers Review in place of
Allow, and Enter answers nothing for a second after you were typing, so a question that appears mid-sentence is never
approved by accident.

### A browser Claude can drive

<p align="center">
  <img src="assets/readme/browser.gif" alt="Claude opening a page in the Browser panel, pressing its Order button and filling in the order form, with its pointer shown on the page">
</p>

Ask Claude to check a page and it opens in the Browser panel: a real browser (Qt WebEngine) in the session's own
column, not a window on some other desktop. With the [Playwright MCP server](https://github.com/microsoft/playwright-mcp)
installed, Claude reads the page, presses its buttons and fills in its forms, and a pointer on the page shows where
each press lands. The page is yours too: type an address, follow links, find, zoom, print, download or open the web
inspector.

### Pictures and video in the terminal

<p align="center">
  <img src="assets/readme/media.gif" alt="Claude showing a picture and a video: thumbnails appear in the terminal under the tool call, and the Media panel opens beside it">
</p>

When Claude shows you a screenshot or a video, a thumbnail appears in the terminal under the line that showed it, the
way the Claude app shows one in a chat. Press it and the Media panel opens: zoom, fit, drag, rotate, compare two side
by side, step a video one frame at a time, or watch it full screen. A film strip keeps everything the session has
shown.

### Charts from numbers

<p align="center">
  <img src="assets/readme/chart.gif" alt="Claude drawing a line chart of sales in the Chart panel, with the rows as an editable table under it">
</p>

Hand Claude a spreadsheet and ask what it says. The answer comes back as a chart in the Chart panel, drawn from a
[Vega-Lite](https://vega.github.io/vega-lite/) description, with its rows in a table underneath. Change any cell and
the chart redraws; save it as a picture once it is right.

### Subagents in the open

<p align="center">
  <img src="assets/readme/agents.gif" alt="Two subagents listed under their session, and one subagent's work shown in the main column">
</p>

When Claude sends subagents off to work, each one is listed under its session with the job it was given. Choose one
and the main column follows it: what it was asked, every tool it ran and what it reported back, while the session
carries on.

### Every change, as it happens

The Changes panel keeps every file Claude edits, with the lines before and after, for this turn or the whole session.
A dot on its tab says something new arrived, without pulling you away from the panel you are reading.

### Commands as blocks, and what is running

<p align="center">
  <img src="assets/readme/shell.gif" alt="A plain shell in Ectoshell: commands as blocks, a failed one tinted red with its exit code, and a web server listed in the Processes panel">
</p>

In a plain shell, each command and its output is a block. A failed one is tinted red with its exit code, and any block
can copy its output or run again. Blocks work in bash, zsh and fish 4 or later.

The Processes panel lists every command the session started, Claude's and yours: running or finished, how long each
took, how it ended, and a failed one's last lines. Stopping one takes a single press, with the whole command in front
of you.

### A writing box that behaves like a text field

Claude Code's own prompt is a line in a terminal: the mouse does nothing in it, one Ctrl+C clears it, and a stray
arrow key swaps your words for an older prompt. Ectoshell puts a real text field in its place. Click to place the
cursor, drag to select, paste words or pictures, and a draft waits with its shell until you send it. Claude Code's
slash commands and file suggestions open as the box's own menu.

In a plain shell the same box is the command line. It carries your prompt, suggests from your own history in gray
(Tab takes it), searches history with Ctrl+R, and keeps Tab completion working.

### Pointing

The pointer button in the Browser, Media and Chart panels lets you press on the thing you mean and write a note.
Claude receives the element on the page, the spot in the picture, the moment in the video or the bar in the chart,
with your words, in the session it is already working in.

### Around the session

- **Shells.** A window holds several shells, listed down the left, each its own session. Ctrl+Shift+T opens one, and
  Ctrl+PgUp and Ctrl+PgDown, or Shift+Left and Shift+Right, move between them, as in Konsole.
- **Status at a glance.** Each shell's row says whether Claude is working, waiting on you or done, and the task it is
  on. Its hover card has the whole task list, the context in use and the commits waiting for push.
- **The session bar.** Over the terminal: the folder, the git branch, the commits waiting for push, how much of the
  context is used, and whether Claude Code's Remote Control is connected.
- **Usage.** A panel with your plan's limits: how much is used, when each resets, and a graph of the week by model.
- **The machine.** CPU and RAM in use at the bottom of the Shells list, and GPU and VRAM on NVIDIA and AMD cards.
- **Messages between sessions.** When one session writes to another, the message shows on the receiving shell's row.
- **Search.** Ctrl+Shift+P finds a shell, a command it ran, or a panel.
- **Light and dark.** The window follows the desktop's color scheme.

## How it works with Claude Code

Ectoshell changes nothing in your own Claude Code settings, and Claude Code outside Ectoshell is untouched.

1. **A small `claude` program goes first on the terminal's `PATH`.** When you type `claude`, it finds the real
   Claude Code further down `PATH` and starts it with `--settings` and `--mcp-config` pointing at two files Ectoshell
   wrote for that terminal, in a private folder. Every flag you type is passed on.
2. **Hooks.** The settings file adds HTTP hooks for Claude Code's own events (`UserPromptSubmit`, `PreToolUse`,
   `PostToolUse`, `PostToolUseFailure`, `PermissionRequest`, `Notification`, `Stop`, `StopFailure`, `TaskCreated`,
   `TaskCompleted`, `SubagentStart`, `SubagentStop`, `Elicitation` and `SessionEnd`). They post to a listener inside
   Ectoshell on 127.0.0.1, each terminal to its own address, with a token only Ectoshell's own terminals are given.
   A request that waits on you is answered through the same hook.
3. **Status line.** A small helper, `ectoshell-statusline`, gives Claude Code its status line and passes the model and
   the context in use to the window.
4. **An MCP server inside the app.** Claude gets four tools from it, served on 127.0.0.1:

   | Tool | What it does |
   |---|---|
   | `panel_show` | Brings one of the session's panels to the front: processes, changes, browser, media, chart or usage. |
   | `media_show` | Shows a picture or a video file in the terminal and the Media panel. |
   | `chart_show` | Draws a Vega-Lite chart in the Chart panel, with its rows as a table. |
   | `browser_open` | Opens a page in the Browser panel. |

5. **The browser's tools.** When `playwright-mcp` is on `PATH`, the MCP file also lists it as `ectoshell-browser`,
   connected through a relay to this session's Browser panel and no other page. The relay reaches the panel through
   the DevTools port of the Browser panel's Chromium, on 127.0.0.1 (see [Known limits](#known-limits)).
6. **What Claude Code draws.** Its slash command list, its own menus and its Remote Control mark are read from the
   terminal's screen, and a subagent's work from the transcript Claude Code keeps beside the session.

## Keys

| Keys | What they do |
|---|---|
| Enter / Shift+Enter | Send / a new line in the writing box |
| Tab | Take the gray suggestion, or complete in the shell |
| Ctrl+R | Search the command history |
| Ctrl+Up / Ctrl+Down | Walk the command history |
| Ctrl+Shift+P | Search shells, commands and panels |
| Ctrl+Shift+T | A new shell |
| Ctrl+PgUp / Ctrl+PgDown | The previous and the next shell |
| Shift+Left / Shift+Right | The previous and the next shell, from the terminal or an empty writing box |
| Ctrl+Shift+W | Close the shell showing |
| F6 / Shift+F6 | The next and the previous region (title bar, Shells list, shell, column); Ctrl+F6 while a program has the terminal |
| Ctrl+click | Open a link from the terminal in the Browser panel (a plain click opens nothing) |
| Ctrl+Shift+C / Ctrl+Shift+V | The terminal's copy and paste |
| Esc | Back to the shell, from a control reached with Tab or F6 |

In the Browser panel these work as in a browser: F5 and Ctrl+R, Alt+Left and Alt+Right, Ctrl+F, Ctrl+plus, Ctrl+minus
and Ctrl+0, Ctrl+P, Ctrl+U, and F12 or Ctrl+Shift+I.

## Settings

The gear at the top of the Shells list opens the settings:

- **PC resources.** Which readings show in the Shells list.
- **Notices.** Whether the desktop is told when a shell waits on you.
- **Shortcut protection.** Ctrl+C copies what is selected and never throws a draft away. In the writing box, Ctrl+C
  and Ctrl+D reach the program only when pressed twice.
- **Up and Down in the writing box.** Move the cursor, or walk the history as a shell does.
- **Shell.** Show commands as blocks, and keep your own prompt or use Ectoshell's.
- **Session limits.** Whether the Usage panel is offered, and how often it reads.

## Requirements

- **Linux**, with **KDE Plasma 6 on Wayland**, the desktop it is made and tested on.
- **Qt 6** (made and tested with Qt 6.11; older Qt 6 versions are untested): Qt Quick, Qt Network, Qt DBus, Qt
  Multimedia and Qt WebEngine, Qt SVG for the window's icon, and **KF6 WindowSystem**.
- **Claude Code** on `PATH`, signed in.
- `notify-send` (libnotify), for the desktop notices when a shell waits on you.
- Optional: **`playwright-mcp`** on `PATH` (`npm install -g @playwright/mcp`), so Claude can drive the Browser panel.

To build:

- **Rust** (stable) and Cargo.
- **Zig 0.17**, to build libghostty-vt, from [ziglang.org/download](https://ziglang.org/download/).
- **clang** (`libclang`), a C++ compiler, `pkg-config`, curl, and Python 3 with the `cryptography` package.

On Fedora:

```sh
sudo dnf install qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtmultimedia-devel kf6-kwindowsystem-devel \
  qt6-qtwebengine qt6-qtwebengine-devtools qt6-qtsvg libnotify clang-devel gcc-c++ python3-cryptography curl
```

## Build from source

```sh
git clone https://github.com/ectonomic/ectoshell.git
cd ectoshell

# 1. libghostty-vt: fetches the signed source release, checks both signatures, builds it into vendor/prefix.
tools/build-libghostty.sh

# 2. The app, and the status line helper beside it.
cd app
cargo build --release -p ectoshell -p ecto-claude

# 3. Run it.
target/release/ectoshell
```

If the build says it cannot find libclang, set `LIBCLANG_PATH` to the folder that holds `libclang.so`
(`/usr/lib64` on Fedora, `/usr/lib/llvm-*/lib` on Debian and Ubuntu).

## Install

The [releases](https://github.com/ectonomic/ectoshell/releases) hold a ready-built package for x86_64 Linux. It
uses the Qt 6 and KDE libraries already on the machine (see [Requirements](#requirements)):

```sh
tar -xzf ectoshell-*-linux-x86_64.tar.gz
cd ectoshell-*-linux-x86_64
./install.sh                          # into ~/.local, for you alone, no root needed
```

Ectoshell is then in the application menu. `./install.sh --uninstall` from the same folder removes exactly what
was installed.

To build the package yourself, `tools/package.sh` builds Ectoshell for other machines and stages it in `dist/`: the two programs with the build
machine's paths taken out, the menu entry, the icon, the licenses of everything inside, and `install.sh`. Then it
checks the result and installs it into an empty home folder, as a stranger would.

```sh
tools/fetch_inspector.sh              # once: the web inspector the package carries (uses dnf, so Fedora for now)
tools/package.sh
cd dist/ectoshell-*-linux-*
./install.sh                          # into ~/.local, for you alone, no root needed
sudo ./install.sh PREFIX=/usr/local   # for everyone on the machine
./install.sh --uninstall              # removes exactly what was installed
```

## How the code is laid out

```
app/
  crates/
    ecto-term      the terminal: the pseudo-terminal and libghostty, blocks, links, the prompt's place
    ecto-session   what a session is doing: the program in front, its folder, git, the commands it runs
    ecto-machine   the machine's readings, and the file chooser's listing
    ecto-claude    the listener Claude Code's hooks post to, the MCP server, the status line helper
    ecto-cdp       the relay between Playwright and the Browser panel
    ecto-peers     how the windows of one user find each other and pass messages
  ectoshell/       the window: QML, with C++ where Qt has no Rust binding (drawing the terminal, video stills)
  checks/          checks that drive the real window
tools/             building libghostty, packaging, installing, and recording this README's pictures
design/mark/       the app's mark
```

The crates under `app/crates/` know nothing about Qt. Each one's `tests/boundary.rs` reads its real dependency tree and
fails on any window toolkit. The window is Rust and QML through [CXX-Qt](https://github.com/KDAB/cxx-qt).

## Tests and checks

```sh
cd app
cargo test --workspace          # the crates, with no window
bash checks/blocks.sh           # one check of the real window
for c in checks/*.sh; do bash "$c"; done
```

The checks in `app/checks/` run the real app with its window hidden, through a test driver
(`app/ectoshell/qml/TestDriver.qml`) that sends real key and pointer events and reads back what the window drew.
They use a home folder, settings, history and caches of their own. (`maximize_real.sh` is the one that shows a
window, inside a virtual KWin session it starts for itself.) None of them touches your speakers, clipboard,
history or Claude Code account, and none opens a print dialog. Where Claude Code is needed, a stand-in posts its
hooks' events, so the checks run without it. Some checks need more: ffmpeg (video), openssl (`column.sh`), Node 22
(`panel_input.sh`), `playwright-mcp` (`browser_drive.sh`), and `kwin_wayland` with `dbus-run-session`
(`maximize_real.sh`).

The pictures in this README are recorded the same way, with the real Claude Code in a made-up project:
`tools/readme/all.sh`.

## Known limits

- Made and tested on KDE Plasma 6 on Wayland only. Other desktops may work, untested.
- Qt WebEngine's own pop-up for drop-down lists does not appear on Wayland in Qt 6.11, so Ectoshell draws its own
  menu for them.
- **The Browser panel's DevTools port has no password.** Its Chromium answers DevTools commands on a port on
  127.0.0.1, which is how Playwright drives the panel. Chromium refuses web pages that try to use it, but any program
  running on the same machine can connect to it and drive the panel's pages. Do not use the Browser panel for sites
  you are signed in to on a machine other people use.
- Playwright's MCP server will not drive a `file://` page unless it is started with `--allow-unrestricted-file-access`.
  Ectoshell leaves that default alone: serve a local page over http (`python3 -m http.server`) for Claude to use it.
- Claude Code's `SessionStart` hook only runs command hooks, so a session is first seen at its first prompt.
- The pointer cannot yet be used in the Changes panel.
- Which desktop a session's window is on is not shown, as Wayland does not tell a program where its windows are.

## License

Ectoshell is under the [MIT License](LICENSE).

It includes or uses these parts, each under its own license. The package `tools/package.sh` makes carries every
license text in its `licenses` folder, with a list of every part in `licenses/THIRD-PARTY.md`.

- [libghostty-vt](https://ghostty.org) (MIT), built from Ghostty's signed source release, with the libraries it links
  in: Highway (Apache 2.0 or BSD 3-Clause), simdutf and Wuffs (Apache 2.0 or MIT), uucode (MIT and Unicode 3.0) and
  translate_c (MIT)
- [Geist and Geist Mono](https://vercel.com/font) (SIL Open Font License 1.1, `app/ectoshell/fonts/OFL.txt`)
- [Vega and Vega-Lite](https://vega.github.io/) (BSD 3-Clause, `app/ectoshell/chart/vendor/`)
- [Lucide](https://lucide.dev) icons (ISC, `packaging/licenses/LICENSE-lucide`)
- Chromium's DevTools front end, for the web inspector, in the installed package only (BSD 3-Clause; parts inside
  it under MIT, Apache 2.0 and MPL 2.0)
- Rust crates, each under its own license
- Qt (LGPL 3) and KDE Frameworks (LGPL), linked from your system, not bundled

Claude and Claude Code are products of Anthropic. Ectoshell is an independent project and is not made by or
affiliated with Anthropic.
