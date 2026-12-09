#!/usr/bin/env python3
"""Writes Nightshift's app icon as separate SVG layers (docs/icon/), for Apple's Icon Composer.

The design is variant C: a record in the console's matte graphite, in a recessed well, with the platter's
position arc along its rim, a dark label with the deck's orange light and the spindle. The layers are flat (no
shadows or gloss): Icon Composer adds the depth, the glass and the mask itself. Canvas: 1024 x 1024, full bleed.
"""
import math, pathlib

OUT = pathlib.Path(__file__).resolve().parent.parent / "docs" / "icon"
C = 512.0                      # Centre of the record
R = 395.0                      # The record's radius
WELL = 415.0                   # The recessed well around it
LABEL = 158.0                  # The label
ARC_R, ARC_W = 396.0, 20.0     # The position arc on the rim
OFF_WHITE = "#E6E3DB"
ORANGE = "#FF6B3D"

def svg(body, defs=""):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
            + (f"<defs>{defs}</defs>\n" if defs else "") + body + "\n</svg>\n")

def circle(r, fill, cx=C, cy=C, extra=""):
    return f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}" fill="{fill}"{extra}/>'

def arc_path():
    # From the top, clockwise round the right side, to just past the bottom-left (about 200 degrees)
    end = math.radians(-111.6)
    x0, y0 = C, C - ARC_R
    x1, y1 = C + ARC_R * math.cos(end), C - ARC_R * math.sin(end)
    return (f'<path d="M {x0:.1f} {y0:.1f} A {ARC_R} {ARC_R} 0 1 1 {x1:.1f} {y1:.1f}" fill="none" '
            f'stroke="{OFF_WHITE}" stroke-width="{ARC_W}" stroke-linecap="round"/>')

def grooves():
    rings, r = [], LABEL + 70
    while r < R - 8:
        rings.append(f'<circle cx="{C}" cy="{C}" r="{r:.1f}" fill="none" stroke="#FFFFFF" stroke-opacity="0.05" stroke-width="1.7"/>')
        r += 6.8
    return "\n".join(rings)

LAYERS = {
    "1-background": svg('<rect width="1024" height="1024" fill="url(#body)"/>',
                        '<linearGradient id="body" x1="0" y1="0" x2="0" y2="1">'
                        '<stop offset="0" stop-color="#3C3C3C"/><stop offset="1" stop-color="#222222"/></linearGradient>'),
    "2-well": svg(circle(WELL, "#0D0D0D")),
    "3-record": svg(circle(R, "#131313") + "\n" + grooves()),
    "4-label": svg(circle(LABEL, "url(#label)") + "\n"
                   + circle(LABEL - 2, "none", extra=' stroke="#FFFFFF" stroke-opacity="0.1" stroke-width="2.5"'),
                   '<linearGradient id="label" x1="0" y1="0" x2="0" y2="1">'
                   '<stop offset="0" stop-color="#333333"/><stop offset="1" stop-color="#212121"/></linearGradient>'),
    "5-rim-arc": svg(arc_path()),
    "6-light": svg(circle(13.7, ORANGE, cx=C - 82.2, cy=C + 47.4)),
    "7-spindle": svg(circle(12.4, OFF_WHITE)),
}

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    bodies = []
    for name, text in LAYERS.items():
        (OUT / f"{name}.svg").write_text(text)
        bodies.append(text)
    # Everything in one file, for a quick look (Icon Composer wants the separate layers)
    defs = "".join(t.split("<defs>")[1].split("</defs>")[0] for t in bodies if "<defs>" in t)
    inner = "\n".join(t.split("\n", 1)[1].rsplit("</svg>", 1)[0].split("</defs>\n")[-1] for t in bodies)
    (OUT / "all-layers.svg").write_text(svg(inner, defs))
    print(f"Wrote {len(LAYERS)} layers to {OUT}")

if __name__ == "__main__":
    main()
