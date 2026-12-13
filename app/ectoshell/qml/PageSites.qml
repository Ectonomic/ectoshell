pragma Singleton
import QtQuick

// What the Browser panels keep about a site while the app runs, and let go of when it ends: the zoom the person chose
// for it, and what they answered when it asked for a permission. A site's zoom is by its host (the page of a file is
// the site "file"), so every page of it, and every Browser panel of the window, shows it at the same zoom, as in any
// browser; a permission is by its origin. Nothing here is written anywhere.
QtObject {
    // The browser's own steps, in the order Ctrl+plus and Ctrl+minus walk them: 25 to 500 percent.
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]

    // The site of an address: its host without the port, lower case; "file" for a file; "" for anything with no host
    // (about:blank, data:).
    function siteOf(address) {
        var found = /^([a-z][a-z0-9+.-]*):\/\/(?:[^\/?#@]*@)?([^\/?#:]*)/i.exec(String(address))
        if (!found)
            return ""
        if (found[1].toLowerCase() === "file")
            return "file"
        return found[2].toLowerCase()
    }

    // The origin of an address, as the browser keeps a site's permissions: its scheme, host and port ("" for an address with no host).
    function originOf(address) {
        var found = /^([a-z][a-z0-9+.-]*):\/\/(?:[^\/?#@]*@)?([^\/?#]*)/i.exec(String(address))
        return found ? found[1].toLowerCase() + "://" + found[2].toLowerCase() : ""
    }
    // The host of an origin with its port, as a person reads a site's name ("example.org", "127.0.0.1:8000"); "This file" for a file.
    function nameOf(address) {
        var found = /^([a-z][a-z0-9+.-]*):\/\/(?:[^\/?#@]*@)?([^\/?#]*)/i.exec(String(address))
        if (found && found[1].toLowerCase() === "file")
            return "This file"
        return found && found[2] !== "" ? found[2] : "This page"
    }

    // What the person answered to a site's request for a permission: true (allowed) or false (blocked), by the site's
    // origin and the kind asked for. The answer holds while the app runs, for every Browser panel, and is not kept after.
    property var answers: ({})
    function answerFor(origin, kind) {
        return answers[origin + " " + kind]
    }
    function answer(origin, kind, allowed) {
        var next = Object.assign({}, answers)
        next[origin + " " + kind] = allowed
        answers = next
    }

    // The zoom chosen for each site.
    property var zooms: ({})
    function zoomFor(site) {
        return site !== "" && zooms[site] !== undefined ? zooms[site] : 1
    }
    function setZoom(site, factor) {
        if (site === "")
            return
        var next = Object.assign({}, zooms)
        next[site] = factor
        zooms = next
    }
    // The next step up (direction 1) or down (-1) from a zoom, which need not be one of the steps.
    function stepFrom(current, direction) {
        var last = zoomSteps.length - 1
        if (direction > 0) {
            for (var up = 0; up <= last; up++)
                if (zoomSteps[up] > current + 0.001)
                    return zoomSteps[up]
            return zoomSteps[last]
        }
        for (var down = last; down >= 0; down--)
            if (zoomSteps[down] < current - 0.001)
                return zoomSteps[down]
        return zoomSteps[0]
    }
}
