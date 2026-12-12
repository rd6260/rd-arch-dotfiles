pragma Singleton

import QtQuick
import Quickshell.Services.Notifications
import "."

/**
 * The D-Bus notification server.
 * `trackedNotifications` is exactly the set of popups on screen; history keeps
 * its own lightweight snapshots.
 */
NotificationServer {
    id: server

    /** Popups on screen at once; the oldest expires beyond this. */
    readonly property int maxPopups: 5

    bodySupported: true
    actionsSupported: true
    imageSupported: true
    persistenceSupported: true

    onNotification: notification => {
        // Re-delivered after a config reload: it was already shown once.
        if (notification.lastGeneration)
            return;

        record(notification);

        // Untracked notifications are released immediately, so DND holds nothing.
        if (NotifHistoryService.dndEnabled)
            return;
        notification.tracked = true;

        // An app replacing a notification updates it in place without a new signal.
        notification.summaryChanged.connect(() => record(notification));
        notification.bodyChanged.connect(() => record(notification));

        Qt.callLater(trim);
    }

    function record(notification) {
        if (!notification.transient)
            NotifHistoryService.addNotification(notification);
    }

    function trim() {
        const live = trackedNotifications.values;
        const excess = live.slice(0, Math.max(0, live.length - maxPopups));
        for (const n of excess)
            n.expire();
    }
}
