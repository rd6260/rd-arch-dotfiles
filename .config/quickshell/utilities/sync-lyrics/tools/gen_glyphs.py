#!/usr/bin/env python3
"""
Generate chunky, hand-cut "boiling" glyphs + doodles for the
synced-lyrics "ink" style.

Pipeline per glyph, per boil frame:
  1. skeleton  - a single-stroke sans from Inkscape's SVG fonts (pen centre
                 lines); lowercase is stretched toward cap height (unicase-ish)
  2. wobble    - smooth hand-tremor noise on the skeleton + a small random
                 rotation / shift / scale of the whole letter (a fresh "redraw")
  3. marker    - rasterised as a fat stroke whose width swells along its length,
                 with blunt, slightly skewed ends (cairo)
  4. rough     - blur + two octaves of value noise + threshold → torn,
                 cut-paper edges (numpy / PIL)
  5. trace     - potrace back to a filled vector path
Doodles (stars, sparkles, notes, swirls, …) go through the same pipeline.

Outputs
  glyphs/svg/*.svg      one animated SVG per letter / doodle (frames swap, SMIL)
  glyphs/preview.html   sheet of all of them
  qml/glyphs/marker.js  path data the QML overlay draws (QtSvg can't play SMIL)

Usage:  gen_glyphs.py [--skeleton HersheySans1] [--frames 4] [--seed 3]
Needs:  python-cairo, python-pillow, python-numpy, potrace
"""

import argparse
import html
import json
import math
import os
import random
import re
import subprocess
import tempfile

import cairo
import numpy as np
from PIL import Image, ImageFilter

FONT_DIR = "/usr/share/inkscape/extensions/svg_fonts"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

P = dict(
    weight=0.27,        # marker width as a fraction of cap height
    width_swell=0.13,   # ± width variation along a stroke
    tremor=0.035,       # skeleton wobble, fraction of cap height
    rot=3.2,            # ± degrees per-frame letter rotation
    shift=0.025,        # ± per-frame letter shift, fraction of cap height
    lc_height=0.80,     # lowercase x-height as a fraction of cap height
    lc_widen=1.12,      # lowercase horizontal stretch
    track=0.10,         # extra letter spacing, fraction of cap height
    px_cap=220,         # raster resolution: cap height in pixels
    rough=0.22,         # edge roughness
)


# ── skeleton font ────────────────────────────────────────────────────────────

def flatten_path(d):
    """M/L/C (absolute) → list of polylines; cubics are sampled."""
    toks = re.findall(r"[MLCmlc]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?", d)
    strokes, cur, cmd, i = [], None, None, 0
    while i < len(toks):
        t = toks[i]
        if t in "MLCmlc":
            cmd = t.upper()
            i += 1
            continue
        if cmd == "C":
            if i + 5 >= len(toks):
                break
            c1 = (float(toks[i]), float(toks[i + 1]))
            c2 = (float(toks[i + 2]), float(toks[i + 3]))
            p3 = (float(toks[i + 4]), float(toks[i + 5]))
            p0 = cur[-1]
            for k in range(1, 9):
                u = k / 8
                a, b, c, e = (1 - u) ** 3, 3 * u * (1 - u) ** 2, 3 * u * u * (1 - u), u ** 3
                cur.append((a * p0[0] + b * c1[0] + c * c2[0] + e * p3[0],
                            a * p0[1] + b * c1[1] + c * c2[1] + e * p3[1]))
            i += 6
            continue
        if i + 1 >= len(toks) or toks[i + 1] in "MLCmlc":
            i += 1
            continue
        pt = (float(toks[i]), float(toks[i + 1]))
        i += 2
        if cmd == "M":
            cur = [pt]
            strokes.append(cur)
            cmd = "L"
        else:
            cur.append(pt)
    return strokes


