import QtQuick
import "../../../theme"
import "glyphs/marker.js" as Marker

/**
 * "ink" lyrics look: chunky hand-cut letters that "boil" (redrawn a few times
 * a second), with the odd doodle around the line. Coloured from the shell
 * theme. Glyphs/doodles come from ../tools/gen_glyphs.py.
 */
Item {
    id: view

    required property var lyrics       // SyncLyrics root

    readonly property real fontPx: 92  // em size; capitals are ~57px tall
    readonly property real boilFps: 3
    property int boilFrame: 0
    property bool showingA: false

    Component.onCompleted: if (lyrics.hasLyric) setLine(lyrics.currentLyric)

    Timer {
        interval: 1000 / view.boilFps
        repeat: true
        running: view.lyrics.hasLyric && view.lyrics.isPlaying   // letters hold still while paused
        onTriggered: view.boilFrame = (view.boilFrame + 1) % 840
    }

    Connections {
        target: view.lyrics
        function onLyric(text) { view.setLine(text); }
        function onHasLyricChanged() {
            if (!view.lyrics.hasLyric) { view.hide(lineA); view.hide(lineB); }
        }
    }

    function hide(l) {
        const a = l === lineA ? fadeA : fadeB;
        a.stop();
        a.to = 0; a.duration = 200;
        a.start();
    }

    function setLine(text) {
        const incoming = showingA ? lineB : lineA;
        const outgoing = showingA ? lineA : lineB;
        const a = showingA ? fadeB : fadeA;
        incoming.show(text);
        a.stop();
        incoming.opacity = 0;
        a.to = 1; a.duration = 140;
        a.start();
        hide(outgoing);
        showingA = !showingA;
    }

    component InkLine: LyricLine {
        anchors.centerIn: parent
        opacity: 0
        glyphFont: Marker
        fontPx: view.fontPx
        maxWidth: view.width * 0.66
        ink: Theme.primary
        doodleInk: Theme.tertiary
        shadowColor: Theme.on_primary
        boilFrame: view.boilFrame
    }

    Item {
        anchors.fill: parent
        opacity: view.lyrics.isPlaying ? 1.0 : 0.45
        Behavior on opacity { NumberAnimation { duration: 300 } }

        InkLine { id: lineA }
        InkLine { id: lineB }
    }

    NumberAnimation { id: fadeA; target: lineA; property: "opacity"; easing.type: Easing.OutQuad }
    NumberAnimation { id: fadeB; target: lineB; property: "opacity"; easing.type: Easing.OutQuad }
}
