#!/usr/bin/env python3
"""Generate Traymeister 0.2.0 tray textures (uncompressed 32-bit TGA, bottom-left origin)
and a 2x preview sheet. Shared slice constants must match SLICES in Traymeister.lua.

Usage: python3 tools/traymeister_media.py [--preview OUT.png]
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
MEDIA = os.path.join(REPO, "Traymeister", "media")
DESIGN = "/workspace/buttontray/design"

S = 2  # texture pixels per 1x UI unit

# name: (texW, texH, refW, refH, left, right, top, bottom, outset, center)
SLICES = {
    "fill":      (128, 256, 60, 80, 9, 9, 9, 31, 0, True),
    "neon-rim":  (128, 128, 50, 50, 16, 16, 16, 16, 5, False),
    "neon-glow": (256, 256, 80, 80, 32, 32, 32, 32, 24, False),
}

SLOT, GAP, PAD, FOOT = 31, 4, 8, 22
RADIUS = 8

CYAN = np.array([135, 204, 255], float)
erfc = np.vectorize(math.erfc)


# ---------------------------------------------------------------- helpers
def write_tga(path, rgba):
    rgba = np.clip(np.round(rgba), 0, 255).astype(np.uint8)
    h, w = rgba.shape[:2]
    head = bytes([0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                  w & 255, w >> 8, h & 255, h >> 8, 32, 8])
    body = rgba[::-1, :, [2, 1, 0, 3]].tobytes()
    with open(path, "wb") as f:
        f.write(head + body)


def read_tga_check(path):
    b = open(path, "rb").read()
    w, h = b[12] | (b[13] << 8), b[14] | (b[15] << 8)
    assert b[2] == 2 and b[16] == 32 and (b[17] & 0x0F) == 8, path
    assert (b[17] & 0x20) == 0, "expected bottom-left origin"
    assert len(b) == 18 + w * h * 4, path
    assert w & (w - 1) == 0 and h & (h - 1) == 0, "power of two"
    return w, h


def canvas(w, h):
    return np.zeros((h, w, 4), float)


def grid_1x(w_px, h_px):
    """Pixel-centre coordinates in 1x units for a w_px by h_px texture area."""
    yy, xx = np.mgrid[0:h_px, 0:w_px].astype(float)
    return (xx + 0.5) / S, (yy + 0.5) / S


def rrect_sdf(x, y, x0, y0, x1, y1, r):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
    qx, qy = np.abs(x - cx) - hx, np.abs(y - cy) - hy
    out = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))
    inside = np.minimum(np.maximum(qx, qy), 0)
    return out + inside - r


def band(d, lo, hi):
    """Pixel coverage of distance band [lo, hi] (1x units), antialiased."""
    px = 1.0 / S
    return np.clip((hi - d) / px + 0.5, 0, 1) - np.clip((lo - d) / px + 0.5, 0, 1)


def over(dst, rgb, a):
    """Straight-alpha 'over' compositing of a layer onto dst (H, W, 4)."""
    a = np.clip(a, 0, 1)[..., None]
    da = dst[..., 3:4] / 255.0
    oa = a + da * (1 - a)
    rgb = np.broadcast_to(np.asarray(rgb, float), dst[..., :3].shape)
    col = np.where(oa > 1e-6, (rgb * a + dst[..., :3] * da * (1 - a)) / np.maximum(oa, 1e-6), 0)
    dst[..., :3] = col
    dst[..., 3:4] = oa * 255.0
    return dst


def bleed(img, rgb):
    m = img[..., 3] < 1
    img[m, 0:3] = rgb
    return img


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- tray pieces
def make_fill():
    texW, texH, rw, rh, l, r, t, b, o, _ = SLICES["fill"]
    img = canvas(texW, texH)
    w_px, h_px = rw * S, rh * S
    x, y = grid_1x(w_px, h_px)
    d = rrect_sdf(x, y, 0, 0, rw, rh, RADIUS)
    cover = np.clip(0.5 - d * S, 0, 1)
    # vertical dark glass gradient #1B2027 -> #0C0E11
    top, bot = np.array([27, 32, 39], float), np.array([12, 14, 17], float)
    k = (y / rh)[..., None]
    glass = top * (1 - k) + bot * k
    # the hole: 8,8 to (rw-8),(rh-30); inner 1 px lip
    hx0, hy0, hx1, hy1 = PAD, PAD, rw - PAD, rh - PAD - FOOT
    in_hole = (x >= hx0) & (x < hx1) & (y >= hy0) & (y < hy1)
    lip = in_hole & ((x < hx0 + 1) | (x >= hx1 - 1) | (y < hy0 + 1) | (y >= hy1 - 1))
    rgb = glass.copy()
    a = cover.copy()
    # 16% dark scrim in the hole
    scrim = np.array([16, 22, 28], float)
    rgb[in_hole] = scrim
    a[in_hole] = 0.16
    # 1 px cyan lip (rgba 135,204,255,.32) over the scrim
    la = 0.32
    sa = 0.16
    oa = la + sa * (1 - la)
    rgb[lip] = (CYAN * la + scrim * sa * (1 - la)) / oa
    a[lip] = oa
    # footer hairline 8 px under the hole, rgba(135,204,255,.18) over solid glass
    hair = (y >= hy1 + PAD) & (y < hy1 + PAD + 1) & (cover > 0)
    rgb[hair] = rgb[hair] * (1 - 0.18) + CYAN * 0.18
    piece = np.dstack([rgb, a * 255.0])
    img[:h_px, :w_px] = piece
    return bleed(img, [20, 24, 30])


def make_rim():
    texW, texH, rw, rh, l, r, t, b, o, _ = SLICES["neon-rim"]
    img = canvas(texW, texH)
    w_px, h_px = rw * S, rh * S
    x, y = grid_1x(w_px, h_px)
    x0, y0, x1, y1 = o, o, rw - o, rh - o
    d = rrect_sdf(x, y, x0, y0, x1, y1, RADIUS)
    layer = canvas(w_px, h_px)
    depth = -d
    # inner glow layers (bottom first), faded out before the slice edge (11 px in)
    fade = 1 - smoothstep(7.0, 10.5, depth)
    inside = (d < 0).astype(float) * np.clip(-d * S + 0.5, 0, 1)
    g2 = 0.18 * 0.5 * erfc((depth - 4) / (9 * math.sqrt(2))) * fade * inside
    over(layer, [80, 170, 230], g2)
    g1 = 0.45 * 0.5 * erfc((depth - 2) / (4 * math.sqrt(2))) * fade * inside
    over(layer, CYAN, g1)
    # top hairline highlight inside (inset 0 1px 0 white .28)
    d_shift = rrect_sdf(x, y, x0, y0 + 1, x1, y1 + 1, RADIUS)
    hi = inside * np.clip(d_shift * S + 0.5, 0, 1)
    over(layer, [255, 255, 255], 0.28 * hi)
    # inner rim light, 1 px
    over(layer, [215, 243, 255], 0.9 * band(d, -1, 0))
    # the tube outside the edge, from the edge outward
    over(layer, [7, 16, 24], band(d, 0, 1))
    over(layer, [215, 243, 255], band(d, 1, 3))
    over(layer, [94, 180, 230], band(d, 3, 4))
    over(layer, [26, 78, 114], band(d, 4, 5))
    img[:h_px, :w_px] = layer
    return bleed(img, CYAN)


def make_glow():
    texW, texH, rw, rh, l, r, t, b, o, _ = SLICES["neon-glow"]
    img = canvas(texW, texH)
    w_px, h_px = rw * S, rh * S
    x, y = grid_1x(w_px, h_px)
    d = rrect_sdf(x, y, o, o, rw - o, rh - o, RADIUS)
    outside = np.clip(d * S + 0.5, 0, 1)
    fade = 1 - smoothstep(16.0, 23.5, d)
    layer = canvas(w_px, h_px)
    blooms = [  # (alpha, spread, blur, colour), bottom first
        (0.32, 14, 40, [80, 170, 230]),
        (0.55, 8, 22, CYAN),
        (0.85, 3, 10, CYAN),
        (0.95, 1, 4, [190, 236, 255]),
    ]
    for amp, spread, blur, col in blooms:
        sig = blur / 2.0
        a = amp * 0.5 * erfc((d - spread) / (sig * math.sqrt(2))) * outside * fade
        over(layer, col, a)
    img[:h_px, :w_px] = layer
    return bleed(img, CYAN)


# ---------------------------------------------------------------- small art
def supersample(fn, size, ss=4):
    yy, xx = np.mgrid[0:size * ss, 0:size * ss].astype(float)
    x = (xx + 0.5) / ss
    y = (yy + 0.5) / ss
    m = fn(x, y).astype(float)
    return m.reshape(size, ss, size, ss).mean(axis=(1, 3))


def ring_mask(size, r, w):
    c = size / 2
    return supersample(lambda x, y: np.abs(np.hypot(x - c, y - c) - r) <= w / 2, size)


def make_slot_ring():
    # displayed 36x36 around a 31 px slot; ring at 17 px radius, 1 px wide
    k = 64 / 36
    a = ring_mask(64, 17 * k, 1.0 * k)
    img = canvas(64, 64)
    img[..., :3] = 255
    img[..., 3] = a * 255
    return img


def make_dash_ring():
    k = 64 / 36
    c = 32

    def fn(x, y):
        rr = np.hypot(x - c, y - c)
        ang = (np.arctan2(y - c, x - c) + math.pi) / (2 * math.pi)
        dash = (ang * 14) % 1.0 < 0.55
        return (np.abs(rr - 17 * k) <= 0.8 * k) & dash

    a = supersample(fn, 64)
    img = canvas(64, 64)
    img[..., :3] = 255
    img[..., 3] = a * 255
    return img


def make_eye():
    # 32x32, displayed 16x16. Almond outline plus a pupil, white (tinted in game).
    c = 16.0

    def lid(x, y):
        u = (x - c) / 13.0
        hgt = 8.0 * np.clip(1 - u * u, 0, 1)
        return np.abs(np.abs(y - c) - hgt) <= 1.25

    def pupil(x, y):
        return np.hypot(x - c, y - c) <= 4.2

    a = np.maximum(supersample(lid, 32) * (np.abs(np.arange(32)[None, :] + 0.5 - c) <= 13.5), supersample(pupil, 32))
    img = canvas(32, 32)
    img[..., :3] = 255
    img[..., 3] = np.clip(a, 0, 1) * 255
    return img


def load_icon():
    im = Image.open(os.path.join(DESIGN, "icon-64.tga")).convert("RGBA")
    return np.asarray(im).astype(float)


RING_ICONS = os.path.join(DESIGN, "ring-icons")
GLYPH_SRC = os.path.join(RING_ICONS, "concept-peeking-rings-128.png")
# The glyph is 16 px inside the 31 px button, top-left at 7,7 (Robin's ring31 placement).
GLYPH_UI, GLYPH_AT, BTN_UI = 16, 7, 31


def make_empty_ring(icon):
    """Robin's steel ring with a plain dark well: the lattice and its lip are painted out."""
    yy, xx = np.mgrid[0:64, 0:64].astype(float)
    rr = np.hypot(xx + 0.5 - 32, yy + 0.5 - 32)
    out = icon.copy()
    # radial well colour taken from the clean band of the original well (r 15.5 to 23.5)
    prof = []
    for k in range(16, 24):
        m = (rr >= k - 0.5) & (rr < k + 0.5)
        prof.append(icon[m][:, :3].mean(axis=0))
    prof = np.array(prof)
    ks = np.arange(16, 24, dtype=float)
    r_clamped = np.clip(rr, 16, 23)
    col = np.stack([np.interp(r_clamped, ks, prof[:, c]) for c in range(3)], axis=-1)
    # faint top-down sheen like the source well
    sheen = (1.06 - 0.12 * (yy / 64.0))[..., None]
    col = np.clip(col * sheen, 0, 255)
    m = rr < 23.5
    out[m, :3] = col[m]
    out[m, 3] = 255
    return out


