pragma Singleton
import QtQuick

// The app's small wordings, kept in one place so every panel says a count and a length of time the same way.
QtObject {
    // "1 file", "2 files".
    // How long a command took, short: "0.4s", "12s", "2m 5s", "1h 3m".
    function took(ms) {
        var s = ms / 1000
        if (s < 10) return (Math.round(s * 10) / 10).toFixed(1) + "s"
        if (s < 60) return Math.round(s) + "s"
        if (s < 3600) return Math.floor(s / 60) + "m " + Math.round(s % 60) + "s"
        return Math.floor(s / 3600) + "h " + Math.round((s % 3600) / 60) + "m"
    }
    function count(n, word) { return n + " " + word + (n === 1 ? "" : "s") }
    // How long, in the largest whole unit: "9 seconds", "33 minutes", "2 hours".
    function span(ms) {
        var s = Math.max(0, Math.round(ms / 1000))
        if (s < 60) return count(s, "second")
        if (s < 3600) return count(Math.floor(s / 60), "minute")
        if (s < 86400) return count(Math.floor(s / 3600), "hour")
        return count(Math.floor(s / 86400), "day")
    }
    // The time of day: "10 PM", "9:30 AM".
    function clock(date) {
        var hour = date.getHours(), minute = date.getMinutes()
        return (hour % 12 === 0 ? 12 : hour % 12) + (minute > 0 ? ":" + (minute < 10 ? "0" : "") + minute : "") + (hour < 12 ? " AM" : " PM")
    }
    // How long is left, in its two largest units: "5 days 16 hours", "2 hours 5 minutes", "12 minutes".
    function left(ms) {
        var minutes = Math.max(0, Math.round(ms / 60000))
        var days = Math.floor(minutes / 1440), hours = Math.floor(minutes % 1440 / 60)
        if (days > 0)
            return count(days, "day") + (hours > 0 ? " " + count(hours, "hour") : "")
        if (hours > 0)
            return count(hours, "hour") + (minutes % 60 > 0 ? " " + count(minutes % 60, "minute") : "")
        return count(minutes, "minute")
    }
    // The moment Claude Code's words for a reset name ("Nov 22, 10pm (America/New_York)", "3pm"), in milliseconds
    // since 1970, read as this machine's own time; 0 for words that are not a time. The words may carry no year
    // ("Nov 22, 10pm"; Claude Code 2.1.358 gives one, "Jan 3, 2027, 10pm", when the reset falls in another year),
    // and a time alone no day: with no year the moment is the one nearest ahead of `nowMs`.
    function moment(words, nowMs) {
        var text = String(words || "").replace(/\(.*?\)/g, "").trim()
        var m = /^(?:([A-Za-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?(?:,? (\d{4}))?(?:,| at|, at)? )?(\d{1,2})(?::(\d{2}))? ?([ap])\.?m\.?$/i.exec(text)
        if (!m)
            return 0
        var hour = parseInt(m[4]) % 12 + (m[6].toLowerCase() === "p" ? 12 : 0)
        var minute = m[5] ? parseInt(m[5]) : 0
        var now = new Date(nowMs)
        if (!m[1]) {
            var today = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour, minute).getTime()
            // A reading can be a little old, so a time just gone is still today's.
            return today < nowMs - 3600000 ? new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, hour, minute).getTime() : today
        }
        var month = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].indexOf(m[1].slice(0, 3).toLowerCase())
        if (month < 0)
            return 0
        if (m[3])
            return new Date(parseInt(m[3]), month, parseInt(m[2]), hour, minute).getTime()
        var at = new Date(now.getFullYear(), month, parseInt(m[2]), hour, minute).getTime()
        return at < nowMs - 182 * 86400000 ? new Date(now.getFullYear() + 1, month, parseInt(m[2]), hour, minute).getTime() : at
    }
    function capital(word) { return word.charAt(0).toUpperCase() + word.slice(1) }
    // Text made safe to set inside styled or rich text.
    function plain(text) { return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
}
