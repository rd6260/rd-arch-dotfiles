import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "../../control-panel"
import "../../media-panel"

/**
 * Synced-lyrics overlay — embedded directly in the main ShellRoot.
 *
 * Follows the MPRIS player focused in the media panel (swipe there to switch;
 * MediaPanelService.focusedPlayer). On a track change the synced-lyrics binary looks
 * the lyrics up (~/.lrc cache, then lrclib.net); the line is then picked from
 * the player's position here.
 *
 * Two looks, switched from the control panel (ControlPanelService.lyricsStyle):
 *   classic — plain sliding text      (ClassicLyricsView)
 *   ink     — hand-cut boiling letters (InkLyricsView, glyphs from ../tools/gen_glyphs.py)
 *
 * Click-through on every screen; on/off via ControlPanelService.lyricsEnabled.
 */
QtObject {
    id: root

    readonly property string binaryPath: "/home/senku/.config/quickshell/native/target/release/synced-lyrics"

    readonly property bool enabled: ControlPanelService.lyricsEnabled
    readonly property var player: enabled ? MediaPanelService.focusedPlayer : null
    readonly property bool isPlaying: player?.isPlaying ?? false

    // Identity of the current track; lyrics are looked up per key.
    readonly property string trackTitle: player?.trackTitle ?? ""
    readonly property string trackArtist: player?.trackArtist ?? ""
    readonly property string trackKey: trackTitle === "" ? "" : trackArtist + "\n" + trackTitle

    // ── state the views read ─────────────────────────────────────────────────
    property string currentLyric: ""
    property bool hasLyric: false
    signal lyric(string text)          // a new line became current

    // ── lyrics of the current track ──────────────────────────────────────────
    property var lines: []             // [{t: ms, text}], sorted by t
    property int activeIndex: -1
    property var _cache: ({})          // trackKey → lines, for this session

    onTrackKeyChanged: {
        lines = [];
        activeIndex = -1;
        hasLyric = false;
        // Metadata often arrives in pieces (title, then artist, then length)
        _fetchDelay.restart();
    }
    onIsPlayingChanged: tick()
    onLinesChanged: tick()

    function _fetch() {
        if (!player || trackKey === "") return;
        if (_cache[trackKey] !== undefined) {
            lines = _cache[trackKey];
            return;
        }
        // --flag=value so a title starting with "-" isn't taken for a flag
        let cmd = [binaryPath, "--artist=" + trackArtist, "--title=" + trackTitle];
        if (player.trackAlbum) cmd.push("--album=" + player.trackAlbum);
        if (player.lengthSupported && player.length > 0) cmd.push("--duration=" + player.length);
        _fetchProc.exec(cmd);   // replaces a lookup still running for the previous track
    }

    function _onFetched(out) {
        let res;
        try { res = JSON.parse(out); } catch (e) { return; }
        const key = res.artist + "\n" + res.title;
        const parsed = (res.lines || []).map(l => ({ t: l.t, text: l.text }));
        _cache[key] = parsed;
        if (key === trackKey) lines = parsed;   // ignore answers for a track we left
    }

    // Pick the line for the player's current position.
    function tick() {
        if (!player || lines.length === 0) {
            if (activeIndex !== -1) { activeIndex = -1; hasLyric = false; }
            return;
        }
        // MprisPlayer.position is computed when read, so no positionChanged() needed
        const ms = player.position * 1000;
        let lo = 0, hi = lines.length;            // first line with t > ms
        while (lo < hi) {
            const mid = (lo + hi) >> 1;
            if (lines[mid].t <= ms) lo = mid + 1; else hi = mid;
        }
        const idx = lo - 1;
        if (idx === activeIndex) return;
        activeIndex = idx;
        const text = idx >= 0 ? lines[idx].text : "";
        if (text.trim().length > 0) {
            currentLyric = text;
            hasLyric = true;
            lyric(text);
        } else {
            hasLyric = false;
        }
    }

    property var _fetchDelay: Timer {
        interval: 350
        onTriggered: root._fetch()
    }

    property var _ticker: Timer {
        interval: 50
        repeat: true
        running: root.isPlaying && root.lines.length > 0
        onTriggered: root.tick()
    }

    property var _fetchProc: Process {
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() !== "") root._onFetched(text)
        }
    }

    // ── per-screen overlay windows ───────────────────────────────────────────
    property var _screens: Variants {
        model: Quickshell.screens

        PanelWindow {
            id: window
            required property var modelData
            screen: modelData

            visible: root.enabled

            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "synced-lyrics"
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}  // empty input region = click-through

            Loader {
                anchors.fill: parent
                sourceComponent: ControlPanelService.lyricsStyle === "ink" ? inkView : classicView
            }

            Component {
                id: classicView
                ClassicLyricsView { lyrics: root }
            }
            Component {
                id: inkView
                InkLyricsView { lyrics: root }
            }
        }
    }
}
