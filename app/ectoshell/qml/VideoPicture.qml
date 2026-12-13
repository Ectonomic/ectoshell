import QtQuick
import QtMultimedia

// A video and its picture, for the Media panel's stage and for the thumbnails of its strip: a player, held at its start
// and never played until asked, and the output that draws it. The output keeps the frame it was given only in the
// scene graph's own node, which goes whenever the item is hidden (the panel's tab, the strip while a video is full
// screen), is moved into another window (full screen), or has its window's scene graph rebuilt. A player that is not
// playing never gives the frame again, so the output would stay empty until Play was pressed. So whenever any of those
// happens the player is asked for the frame it is at (a seek to where it already is), and the picture comes back: its
// first frame for a video that never played, the frame it stopped on for one that is paused. Nothing is played to get
// it, and no sound is made.
Item {
    id: still
    // The video's address. The player is given it when the player is not in the middle of loading another (see `follow`).
    property url source
    property alias fillMode: output.fillMode
    // The sound, for the one that plays (a thumbnail has none).
    property alias audioOutput: player.audioOutput
    readonly property alias media: player
    readonly property alias output: output
    // Whether a frame is held for the output to draw: a video that is loaded and not playing.
    readonly property bool holding: player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia

    // A player given another address while it is still loading the one before is torn down in the middle of its reading:
    // the decoder prints "Packet corrupt" for the packet it was at, and the events of the old media reach the new one (a
    // pause given before the media was there is never carried out, and the picture never comes). So the address waits
    // until the player has finished loading (or, as a last resort, a few seconds).
    property int waited: 0
    property bool fresh: true
    function follow() {
        if (String(player.source) === String(still.source))
            return
        var loading = player.mediaStatus === MediaPlayer.LoadingMedia || player.mediaStatus === MediaPlayer.BufferingMedia
            || (player.mediaStatus === MediaPlayer.LoadedMedia && player.playbackState === MediaPlayer.StoppedState)
        if (loading && still.waited < 30) {
            still.waited += 1
            patience.restart()
            return
        }
        still.waited = 0
        // (Stopped, so that the new media is paused when it is loaded, and not kept in the old one's pause.)
        player.stop()
        still.fresh = false
        player.source = still.source
    }
    onSourceChanged: { still.waited = 0; follow() }
    Timer { id: patience; interval: 100; onTriggered: still.follow() }

    MediaPlayer {
        id: player
        videoOutput: output
        // Show the first frame without playing: held at the start, and asked for once it is held.
        onMediaStatusChanged: {
            still.follow()
            // The player's events are queued: those that come right after the address was changed may still be the old
            // media's (its "loaded", its "buffering"), and a pause given on them is given before the new media is there
            // and never carried out. The new media's own events begin with its loading.
            if (mediaStatus === MediaPlayer.LoadingMedia)
                still.fresh = true
            if (!still.fresh)
                return
            if (mediaStatus === MediaPlayer.LoadedMedia && playbackState === MediaPlayer.StoppedState)
                pause()
            if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)
                later.restart()
        }
        onPlaybackStateChanged: if (playbackState === MediaPlayer.PausedState) later.restart()
    }
    VideoOutput { id: output; anchors.fill: parent }

    // Ask the player for the frame it is at, when it is not playing: a seek to where it is. (A seek to the very start
    // of a player that is held there is taken for no move and draws nothing, so the start is asked for as a
    // millisecond in.)
    function ask() {
        if (holding && player.playbackState !== MediaPlayer.PlayingState)
            player.position = Math.max(1, player.position)
    }
    // (Several of the causes come at once; the player is asked once, a moment after.)
    Timer { id: later; interval: 40; onTriggered: still.ask() }
    onVisibleChanged: if (visible) later.restart()
    onWindowChanged: later.restart()
    Connections {
        target: still.Window.window
        function onSceneGraphInitialized() { later.restart() }
        function onSceneGraphInvalidated() { later.restart() }
    }
    // The output was drawn again with a new size (the panel moved into full screen): its node is new.
    onWidthChanged: later.restart()
}