def parse_font(path):
    src = open(path, encoding="utf-8").read()
    attrs = lambda s: {k: html.unescape(v) for k, v in re.findall(r'([\w:-]+)="([^"]*)"', s)}
    font = attrs(re.search(r"<font\s([^>]*)>", src).group(1))
    default_adv = float(font.get("horiz-adv-x", 500))
    glyphs = {}
    for m in re.finditer(r"<glyph\s([^>]*?)/?>", src):
        a = attrs(m.group(1))
        u = a.get("unicode")
        if u and len(u) == 1:
            glyphs[u] = {"name": a.get("glyph-name", "u%04x" % ord(u)),
                         "adv": float(a.get("horiz-adv-x", default_adv)),
                         "strokes": flatten_path(a.get("d", ""))}
    top = lambda ch: max(y for s in glyphs[ch]["strokes"] for _, y in s)
    return glyphs, {"cap": top("H"), "xh": top("x"), "asc_lc": top("l")}


def unicase(strokes, m):
    """Lift lowercase toward cap height: piecewise-linear vertical remap."""
    cap, xh = m["cap"], m["xh"]
    xh2 = cap * P["lc_height"]
    asc2 = cap * 1.06
    def fy(y):
        if y <= 0:
            return y * 0.9
        if y <= xh:
            return y * xh2 / xh
        return xh2 + (y - xh) * (asc2 - xh2) / max(1, m["asc_lc"] - xh)
    return [[(x * P["lc_widen"], fy(y)) for x, y in s] for s in strokes]


# ── geometry helpers ─────────────────────────────────────────────────────────

def resample(pts, step):
    if len(pts) < 2:
        return list(pts)
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        n = max(1, int(math.dist(a, b) / step))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
    return out


class Noise2:
    def __init__(self, rng, freq):
        self.w = [(rng.uniform(.5, 1.5) * freq, rng.uniform(.5, 1.5) * freq,
                   rng.uniform(0, 6.3), rng.uniform(0, 6.3)) for _ in range(4)]

    def __call__(self, x, y):
        dx = sum(math.sin(x * fx + y * fy + p) for fx, fy, p, _ in self.w) / 2
        dy = sum(math.sin(x * fy - y * fx + q) for fx, fy, _, q in self.w) / 2
        return dx, dy


def wobble(strokes, rng, unit):
    """Per-frame redraw: tremor + small rigid rotate/shift/scale about centre."""
    pts = [p for s in strokes for p in s] or [(0, 0)]
    cx = (min(p[0] for p in pts) + max(p[0] for p in pts)) / 2
    cy = (min(p[1] for p in pts) + max(p[1] for p in pts)) / 2
    ang = math.radians(rng.uniform(-P["rot"], P["rot"]))
    sc = 1 + rng.uniform(-0.03, 0.03)
    sh = (rng.uniform(-1, 1) * P["shift"] * unit, rng.uniform(-1, 1) * P["shift"] * unit)
    nz = Noise2(rng, 2.2 / unit)
    amp = P["tremor"] * unit
    ca, sa = math.cos(ang), math.sin(ang)
    out = []
    for s in strokes:
        o = []
        for x, y in resample(s, unit * 0.04):
            dx, dy = nz(x, y)
            x, y = x + dx * amp, y + dy * amp
            x, y = x - cx, y - cy
            o.append((cx + sc * (x * ca - y * sa) + sh[0], cy + sc * (x * sa + y * ca) + sh[1]))
        out.append(o)
    return out


# ── raster: marker + roughness ──────────────────────────────────────────────