def make_glyph():
    """32x32 render of the 128 px Peeking Rings art, shown at 16x16 in game."""
    im = Image.open(GLYPH_SRC).convert("RGBA")
    # premultiply before the downscale so transparent edges do not go dark
    a = np.asarray(im).astype(float)
    pm = a.copy()
    pm[..., :3] *= a[..., 3:4] / 255.0
    pm_im = Image.fromarray(np.clip(pm, 0, 255).astype(np.uint8), "RGBA")
    small = np.asarray(pm_im.resize((32, 32), Image.LANCZOS)).astype(float)
    al = small[..., 3:4] / 255.0
    rgb = np.where(al > 1e-3, small[..., :3] / np.maximum(al, 1e-3), 0)
    out = np.dstack([np.clip(rgb, 0, 255), small[..., 3]])
    return bleed(out, [135, 204, 255])


def glyph_on_64(glyph):
    """Place the glyph where the game draws it, in the 64 px button texture space."""
    k = 64.0 / BTN_UI
    size = GLYPH_UI * k
    at = GLYPH_AT * k
    big = 256
    f = big / 64.0
    gl = Image.fromarray(np.clip(glyph, 0, 255).astype(np.uint8), "RGBA").resize(
        (int(round(size * f)), int(round(size * f))), Image.LANCZOS)
    cv = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    cv.alpha_composite(gl, (int(round(at * f)), int(round(at * f))))
    return np.asarray(cv.resize((64, 64), Image.LANCZOS)).astype(float)


