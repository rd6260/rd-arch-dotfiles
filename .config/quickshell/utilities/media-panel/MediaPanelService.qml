pragma Singleton

import QtQuick
import Quickshell.Services.Mpris

/**
 * Singleton holding state for the media panel.
 */
QtObject {
    id: root

    // --- Panel visibility ---
    property bool panelOpen: false
    // Name of the screen the panel is open on
    property string panelScreen: ""

    // --- Focused player ---
    // dbusName of the player swiped to in the panel ("" = the first one).
    // Other features (synced lyrics) follow this player.
    property string focusedPlayerName: ""
    readonly property var focusedPlayer: Mpris.players.values.find(p => p.dbusName === focusedPlayerName)
        ?? Mpris.players.values[0] ?? null
    readonly property int focusedIndex: Math.max(0, Mpris.players.values.indexOf(focusedPlayer))
}
