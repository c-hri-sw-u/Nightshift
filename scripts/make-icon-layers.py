#!/usr/bin/env python3
"""Draws the vector layers of Nightshift's app icon, for Icon Composer.

A record in square cells of light on black metal, as the level meter is in the console: so big that it leaves the icon
at the bottom left, with a lit label, a half-lit rim and a tonearm. This only writes the shapes, into
Resources/AppIcon.icon/Assets. The background, the glass and the glow are set in Icon Composer, which keeps them in
icon.json: open Resources/AppIcon.icon there to change them. build.sh compiles the result with actool.

The glow is Icon Composer's own: the lit cells are in the icon twice, and between the two lies 0-frost, a sheet of
almost clear glass over the whole icon whose blur spreads the light of the lower ones. Its blur is how far the light
reaches. (A shadow in the layer's color also glows, but only downwards.)
Canvas: 1024 x 1024.
"""
import math, pathlib

ASSETS = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "AppIcon.icon" / "Assets"
S = 1024
N = 12                      # Cells across the icon
PITCH = 85.75
CELL = PITCH * 0.88
START = (S - (N * PITCH - (PITCH - CELL))) / 2
CENTER = (2, 9)             # The cell with the record's hole
ARM = {(9, 1), (10, 1), (9, 2), (10, 2),            # Its base
       (9, 3), (9, 4), (8, 4), (8, 5),
       (6, 5), (7, 5), (6, 6), (7, 6)}              # Its head


def layer(x, y):
    """The layer a cell belongs to, or None where the metal is plain"""
    if (x, y) in ARM:
        return "3-arm"
    r = math.hypot(x - CENTER[0], y - CENTER[1])
    if r >= 7.5:
        return None
    if 0.75 <= r < 2.3:
        return "2-label"
    beside_arm = any(max(abs(x - i), abs(y - j)) <= 1 for i, j in ARM)
    return "4-rim" if r > 6.5 and not beside_arm else "1-unlit"


def main():
    ASSETS.mkdir(parents=True, exist_ok=True)
    layers = {"1-unlit": [], "2-label": [], "3-arm": [], "4-rim": []}
    for y in range(N):
        for x in range(N):
            if name := layer(x, y):
                layers[name].append(f'<rect x="{START + x * PITCH:.2f}" y="{START + y * PITCH:.2f}" width="{CELL:.2f}" '
                                    f'height="{CELL:.2f}" rx="{CELL * 0.14:.2f}"/>')
    for name, cells in layers.items():
        body = "\n".join(cells)
        (ASSETS / f"{name}.svg").write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}" fill="#FFFFFF">\n'
            f"{body}\n</svg>\n")
    # Wider than the canvas, so that the glass has no edge in sight
    (ASSETS / "0-frost.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}" fill="#FFFFFF">\n'
        f'<rect x="-64" y="-64" width="{S + 128}" height="{S + 128}"/>\n</svg>\n')
    print(f"Wrote {len(layers) + 1} layers to {ASSETS}")


if __name__ == "__main__":
    main()