def make_edge_lit(glyph):
    """Additive overlay for the open state: a brighter glyph and a faint cyan inner ring."""
    g = glyph_on_64(glyph)
    lum = g[..., :3].mean(axis=2) / 255.0
    ga = g[..., 3] / 255.0
    bright = np.clip(ga * (0.35 + 0.65 * lum), 0, 1)
    inner = ring_mask(64, 23.2, 1.6)
    img = canvas(64, 64)
    # cyan-tinted lift for the glyph, so the front ring stays cyan instead of going white
    lift = np.clip(0.30 * bright, 0, 1)
    ring = np.clip(0.38 * inner, 0, 1)
    a = np.clip(lift + ring * (1 - lift), 0, 1)
    col = np.array([150, 210, 255], float) * lift[..., None] + CYAN * (ring * (1 - lift))[..., None]
    img[..., :3] = np.where(a[..., None] > 1e-3, col / np.maximum(a[..., None], 1e-3), CYAN)
    img[..., 3] = a * 255
    return img


def make_edge_glow():
    # displayed 44x44 under the 31 px button; peak at the steel ring's outer edge
    yy, xx = np.mgrid[0:64, 0:64].astype(float)
    rr = np.hypot(xx + 0.5 - 32, yy + 0.5 - 32)
    peak = 15.5 * 64 / 44
    a = np.exp(-((rr - peak) ** 2) / (2 * 3.6 ** 2))
    a = a * (1 - smoothstep(29.0, 31.8, rr))
    img = canvas(64, 64)
    img[..., :3] = CYAN
    img[..., 3] = np.clip(a, 0, 1) * 255
    return img