def render_marker(strokes, width, rng, k):
    """strokes in y-up units → (binary image, origin_x, origin_y_top) in units."""
    pts = [p for s in strokes for p in s]
    pad = width * 1.2
    x0, x1 = min(p[0] for p in pts) - pad, max(p[0] for p in pts) + pad
    y0, y1 = min(p[1] for p in pts) - pad, max(p[1] for p in pts) + pad
    W, H = int((x1 - x0) * k) + 1, int((y1 - y0) * k) + 1
    surf = cairo.ImageSurface(cairo.FORMAT_A8, W, H)
    c = cairo.Context(surf)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    to_px = lambda p: ((p[0] - x0) * k, (y1 - p[1]) * k)

    for s in strokes:
        s = [to_px(p) for p in s]
        wbase = width * k * rng.uniform(0.9, 1.08)
        ph, fr = rng.uniform(0, 6.3), rng.uniform(0.008, 0.02)
        if len(s) == 1:
            c.arc(*s[0], wbase * 0.62, 0, 2 * math.pi)
            c.fill()
            continue
        acc = 0.0
        for a, b in zip(s, s[1:]):
            acc += math.dist(a, b)
            c.set_line_width(wbase * (1 + P["width_swell"] * math.sin(acc * fr + ph)))
            c.move_to(*a)
            c.line_to(*b)
            c.stroke()
        # blunt, slightly skewed ends (a square cap rotated a bit)
        for end, prev in ((s[0], s[min(3, len(s) - 1)]), (s[-1], s[max(-4, -len(s))])):
            dx, dy = end[0] - prev[0], end[1] - prev[1]
            n = math.hypot(dx, dy) or 1
            ux, uy = dx / n, dy / n
            ang = rng.uniform(-0.35, 0.35)
            ux, uy = ux * math.cos(ang) - uy * math.sin(ang), ux * math.sin(ang) + uy * math.cos(ang)
            hw, ext = wbase / 2, wbase * 0.42
            c.move_to(end[0] - uy * hw, end[1] + ux * hw)
            c.line_to(end[0] - uy * hw + ux * ext, end[1] + ux * hw + uy * ext)
            c.line_to(end[0] + uy * hw + ux * ext, end[1] - ux * hw + uy * ext)
            c.line_to(end[0] + uy * hw, end[1] - ux * hw)
            c.close_path()
            c.fill()
    surf.flush()
    buf = np.ndarray((H, surf.get_stride()), np.uint8, surf.get_data())[:, :W].astype(np.float32) / 255
    return buf, x0, y1


def value_noise(shape, cell, rng):
    h, w = shape
    gh, gw = h // cell + 3, w // cell + 3
    g = Image.fromarray((np.array([[rng.random() for _ in range(gw)] for _ in range(gh)]) * 255).astype(np.uint8))
    g = g.resize((gw * cell, gh * cell), Image.BICUBIC)
    return np.asarray(g, np.float32)[:h, :w] / 255 - 0.5


