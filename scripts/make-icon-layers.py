#!/usr/bin/env python3
"""Draws the vector layers of Nightshift's app icon, for Icon Composer.

A record in square cells of light on black metal, as the level meter is in the console: a lit label with its hole, and
the song's progress as a ring round the rim, the part still to play half lit. This only writes the shapes, into Resources/AppIcon.icon/Assets. The
background, the glass and the glow are set in Icon Composer, which keeps them in icon.json: open
Resources/AppIcon.icon there to change them. build.sh compiles the result with actool.

The glow is Icon Composer's own: the lit cells are in the icon twice, and between the two lies 0-frost, a sheet of
almost clear glass over the whole icon whose blur spreads the light of the lower ones. Its blur is how far the light
reaches. (A shadow in the layer's color also glows, but only downwards.)
Canvas: 1024 x 1024.
"""
import math, pathlib

ASSETS = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "AppIcon.icon" / "Assets"
S = 1024
N = 13                      # Cells across the disc
PITCH = 58.0
CELL = PITCH * 0.88
START = (S - (N * PITCH - (PITCH - CELL))) / 2
MIDDLE = (N - 1) / 2
PROGRESS = 0.64             # How much of the ring is lit, clockwise from the top


def layer(x, y):
    """The layer a cell belongs to, or None outside the disc"""
    r = math.hypot(x - MIDDLE, y - MIDDLE)
    if r > 6.45:
        return None
    turn = (math.atan2(y - MIDDLE, x - MIDDLE) / math.tau + 0.25) % 1
    if 0.6 <= r < 2.3:
        return "2-label"
    if r > 5.3:
        return "3-ring" if turn <= PROGRESS else "4-ring-rest"
    return "1-unlit"


def main():
    ASSETS.mkdir(parents=True, exist_ok=True)
    layers = {"1-unlit": [], "2-label": [], "3-ring": [], "4-ring-rest": []}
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
