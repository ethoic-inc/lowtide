"""Render the Lowtide app icon.

A moon setting into still water; its reflection is a sound wave.

Drawn with signed distance fields at 3x and filtered down, mixed in linear
light with OKLab gradients, a soft bloom on the bright parts and a touch of
grain so the dark gradients never band.

    python3 -m venv .venv && .venv/bin/pip install numpy scipy pillow
    .venv/bin/python Brand/make-icon.py App/Assets.xcassets/AppIcon.appiconset

Writes AppIcon.png (light), AppIcon-Dark.png and AppIcon-Tinted.png.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

OUT = 1024
SS = 3                      # supersampling factor
N = OUT * SS
RNG = np.random.default_rng(7)

# Layout, in 0–1 units of the canvas.
CX = 0.5
HORIZON = 0.55
MOON_R = 0.235
BAR_COUNT = 9
# Wave heights for the bars, left to right, before the circular envelope.
WAVE = [0.50, 0.78, 0.62, 0.94, 1.00, 0.86, 0.70, 0.84, 0.56]


# ---------- colour helpers (sRGB <-> linear <-> OKLab) ----------

def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def to_linear(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


_M1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                [0.2119034982, 0.6806995451, 0.1073969566],
                [0.0883024619, 0.2817188376, 0.6299787005]])
_M2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                [1.9779984951, -2.4285922050, 0.4505937099],
                [0.0259040371, 0.7827717662, -0.8086757660]])


def lin_to_oklab(c):
    return np.einsum('ij,...j', _M2, np.cbrt(np.einsum('ij,...j', _M1, c)))


def oklab_to_lin(c):
    return np.einsum('ij,...j', np.linalg.inv(_M1), np.einsum('ij,...j', np.linalg.inv(_M2), c) ** 3)


def gradient(t, stops):
    """Vertical gradient through (position, hex) stops, mixed in OKLab."""
    pos = np.array([p for p, _ in stops])
    labs = np.array([lin_to_oklab(to_linear(hex_rgb(h))) for _, h in stops])
    # Gradients here are vertical: build one column, then spread it across.
    col = np.clip(t[:, 0], pos[0], pos[-1])
    out = np.stack([np.interp(col, pos, labs[:, k]) for k in range(3)], -1)
    return np.broadcast_to(np.clip(oklab_to_lin(out), 0, 1)[:, None, :], t.shape + (3,))


def smooth(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)


def cover(d, px):
    """Anti-aliased coverage of a shape from its signed distance."""
    return np.clip(0.5 - d / px, 0, 1)


def over(base, color, alpha):
    a = alpha[..., None]
    return base * (1 - a) + color * a


# ---------- the scene ----------

def render(variant):
    px = 1.0 / N
    y, x = np.mgrid[0:N, 0:N].astype(np.float64)
    x = (x + 0.5) / N
    y = (y + 0.5) / N
    dx = x - CX
    above = y < HORIZON

    # Sky and sea.
    if variant == "light":
        sky = gradient(y / HORIZON, [(0, "#031A23"), (0.55, "#0A3E4A"), (1, "#16717A")])
        sea = gradient((y - HORIZON) / (1 - HORIZON), [(0, "#08333E"), (0.45, "#041D25"), (1, "#010A0E")])
    elif variant == "dark":
        sky = gradient(y / HORIZON, [(0, "#000000"), (1, "#06262D")])
        sea = gradient((y - HORIZON) / (1 - HORIZON), [(0, "#041A20"), (1, "#000000")])
    else:  # tinted: greyscale, the system supplies the colour
        sky = gradient(y / HORIZON, [(0, "#000000"), (1, "#1A1A1A")])
        sea = gradient((y - HORIZON) / (1 - HORIZON), [(0, "#111111"), (1, "#000000")])
    img = np.where(above[..., None], sky, sea)

    mono = variant == "tinted"
    moon_hi = to_linear(hex_rgb("#FFFFFF" if mono else "#FBFFFE"))
    moon_lo = to_linear(hex_rgb("#D8D8D8" if mono else "#BFEFEA"))
    amber = to_linear(hex_rgb("#E6E6E6" if mono else "#FFC07A"))
    teal = to_linear(hex_rgb("#BFBFBF" if mono else "#7FE3DC"))

    # Light that the bloom pass will spread. Kept separate from the image.
    glow = np.zeros_like(img)

    # Atmospheric halo around the moon, above the water.
    r = np.hypot(dx, (y - HORIZON) * 1.05)
    halo = np.exp(-((r - MOON_R) / 0.16).clip(0) ** 2 * 1.0) * above * smooth(MOON_R - 0.01, MOON_R + 0.02, r)
    img = img + (teal * (0.10 if variant == "light" else 0.06)) * halo[..., None]

    # The moon: a half disc resting on the horizon.
    d_moon = np.hypot(dx, y - HORIZON) - MOON_R
    moon_a = cover(d_moon, px) * cover(y - HORIZON, px)
    # Lit from upper left, warming toward the waterline.
    shade = smooth(-0.2, 0.25, np.hypot(dx + 0.08, y - (HORIZON - 0.17)))
    moon = moon_hi * (1 - shade[..., None]) + moon_lo * shade[..., None]
    warm = smooth(HORIZON - 0.09, HORIZON, y)[..., None]
    moon = moon * (1 - warm * 0.55) + amber * warm * 0.55
    img = over(img, moon, moon_a)
    glow += moon * moon_a[..., None]

    # Warm seam where moon meets water.
    seam = np.exp(-((y - HORIZON) / 0.0035) ** 2) * np.exp(-(dx / (MOON_R * 1.15)) ** 2)
    img = img + amber[None, None, :] * (seam * 0.9)[..., None]
    glow += amber * (seam * 1.2)[..., None]
    # Thin horizon line across the whole width.
    line = np.exp(-((y - HORIZON) / 0.0012) ** 2) * 0.22
    img = img + teal * line[..., None]

    # The reflection: rounded bars inside the mirrored half disc, heights from WAVE.
    span = 2 * MOON_R * 0.96
    pitch = span / BAR_COUNT
    bar_w = pitch * 0.5
    gap_top = 0.016
    bars = np.zeros((N, N))
    for i, w in enumerate(WAVE):
        bx = CX - span / 2 + pitch * (i + 0.5)
        # The circle's depth at this x, so the bars outline a mirrored moon.
        env = np.sqrt(max(MOON_R ** 2 - (bx - CX) ** 2, 0))
        h = max(env * w, bar_w * 1.2)
        top = HORIZON + gap_top
        # Signed distance to a vertical capsule from top to top+h.
        cy_ = np.clip(y, top + bar_w / 2, top + h - bar_w / 2)
        d = np.hypot(x - bx, y - cy_) - bar_w / 2
        bars = np.maximum(bars, cover(d, px))
    depth = smooth(HORIZON, HORIZON + MOON_R * 1.05, y)
    # Warm only at the very top, then moonlight, cooling to teal with depth.
    warm_top = (1 - smooth(0, 0.18, depth))[..., None] * 0.45
    cool = depth[..., None] * 0.7
    bar_col = moon_hi * (1 - cool) + teal * cool
    bar_col = bar_col * (1 - warm_top) + amber * warm_top
    bar_a = bars * (1 - 0.55 * depth)
    img = over(img, bar_col, bar_a)
    glow += bar_col * (bar_a * 0.6)[..., None]

    # A few faint ripples out on the water, either side of the reflection.
    rip = np.zeros((N, N))
    # (depth below horizon, distance out from centre, length), mirrored with a little drift.
    ripples = [(0.035, 0.30, 0.07), (0.075, 0.36, 0.05), (0.13, 0.31, 0.06),
               (0.20, 0.39, 0.04), (0.29, 0.33, 0.035)]
    for side in (-1, 1):
      for dy, off, rw in ripples:
        j = RNG.uniform(-0.015, 0.015)
        ry = HORIZON + dy + j * 0.3
        rx = CX + side * (off + j)
        th = 0.0028
        cx_ = np.clip(x, rx - rw / 2, rx + rw / 2)
        d = np.hypot(x - cx_, y - ry) - th
        rip = np.maximum(rip, cover(d, px) * (0.35 - 0.5 * (ry - HORIZON)))
    img = over(img, teal, rip.clip(0) * 0.45)

    # Bloom: spread the bright layer and add it back softly.
    sigma = N * 0.022
    bloom = np.stack([gaussian_filter(glow[..., k], sigma) for k in range(3)], -1)
    wide = np.stack([gaussian_filter(glow[..., k], sigma * 3.5) for k in range(3)], -1)
    img = img + bloom * 0.28 + wide * 0.18

    # Vignette toward the corners.
    vr = np.hypot(dx, y - 0.5)
    img = img * (1 - 0.28 * smooth(0.35, 0.75, vr))[..., None]

    # Down to 1024, back to sRGB, with grain to stop banding.
    small = img.reshape(OUT, SS, OUT, SS, 3).mean(axis=(1, 3))
    srgb = to_srgb(small) * 255
    srgb += RNG.normal(0, 0.6, srgb.shape)
    out = np.clip(np.round(srgb), 0, 255).astype(np.uint8)
    if mono:
        out = np.repeat(out.mean(axis=2, keepdims=True).astype(np.uint8), 3, axis=2)
    return Image.fromarray(out)


if __name__ == "__main__":
    dest = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    names = {"light": "AppIcon.png", "dark": "AppIcon-Dark.png", "tinted": "AppIcon-Tinted.png"}
    only = sys.argv[2:] or list(names)
    for v in only:
        render(v).save(dest / names[v], optimize=True)
        print("wrote", dest / names[v])