def roughen(a, rng, k_unit):
    img = Image.fromarray((a * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(k_unit * 0.012))
    v = np.asarray(img, np.float32) / 255
    r = P["rough"]
    v = v + value_noise(v.shape, max(3, int(k_unit * 0.05)), rng) * r \
          + value_noise(v.shape, max(2, int(k_unit * 0.018)), rng) * r * 0.35
    return v > 0.5


# ── vector: potrace ─────────────────────────────────────────────────────────

def trace(mask):
    with tempfile.TemporaryDirectory() as td:
        pbm = os.path.join(td, "g.pbm")
        Image.fromarray(((~mask) * 255).astype(np.uint8)).convert("1").save(pbm)
        svg = subprocess.run(["potrace", pbm, "-b", "svg", "-o", "-", "-t", "6", "-a", "1.0", "-O", "0.4"],
                             capture_output=True, text=True, check=True).stdout
    H = mask.shape[0]
    tr = re.search(r'translate\(([-\d.]+),([-\d.]+)\) scale\(([-\d.]+),([-\d.]+)\)', svg)
    tx, ty, sx, sy = map(float, tr.groups()) if tr else (0, H, 0.1, -0.1)
    ds = " ".join(re.findall(r'<path d="([^"]*)"', svg, re.S))
    return absolute_path(ds, lambda x, y: (tx + sx * x, ty + sy * y))


def absolute_path(d, xf):
    """Potrace emits relative m/l/c; return absolute point lists per command."""
    toks = re.findall(r"[MmLlCcZz]|-?\d+(?:\.\d+)?", d)
    out, i, cmd = [], 0, None
    cx = cy = sx = sy = 0.0
    while i < len(toks):
        t = toks[i]
        if t.isalpha():
            cmd = t
            i += 1
            if cmd in "Zz":
                out.append(("Z",))
                cx, cy = sx, sy
            continue
        n = {"M": 2, "m": 2, "L": 2, "l": 2, "C": 6, "c": 6}[cmd]
        v = [float(x) for x in toks[i:i + n]]
        i += n
        rel = cmd.islower()
        if cmd in "Mm":
            cx, cy = (cx + v[0], cy + v[1]) if rel else (v[0], v[1])
            sx, sy = cx, cy
            out.append(("M", xf(cx, cy)))
            cmd = "l" if rel else "L"
        elif cmd in "Ll":
            cx, cy = (cx + v[0], cy + v[1]) if rel else (v[0], v[1])
            out.append(("L", xf(cx, cy)))
        else:
            pts = [(cx + v[j], cy + v[j + 1]) if rel else (v[j], v[j + 1]) for j in (0, 2, 4)]
            cx, cy = pts[2]
            out.append(("C", *[xf(*p) for p in pts]))
    return out


def to_d(cmds, k, ox, oy_top, scale=1.0):
    """pixel commands → SVG path in output units (y-down, origin at baseline-left)."""
    f = lambda p: "%.1f %.1f" % ((p[0] / k + ox) * scale, (p[1] / k - oy_top) * scale)
    parts = []
    for c in cmds:
        parts.append("Z" if c[0] == "Z" else c[0] + " " + " ".join(f(p) for p in c[1:]))
    return " ".join(parts)


def make_frames(strokes, unit, width, frames, seed, out_scale):
    """unit = cap height (letters) or doodle size; output scaled by out_scale."""
    k = P["px_cap"] / unit
    ds = []
    for f in range(frames):
        rng = random.Random(seed * 1000 + f)
        w = wobble(strokes, rng, unit)
        img, ox, oy = render_marker(w, width, rng, k)
        mask = roughen(img, rng, P["px_cap"])
        # y-up units → y-down: y_down = -(y_up); oy is the top edge in y-up units
        ds.append(to_d(trace(mask), k, ox, oy, out_scale) if mask.any() else "")
    return ds


# ── doodles (skeletons in a ±50 box, y-up) ──────────────────────────────────

def circle(cx, cy, r, a0=0, a1=2 * math.pi, n=40):
    return [(cx + r * math.cos(a0 + (a1 - a0) * i / n), cy + r * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]


def doodles():
    D = {}
    star = [(42 * math.cos(math.pi / 2 + i * math.pi / 5) * (1 if i % 2 == 0 else 0.45),
             42 * math.sin(math.pi / 2 + i * math.pi / 5) * (1 if i % 2 == 0 else 0.45)) for i in range(11)]
    D["star"] = [star]
    D["sparkle"] = [[(x * f, y * f) for x, y in twinkle()] for f in (0.9, 0.55, 0.25)]
    D["cross"] = [[(-30, -30), (30, 30)], [(-30, 30), (30, -30)]]
    D["dots"] = [[(-28, 10)], [(4, -18)], [(26, 22)]]
    D["burst"] = [[(18 * math.cos(a), 18 * math.sin(a)), (44 * math.cos(a), 44 * math.sin(a))]
                  for a in (math.radians(d) for d in (45, 90, 135))]
    D["swirl"] = [[(r * math.cos(t), r * math.sin(t)) for t, r in
                   ((i * 0.22, 4 + i * 1.05) for i in range(42))]]
    D["squiggle"] = [[(-48 + i * 2.4, 14 * math.sin(i * 0.42)) for i in range(41)]]
    D["heart"] = [[(2.6 * 16 * math.sin(t) ** 3,
                    2.6 * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) + 4)
                   for t in (i * 2 * math.pi / 48 for i in range(49))]]
    D["bolt"] = [[(12, 48), (-16, 2), (10, 4), (-14, -48)]]
    D["note"] = [circle(-14, -30, 8, n=24), circle(-14, -30, 3, n=12),
                 [(-6, -30), (-6, 40), (6, 32), (16, 18)]]
    D["notes"] = [circle(-26, -32, 7, n=20), circle(-26, -32, 2.5, n=10),
                  circle(22, -22, 7, n=20), circle(22, -22, 2.5, n=10),
                  [(-19, -32), (-19, 34), (29, 44), (29, -22)], [(-19, 22), (29, 32)]]
    D["smiley"] = [circle(0, 0, 40), [(-14, 10)], [(14, 10)], circle(0, 2, 22, math.radians(205), math.radians(335), 16)]
    D["ring"] = [circle(0, 0, 30, 0.3, 2 * math.pi + 0.1)]
    D["crown"] = [[(-40, -24), (-44, 26), (-20, 4), (0, 34), (20, 4), (44, 26), (40, -24), (-40, -24)]]
    D["arrow"] = [[(-44, -10), (-10, 6), (20, -4), (42, 10)], [(28, 22), (42, 10), (28, -4)]]
    return D


def marks():
    """Accent skeletons (±50 box, y-up); placed over base letters at runtime."""
    return {
        "acute": [[(-14, -12), (16, 16)]],
        "grave": [[(14, -12), (-16, 16)]],
        "diaeresis": [[(-20, 0)], [(20, 0)]],
        "circumflex": [[(-22, -12), (0, 14), (22, -12)]],
        "caron": [[(-22, 12), (0, -14), (22, 12)]],
        "tilde": [[(-26 + i * 2.6, 9 * math.sin(i * 0.33)) for i in range(21)]],
        "ring": [circle(0, 0, 12, n=20)],
        "cedilla": [[(0, 20), (4, 4), (14, -4), (10, -16), (-6, -20)]],
    }


def twinkle():
    pts = []
    for i in range(4):
        a0 = i * math.pi / 2
        tip = (46 * math.cos(a0), 46 * math.sin(a0))
        nxt = (46 * math.cos(a0 + math.pi / 2), 46 * math.sin(a0 + math.pi / 2))
        for t in range(1, 11):
            u = t / 10  # quadratic curve tip → centre-ish → next tip
            ctrl = (0, 0)
            x = (1 - u) ** 2 * tip[0] + 2 * u * (1 - u) * ctrl[0] + u * u * nxt[0]
            y = (1 - u) ** 2 * tip[1] + 2 * u * (1 - u) * ctrl[1] + u * u * nxt[1]
            pts.append((x, y))
    return [pts[-1]] + pts


# ── output ───────────────────────────────────────────────────────────────────

def anim_svg(frames, vb, title, fps, ink):
    vals = ";".join(frames)
    x, y, w, h = vb
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x:.0f} {y:.0f} {w:.0f} {h:.0f}" '
            f'width="{w / 5:.0f}" height="{h / 5:.0f}"><title>{html.escape(title)}</title>'
            f'<path fill="{ink}" d="{frames[0]}"><animate attributeName="d" values="{vals}" '
            f'dur="{len(frames) / fps:.3f}s" calcMode="discrete" repeatCount="indefinite"/></path></svg>\n')


