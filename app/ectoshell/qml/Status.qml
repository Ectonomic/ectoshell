pragma Singleton
import QtQuick

// How a session's state looks wherever it is named: the mock's STATUS table. Claude Code's state (working, waiting,
// done, failed) has its own icon, word and color; a session with Claude Code idle, or with none in front, is
// quiet, and is called by what it is.
QtObject {
    // The look of a status: {icon, word, color, spin}. `status` is the word Claude Code's state is kept under (none,
    // idle, working, waiting, done, failed).
    function look(status) {
        switch (status) {
        case "working": return { icon: "loader-circle", word: "Working", color: Theme.info, spin: true }
        case "waiting": return { icon: "hand", word: "Waiting on you", color: Theme.attention, spin: false }
        case "done": return { icon: "check", word: "Done", color: Theme.success, spin: false }
        case "failed": return { icon: "triangle-alert", word: "Failed", color: Theme.error, spin: false }
        case "idle": return { icon: "moon", word: "Idle", color: Theme.fgSubtle, spin: false }
        default: return { icon: "terminal", word: "Shell", color: Theme.fgSubtle, spin: false }
        }
    }
    // The model a session's Claude Code is running and its effort, as the writing box's foot and the hover card name the two:
    // "Opus 5.5 · high effort"; "" while Claude Code has given no name.
    function model(claude) {
        return claude.model === "" ? "" : claude.model + (claude.effort !== "" ? " \u00b7 " + claude.effort + " effort" : "")
    }
    // A length of time as the rail writes it: 9s, 2m, 1h.
    function short(ms) {
        var seconds = Math.max(0, Math.floor(ms / 1000))
        if (seconds < 60) return seconds + "s"
        if (seconds < 3600) return Math.floor(seconds / 60) + "m"
        return Math.floor(seconds / 3600) + "h"
    }
    // A length of time as a short sentence part: "9 seconds", "1 minute", "2 hours" (the hover card's "for 2 minutes").
    function long(ms) {
        var seconds = Math.max(0, Math.floor(ms / 1000))
        var n = seconds < 60 ? seconds : (seconds < 3600 ? Math.floor(seconds / 60) : Math.floor(seconds / 3600))
        var unit = seconds < 60 ? "second" : (seconds < 3600 ? "minute" : "hour")
        return n + " " + unit + (n === 1 ? "" : "s")
    }
    // How long ago, as the search lists a command: "9s ago", "4m ago", "2h ago", "3d ago".
    function ago(ms) {
        var seconds = Math.max(0, Math.floor(ms / 1000))
        if (seconds < 60) return seconds + "s ago"
        if (seconds < 3600) return Math.floor(seconds / 60) + "m ago"
        if (seconds < 86400) return Math.floor(seconds / 3600) + "h ago"
        return Math.floor(seconds / 86400) + "d ago"
    }
}
