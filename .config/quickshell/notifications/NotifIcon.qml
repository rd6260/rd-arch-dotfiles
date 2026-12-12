import QtQuick
import Quickshell.Widgets
import "../theme"

/** Rounded notification/app icon with a text fallback. */
ClippingRectangle {
    id: root

    property string source: ""
    property string fallbackText: "!"
    property int fillMode: Image.PreserveAspectCrop

    color: image.status === Image.Ready ? "transparent" : Theme.primary_container

    Text {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        text: root.fallbackText
        color: Theme.on_primary_container
        font {
            family: "Google Sans Medium"
            pixelSize: Math.round(root.height * 0.45)
            bold: true
        }
    }

    Image {
        id: image
        anchors.fill: parent
        source: root.source
        sourceSize: Qt.size(root.width * 2, root.height * 2)
        fillMode: root.fillMode
        asynchronous: true
    }
}
