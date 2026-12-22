#!/usr/bin/env python3
"""Draws the vector layers of Nightshift's app icon, for Icon Composer.

A record in square cells of light on black metal, as the level meter is in the console: so big that it leaves the icon
at the bottom left, with a lit label, two beams of light across its grooves, and a tonearm. This only writes the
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
BEAMS = (62, 3.6, 1.0), (-4, 5.0, 0.5)  # Direction in degrees, half its width at the rim in cells, strength
STEPS = 0.0, 0.16, 0.36, 0.62, 0.9      # The brightness a beam steps through, cell by cell, to its middle line
WEAVE = 0.7                 # Every second cell of a beam is this much as bright: some life, but no checkerboard
DARK = 0.06                 # Grooves outside the beams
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
    if r < LABEL:
        return "2-label", 0.96
    lit = light(x - CENTER[0], CENTER[1] - y)
    to_arm = min(math.hypot(x - i, y - j) for i, j in ARM)      # In cells
    if r > RADIUS - 1 and to_arm >= 1.5:
        return "4-rim", 0.32 + 0.6 * lit
    lit *= 0.8 * (0.62 + 0.38 * (r - LABEL) / (RADIUS - 1 - LABEL))     # Stronger towards the rim
    if (x + y) % 2 == 0:
        lit *= WEAVE
    lit *= min(1, max(0.2, 0.2 + 0.8 * (to_arm - 1) / 1.6))     # Fades beside the arm, which stands free
    lit += DARK
    return ("5-light" if lit >= 0.2 else "1-grooves"), lit


def light(dx, dy):
    """How much of the beams falls on a cell, from the record's middle"""
    most = 0.0
    for degrees, half, strength in BEAMS:
        c, s = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
        along, off = dx * c + dy * s, abs(dy * c - dx * s)
        if along > 0:
            most = max(most, strength * (1 - off / (half * along / 8 + 0.9)))
    return STEPS[min(len(STEPS) - 1, int(most * 4.6 + 0.35))]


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
