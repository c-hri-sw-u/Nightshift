#!/usr/bin/env python3
"""Writes Nightshift's app icon, Resources/AppIcon.icon, which build.sh compiles with actool.

A record in square cells of light, shining through black blasted metal, as the level meter does in the console: a lit
label with its hole, and two fans of light across the grooves. The light, its glow and the metal's grain are drawn
here, so Icon Composer's glass is off; the system adds the mask and its edge.
Canvas: 1024 x 1024, full bleed. Needs nothing but Python.
"""
import json, math, pathlib, random, struct, zlib

ICON = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "AppIcon.icon"
S = 1024
N = 13                      # Cells across the disc
PITCH = 54.0
CELL = PITCH * 0.88
START = (S - (N * PITCH - (PITCH - CELL))) / 2
MIDDLE = (N - 1) / 2
LIGHT = (0xFB, 0xFE, 0xFF)

random.seed(7)              # The same icon each time


def cells():
    """Each cell of the disc: column, row, and how brightly it is lit"""
    for y in range(N):
        for x in range(N):
            r = math.hypot(x - MIDDLE, y - MIDDLE)
            if r > 6.45:
                continue
            if r < 0.6 or 2.3 <= r < 3.3:
                lit = 0.0       # The hole, and the gap round the label
            elif r < 2.3:
                lit = 1.0
            else:
                lit = min(1.0, 0.1 + 0.95 * math.cos(math.atan2(y - MIDDLE, x - MIDDLE) + 0.7) ** 4)
            yield x, y, lit * random.uniform(0.93, 1.0)


def svg(squares):
    body = "\n".join(
        f'<rect x="{START + x * PITCH:.2f}" y="{START + y * PITCH:.2f}" width="{CELL:.2f}" height="{CELL:.2f}" '
        f'rx="{CELL * 0.14:.2f}" fill="{color}" fill-opacity="{opacity:.3f}"/>' for x, y, color, opacity in squares)
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">\n{body}\n</svg>\n'


def png(path, pixels):
    """8-bit RGBA"""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes(pixels[y * S * 4:(y + 1) * S * 4]) for y in range(S))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def glow(lit):
    """The light spilling from the cells: each one blurred, near and far"""
    total = [0.0] * (S * S)
    for sigma, strength in ((PITCH * 0.42, 0.75), (PITCH * 1.1, 0.4)):
        def edge(start):
            a, b = start, start + CELL
            k = 1 / (sigma * math.sqrt(2))
            lo, hi = max(0, int(a - 3 * sigma)), min(S, int(b + 3 * sigma) + 1)
            return lo, [(math.erf((b - p - 0.5) * k) - math.erf((a - p - 0.5) * k)) / 2 for p in range(lo, hi)]
        for x, y, v in lit:
            x0, across = edge(START + x * PITCH)
            y0, down = edge(START + y * PITCH)
            for j, d in enumerate(down):
                row, f = (y0 + j) * S + x0, d * v * strength
                for i, a in enumerate(across):
                    total[row + i] += a * f
    out = bytearray(S * S * 4)
    for i, v in enumerate(total):
        if v > 0.002:
            out[i * 4:i * 4 + 4] = bytes((*LIGHT, int(min(1.0, v) * 255 + random.random())))
    return out


def grain(strength):
    """Blasted metal: light and dark specks, two pixels wide"""
    out = bytearray(S * S * 4)
    for y in range(0, S, 2):
        for x in range(0, S, 2):
            v = random.random() + random.random() - 1
            speck = bytes((255, 255, 255, int(v * strength))) if v > 0 else bytes((0, 0, 0, int(-v * strength)))
            for j in (y, y + 1):
                at = (j * S + x) * 4
                out[at:at + 8] = speck * 2
    return out


def main():
    assets = ICON / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    disc = list(cells())
    lit = [(x, y, v) for x, y, v in disc if v > 0.02]
    (assets / "1-cells.svg").write_text(svg((x, y, "#FFFFFF", 0.06) for x, y, _ in disc))
    png(assets / "2-glow.png", glow(lit))
    (assets / "3-light.svg").write_text(svg((x, y, "#%02X%02X%02X" % LIGHT, v) for x, y, v in lit))
    png(assets / "4-grain.png", grain(30))
    # From the top layer down
    layers = [{"image-name": name, "name": name.split(".")[0], "glass": False}
              for name in ("4-grain.png", "3-light.svg", "2-glow.png", "1-cells.svg")]
    icon = {
        "fill": {"linear-gradient": ["srgb:0.20800,0.21600,0.22700,1.00000", "srgb:0.07100,0.07500,0.07800,1.00000"]},
        "groups": [{"layers": layers, "shadow": {"kind": "none", "opacity": 0.5}, "specular": False,
                    "translucency": {"enabled": False, "value": 0.5}}],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    (ICON / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
    print(f"Wrote {ICON}")


if __name__ == "__main__":
    main()
