import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "../theme"
import "."

/**
 * Stack of transient desktop notifications on the focused monitor.
 * A single window, so each notification has exactly one expiry timer.
 */
PanelWindow {
    id: popupWindow

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    visible: CentralNotifServer.trackedNotifications.values.length > 0

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "notification_overlay"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    color: "transparent"

    anchors {
        top: true
        right: true
    }
    margins {
        top: 40
        right: 5
    }

    implicitWidth: 390
    implicitHeight: Math.max(1, stack.implicitHeight + 40)

    Column {
        id: stack
        width: 350
        spacing: 12
        anchors {
            top: parent.top
            right: parent.right
            topMargin: 20
            rightMargin: 20
        }

        Repeater {
            // Newest first. ScriptModel keeps existing delegates (and their timers) alive.
            model: ScriptModel {
                values: [...CentralNotifServer.trackedNotifications.values].reverse()
            }

            delegate: Item {
                id: entry
                width: 350
                height: card.height + 20

                required property var modelData
                readonly property bool critical: modelData.urgency === NotificationUrgency.Critical
                readonly property var buttons: modelData.actions.filter(a => a.identifier !== "default")
                property real remaining: 1.0

                NumberAnimation on remaining {
                    id: expiry
                    from: 1.0
                    to: 0.0
                    duration: 5000
                    running: !entry.critical
                    paused: !entry.critical && hover.hovered
                    onFinished: entry.modelData.expire()
                }

                Connections {
                    target: entry.modelData
                    function onSummaryChanged() { if (!entry.critical) expiry.restart(); }
                    function onBodyChanged() { if (!entry.critical) expiry.restart(); }
                }

                RectangularShadow {
                    anchors.fill: card
                    radius: card.radius
                    blur: hover.hovered ? 20 : 12
                    offset.y: hover.hovered ? 6 : 3
                    color: "#66000000"
                }

                Rectangle {
                    id: card
                    width: parent.width
                    height: content.implicitHeight + 32
                    y: 4
                    radius: 12
                    border.width: 1
                    border.color: entry.critical ? Theme.critical : Theme.outline_variant
                    color: hover.hovered ? Qt.lighter(Theme.surface_container, 1.06) : Theme.surface_container
                    scale: cardArea.pressed ? 0.98 : 1.0

                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

                    HoverHandler { id: hover }

                    MouseArea {
                        id: cardArea
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const action = entry.modelData.actions.find(a => a.identifier === "default");
                            if (action)
                                action.invoke();
                            else
                                entry.modelData.dismiss();
                        }
                    }

                    Column {
                        id: content
                        width: parent.width - 32
                        anchors.centerIn: parent
                        spacing: 12

                        Item {
                            width: parent.width
                            height: Math.max(icon.height, texts.implicitHeight)

                            NotifIcon {
                                id: icon
                                width: 48
                                height: 48
                                radius: width / 2
                                source: NotifHistoryService.resolveIcon(entry.modelData.image)
                                    || NotifHistoryService.resolveIcon(entry.modelData.appIcon)
                            }

                            Column {
                                id: texts
                                spacing: 4
                                anchors {
                                    left: icon.right
                                    right: closeButton.left
                                    top: parent.top
                                    leftMargin: 12
                                    rightMargin: 8
                                }

                                Text {
                                    width: parent.width
                                    text: entry.modelData.appName || "Notification"
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.on_surface_variant
                                    font { family: "Google Sans Medium"; pointSize: 8 }
                                }

                                Text {
                                    width: parent.width
                                    text: entry.modelData.summary
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.on_surface
                                    font { family: "Google Sans Medium"; pointSize: 10; bold: true }
                                }

                                Text {
                                    width: parent.width
                                    text: entry.modelData.body.replace(/\n/g, "<br>")
                                    textFormat: Text.StyledText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 6
                                    elide: Text.ElideRight
                                    color: Theme.on_surface_variant
                                    font { family: "Google Sans"; pointSize: 10 }
                                }
                            }

                            // Close button with countdown ring
                            Rectangle {
                                id: closeButton
                                width: 24
                                height: 24
                                radius: 12
                                anchors { top: parent.top; right: parent.right }
                                color: closeArea.containsMouse ? Qt.lighter(Theme.surface_variant, 1.05) : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }

                                Shape {
                                    anchors.fill: parent
                                    visible: !entry.critical
                                    preferredRendererType: Shape.CurveRenderer

                                    ShapePath {
                                        strokeColor: Theme.critical
                                        strokeWidth: 3
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap

                                        PathAngleArc {
                                            centerX: 12
                                            centerY: 12
                                            radiusX: 10
                                            radiusY: 10
                                            startAngle: -90
                                            sweepAngle: 360 * entry.remaining
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -1
                                    text: "×"
                                    color: closeArea.containsMouse ? Theme.on_surface : Theme.on_surface_variant
                                    font { pixelSize: 18; bold: true }
                                }

                                MouseArea {
                                    id: closeArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: entry.modelData.dismiss()
                                }
                            }
                        }

                        // Non-default actions (the default one is the card click)
                        Flow {
                            width: parent.width
                            spacing: 8
                            visible: entry.buttons.length > 0

                            Repeater {
                                model: entry.buttons

                                delegate: Rectangle {
                                    id: button
                                    required property var modelData
                                    height: 28
                                    width: Math.min(content.width, Math.max(80, label.implicitWidth + 24))
                                    radius: 6
                                    color: buttonArea.pressed ? Qt.darker(Theme.secondary_container, 1.1)
                                        : buttonArea.containsMouse ? Theme.secondary_container : "transparent"
                                    border.width: 1
                                    border.color: Theme.outline_variant
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Text {
                                        id: label
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - 16)
                                        text: button.modelData.text
                                        elide: Text.ElideRight
                                        color: Theme.on_surface
                                        font { family: "Google Sans Medium"; pointSize: 9 }
                                    }

                                    MouseArea {
                                        id: buttonArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: button.modelData.invoke()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
