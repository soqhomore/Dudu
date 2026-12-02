#!/usr/bin/env python3
"""Turns a square icon artwork PNG into Resources/AppIcon.icns on Apple's icon grid.

The artwork's opaque shape is measured, scaled to 824px wide, and placed with its
top at y=100 on a 1024px canvas, matching the macOS app icon template.

Usage: scripts/make-icon.py [artwork.png]   (default: Resources/AppIcon/Mole-AppIcon2.png)
Needs Pillow (pip3 install pillow) and macOS iconutil.
"""
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "Resources/AppIcon/Mole-AppIcon2.png")
SHAPE_WIDTH, SHAPE_TOP, CANVAS = 824, 100, 1024

art = Image.open(SOURCE).convert("RGBA")
# Ignore faint edge fringe from background removal when finding the shape.
x0, y0, x1, y1 = art.split()[3].point(lambda a: 255 if a > 200 else 0).getbbox()
scale = SHAPE_WIDTH / (x1 - x0)
scaled = art.resize((round(art.width * scale), round(art.height * scale)), Image.LANCZOS)

canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
canvas.alpha_composite(scaled, (round(CANVAS / 2 - (x0 + x1) / 2 * scale), round(SHAPE_TOP - y0 * scale)))
canvas.save(os.path.join(ROOT, "Resources/AppIcon-1024.png"))

iconset = tempfile.mkdtemp(suffix=".iconset")
try:
    for base in (16, 32, 128, 256, 512):
        for factor in (1, 2):
            suffix = "@2x" if factor == 2 else ""
            canvas.resize((base * factor,) * 2, Image.LANCZOS).save(f"{iconset}/icon_{base}x{base}{suffix}.png")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(ROOT, "Resources/AppIcon.icns")], check=True)
finally:
    shutil.rmtree(iconset)

shape = canvas.split()[3].point(lambda a: 255 if a > 200 else 0).getbbox()
print(f"AppIcon.icns written; shape on 1024 canvas: {shape}")
