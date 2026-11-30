# MooreOS's built-in wallpapers: monochrome, in the style of the boot screens.
# Run at build time:  wallpapers.py OUTDIR DODECA_PY FONT [WIDTH HEIGHT]
# Deterministic (fixed seeds), so every build draws the same pictures.
#
#   dodeca   the tumbling solid, large, in ASCII, inside a thin ring (the default)
#   ring     just the ring and viewfinder corners, very quiet
#   signal   dotted waveform strands drifting across the screen
#   grid     a fine dot grid with a small solid off to one side
#   void     black, with the tagline in small print
import importlib.util
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT, DODECA, FONT = sys.argv[1], sys.argv[2], sys.argv[3]
W = int(sys.argv[4]) if len(sys.argv) > 4 else 3840
H = int(sys.argv[5]) if len(sys.argv) > 5 else 2160
S = H / 2160                                    # designs are drawn at 3840×2160

spec = importlib.util.spec_from_file_location("dodeca", DODECA)
dodeca = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dodeca)

BLACK = (0, 0, 0)
DIM = (70, 70, 70)
MID = (120, 120, 120)
TEXT = (200, 200, 200)


def canvas():
    return Image.new("RGB", (W, H), BLACK)


def ring(d, cx, cy, r, col=DIM, width=None):
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=col, width=width or max(2, int(3 * S)))


def corners(d, cx, cy, q, arm, col=TEXT):
    w = max(2, int(3 * S))
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = cx + sx * q, cy + sy * q
            d.line((x, y, x - sx * arm, y), fill=col, width=w)
            d.line((x, y, x, y - sy * arm), fill=col, width=w)


def solid(rows, frame, px, brightness=1.0):
    img = dodeca.picture(dodeca.frame(rows, frame, 60), FONT, px)
    if brightness != 1.0:
        r, g, b, a = img.split()
        f = lambda v: int(v * brightness)
        img = Image.merge("RGBA", (r.point(f), g.point(f), b.point(f), a))
    return img


def paste_center(base, img, cx, cy):
    base.paste(img, (int(cx - img.width / 2), int(cy - img.height / 2)), img)


def tagline(d, text, cx, y, size, col=MID):
    font = ImageFont.truetype(FONT, int(size * S))
    t = " ".join(text.upper())
    w = d.textlength(t, font=font)
    d.text((cx - w / 2, y), t, font=font, fill=col)


def save(img, name):
    img.save(os.path.join(OUT, name + ".png"), optimize=True)


os.makedirs(OUT, exist_ok=True)

# dodeca: the default
img = canvas(); d = ImageDraw.Draw(img)
cx, cy = W / 2, H * 0.47
ring(d, cx, cy, H * 0.40)
corners(d, cx, cy, H * 0.29, H * 0.04)
s = solid(46, 5, int(22 * S))
s = s.resize((int(H * 0.56 * s.width / s.height), int(H * 0.56)), Image.LANCZOS)
paste_center(img, s, cx, cy)
tagline(d, "Moore Performance Industries", cx, H * 0.92, 30)
save(img, "dodeca")

# ring: quiet
img = canvas(); d = ImageDraw.Draw(img)
ring(d, W / 2, H / 2, H * 0.36, col=(45, 45, 45))
corners(d, W / 2, H / 2, H * 0.22, H * 0.035, col=(90, 90, 90))
save(img, "ring")

# signal: dotted waveform strands
img = canvas(); d = ImageDraw.Draw(img)
rnd = random.Random(7)
for strand in range(5):
    base = H * (0.30 + 0.10 * strand)
    amp = H * (0.10 - 0.012 * strand)
    lv = 70 + 30 * strand
    for i in range(0, 900):
        x = W * i / 900
        y = base + amp * math.sin(i * 0.011 + strand) * math.sin(i * 0.0037 - strand * 0.7) + rnd.uniform(-6, 6) * S
        r = 2.2 * S
        d.ellipse((x - r, y - r, x + r, y + r), fill=(lv, lv, lv))
save(img, "signal")

# grid: fine dot grid, a small solid off to the side
img = canvas(); d = ImageDraw.Draw(img)
step = int(48 * S)
for y in range(step // 2, H, step):
    for x in range(step // 2, W, step):
        d.point((x, y), fill=(40, 40, 40))
s = solid(30, 20, int(14 * S), 0.9)
s = s.resize((int(H * 0.30 * s.width / s.height), int(H * 0.30)), Image.LANCZOS)
paste_center(img, s, W * 0.72, H * 0.42)
corners(d, W * 0.72, H * 0.42, H * 0.17, H * 0.025, col=(110, 110, 110))
save(img, "grid")

# void: black, tagline in small print
img = canvas(); d = ImageDraw.Draw(img)
tagline(d, "Moore Performance Industries", W / 2, H * 0.94, 24, col=(60, 60, 60))
save(img, "void")
