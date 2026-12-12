import QtQuick

/**
 * "classic" lyrics look: the current line centred on screen in plain bold
 * text; a new line slides up into place as the old one slides out.
 */
Item {
    id: view

    required property var lyrics       // SyncLyrics root
    readonly property int slideOffset: 40

    property bool showingA: false

    Component.onCompleted: if (lyrics.hasLyric) setLine(lyrics.currentLyric)

    Connections {
        target: view.lyrics
        function onLyric(text) { view.setLine(text); }
        function onHasLyricChanged() {
            if (!view.lyrics.hasLyric) {
                textA.opacity = 0;
                textB.opacity = 0;
            }
        }
    }

    function setLine(text) {
        slideOutA.stop(); slideInA.stop();
        slideOutB.stop(); slideInB.stop();

        const incoming = showingA ? textB : textA;
        incoming.text = text;
        incoming.y = slideOffset;
        incoming.opacity = 0;
        if (showingA) { slideOutA.start(); slideInB.start(); }
        else { slideOutB.start(); slideInA.start(); }
        showingA = !showingA;
    }

    component LyricText: Text {
        id: t
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width * 0.75
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.family: "sans-serif"
        font.pixelSize: 28
        font.weight: Font.DemiBold
        font.letterSpacing: 0.5
        color: "#ffffff"
        style: Text.Raised
        styleColor: Qt.rgba(0, 0, 0, 0.5)
        wrapMode: Text.WordWrap
        opacity: 0
        transform: Translate { y: -t.height / 2 }   // centre on y = 0
    }

    Item {
        anchors.centerIn: parent
        width: parent.width
        height: 0  // y = 0 is the screen centre
        visible: view.lyrics.hasLyric
        opacity: view.lyrics.isPlaying ? 1.0 : 0.4
        Behavior on opacity { NumberAnimation { duration: 200 } }

        LyricText { id: textA }
        LyricText { id: textB }
    }

    ParallelAnimation {
        id: slideOutA
        NumberAnimation { target: textA; property: "y"; to: -view.slideOffset; duration: 120; easing.type: Easing.OutCubic }
        NumberAnimation { target: textA; property: "opacity"; to: 0; duration: 120; easing.type: Easing.OutCubic }
    }
    ParallelAnimation {
        id: slideInA
        NumberAnimation { target: textA; property: "y"; to: 0; duration: 120; easing.type: Easing.OutCubic }
        NumberAnimation { target: textA; property: "opacity"; to: 1; duration: 120; easing.type: Easing.OutCubic }
    }
    ParallelAnimation {
        id: slideOutB
        NumberAnimation { target: textB; property: "y"; to: -view.slideOffset; duration: 120; easing.type: Easing.OutCubic }
        NumberAnimation { target: textB; property: "opacity"; to: 0; duration: 120; easing.type: Easing.OutCubic }
    }
    ParallelAnimation {
        id: slideInB
        NumberAnimation { target: textB; property: "y"; to: 0; duration: 120; easing.type: Easing.OutCubic }
        NumberAnimation { target: textB; property: "opacity"; to: 1; duration: 120; easing.type: Easing.OutCubic }
    }
}
