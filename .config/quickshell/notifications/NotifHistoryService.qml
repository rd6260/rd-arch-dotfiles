pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Singleton service that stores the notification history as plain snapshots,
 * newest first.
 */
Singleton {
    id: root

    // --- Configuration ---
    /** Number of recent notifications to show in the "latest" section. */
    readonly property int latestCount: 7
    /** Oldest entries are dropped beyond this. */
    readonly property int maxHistory: 100

    // --- State ---
    property bool panelOpen: false

    /** When true, incoming notification popups are suppressed (Do Not Disturb). */
    property bool dndEnabled: false

    /** appName -> true for groups expanded in the panel. */
    property var expandedApps: ({})

    property var allNotifications: []

    property int _revision: 0

    /**
     * Turn an icon name, file path or URL into an image source ("" if unusable).
     */
    function resolveIcon(source) {
        // Icon names arrive wrapped as image://icon/<name>; unwrap so missing ones are skipped.
        source = String(source || "").replace(/^image:\/\/icon\//, "");
        if (!source)
            return "";
        if (source.startsWith("/"))
            return "file://" + source;
        if (source.includes(":"))
            return source;
        return Quickshell.iconPath(source, true);
    }

    /**
     * Add (or update, by id) a notification snapshot.
     */
    function addNotification(notification) {
        // Inline pixmaps die with the live notification, so don't keep their URL.
        const image = String(notification.image || "");
        const keptImage = image.startsWith("image://qsimage") ? "" : resolveIcon(image);

        const snapshot = {
            id: notification.id,
            revision: ++_revision,
            appName: notification.appName || "Notification",
            summary: notification.summary || "",
            body: notification.body || "",
            icon: keptImage || resolveIcon(notification.appIcon),
            timestamp: new Date()
        };

        const others = allNotifications.filter(n => n.id !== snapshot.id);
        allNotifications = [snapshot, ...others.slice(0, maxHistory - 1)];
    }

    function toggleApp(appName) {
        const next = Object.assign({}, expandedApps);
        next[appName] = !next[appName];
        expandedApps = next;
    }

    function clearAll() {
        allNotifications = [];
        expandedApps = ({});
    }

    function removeById(id) {
        allNotifications = allNotifications.filter(n => n.id !== id);
    }

    // `qs ipc call notifications toggle`
    IpcHandler {
        target: "notifications"
        function toggle(): void { root.panelOpen = !root.panelOpen; }
        function clear(): void { root.clearAll(); }
        function toggleDnd(): void { root.dndEnabled = !root.dndEnabled; }
    }
}
