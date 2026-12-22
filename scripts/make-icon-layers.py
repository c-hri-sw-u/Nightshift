#!/usr/bin/env python3
"""Draws the vector layers of Nightshift's app icon, for Icon Composer.

A record in square cells of light on black metal, as the level meter is in the console: so big that it leaves the icon
at the bottom left, with a lit label, light that runs along its grooves in arcs, and a tonearm. This only writes the
shapes and how brightly each cell is lit, into Resources/AppIcon.icon/Assets. The background, the glass and the glow are
set in Icon Composer, which keeps them in icon.json: open Resources/AppIcon.icon there to change them. build.sh compiles
the result with actool. (Icon Composer reads a cell's opacity, but ignores fill-opacity here.)

The glow is Icon Composer's own: the lit cells are in the icon twice, and between the two lies 0-frost, a sheet of
almost clear glass over the whole icon whose blur spreads the light of the lower ones. Its blur is how far the light
reaches. (A shadow in the layer's color also glows, but only downwards.)
Canvas: 1024 x 1024.
"""
import math, pathlib

ASSETS = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "AppIcon.icon" / "Assets"
S = 1024
PITCH = 74.0
CELL = PITCH * 0.88
START = (-30.0, -24.0)      # The first cell, partly outside: the icon's edge cuts through cells, not between them
CENTER = (2, 11)            # The cell with the record's hole
RADIUS = 8.6
LABEL = 2.6
LIGHT = 72                  # Where the light falls, in degrees: 0 to the right, 90 straight up
SPREAD = 30                 # How far it runs along a groove to either side
RIM = 0.30, 0.60            # How bright the rim is away from the light, and what the light adds
GROOVES = {6.1: (0.07, 0.34), 4.1: (0.06, 0.20)}    # The same for the grooves that catch it, by radius
DARK = 0.05                 # The other grooves
ARM = {(11, 2), (12, 2), (11, 3), (12, 3),          # Its base
       (11, 4), (11, 5), (10, 6), (9, 7),
       (7, 8), (8, 8), (7, 9), (8, 9)}              # Its head


def cell(x, y):
    """The layer a cell belongs to and how brightly it is lit, or None where the metal is plain"""
    if (x, y) in ARM:
        return "3-arm", 1.0
    r = math.hypot(x - CENTER[0], y - CENTER[1])
    if r >= RADIUS:
        return None
    if r < 0.75:
        return "1-grooves", DARK    # The hole
    angle = math.degrees(math.atan2(CENTER[1] - y, x - CENTER[0]))
    if r < LABEL:
        # A little darker on the side away from the light
        away = 1 - max(0, math.cos(math.radians(angle - LIGHT)))
        return "2-label", 0.96 - 0.35 * away * r / LABEL
    light = math.exp(-((angle - LIGHT) / SPREAD) ** 2)
    beside_arm = any(max(abs(x - i), abs(y - j)) <= 1 for i, j in ARM)     # Kept dark, so that the arm stands free
    if r > RADIUS - 1:
        return ("1-grooves", DARK) if beside_arm else ("4-rim", RIM[0] + RIM[1] * light)
    for radius, (rest, added) in GROOVES.items():
        if abs(r - radius) < 0.5:
            lit = min(rest + added * light, 0.1 if beside_arm else 1)
            return ("5-light" if lit >= 0.2 else "1-grooves"), lit
    return "1-grooves", DARK


def visible(start):
    """How much of a cell is inside the canvas, along one side"""
    return (min(start + CELL, S) - max(start, 0)) / CELL


def main():
    ASSETS.mkdir(parents=True, exist_ok=True)
    layers = {"1-grooves": [], "2-label": [], "3-arm": [], "4-rim": [], "5-light": []}
    for y in range(math.ceil(S / PITCH) + 1):
        for x in range(math.ceil(S / PITCH) + 1):
            left, top = START[0] + x * PITCH, START[1] + y * PITCH
            # Cells with only a sliver in the icon are left out
            if min(visible(left), visible(top)) >= 0.4 and (found := cell(x, y)):
                name, lit = found
                layers[name].append(f'<rect x="{left:.2f}" y="{top:.2f}" width="{CELL:.2f}" height="{CELL:.2f}" '
                                    f'rx="{CELL * 0.14:.2f}" opacity="{lit:.3f}"/>')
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
