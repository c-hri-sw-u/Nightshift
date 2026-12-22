# Builds the letters in website/pixels.js from the app's pixel font (Fusion Pixel 10 px, SIL Open Font License 1.1):
#   python3 pixel-font.py <FusionPixel10.ttf>     Needs Pillow. The font is in the app: Sources/Nightshift/Resources
# Each letter is itself, then its columns from left to right, two base-32 digits each: ten cells, the top one is 1
import pathlib, sys
from PIL import Image, ImageDraw, ImageFont
font = ImageFont.truetype(sys.argv[1], 10)
D = '0123456789abcdefghijklmnopqrstuv'
out = []
for ch in [chr(c) for c in range(33, 127)] + list('’±½÷×−·'):
    w = round(font.getlength(ch))
    im = Image.new('1', (w, 12))
    d = ImageDraw.Draw(im)
    d.fontmode = '1'
    d.text((0, 10), ch, 1, font=font, anchor='ls')
    cols = [sum(1 << y for y in range(10) if im.getpixel((x, y + 2))) for x in range(w)]
    out.append(ch + ''.join(D[c >> 5] + D[c & 31] for c in cols))
js = pathlib.Path(__file__).parent.parent / 'pixels.js'
s = js.read_text()
a, b = s.index('/*font*/') + 8, s.index('/*end*/')
import json
js.write_text(s[:a] + json.dumps(' '.join(out), ensure_ascii=False) + s[b:])
print(len(out), 'letters')
