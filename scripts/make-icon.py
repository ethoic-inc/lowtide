#!/usr/bin/env python3
"""Draws the Lowtide app icon: a crescent moon over gentle waves on deep teal.

Usage: python3 scripts/make-icon.py  (needs Pillow)
"""
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 1024
OUT = Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def main():
    top, bottom = (31, 122, 140), (6, 26, 40)
    img = Image.new("RGB", (S, S))
    px = img.load()
    for y in range(S):
        c = lerp(top, bottom, y / (S - 1))
        for x in range(S):
            px[x, y] = c

    # Soft glow behind the moon.
    glow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(glow).ellipse((300, 150, 724, 574), fill=110)
    glow = glow.filter(ImageFilter.GaussianBlur(90))
    img = Image.composite(Image.new("RGB", (S, S), (150, 225, 230)), img, glow)

    # Crescent: a disc minus an offset disc.
    moon = Image.new("L", (S, S), 0)
    ImageDraw.Draw(moon).ellipse((372, 222, 652, 502), fill=255)
    bite = Image.new("L", (S, S), 0)
    ImageDraw.Draw(bite).ellipse((452, 182, 732, 462), fill=255)
    crescent = ImageChops.subtract(moon, bite)
    img.paste((240, 248, 246), mask=crescent)

    # Three waves, lighter to darker toward the bottom.
    draw = ImageDraw.Draw(img)
    for i, (base, color) in enumerate([(640, (79, 179, 196)), (730, (40, 140, 160)), (820, (18, 92, 112))]):
        amp, period, phase = 26 - i * 4, 340 + i * 30, i * 1.3
        points = [(x, base + amp * math.sin(2 * math.pi * x / period + phase)) for x in range(-10, S + 11, 4)]
        draw.polygon(points + [(S + 10, S + 10), (-10, S + 10)], fill=color)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT)
    print(OUT)


if __name__ == "__main__":
    main()