CHARSET = ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
           "!\"#$%&'()*+,-./:;<=>?@[\\]^_{|}~¡¿«»")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--skeleton", default="EMSReadability")
    ap.add_argument("--frames", type=int, default=4)
    ap.add_argument("--seed", type=int, default=3)
    ap.add_argument("--only", help="limit to these characters (for quick tests)")
    args = ap.parse_args()

    G, m = parse_font(os.path.join(FONT_DIR, args.skeleton + ".svg"))
    cap = m["cap"]
    S = 1000 / cap * 0.62           # output units: cap height = 620 of a 1000 em
    width = P["weight"] * cap
    track = P["track"] * cap

    glyphs = {}
    for i, ch in enumerate(args.only or CHARSET):
        if ch not in G or not G[ch]["strokes"]:
            continue
        g = G[ch]
        strokes = unicase(g["strokes"], m) if ch.islower() else g["strokes"]
        adv = g["adv"] * (P["lc_widen"] if ch.islower() else 1) + track
        # thinner marker where the skeleton has small counters (e, a, @ …)
        w = width * (0.86 if ch.islower() else 1) * {"@": 0.62, "%": 0.8, "&": 0.85, "$": 0.85, "#": 0.8, "e": 0.9}.get(ch, 1)
        frames = make_frames(strokes, cap, w, args.frames, args.seed + i * 7919, S)
        glyphs[ch] = {"name": g["name"], "adv": round(adv * S, 1), "f": frames}
        print(ch, end="", flush=True)
    print()

    dd = {}
    for j, (name, strokes) in enumerate(doodles().items()):
        frames = make_frames(strokes, 100, 100 * 0.13, args.frames, args.seed + 50000 + j * 31, 1.0)
        dd[name] = {"f": frames}
        print(name, end=" ", flush=True)
    print()

    mk = {}
    for j, (name, strokes) in enumerate(marks().items()):
        mk[name] = {"f": make_frames(strokes, 100, 100 * 0.15, args.frames, args.seed + 70000 + j * 17, 1.0)}

    js_dir = os.path.join(ROOT, "qml", "glyphs")
    os.makedirs(js_dir, exist_ok=True)
    meta = {"em": 1000, "cap": 620, "ascent": 760, "descent": 240, "space": round((G[" "]["adv"] if " " in G else 300) * S * 0.8, 1)}
    with open(os.path.join(js_dir, "marker.js"), "w", encoding="utf-8") as f:
        f.write(".pragma library\n// Generated by tools/gen_glyphs.py (skeleton: %s). Do not edit.\n" % args.skeleton)
        f.write("// glyphs[ch] = {adv, f:[pathFrame0..]}  - y-down, baseline at y=0\n")
        f.write("// doodles[name] = {f:[...]}            - centred on 0,0, ~100 units across\n")
        f.write("var meta = " + json.dumps(meta) + ";\n")
        f.write("var glyphs = " + json.dumps({c: {"adv": v["adv"], "f": v["f"]} for c, v in glyphs.items()},
                                             ensure_ascii=False, separators=(",", ":")) + ";\n")
        f.write("var doodles = " + json.dumps(dd, separators=(",", ":")) + ";\n")
        f.write("var marks = " + json.dumps(mk, separators=(",", ":")) + ";\n")

    gdir = os.path.join(ROOT, "glyphs")
    svgdir = os.path.join(gdir, "svg")
    os.makedirs(svgdir, exist_ok=True)
    for old in os.listdir(svgdir):
        os.remove(os.path.join(svgdir, old))
    cells = []
    fps = 3
    for ch, v in glyphs.items():
        fn = "%04x-%s.svg" % (ord(ch), re.sub(r"[^\w-]", "_", v["name"]))
        with open(os.path.join(svgdir, fn), "w") as f:
            f.write(anim_svg(v["f"], (-80, -820, v["adv"] + 160, 1100), ch, fps, "#137a6f"))
        cells.append((fn, ch))
    for name, v in dd.items():
        fn = "doodle-%s.svg" % name
        with open(os.path.join(svgdir, fn), "w") as f:
            f.write(anim_svg(v["f"], (-75, -75, 150, 150), name, fps, "#137a6f"))
        cells.append((fn, name))
    with open(os.path.join(gdir, "preview.html"), "w") as f:
        f.write("<!doctype html><meta charset=utf-8><title>ink-lyrics glyphs</title><style>"
                "body{background:#f3f0e8;font:13px sans-serif;color:#888;margin:24px}main{display:flex;flex-wrap:wrap;gap:6px}"
                "figure{margin:0;text-align:center}img{height:120px;display:block}</style>"
                f"<h3>{len(glyphs)} glyphs · {len(dd)} doodles · {args.frames} boil frames @ {fps} fps</h3><main>"
                + "".join(f'<figure><img src="svg/{fn}"><figcaption>{html.escape(c)}</figcaption></figure>' for fn, c in cells)
                + "</main>")
    for stale in ("allure", "felix"):           # outputs of the earlier stroke-writing version
        p = os.path.join(js_dir, stale + ".js")
        if os.path.exists(p):
            os.remove(p)
    print(f"→ qml/glyphs/marker.js, glyphs/svg/ ({len(cells)} files), glyphs/preview.html")


if __name__ == "__main__":
    main()
