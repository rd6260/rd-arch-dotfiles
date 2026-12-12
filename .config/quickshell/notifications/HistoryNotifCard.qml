import QtQuick
import "../theme"
import "."

/** A single notification card in the history panel. */
Item {
    id: root

    required property var notification
    /** Current time, supplied by the panel so relative timestamps stay fresh. */
    required property date now

    signal dismissed()

    height: cardRow.implicitHeight + 28

    function formatTime(ts) {
        const diff = Math.floor((now - ts) / 1000);
        if (diff < 60) return "just now";
        if (diff < 3600) return Math.floor(diff / 60) + "m ago";
        if (diff < 86400) return Math.floor(diff / 3600) + "h ago";
        return ts.toLocaleDateString();
    }

    Rectangle {
        id: card
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 16
            rightMargin: 16
        }
        height: cardRow.implicitHeight + 20
        radius: 12
        color: hover.hovered ? Qt.lighter(Theme.surface_container_high, 1.05) : Theme.surface_container
        border.width: 1
        border.color: Theme.outline_variant
        Behavior on color { ColorAnimation { duration: 150 } }

        HoverHandler { id: hover }

        Row {
            id: cardRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 14
                rightMargin: 14
            }
            spacing: 12

            NotifIcon {
                id: icon
                width: 36
                height: 36
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                source: root.notification.icon
                fallbackText: root.notification.appName.charAt(0).toUpperCase()
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - icon.width - dismissButton.width - parent.spacing * 2
                spacing: 3

                Text {
                    width: parent.width
                    text: root.notification.appName
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.on_surface_variant
                    font { family: "Google Sans Medium"; pointSize: 8 }
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    text: root.notification.summary
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.on_surface
                    font { family: "Google Sans Medium"; pointSize: 10; bold: true }
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    text: root.notification.body.replace(/\n/g, "<br>")
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: Theme.on_surface_variant
                    font { family: "Google Sans"; pointSize: 9 }
                }

                Text {
                    text: root.formatTime(root.notification.timestamp)
                    color: Theme.outline
                    font { family: "Google Sans"; pointSize: 8 }
                }
            }

            Rectangle {
                id: dismissButton
                width: 22
                height: 22
                radius: 11
                anchors.verticalCenter: parent.verticalCenter
                color: dismissArea.containsMouse ? Qt.lighter(Theme.surface_variant, 1.1) : "transparent"
                Behavior on color { ColorAnimation { duration: 150 } }

                Text {
                    anchors.centerIn: parent
                    text: "×"
                    font { pixelSize: 16; bold: true }
                    color: dismissArea.containsMouse ? Theme.on_surface : Theme.on_surface_variant
                }

                MouseArea {
                    id: dismissArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.dismissed()
                }
            }
        }
    }
}
