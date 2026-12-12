import QtQuick
import Quickshell.Io

/**
 * Brightness of one external monitor, controlled over DDC/CI with ddcutil.
 */
QtObject {
    id: root

    required property var modelData // { bus, name }

    property real value: 0.0   // 0.0 – 1.0
    property bool ready: false // true once the first read succeeded
    property bool dragging: false
    property int _max: 100
    property bool _pending: false // value changed while a write was running

    // Re-read, e.g. after it was changed with the monitor's own buttons
    function refresh() {
        if (!dragging && !_debounce.running && !_set.running) _get.running = true;
    }

    function setValue(v) {
        value = v;
        _debounce.restart();
    }

    function _write() {
        if (_set.running) { _pending = true; return; }
        _set.command = ["ddcutil", "--bus", String(modelData.bus), "--noverify",
                        "setvcp", "10", String(Math.round(value * _max))];
        _set.running = true;
    }

    property var _get: Process {
        command: ["ddcutil", "--bus", String(root.modelData.bus), "--brief", "getvcp", "10"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                // "VCP 10 C <current> <max>"
                const f = text.trim().split(/\s+/);
                const cur = parseInt(f[3]), max = parseInt(f[4]);
                if (isNaN(cur) || !(max > 0)) return;
                // Don't jump the slider if the user moved it in the meantime
                if (root.dragging || root._debounce.running || root._set.running) return;
                root._max = max;
                root.value = cur / max;
                root.ready = true;
            }
        }
    }

    property var _set: Process {
        onExited: {
            if (!root._pending) return;
            root._pending = false;
            root._debounce.restart();
        }
    }

    property var _debounce: Timer {
        interval: 80
        onTriggered: root._write()
    }
}
