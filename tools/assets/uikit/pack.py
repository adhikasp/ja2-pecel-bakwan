#!/usr/bin/env python3
"""Turn the renders of render_kit.py and render_figure.py into the art the game loads (docs/ui/classic-look.md).

    python tools/assets/uikit/pack.py RENDER_DIR GFX_REPO

Writes GFX_REPO/kit/<piece>.png and GFX_REPO/kit/provenance.json. The framed pieces and the figures are copied.
The five tiling materials become wear layers: the colour is split into the tile's mean colour and the least opaque
layer that gives the tile back over it. The style sheets paint the mean colour (tokens.rcss, --c-wood and so on)
under the layer, so a hover, selected or drop colour shows through the same wood, canvas or stone.
Only our own renders are read. The mean colours are printed for tokens.rcss.
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

TILES = ("wood", "canvas", "stone", "slate", "plastic")
FRAMED = ("frame", "plate", "gold", "well", "slot", "button", "button-on", "rail-h", "rail-v", "rail-c")
FIGURES = ("doll", "doll-big", "doll-female")
HALVED = ("frame", "plate", "gold", "well", "button", "button-on", "rail-h", "rail-v", "rail-c")  # rendered at 4 px per dp, shipped at 2
LICENCE = "CC-BY-SA-4.0"


def wear_layer(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """(mean colour, straight-alpha RGBA) with layer over mean == rgb, at the smallest alpha that allows it."""
    base = rgb.reshape(-1, 3).mean(axis=0).round()
    c = rgb.astype(np.float64)
    up = np.where(c > base, (c - base) / np.maximum(255.0 - base, 1.0), 0.0)
    down = np.where(c < base, (base - c) / np.maximum(base, 1.0), 0.0)
    a = np.maximum(up, down).max(axis=2)
    a8 = np.ceil(a * 255.0)
    alpha = np.maximum(a8, 1.0)[..., None] / 255.0
    col = np.clip((c - base * (1.0 - alpha)) / alpha, 0, 255)
    return base.astype(int), np.dstack([col.round(), a8]).astype(np.uint8)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    src, repo = Path(sys.argv[1]), Path(sys.argv[2])
    out = repo / "kit"
    out.mkdir(parents=True, exist_ok=True)
    root = Path(__file__).resolve().parents[3]
    commit = subprocess.run(["git", "-C", str(root), "rev-parse", "--short", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    slots = []
    for name in TILES + FRAMED + FIGURES:
        im = Image.open(src / f"{name}.png")
        if name in TILES:
            base, layer = wear_layer(np.asarray(im.convert("RGB")))
            im = Image.fromarray(layer, "RGBA")
            print(f"--c-{name}: #{base[0]:02X}{base[1]:02X}{base[2]:02X}")
        else:
            im = im.convert("RGBA")
            if name in HALVED:  # premultiplied, so the transparent centre does not bleed into the moulding
                im = im.convert("RGBa").resize((im.width // 2, im.height // 2), Image.Resampling.BOX).convert("RGBA")
        im.save(out / f"{name}.png", optimize=True)
        script = "render_figure.py" if name in FIGURES else "render_kit.py"
        slots.append({
            "slot": f"kit-{name}", "size": list(im.size), "author": "Adhika Setya Pramudita, with Claude",
            "method": "modelled and textured by script, rendered in 3D", "tool": f"Blender 5.3.1 (Cycles), tools/assets/uikit/{script}",
            "seed": "fixed in the script", "source_commit": commit, "licence": LICENCE,
            "inputs": "none: no picture is read, original or other",
        })
    (out / "provenance.json").write_text(json.dumps({"slots": slots}, indent=1) + "\n")
    print(f"{len(slots)} pieces, {sum(p.stat().st_size for p in out.glob('*.png')) / 1e6:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
