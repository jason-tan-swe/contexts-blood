#!/usr/bin/env python3
"""Draws app/bundle/icon.icns: two windows, the front one with a red title bar. Needs Pillow."""
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
image = Image.new("RGBA", (SIZE, SIZE))
draw = ImageDraw.Draw(image)
draw.rounded_rectangle((100, 100, 924, 924), 186, "#1f2328")
draw.rounded_rectangle((236, 250, 656, 570), 44, "#6e7781")
draw.rounded_rectangle((368, 430, 788, 774), 44, "#f6f8fa")
draw.rounded_rectangle((368, 430, 788, 530), 44, "#c0332b", corners=(True, True, False, False))
image.save(Path(__file__).parent.parent / "app/bundle/icon.icns")
