import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Controls
import "../theme"
import "."

/**
 * Notification history side panel, constrained within the BezelsMask workspace area.
 * The window only exists while open (or sliding out), and its list only creates
 * the rows that are on screen.
 */
Scope {
    id: root

    property bool showing: false
    property var targetScreen: null

    Connections {
        target: NotifHistoryService
        function onPanelOpenChanged() {
            if (!NotifHistoryService.panelOpen || root.showing)
                return;
            root.targetScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            root.showing = true;
        }
    }

    LazyLoader {
        active: root.showing

        PanelWindow {
            id: panel

            screen: root.targetScreen

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "notif_history_panel"
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                top: true
                left: true
                right: true
                bottom: true
            }

            // Inset within the BezelsMask workspace boundary
            margins {
                top: Layout.topBarHeight
                bottom: Layout.bottomBarHeight
                left: Layout.sideBarWidth
                right: Layout.sideBarWidth
            }

            color: "transparent"

            readonly property int panelWidth: 400
            readonly property int headerHeight: 56
            readonly property int animDuration: 300

            // --- Slide animation ---
            property real slideX: panelWidth + 32   // starts off-screen right

            NumberAnimation {
                id: slideIn
                target: panel
                property: "slideX"
                to: 0
                duration: panel.animDuration
                easing.type: Easing.OutCubic
            }

            NumberAnimation {
                id: slideOut
                target: panel
                property: "slideX"
                to: panel.panelWidth + 32
                duration: panel.animDuration
                easing.type: Easing.InCubic
                onFinished: root.showing = false
            }

            Component.onCompleted: slideIn.start()

            Connections {
                target: NotifHistoryService
                function onPanelOpenChanged() {
                    if (NotifHistoryService.panelOpen) {
                        slideOut.stop();
                        slideIn.restart();
                    } else {
                        slideIn.stop();
                        slideOut.restart();
                    }
                }
            }

            // --- Data ---
            property date now: new Date()

            Timer {
                interval: 30000
                repeat: true
                running: true
                onTriggered: panel.now = new Date()
            }

            // appName -> { count, icon, entries }, in most-recent order
            readonly property var apps: {
                const map = new Map();
                for (const n of NotifHistoryService.allNotifications) {
                    if (!map.has(n.appName))
                        map.set(n.appName, { count: 0, icon: n.icon, entries: [] });
                    const app = map.get(n.appName);
                    app.count++;
                    app.entries.push(n);
                }
                return map;
            }

            // One flat list, so the ListView can virtualize every row.
            readonly property var rows: {
                const all = NotifHistoryService.allNotifications;
                if (all.length === 0)
                    return [];

                const rows = [{ key: "recent", type: "section", title: "RECENT" }];
                for (const n of all.slice(0, NotifHistoryService.latestCount))
                    rows.push({ key: "r" + n.revision, type: "card", entry: n, indent: 0 });

                rows.push({ key: "byapp", type: "section", title: "BY APP" });
                for (const [name, app] of apps) {
                    rows.push({ key: "g:" + name, type: "group", app: name });
                    if (NotifHistoryService.expandedApps[name]) {
                        for (const n of app.entries)
                            rows.push({ key: "a" + n.revision, type: "card", entry: n, indent: 8 });
                    }
                }
                return rows;
            }

            // --- Scrim (click-to-dismiss) ---
            MouseArea {
                anchors {
                    top: parent.top
                    left: parent.left
                    bottom: parent.bottom
                    right: panelContainer.left
                }
                onClicked: NotifHistoryService.panelOpen = false

                Rectangle {
                    anchors.fill: parent
                    color: Theme.scrim
                    opacity: 0.18
                }
            }

            // --- Panel Container ---
            FocusScope {
                id: panelContainer
                anchors {
                    top: parent.top
                    right: parent.right
                    bottom: parent.bottom
                }
                width: panel.panelWidth
                clip: true
                focus: true
                Keys.onEscapePressed: NotifHistoryService.panelOpen = false

                transform: Translate {
                    x: panel.slideX
                }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.surface_container_low
                }

                // Subtle left border
                Rectangle {
                    anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
                    width: 1
                    color: Theme.outline_variant
                    opacity: 0.6
                }

                Column {
                    anchors.fill: parent

            // --- Header ---
            Item {
                width: parent.width
                height: panel.headerHeight

                // Bottom divider
                Rectangle {
                    anchors {
                        bottom: parent.bottom
                        left: parent.left
                        right: parent.right
                        leftMargin: 16
                        rightMargin: 16
                    }
                    height: 1
                    color: Theme.outline_variant
                    opacity: 0.4
                }

                // Left: Bell icon + Title + Count
                Row {
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                        leftMargin: 20
                    }
                    spacing: 10

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰂚"
                        font {
                            family: "JetBrainsMono Nerd Font"
                            pointSize: 15
                        }
                        color: Theme.primary
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Notifications"
                        font {
                            family: "Google Sans Medium"
                            pointSize: 13
                        }
                        color: Theme.on_surface
                    }

                    // Count pill
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: NotifHistoryService.allNotifications.length > 0
                        height: 18
                        width: Math.max(22, countPillText.implicitWidth + 10)
                        radius: 9
                        color: Theme.primary_container

                        Text {
                            id: countPillText
                            anchors.centerIn: parent
                            text: NotifHistoryService.allNotifications.length
                            font {
                                family: "Google Sans Medium"
                                pointSize: 8
                            }
                            color: Theme.on_primary_container
                        }
                    }
                }

                // Right: Clear All + Close
                Row {
                    anchors {
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        rightMargin: 14
                    }
                    spacing: 4

                    // Clear All
                    Rectangle {
                        visible: NotifHistoryService.allNotifications.length > 0
                        height: 26
                        width: clearLabel.implicitWidth + 18
                        radius: 7
                        color: clearHover.containsMouse ? Theme.secondary_container : "transparent"
                        border.width: 1
                        border.color: clearHover.containsMouse ? "transparent" : Theme.outline_variant
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Text {
                            id: clearLabel
                            anchors.centerIn: parent
                            text: "Clear all"
                            font { family: "Google Sans Medium"; pointSize: 9 }
                            color: clearHover.containsMouse ? Theme.on_secondary_container : Theme.on_surface_variant
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }

                        MouseArea {
                            id: clearHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: NotifHistoryService.clearAll()
                        }
                    }

                    // Close (×)
                    Rectangle {
                        width: 26
                        height: 26
                        radius: 7
                        color: closeHover.containsMouse ? Theme.surface_container_highest : "transparent"
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            font { pixelSize: 18; bold: true }
                            color: closeHover.containsMouse ? Theme.on_surface : Theme.on_surface_variant
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }

                        MouseArea {
                            id: closeHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: NotifHistoryService.panelOpen = false
                        }
                    }
                }
            }

                    ListView {
                        id: list
                        width: parent.width
                        height: parent.height - panel.headerHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                        }

                        model: ScriptModel {
                            values: panel.rows
                            objectProp: "key"
                        }

                        add: Transition {
                            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150 }
                        }
                        displaced: Transition {
                            NumberAnimation { property: "y"; duration: 180; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "opacity"; to: 1; duration: 150 }
                        }

                        footer: Item { width: list.width; height: 20 }

                        delegate: Loader {
                            id: row
                            required property var modelData
                            width: list.width
                            sourceComponent: modelData.type === "card" ? cardRow
                                : modelData.type === "group" ? groupRow : sectionRow

                            Component {
                                id: cardRow
                                Item {
                                    height: card.height
                                    HistoryNotifCard {
                                        id: card
                                        x: row.modelData.indent
                                        width: parent.width - x
                                        notification: row.modelData.entry
                                        now: panel.now
                                        onDismissed: NotifHistoryService.removeById(notification.id)
                                    }
                                }
                            }

                            Component {
                                id: groupRow
                                AppGroupSection {
                                    appName: row.modelData.app
                                    icon: panel.apps.get(appName)?.icon ?? ""
                                    count: panel.apps.get(appName)?.count ?? 0
                                }
                            }

                            Component {
                                id: sectionRow
                                Item {
                                    readonly property bool first: row.modelData.key === "recent"
                                    height: first ? 38 : 42

                                    Rectangle {
                                        visible: !parent.first
                                        anchors {
                                            top: parent.top
                                            left: parent.left
                                            right: parent.right
                                            leftMargin: 16
                                            rightMargin: 16
                                        }
                                        height: 1
                                        color: Theme.outline_variant
                                        opacity: 0.3
                                    }

                                    Text {
                                        anchors {
                                            left: parent.left
                                            bottom: parent.bottom
                                            leftMargin: 20
                                            bottomMargin: 7
                                        }
                                        text: row.modelData.title
                                        font { family: "Google Sans Medium"; pointSize: 8; letterSpacing: 1.5 }
                                        color: parent.first ? Theme.primary : Theme.secondary
                                    }
                                }
                            }
                        }

                        // Empty State
                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 60
                            spacing: 14
                            visible: NotifHistoryService.allNotifications.length === 0

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "󰂜"
                                font { family: "JetBrainsMono Nerd Font"; pointSize: 40 }
                                color: Theme.outline_variant
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "No notifications"
                                font { family: "Google Sans"; pointSize: 12 }
                                color: Theme.outline
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "Notifications will appear here"
                                font { family: "Google Sans"; pointSize: 9 }
                                color: Theme.outline_variant
                            }
                        }
                    }
                }
            }
        }
    }
}
