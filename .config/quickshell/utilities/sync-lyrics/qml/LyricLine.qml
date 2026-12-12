import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

/**
 * One lyric line in chunky hand-cut letters that "boil".
 *
 *  - each glyph has N pre-traced variants (glyphs/marker.js); every boil tick
 *    all letters swap to another variant at once - the hand-drawn wobble
 *  - show(text) lays the line out (word-wrapped, centred) and sometimes
 *    sprinkles a few doodles around it
 */
Item {
    id: line

    // ── inputs ───────────────────────────────────────────────────────────────
    property var glyphFont                  // module: meta, glyphs, doodles
    property real fontPx: 92                // one em; cap height is 0.62 em
    property real maxWidth: 1200
    property color ink: "#137a6f"
    property color doodleInk: ink
    property color shadowColor: "#000000"
    property int boilFrame: 0
    property real lineGap: 0.98             // baseline-to-baseline, in em
    property real doodleChance: 0.45        // per line, when no keyword matches

    // ── state ────────────────────────────────────────────────────────────────
    property var glyphModel: []
    property var doodleModel: []
    property int rowCount: 1

    readonly property real s: fontPx / glyphFont.meta.em
    readonly property real capPx: glyphFont.meta.cap * s

    width: maxWidth
    height: (rowCount - 1) * lineGap * fontPx + capPx

    readonly property var charMap: ({
        "‘": "'", "’": "'", "‚": ",", "“": "\"", "”": "\"",
        "–": "-", "—": "-", "…": "...", " ": " ", "′": "'"
    })

    // Lyrics that mention these get a matching doodle.
    readonly property var keywordDoodles: [
        [/\b(love|heart|kiss|darling|baby)\b/i, ["heart"]],
        [/\b(sing|song|music|melody|dance|danc\w*|rhythm|beat)\b/i, ["notes", "note"]],
        [/\b(star|stars|night|sky|shine|shining|dream\w*|wish)\b/i, ["sparkle", "star"]],
        [/\b(light\w*|thunder|electric|fast|run\w*|power)\b/i, ["bolt"]],
        [/\b(happy|smile|smiling|laugh\w*|fun)\b/i, ["smiley"]],
        [/\b(king|queen|crown|gold\w*)\b/i, ["crown"]],
        [/\b(spin\w*|dizzy|round|crazy|lost)\b/i, ["swirl"]],
        [/\b(go|away|leave|follow|fly|flying)\b/i, ["arrow"]],
    ]
    readonly property var ambientDoodles: ["sparkle", "star", "cross", "dots", "burst", "squiggle", "note", "swirl", "ring"]

    function hash(str) {
        let h = 2166136261;
        for (let i = 0; i < str.length; i++) h = Math.imul(h ^ str.charCodeAt(i), 16777619);
        return h >>> 0;
    }

    readonly property var combining: ({
        "\u0301": "acute", "\u0300": "grave", "\u0308": "diaeresis", "\u0302": "circumflex",
        "\u030C": "caron", "\u0303": "tilde", "\u030A": "ring", "\u0327": "cedilla"
    })

    function resolve(ch) {
        const G = glyphFont.glyphs;
        if (G[ch]) return { ch: ch, g: G[ch], marks: [] };
        const nfd = ch.normalize("NFD");                        // é → e + ´
        const base = nfd.charAt(0);
        if (G[base]) {
            const marks = Array.from(nfd.slice(1)).map(m => combining[m]).filter(m => m && glyphFont.marks[m]);
            return { ch: base, g: G[base], marks: marks };
        }
        const flip = ch === ch.toUpperCase() ? ch.toLowerCase() : ch.toUpperCase();
        if (G[flip]) return { ch: flip, g: G[flip], marks: [] };
        return { ch: ch, g: null, marks: [] };                  // fallback font
    }

    function show(text) {
        const G = glyphFont.glyphs, M = glyphFont.meta;
        let clean = "";
        for (const c of text) clean += (charMap[c] !== undefined ? charMap[c] : c);
        const words = clean.trim().split(/\s+/).filter(w => w.length);
        const fallbackAdv = M.em * 0.55;
        const maxW = maxWidth / s;

        const measured = words.map(w => {
            const chars = Array.from(w).map(resolve);
            return { chars: chars, w: chars.reduce((a, c) => a + (c.g ? c.g.adv : fallbackAdv), 0) };
        });
        const rows = [];
        let row = [], rowW = 0;
        for (const m of measured) {
            const add = (row.length ? M.space : 0) + m.w;
            if (row.length && rowW + add > maxW) { rows.push({ words: row, w: rowW }); row = []; rowW = 0; }
            rowW += (row.length ? M.space : 0) + m.w;
            row.push(m);
        }
        if (row.length) rows.push({ words: row, w: rowW });

        // glyph placement (units; baseline of row 0 at y = cap height)
        const out = [];
        let seed = hash(clean), minX = 1e9, maxX = -1e9;
        rows.forEach((r, ri) => {
            let x = (maxW - r.w) / 2;
            minX = Math.min(minX, x); maxX = Math.max(maxX, x + r.w);
            const y = M.cap + ri * lineGap * M.em;
            r.words.forEach((w, wi) => {
                if (wi > 0) x += M.space;
                for (const c of w.chars) {
                    seed = (Math.imul(seed, 1103515245) + 12345) >>> 0;
                    const lower = c.ch !== c.ch.toUpperCase();
                    const marks = c.marks.map(m => ({
                        frames: glyphFont.marks[m].f,
                        x: c.g.adv / 2 - M.cap * 0.05,
                        y: m === "cedilla" ? 40 : -(lower ? M.cap * 0.8 + 120 : M.cap + 110),
                    }));
                    out.push({ x: x, y: y, ch: c.ch, frames: c.g ? c.g.f : [], marks: marks, phase: seed % 7 });
                    x += c.g ? c.g.adv : fallbackAdv;
                }
            });
        });

        rowCount = Math.max(1, rows.length);
        glyphModel = out;
        doodleModel = pickDoodles(clean, minX * s, maxX * s, hash(clean));
    }

    function pickDoodles(text, left, right, seed) {
        let r = seed;
        const rnd = () => { r = (Math.imul(r, 1664525) + 1013904223) >>> 0; return r / 4294967296; };
        let names = [];
        for (const [re, ds] of keywordDoodles)
            if (re.test(text)) names.push(ds[Math.floor(rnd() * ds.length)]);
        if (!names.length && rnd() < doodleChance) {
            const n = 1 + Math.floor(rnd() * 2.4);
            for (let i = 0; i < n; i++) names.push(ambientDoodles[Math.floor(rnd() * ambientDoodles.length)]);
        }
        names = names.slice(0, 3);

        // spots around the text block: left, right, upper corners - never on it
        const h = height, sz = fontPx * 0.95;
        const spots = [
            { x: left - sz * 1.0, y: h * 0.45 },
            { x: right + sz * 1.0, y: h * 0.55 },
            { x: left + sz * 0.2, y: -sz * 0.95 },
            { x: right - sz * 0.2, y: -sz * 0.95 },
            { x: right + sz * 0.9, y: -sz * 0.4 },
            { x: left - sz * 0.9, y: h + sz * 0.1 },
        ];
        for (let i = spots.length - 1; i > 0; i--) {           // shuffle
            const j = Math.floor(rnd() * (i + 1));
            [spots[i], spots[j]] = [spots[j], spots[i]];
        }
        const D = glyphFont.doodles;
        return names.filter(n => D[n]).map((n, i) => ({
            frames: D[n].f,
            x: spots[i].x + (rnd() - 0.5) * sz * 0.4,
            y: spots[i].y + (rnd() - 0.5) * sz * 0.4,
            size: sz * (0.8 + rnd() * 0.45),
            rot: (rnd() - 0.5) * 40,
            delay: 80 + rnd() * 260,
            phase: Math.floor(rnd() * 7),
        }));
    }

    // Shadow layer on a padded canvas so doodles outside the text box aren't clipped.
    Item {
        id: canvas
        readonly property real pad: line.fontPx * 2.2
        x: -pad; y: -pad
        width: line.width + pad * 2
        height: line.height + pad * 2

        // soft shadow in the theme's "on" colour so light theme inks still read on light wallpapers
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: line.shadowColor
            shadowOpacity: 0.55
            shadowBlur: 0.5
            shadowVerticalOffset: 2
            autoPaddingEnabled: true
        }


        Item {
            x: canvas.pad; y: canvas.pad
            // ── glyphs ───────────────────────────────────────────────────────────────
            Repeater {
                model: line.glyphModel

                delegate: Item {
                    id: glyph
                    required property var modelData
                    readonly property int frame: (line.boilFrame + modelData.phase) % Math.max(1, modelData.frames.length)

                    x: modelData.x * line.s
                    y: modelData.y * line.s       // baseline

                    Item {
                        scale: line.s
                        transformOrigin: Item.TopLeft

                        Repeater {
                            model: glyph.modelData.frames
                            delegate: Shape {
                                required property string modelData
                                required property int index
                                visible: index === glyph.frame
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: line.ink
                                    strokeColor: "transparent"
                                    strokeWidth: -1
                                    fillRule: ShapePath.WindingFill
                                    PathSvg { path: modelData }
                                }
                            }
                        }

                        // accents (é, ñ, ü, ç …) - hand-cut marks over the base letter
                        Repeater {
                            model: glyph.modelData.marks
                            delegate: Item {
                                id: mark
                                required property var modelData
                                x: modelData.x; y: modelData.y
                                scale: 3.2
                                Repeater {
                                    model: mark.modelData.frames
                                    delegate: Shape {
                                        required property string modelData
                                        required property int index
                                        visible: index === glyph.frame % mark.modelData.frames.length
                                        preferredRendererType: Shape.CurveRenderer
                                        ShapePath {
                                            fillColor: line.ink
                                            strokeColor: "transparent"
                                            strokeWidth: -1
                                            PathSvg { path: modelData }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Characters the marker set lacks (CJK, emoji, …)
                    Text {
                        visible: glyph.modelData.frames.length === 0
                        text: glyph.modelData.ch
                        color: line.ink
                        font.pixelSize: line.capPx * 1.25
                        font.weight: Font.Black
                        y: -baselineOffset
                        rotation: (glyph.frame - 1.5) * 1.6       // still wobble a bit
                    }
                }
            }

            // ── doodles ──────────────────────────────────────────────────────────────
            Repeater {
                model: line.doodleModel

                delegate: Item {
                    id: doodle
                    required property var modelData
                    readonly property int frame: (line.boilFrame + modelData.phase) % modelData.frames.length

                    x: modelData.x
                    y: modelData.y
                    rotation: modelData.rot
                    scale: 0

                    SequentialAnimation on scale {
                        PauseAnimation { duration: doodle.modelData.delay }
                        NumberAnimation { to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                    }

                    Item {
                        scale: doodle.modelData.size / 100      // doodles are ~100 units across
                        Repeater {
                            model: doodle.modelData.frames
                            delegate: Shape {
                                required property string modelData
                                required property int index
                                visible: index === doodle.frame
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: line.doodleInk
                                    strokeColor: "transparent"
                                    strokeWidth: -1
                                    PathSvg { path: modelData }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