# ---------------------------------------------------------------- preview
def nine(dst, tex, spec, x, y, w, h, mode, d=2, tint=None):
    """Draw a 9-slice like the Lua does. (x, y, w, h) is the well box in dst pixels at scale d."""
    texW, texH, rw, rh, l, r, t, b, o, center = spec
    sx = [0, l * S, rw * S - r * S, rw * S]
    sy = [0, t * S, rh * S - b * S, rh * S]
    tx = [x - o * d, x - o * d + l * d, x + w + o * d - r * d, x + w + o * d]
    ty = [y - o * d, y - o * d + t * d, y + h + o * d - b * d, y + h + o * d]
    for row in range(3):
        for col in range(3):
            if not center and row == 1 and col == 1:
                continue
            src = tex[sy[row]:sy[row + 1], sx[col]:sx[col + 1]]
            tw, th = int(round(tx[col + 1] - tx[col])), int(round(ty[row + 1] - ty[row]))
            if tw <= 0 or th <= 0:
                continue
            im = Image.fromarray(np.clip(src, 0, 255).astype(np.uint8), "RGBA").resize((tw, th), Image.BILINEAR)
            put(dst, np.asarray(im).astype(float), int(round(tx[col])), int(round(ty[row])), mode, tint)


def put(dst, src, x, y, mode="BLEND", tint=None, alpha=1.0):
    h, w = src.shape[:2]
    H, W = dst.shape[:2]
    x0, y0, x1, y1 = max(x, 0), max(y, 0), min(x + w, W), min(y + h, H)
    if x1 <= x0 or y1 <= y0:
        return
    s = src[y0 - y:y1 - y, x0 - x:x1 - x]
    rgb = s[..., :3]
    if tint is not None:
        rgb = rgb * (np.asarray(tint[:3], float))
        alpha = alpha * (tint[3] if len(tint) > 3 else 1)
    a = (s[..., 3:4] / 255.0) * alpha
    reg = dst[y0:y1, x0:x1, :3]
    if mode == "ADD":
        reg[:] = np.clip(reg + rgb * a, 0, 255)
    else:
        reg[:] = reg * (1 - a) + rgb * a


