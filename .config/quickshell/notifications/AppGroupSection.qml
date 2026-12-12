import QtQuick
import "../theme"
import "."

/** Collapsible header row for one app's notifications in the history panel. */
Item {
    id: root

    required property string appName
    property string icon: ""
    property int count: 0
    readonly property bool expanded: !!NotifHistoryService.expandedApps[appName]

    height: 44

    Rectangle {
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 16
            rightMargin: 16
        }
        height: 36
        radius: 10
        color: headerArea.containsMouse ? Qt.lighter(Theme.surface_container_high, 1.05) : "transparent"
        Behavior on color { ColorAnimation { duration: 150 } }

        NotifIcon {
            id: appIcon
            width: 24
            height: 24
            radius: 6
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            source: root.icon
            fallbackText: root.appName.charAt(0).toUpperCase()
            fillMode: Image.PreserveAspectFit
        }

        Text {
            id: arrow
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: ""
            font { family: "JetBrainsMono Nerd Font"; pointSize: 9 }
            color: Theme.on_surface_variant
            rotation: root.expanded ? 90 : 0
            Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            id: countBadge
            anchors { right: arrow.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            height: 18
            width: Math.max(18, countText.implicitWidth + 10)
            radius: 9
            color: Theme.secondary_container

            Text {
                id: countText
                anchors.centerIn: parent
                text: root.count
                font { family: "Google Sans Medium"; pointSize: 8 }
                color: Theme.on_secondary_container
            }
        }

        Text {
            anchors {
                left: appIcon.right
                right: countBadge.left
                verticalCenter: parent.verticalCenter
                leftMargin: 10
                rightMargin: 8
            }
            text: root.appName
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font { family: "Google Sans Medium"; pointSize: 10 }
            color: Theme.on_surface
        }

        MouseArea {
            id: headerArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: NotifHistoryService.toggleApp(root.appName)
        }
    }
}
