<p align="center">
  <img src="design/mark/ectoshell-app.svg" width="96" alt="">
</p>

<h1 align="center">Ectoshell</h1>

<p align="center"><b>Your Claude Code session, all in one place.</b></p>

<p align="center">
  <img src="assets/readme/hero.gif" alt="Claude Code running in Ectoshell: a prompt typed into the writing box, Claude's request to edit a file answered from a card in the writing box, and the edit shown in the Changes panel">
</p>

Ectoshell is a terminal built to enrich your Claude Code CLI sessions and keep your project decision making in one
place. Everything a Claude Code session opens, shows, changes and asks stays in one window beside the conversation,
so you approve, redirect and review the work without leaving the terminal. Your computer's CPU, GPU and memory
readings and your Claude plan's limits are in the same window. Never go searching outside your terminal again for
media from the project your session is working on.

Ectoshell runs the Claude Code already installed on your computer, on Linux. Ectoshell contains no AI model and
connects to no cloud service.

**Get Ectoshell:** download the [latest release](https://github.com/ectonomic/ectoshell/releases/latest), unpack the
download and run `./install.sh`. Ectoshell then appears in your application menu. See [Install](#install) and
[Requirements](#requirements).

> **Status:** an early release, used every day on KDE Plasma 6 on Wayland. Other desktops are not tested yet.
> See [Known limits](#known-limits).

## Contents

- [What Ectoshell does](#what-ectoshell-does)
- [How Ectoshell works with Claude Code](#how-ectoshell-works-with-claude-code)
- [Keys](#keys)
- [Settings](#settings)
- [Requirements](#requirements)
- [Build from source](#build-from-source)
- [Install](#install)
- [How the code is laid out](#how-the-code-is-laid-out)
- [Tests and checks](#tests-and-checks)
- [Known limits](#known-limits)
- [License](#license)

## What Ectoshell does

### Claude's questions become cards

When Claude Code asks permission to run a command, edit a file or follow a plan, Ectoshell shows the question as a
card in the writing box, the text box where you type to Claude. The card replaces Claude Code's
text menu. The top of the card shows the command or the file edit, with the exact lines the edit would change, before
the file is touched. Under the question, the card leaves room to type what Claude should do instead.

A question can be answered from three more places. The Shells list, down the left side of the window, marks every
shell that has a question waiting. The shell's row in the Shells list carries Allow and Deny buttons, and so does the
hover card, the card that opens when the pointer rests on the row. When the Ectoshell window is behind another window, a desktop
notification carries the same two buttons. The first answer given is the answer Claude Code receives.

While another window is in front, the desktop also marks the Ectoshell window when Claude asks a question, finishes a turn or
fails a turn in any shell of the window. In KDE the mark lights the window's entry in the taskbar. The mark goes out when you go to
the Ectoshell window, and the Ectoshell window never comes forward by itself.

Two safeguards keep every answer deliberate. A command too long to show in full on a Shells list row or a hover card
gets a "Review in the shell" button in place of Allow and Deny, and the shell's writing box then shows the full
command. A desktop notification for a command that long carries no answer buttons. The Enter key answers no question
for one second after your last keystroke, so a question that appears while you are typing is never approved by
accident.

### A browser Claude can drive

<p align="center">
  <img src="assets/readme/browser.gif" alt="Claude opening a web page in the Browser panel, pressing the Order button on the page and filling in the order form, with Claude's pointer shown on the page">
</p>

Ask Claude to check a web page and the page opens in the Browser panel, beside the terminal in the same Ectoshell
window, not in a browser window on another desktop. The Browser panel is a real browser, built on Qt WebEngine. With
the [Playwright MCP server](https://github.com/microsoft/playwright-mcp) installed, Claude reads the page, presses
buttons and fills in forms, and a pointer drawn on the page shows where each of Claude's presses lands. You can use
the same page yourself: type an address, follow links, search the page, zoom, print, download files or open the web
inspector.

The Browser panel has tabs. A link that asks for a new tab opens one, and so does a page's source. Claude can read and
control every tab open in the session's Browser, including a tab you opened and a site you are signed in to: Claude
lists the tabs, picks one, opens new tabs and closes tabs. The tab Claude picks comes to the front, so you see the page
Claude is working on. Claude cannot reach the tabs of another session, the charts or the web inspector.

### Pictures and video in the terminal

<p align="center">
  <img src="assets/readme/media.gif" alt="Claude showing a picture and a video: thumbnails appear in the terminal under the tool call, and the Media panel opens beside the terminal">
</p>

When Claude shows you a screenshot or a video, a thumbnail appears in the terminal under the tool call that showed the
file, the way the Claude app shows a picture in a chat. Click the thumbnail and the Media panel opens beside the
terminal. In the Media panel you can zoom, fit the picture to the panel, drag, rotate, compare two pictures side by
side, step through a video one frame at a time, or watch the video full screen. A film strip in the Media panel keeps
every picture and video the session has shown.

Thumbnails need Claude Code's classic mode (`/tui default`). In full-screen mode, a picture or a video opens in the Media
panel with no thumbnail in the terminal.

### Charts from numbers

<p align="center">
  <img src="assets/readme/chart.gif" alt="Claude drawing a line chart of sales in the Chart panel, with the chart's rows in an editable table under the chart">
</p>

Hand Claude a spreadsheet and ask what the numbers say. Claude's answer comes back as a chart in the Chart panel,
drawn from a [Vega-Lite](https://vega.github.io/vega-lite/) description, with the chart's data in a table underneath.
Change any cell in the table and the chart redraws. Save the finished chart as a picture.

### Subagents in the open

<p align="center">
  <img src="assets/readme/agents.gif" alt="Two subagents listed under the session that started the subagents, and the work of one subagent shown in place of the terminal">
</p>

When Claude starts subagents, the Shells list shows each subagent under the session that started the subagent,
labeled with the assigned job. Click a subagent to read that subagent's instructions, every tool call and the final
report in place of the terminal, while the parent session keeps working.

### Every file Claude edits

The Changes panel keeps every file Claude edits, with the lines before and after each edit, for the current turn or
for the whole session. A dot on the Changes tab signals a new edit without pulling you away from the panel you are
reading.

### Commands as blocks, and every running process

<p align="center">
  <img src="assets/readme/shell.gif" alt="A plain shell in Ectoshell: commands as blocks, a failed command tinted red and labeled with the exit code, and a web server listed in the Processes panel">
</p>

In a plain shell, Ectoshell groups each command and the command's output into one block. The block of a failed
command is tinted red and labeled with the exit code. Every block has buttons to copy the output and to run the
command again. Blocks work in bash, zsh and fish 4 or later.

The Processes panel lists every command the session started, whether Claude or you started the command. Each entry
shows whether the command is running or finished, the run time, the exit status, and the last lines of output from a
failed command. Each running command has a Stop button beside the full command line, so one click stops the right
command.

### A writing box that behaves like a text field

Claude Code's own prompt is a line in a terminal: the mouse does nothing in the prompt, one Ctrl+C clears the prompt,
and a stray arrow key swaps your words for an older prompt. Ectoshell replaces that line with a real text field, the
writing box. Click to place the cursor, drag to select, and paste text or pictures. An unsent draft stays with the
shell the draft was written in. Drag files from Dolphin or any file manager onto a shell to add the files. With Claude Code in front,
a picture is attached to your words, the same as a pasted picture, and any other file (a PDF, code, a folder) is added
with Claude Code's `@`, so Claude reads the file along with your message. At a shell's prompt each file is added by name,
quoted so the shell reads each name as one word. A program that has the whole screen, such as vim or less, gets the names
pasted the way Konsole pastes a dropped file. Claude Code's slash commands and file suggestions open as a menu on the writing box.
The foot of the writing box names the Claude model in use and the model's effort, and follows `/model` and `/effort`.
For a shell that is not in front, the hover card names the model.

The writing box works in both of Claude Code's display modes: the classic mode, and the full-screen mode, where most new
installations of Claude Code start. In full-screen mode Claude Code scrolls the conversation, so the mouse wheel,
Page Up, Page Down, Ctrl+Home and Ctrl+End go from the writing box to Claude Code. A drag with the mouse selects text
inside Claude Code, and Claude Code needs `wl-copy`, `xclip` or `xsel` installed to copy that text. To select and copy
without those programs, hold Shift while dragging, then press Ctrl+Shift+C. To change modes, type `/tui default` or
`/tui fullscreen`.

In a plain shell, the writing box is the command line. The writing box shows your shell prompt, suggests commands
from your own history in gray text (Tab accepts the suggestion), searches history with Ctrl+R and keeps the shell's
Tab completion working.

### Pointing things out to Claude

The pointer button in the Browser (in every tab), Media and Chart panels lets you click the exact thing you mean and
write a note.
Claude receives your note together with the element on the web page, the spot in the picture, the moment in the video
or the bar in the chart, in the same session Claude is already working in.

### The rest of the window

- **Shells.** One Ectoshell window holds several shells, listed down the left side of the window, and each shell is a
  separate session. Ctrl+Shift+T opens a new shell. Ctrl+PgUp and Ctrl+PgDown, or Shift+Left and Shift+Right, switch
  between shells, as in Konsole.
- **Session status.** Each shell's row in the Shells list says whether Claude is working, waiting for your answer or
  finished, and names the task Claude is working on. Resting the pointer on a row opens a card with the full task
  list, the amount of context used and the number of commits not yet pushed.
- **The session bar.** A bar above the terminal shows the working folder, the git branch, the number of commits not
  yet pushed, the amount of context used, and whether Claude Code's Remote Control is connected.
- **Usage.** The Usage panel shows your Claude plan's limits: the share of each limit used, the time each limit
  resets, and a graph of the week's usage by model.
- **Hardware.** The bottom of the Shells list shows the CPU and RAM in use, plus the GPU and VRAM in use on NVIDIA and
  AMD graphics cards.
- **Messages between sessions.** When one Claude Code session sends a message to another session, the message appears
  on the row of the shell that received the message.
- **Search.** Ctrl+Shift+P searches for a shell, a command a shell ran, or a panel.
- **Light and dark.** The Ectoshell window follows the desktop's color scheme.

## How Ectoshell works with Claude Code

Ectoshell is built with Qt on [libghostty](https://ghostty.org), the terminal engine of the Ghostty terminal.
Ectoshell contains no AI model and connects to no cloud service. Everything Ectoshell shows comes from Claude Code,
through the six connections listed below. While the Usage panel is open, Ectoshell also runs `claude -p /usage` on a
timer, at the interval chosen in Settings, to read your plan's limits.

Ectoshell changes nothing in your own Claude Code settings, and Claude Code started outside Ectoshell behaves exactly
as before.

1. **A launcher named `claude`.** The launcher sits ahead of the real Claude Code on the `PATH` of every Ectoshell
   terminal. When you type `claude`, the launcher finds the real Claude Code later on `PATH` and starts the real
   Claude Code with `--settings` and `--mcp-config` pointing at two files that Ectoshell wrote for that terminal, in a
   private folder. The launcher passes on every flag you type.
2. **Hooks.** The settings file adds HTTP hooks for Claude Code's events (`UserPromptSubmit`, `PreToolUse`,
   `PostToolUse`, `PostToolUseFailure`, `PermissionRequest`, `Notification`, `Stop`, `StopFailure`, `TaskCreated`,
   `TaskCompleted`, `SubagentStart`, `SubagentStop`, `Elicitation` and `SessionEnd`). Each hook posts to a listener
   inside Ectoshell on 127.0.0.1. Every terminal posts to a separate address and carries a token given only to
   terminals that Ectoshell started. A permission request that waits for your answer receives the answer through the
   same hook.
3. **Status line.** A small helper program, `ectoshell-statusline`, supplies Claude Code's status line and passes the
   model name, the effort and the amount of context used to the Ectoshell window.
4. **An MCP server inside Ectoshell.** The MCP server gives Claude four tools, served on 127.0.0.1:

   | Tool | What the tool does |
   |---|---|
   | `panel_show` | Brings one of the session's panels to the front: processes, changes, browser, media, chart or usage. |
   | `media_show` | Shows a picture or a video file in the terminal and the Media panel. |
   | `chart_show` | Draws a Vega-Lite chart in the Chart panel, with the chart's rows in a table. |
   | `browser_open` | Opens a web page in the first tab of the Browser panel. |

5. **Browser tools.** When `playwright-mcp` is on `PATH`, the MCP configuration file also lists the Playwright MCP
   server under the name `ectoshell-browser`. A relay connects Playwright to the Browser tabs of the same session and
   to no other page. When Claude opens, picks or closes a tab, the relay has the Ectoshell window do so. The relay reaches the Browser panel through the DevTools port of the panel's Chromium engine, on
   127.0.0.1 (see [Known limits](#known-limits)).
6. **Claude Code's screen and transcripts.** Ectoshell reads Claude Code's slash command list, Claude Code's menus and
   the Remote Control indicator from the terminal screen, and reads each subagent's work from the transcript file
   Claude Code keeps for the session.

## Keys

| Keys | What the keys do |
|---|---|
| Enter / Shift+Enter | Send the message / start a new line in the writing box |
| Tab | Accept the gray history suggestion, or run the shell's Tab completion |
| Ctrl+R | Search the command history |
| Ctrl+Up / Ctrl+Down | Step back and forward through the command history |
| Ctrl+Shift+P | Search shells, commands and panels |
| Ctrl+Shift+T | Open a new shell |
| Ctrl+PgUp / Ctrl+PgDown | Switch to the previous or the next shell |
| Shift+Left / Shift+Right | Switch to the previous or the next shell, from the terminal or an empty writing box |
| Ctrl+Shift+W | Close the current shell |
| F6 / Shift+F6 | Move keyboard focus to the next or the previous part of the window (title bar, Shells list, shell, panels). While a program is running in the terminal, F6 goes to that program and Ctrl+F6 moves the focus |
| Ctrl+click | Open a link from the terminal in the Browser panel (a plain click opens nothing) |
| Ctrl+Shift+C / Ctrl+Shift+V | Copy from the terminal / paste into the terminal |
| Esc | Return keyboard focus to the shell from a control reached with Tab or F6 |

While the keyboard is in the Browser panel (the page, the address field or the find bar), the Browser panel uses the
keys Chrome and Firefox share. In a shell, every one of these keys still goes to the shell.

| Keys | What the keys do in the Browser panel |
|---|---|
| Ctrl+T | Open a new tab, with the keyboard in the new tab's address field |
| Ctrl+W / Ctrl+F4 | Close the tab. Closing the first tab works like the first tab's close button |
| Ctrl+Shift+T | Reopen the last tab closed since Ectoshell started |
| Ctrl+Tab / Ctrl+Shift+Tab, Ctrl+PgDown / Ctrl+PgUp | Go to the next or the previous Browser tab |
| Ctrl+1 to Ctrl+8 / Ctrl+9, or Alt+1 to Alt+8 / Alt+9 | Go to that Browser tab / the last Browser tab |
| Ctrl+Shift+PgUp / Ctrl+Shift+PgDown | Move the tab one place left or right |
| Ctrl+L, Alt+D, F6 | Go to the address field with the whole address selected. F6 in the address field moves on to the next part of the window |
| Enter / Ctrl+Enter / Alt+Enter in the address field | Go to the address / add www. and .com to a bare name / open the address in a new tab |
| F5, Ctrl+R / Shift+F5, Ctrl+Shift+R | Reload / reload without the cache |
| Alt+Left / Alt+Right | Go back / go forward |
| Esc | Stop a page that is loading |
| Ctrl+F, then F3 or Ctrl+G | Find on the page, then go to the next match (with Shift, the previous match) |
| Ctrl+plus / Ctrl+minus / Ctrl+0 | Zoom in / zoom out / reset the zoom |
| Ctrl+P | Print |
| Ctrl+S | Save the page as one file (MHTML) in the Downloads folder |
| Ctrl+U | Show the page source in a new tab |
| F12 / Ctrl+Shift+I | Open the web inspector |
| F11 | Show the first Browser tab full screen, or leave full screen |
| Space / Shift+Space, PgDown / PgUp, Home / End | Scroll the page |
| Ctrl+click or middle-click on a link / Ctrl+Shift+click | Open the link in a tab behind the current tab / in a tab that comes forward |
| Middle-click on a tab | Close the tab |

A page that handles a key keeps the key, as in Chrome, except Ctrl+T, Ctrl+W, Ctrl+F4, Ctrl+Shift+T and the keys for
the next and the previous tab: the Browser panel always takes those keys first. While the keyboard is in the Browser
panel, Ctrl+Shift+T, Ctrl+PgUp and Ctrl+PgDown work on Browser tabs instead of shells. KDE Plasma keeps Ctrl+F4 for
switching to the fourth desktop unless that shortcut is changed, so on Plasma Ctrl+W closes the tab.

## Settings

The gear button at the top of the Shells list opens Settings:

- **PC resources.** Chooses which hardware readings appear in the Shells list.
- **Notices.** Turns the desktop notification for a shell that is waiting for your answer on or off. The mark on the
  window stays on either way.
- **Shortcut protection.** Ctrl+C copies the selected text and never discards a draft. In the writing box, Ctrl+C
  and Ctrl+D reach the running program only when pressed twice.
- **Up and Down in the writing box.** Chooses whether the Up and Down keys move the cursor between lines or step
  through the history, as in a shell.
- **Shell.** Turns command blocks on or off, and chooses between your own shell prompt and Ectoshell's prompt.
- **Session limits.** Turns the Usage panel on or off, and sets how often the Usage panel reads your plan's limits.

## Requirements

- **Linux** with **KDE Plasma 6 on Wayland**, the desktop Ectoshell is developed and tested on.
- **Qt 6** (developed and tested with Qt 6.11; older Qt 6 versions are untested): Qt Quick, Qt Network, Qt DBus, Qt
  Multimedia and Qt WebEngine, Qt SVG for the window's icon, and **KF6 WindowSystem**.
- **Claude Code** on `PATH`, signed in.
- `notify-send` (libnotify), for the desktop notification when a shell is waiting for your answer.
- Optional: **`playwright-mcp`** on `PATH` (`npm install -g @playwright/mcp`), so Claude can control the Browser
  panel.

Building Ectoshell from source also needs:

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

# 1. Fetch the signed libghostty-vt source release, check both signatures and build the library into vendor/prefix.
tools/build-libghostty.sh

# 2. Build Ectoshell and the status line helper.
cd app
cargo build --release -p ectoshell -p ecto-claude

# 3. Run Ectoshell.
target/release/ectoshell
```

If the build reports that libclang cannot be found, set `LIBCLANG_PATH` to the folder that holds `libclang.so`
(`/usr/lib64` on Fedora, `/usr/lib/llvm-*/lib` on Debian and Ubuntu).

## Install

The [releases page](https://github.com/ectonomic/ectoshell/releases) holds a ready-built package for x86_64 Linux.
The package uses the Qt 6 and KDE libraries already installed on your computer (see [Requirements](#requirements)):

```sh
tar -xzf ectoshell-*-linux-x86_64.tar.gz
cd ectoshell-*-linux-x86_64
./install.sh                          # installs into ~/.local for your user account; no root needed
```

Ectoshell then appears in the application menu. `./install.sh --uninstall`, run from the same folder, removes exactly
the files that `install.sh` installed.

To build the package yourself, run `tools/package.sh`. The script builds Ectoshell for use on other computers and
stages the package in `dist/`: the two programs with the build computer's paths removed, the menu entry, the icon, the
license of every bundled part, and `install.sh`. The script then checks the package and installs the package into an
empty home folder, the way a new user would.

```sh
tools/fetch_inspector.sh              # run once: fetches the web inspector files for the package (uses dnf, so Fedora only for now)
tools/package.sh
cd dist/ectoshell-*-linux-*
./install.sh                          # installs into ~/.local for your user account; no root needed
sudo ./install.sh PREFIX=/usr/local   # installs for every user of the computer
./install.sh --uninstall              # removes exactly the installed files
```

## How the code is laid out

```
app/
  crates/
    ecto-term      the terminal: the pseudo-terminal, libghostty, command blocks, links, the position of the shell prompt
    ecto-session   the state of a session: the foreground program, the working folder, git status, the commands the session runs
    ecto-machine   CPU, memory and GPU readings, and the folder listing for the file chooser
    ecto-claude    the listener that receives Claude Code's hooks, the MCP server, the status line helper
    ecto-cdp       the relay between Playwright and the Browser panel
    ecto-peers     discovery and messaging between the Ectoshell windows of one user
  ectoshell/       the window: QML, plus C++ where Qt has no Rust binding (terminal drawing, video still pictures)
  checks/          checks that run the real Ectoshell window
tools/             scripts that build libghostty, package and install Ectoshell, and record the pictures in this README
design/mark/       the Ectoshell logo
```

The crates under `app/crates/` contain no Qt code. In every crate, `tests/boundary.rs` reads the crate's real
dependency tree and fails when the tree contains any window toolkit. The window is written in Rust and QML, joined
through [CXX-Qt](https://github.com/KDAB/cxx-qt).

## Tests and checks

```sh
cd app
cargo test --workspace                 # unit tests for the crates; no window opens
bash checks/blocks.sh                  # one check that runs the real window
for c in checks/*.sh; do bash "$c"; done   # every check
```

The checks in `app/checks/` run the real Ectoshell program with the window hidden. A test driver
(`app/ectoshell/qml/TestDriver.qml`) sends real key and pointer events and reads back what the window drew. The checks
use a separate home folder with separate settings, history and caches. (`maximize_real.sh` is the only check that
shows a window, and that window opens inside a virtual KWin session the check starts.) No check touches your speakers,
clipboard, shell history or Claude Code account, and no check opens a print dialog. Where a check needs Claude Code, a
stand-in program posts the same hook events, so the checks run without Claude Code. Some checks need extra tools:
ffmpeg (the video checks), openssl (`column.sh`), Node 22 (`panel_input.sh`), `playwright-mcp`
(`browser_drive.sh`, `browser_tabs.sh`, `file_chooser_claude.sh`), and `kwin_wayland` with `dbus-run-session` (`maximize_real.sh`).

The pictures in this README are recorded with the same test driver, running the real Claude Code in a made-up
project: `tools/readme/all.sh`.

## Known limits

- Ectoshell is developed and tested on KDE Plasma 6 on Wayland only. Other desktops may work but are untested.
- In Qt 6.11 on Wayland, Qt WebEngine's pop-up for drop-down lists does not appear, so Ectoshell draws a replacement
  menu for drop-down lists.
- **The Browser panel's DevTools port has no password.** The Browser panel's Chromium engine accepts DevTools commands
  on a port on 127.0.0.1, and Playwright controls the Browser panel through that port. Chromium refuses web pages that
  try to use the port, but any program running on the same computer can connect to the port and control the pages in
  the Browser panel. On a computer that other people use, do not sign in to websites in the Browser panel.
- **Claude sees what you are signed in to.** With `playwright-mcp` installed, Claude can read and act in every tab of the
  session's Browser as you, on every site you are signed in to there. Close a tab you do not want Claude to reach.
- Playwright's MCP server refuses to control a `file://` page unless the server is started with
  `--allow-unrestricted-file-access`. Ectoshell keeps that default. To let Claude use a local page, serve the page
  over http (`python3 -m http.server`).
- Claude Code's `SessionStart` hook runs only command hooks, so Ectoshell first sees a session at the session's first
  prompt.
- The pointer button is not yet available in the Changes panel.
- Ectoshell does not show which virtual desktop a session's window is on, because Wayland does not tell a program
  where the program's windows are.

## License

Ectoshell is released under the [MIT License](LICENSE).

Ectoshell includes or uses the parts below, each under a separate license. The package built by `tools/package.sh`
carries every license text in the `licenses` folder, and `licenses/THIRD-PARTY.md` lists every part.

- [libghostty-vt](https://ghostty.org) (MIT), built from Ghostty's signed source release, with the libraries that
  libghostty-vt links in: Highway (Apache 2.0 or BSD 3-Clause), simdutf and Wuffs (Apache 2.0 or MIT), uucode (MIT and Unicode 3.0) and
  translate_c (MIT)
- [Geist and Geist Mono](https://vercel.com/font) (SIL Open Font License 1.1, `app/ectoshell/fonts/OFL.txt`)
- [Vega and Vega-Lite](https://vega.github.io/) (BSD 3-Clause, `app/ectoshell/chart/vendor/`)
- [Lucide](https://lucide.dev) icons (ISC, `packaging/licenses/LICENSE-lucide`)
- Chromium's DevTools front end, for the web inspector, in the installed package only (BSD 3-Clause; some included
  parts under MIT, Apache 2.0 and MPL 2.0)
- Rust crates, each under the license of that crate
- Qt (LGPL 3) and KDE Frameworks (LGPL), linked from your system, not bundled

Claude and Claude Code are products of Anthropic. Ectoshell is an independent project and is not made by or
affiliated with Anthropic.