def scaled(tex, w, h):
    im = Image.fromarray(np.clip(tex, 0, 255).astype(np.uint8), "RGBA").resize((w, h), Image.LANCZOS)
    return np.asarray(im).astype(float)


def stand_in_slot(size, face, blank=False):
    """A rough native-looking slot: dark face plus a brass ring. Stand-in only."""
    ss = 4
    n = size * ss
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    c = n / 2
    rr = np.hypot(xx + 0.5 - c, yy + 0.5 - c) / ss
    R = size / 2
    img = np.zeros((n, n, 4), float)
    facem = rr <= R * 0.70
    ringm = (rr > R * 0.70) & (rr <= R * 0.98)
    shade = np.clip(1 - (yy / n) * 0.6, 0.35, 1)[..., None]
    if not blank:
        img[facem, :3] = (np.array(face, float) * shade)[facem]
        img[facem, 3] = 255
    else:
        img[facem, :3] = [12, 12, 14]
        img[facem, 3] = 255
    brass = np.array([196, 160, 82], float)
    t = np.clip((rr - R * 0.70) / (R * 0.28), 0, 1)
    ringc = brass * (0.55 + 0.6 * np.sin(t * math.pi))[..., None] * (1.15 - (yy / n) * 0.5)[..., None]
    img[ringm, :3] = np.clip(ringc, 0, 255)[ringm]
    img[ringm, 3] = 255
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGBA").resize((size, size), Image.LANCZOS)
    return np.asarray(im).astype(float)


def draw_button(dst, tex, x, y, hover, opened, d):
    """Draw the edge button with its top-left at x, y in dst pixels, at d pixels per UI unit."""
    bsz = BTN_UI * d
    gsz = 44 * d
    a = (0.55 if hover else 0) + (0.4 if opened else 0)
    if a > 0:
        off = (gsz - bsz) // 2
        put(dst, scaled(tex["edge-glow"], gsz, gsz), x - off, y - off, "ADD", tint=(1, 1, 1, min(a, 0.8)))
    put(dst, scaled(tex["edge"], bsz, bsz), x, y, "BLEND")
    gs = GLYPH_UI * d
    go = GLYPH_AT * d
    put(dst, scaled(tex["glyph"], gs, gs), x + go, y + go, "BLEND")
    if opened:
        put(dst, scaled(tex["edge-lit"], bsz, bsz), x, y, "ADD")


