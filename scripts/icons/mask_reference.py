"""Apply an iOS-style squircle alpha mask to an exact reference icon.

The RGB pixels inside the mask are kept unchanged. Only the paper-coloured
corners outside the icon shape become transparent, so README, web and catalog
surfaces match the way iOS clips an app icon without redrawing the bell.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image


def mask(path: Path, exponent: float = 4.5, inset: int = 0, alpha_from: Path | None = None) -> None:
    with Image.open(path).convert("RGBA") as source:
        size = source.width
        if source.width != source.height:
            raise SystemExit(f"Icon must be square: {path}")
        if alpha_from:
            with Image.open(alpha_from).convert("RGBA") as shape:
                if shape.size != source.size:
                    raise SystemExit(f"Shape reference must match {path}: {alpha_from}")
                source.putalpha(shape.getchannel("A"))
                source.save(path, format="PNG", optimize=True)
                return
        scale = 4
        mask = Image.new("L", (size * scale, size * scale), 0)
        half = (size * scale - 1) / 2
        radius = half - inset * scale
        yy, xx = np.ogrid[: mask.height, : mask.width]
        nx = (xx - half) / radius
        ny = (yy - half) / radius
        mask = Image.fromarray((255 * ((abs(nx) ** exponent + abs(ny) ** exponent) <= 1)).astype("uint8"), "L")
        mask = mask.resize((size, size), Image.Resampling.LANCZOS)
        source.putalpha(mask)
        source.save(path, format="PNG", optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("paths", nargs="+", type=Path)
    parser.add_argument("--alpha-from", type=Path, help="copy only the transparent iOS shape from this reference")
    args = parser.parse_args()
    for path in args.paths:
        mask(path, alpha_from=args.alpha_from)


if __name__ == "__main__":
    main()
