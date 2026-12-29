#!/usr/bin/env python3
"""Cuts the app's panels out of the pictures in docs/features, so the site shows them on its own paper.
   npm run panels        (after scripts/shots/shots.py took new pictures)"""
from pathlib import Path
from PIL import Image, ImageDraw

here = Path(__file__).resolve().parents[1]
pictures, panels = here.parent / "docs/features", here / "src/assets/panels"
panels.mkdir(parents=True, exist_ok=True)
# As in shots.py: the wallpaper around a panel, and the corner of the panel.
margin, corner = 150, 48
for file in sorted(pictures.glob("*.webp")):
    picture = Image.open(file).convert("RGB")
    panel = picture.crop((margin, margin, picture.width - margin, picture.height - margin))
    # What the preview shows, for the pleated paper on the home page.
    if file.stem.startswith("preview-") or file.stem == "changes": panel.crop((690, 116, 1756, 1000)).save(panels / f"see-{file.stem.removeprefix('preview-')}.webp", quality=90, method=5)
    shape = Image.new("L", (panel.width * 2, panel.height * 2), 0)
    ImageDraw.Draw(shape).rounded_rectangle([0, 0, shape.width - 1, shape.height - 1], corner * 2, fill=255)
    panel.putalpha(shape.resize(panel.size, Image.LANCZOS))
    panel.save(panels / file.name, quality=90, method=5)
print(len(list(panels.glob("*.webp"))), "pictures")