def ring_preview(out_path, tex):
    """Idle, hover, open at true 1x and as a 4x nearest zoom of that 1x render, plus a smooth 4x render."""
    states = [("idle", False, False), ("hover", True, False), ("open", False, True)]
    font_p = "/usr/share/fonts/truetype/sand-box/google/Archivo Narrow/ArchivoNarrow-VariableFont_wght.ttf"
    serif_p = "/usr/share/fonts/truetype/sand-box/google/Marcellus/Marcellus-Regular.ttf"
    terr = Image.open(os.path.join(DESIGN, "art", "minimap-terrain.jpg")).convert("RGB")
    W, H = 960, 760
    sheet = np.zeros((H, W, 3), float)
    sheet[:] = [11, 14, 18]
    # 1x row on a map crop
    cell1 = 48
    for k, (name, hov, opn) in enumerate(states):
        bgc = np.asarray(terr.crop((300 + k * 60, 300, 300 + k * 60 + cell1, 300 + cell1))).astype(float) * 0.75
        tile = bgc.copy()
        draw_button(tile, tex, (cell1 - BTN_UI) // 2, (cell1 - BTN_UI) // 2, hov, opn, 1)
        x0, y0 = 220 + k * 260, 120
        sheet[y0:y0 + cell1, x0:x0 + cell1] = tile
        # 4x nearest zoom of the exact 1x pixels
        z = np.asarray(Image.fromarray(np.clip(tile, 0, 255).astype(np.uint8)).resize((cell1 * 4, cell1 * 4), Image.NEAREST)).astype(float)
        x1, y1 = 220 + k * 260 - 72, 220
        sheet[y1:y1 + cell1 * 4, x1:x1 + cell1 * 4] = z
        # smooth 4x render (how it looks at a large UI scale)
        bg4 = np.asarray(terr.crop((300 + k * 60, 300, 300 + k * 60 + cell1, 300 + cell1)).resize((cell1 * 4, cell1 * 4), Image.LANCZOS)).astype(float) * 0.75
        draw_button(bg4, tex, (cell1 * 4 - BTN_UI * 4) // 2, (cell1 * 4 - BTN_UI * 4) // 2, hov, opn, 4)
        y2 = 470
        sheet[y2:y2 + cell1 * 4, x1:x1 + cell1 * 4] = bg4
    img = Image.fromarray(np.clip(sheet, 0, 255).astype(np.uint8))
    dr = ImageDraw.Draw(img)
    f = ImageFont.truetype(font_p, 18)
    fs = ImageFont.truetype(serif_p, 26)
    dr.text((40, 24), "Traymeister 0.2.0 \u00b7 ring button, Peeking Rings", font=fs, fill=(242, 237, 226))
    dr.text((40, 62), "edge.tga (steel ring) + glyph.tga (32x32 from the 128 px art, drawn 16x16) + edge-glow.tga / edge-lit.tga (ADD)",
            font=f, fill=(170, 178, 188))
    for k, (name, _, _) in enumerate(states):
        cx = 220 + k * 260 + 24
        dr.text((cx, 98), name, font=f, fill=(220, 226, 232), anchor="mm")
    dr.text((40, 140), "1x", font=f, fill=(141, 150, 161))
    dr.text((10, 300), "4x of 1x\n(nearest)", font=f, fill=(141, 150, 161))
    dr.text((10, 560), "4x render\n(smooth)", font=f, fill=(141, 150, 161))
    img.save(out_path, optimize=True)
    return out_path


def preview(out_path, tex):
    D = 2
    bg = Image.open(os.path.join(DESIGN, "frame-glass", "glass-ingame-bg.jpg")).convert("RGB")
    W, H = 1200, 720
    bg = bg.resize((W, H), Image.LANCZOS)
    dst = np.asarray(bg).astype(float).copy()
    # slight dim so the sheet reads
    dst *= 0.92
    font_p = "/usr/share/fonts/truetype/sand-box/google/Archivo Narrow/ArchivoNarrow-VariableFont_wght.ttf"
    serif_p = "/usr/share/fonts/truetype/sand-box/google/Marcellus/Marcellus-Regular.ttf"
    faces = [(70, 110, 150), (150, 90, 60), (60, 120, 90), (120, 70, 140), (40, 40, 44),
             (90, 130, 160), (160, 140, 60), (70, 70, 120), (130, 60, 70), (60, 140, 140),
             (110, 110, 110), (150, 100, 150), (80, 150, 80), (40, 40, 44), (100, 80, 60)]
    blanks = {4, 13}

    def tray(x, y, cols, n_live, n_parked, label):
        rows = max(1, math.ceil((n_live + n_parked) / cols))
        used = max(1, min(cols, n_live + n_parked))
        w1 = 2 * PAD + used * SLOT + (used - 1) * GAP
        h1 = PAD + rows * SLOT + (rows - 1) * GAP + PAD + FOOT
        w, h = w1 * D, h1 * D
        nine(dst, tex["neon-glow"], SLICES["neon-glow"], x, y, w, h, "ADD")
        nine(dst, tex["fill"], SLICES["fill"], x, y, w, h, "BLEND")
        nine(dst, tex["neon-rim"], SLICES["neon-rim"], x, y, w, h, "BLEND")
        for i in range(n_live + n_parked):
            c, r = i % cols, i // cols
            cx = x + (PAD + c * (SLOT + GAP)) * D
            cy = y + (PAD + r * (SLOT + GAP)) * D
            parked = i >= n_live
            slot = stand_in_slot(SLOT * D, faces[i % len(faces)], blank=(i in blanks))
            put(dst, slot, cx, cy, "BLEND", alpha=0.42 if parked else 1.0)
            ring_px = 36 * D
            off = (ring_px - SLOT * D) // 2
            if parked:
                put(dst, scaled(tex["dash-ring"], ring_px, ring_px), cx - off, cy - off, "BLEND",
                    tint=(0.55, 0.60, 0.66, 0.9))
            if label == "hover" and i == 6:
                put(dst, scaled(tex["slot-ring"], ring_px, ring_px), cx - off, cy - off, "BLEND",
                    tint=(0.53, 0.80, 1.0, 1.0))
        # footer
        img = Image.fromarray(np.clip(dst, 0, 255).astype(np.uint8))
        dr = ImageDraw.Draw(img)
        f = ImageFont.truetype(font_p, 11 * D)
        txt = str(n_live) if n_parked == 0 else f"{n_live} \u00b7 {n_parked} hidden"
        fy = y + h - (FOOT * D) // 2
        dr.text((x + 14 * D, fy), txt, font=f, fill=(141, 150, 161), anchor="lm")
        dst[:] = np.asarray(img).astype(float)
        eye = scaled(tex["eye"], 16 * D, 16 * D)
        tint = (0.53, 0.80, 1.0, 1.0) if n_parked and label == "hide" else (0.55, 0.60, 0.66, 1.0)
        put(dst, eye, x + w - 20 * D - 8 * D, fy - 8 * D, "BLEND", tint=tint)
        return w, h

    tray(110, 120, 5, 15, 0, "hover")
    tray(640, 120, 5, 13, 2, "hide")
    # edge button states
    bx, by = 130, 560
    states = [("idle", False, False), ("hover", True, False), ("open", False, True), ("open + hover", True, True)]
    for k, (name, hov, opn) in enumerate(states):
        draw_button(dst, tex, bx + k * 150, by, hov, opn, D)
    img = Image.fromarray(np.clip(dst, 0, 255).astype(np.uint8))
    dr = ImageDraw.Draw(img)
    f = ImageFont.truetype(font_p, 22)
    fs = ImageFont.truetype(serif_p, 30)
    dr.text((110, 40), "Traymeister 0.2.0 \u00b7 grid pane textures at 2x", font=fs, fill=(242, 237, 226))
    dr.text((110, 84), "Generated media/*.tga drawn with the addon's 9-slice math. Slot faces are stand-ins; in game the author icons are untouched.",
            font=f, fill=(190, 198, 206))
    dr.text((110, 470), "Default: 15 collected, slot 7 hovered (1 px cyan ring)", font=f, fill=(220, 226, 232))
    dr.text((640, 470), "Hide mode: 13 \u00b7 2 hidden, dimmed to 42% with dashed steel ring", font=f, fill=(220, 226, 232))
    for k, (name, _, _) in enumerate(states):
        dr.text((130 + k * 150 + 31, 640), name, font=f, fill=(220, 226, 232), anchor="mm")
    img.save(out_path, optimize=True)
    return out_path


def main():
    os.makedirs(MEDIA, exist_ok=True)
    icon = load_icon()
    glyph = make_glyph()
    tex = {
        "fill": make_fill(),
        "neon-rim": make_rim(),
        "neon-glow": make_glow(),
        "slot-ring": make_slot_ring(),
        "dash-ring": make_dash_ring(),
        "eye": make_eye(),
        "edge": make_empty_ring(icon),
        "glyph": glyph,
        "edge-lit": make_edge_lit(glyph),
        "edge-glow": make_edge_glow(),
    }
    for name, img in tex.items():
        path = os.path.join(MEDIA, name + ".tga")
        write_tga(path, img)
        w, h = read_tga_check(path)
        print(f"{name}.tga {w}x{h} {os.path.getsize(path)} bytes")
    opts = dict(zip(sys.argv[1::2], sys.argv[2::2]))
    if "--preview" in opts:
        out = opts["--preview"]
        os.makedirs(os.path.dirname(out), exist_ok=True)
        print("preview", preview(out, tex))
    if "--ring-preview" in opts:
        out = opts["--ring-preview"]
        os.makedirs(os.path.dirname(out), exist_ok=True)
        print("ring preview", ring_preview(out, tex))

if __name__ == "__main__":
    main()
