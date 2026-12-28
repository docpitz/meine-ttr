"""Zeichnet das Logo und schreibt alle App-Symbole für Android und iOS.

    python3 tool/logo.py            (braucht Pillow)

Schläger mit steigender TTR-Kurve, der Ball ist der aktuelle Punkt.
Nachgezeichnet nach einem Entwurf von ChatGPT.
"""
import json
import math
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
N, K = 1024, 3
BLUE, WHITE, BALL = (18, 62, 115, 255), (255, 255, 255, 255), (255, 138, 43, 255)
CLEAR = (0, 0, 0, 0)
# Bézierzüge: Startpunkt, dann je zwei Kontrollpunkte und ein Endpunkt.
BLADE = [(348, 577), (300, 540), (288, 440), (330, 350), (382, 238), (490, 180), (602, 184),
         (742, 189), (836, 288), (836, 402), (836, 570), (712, 704), (560, 704),
         (522, 704), (496, 696), (468, 680)]
HANDLE = [(336, 598), (334, 640), (296, 668), (214, 750), (192, 773), (194, 798), (212, 815),
          (221, 823), (231, 832), (240, 839), (262, 856), (284, 848), (300, 829),
          (362, 754), (384, 706), (450, 694)]
LINE = [(369, 545), (443, 502), (535, 462), (618, 408), (716, 330)]
WIDTH, DOT, BALL_R, RING = 24, 29, 74, 20


def dot(d, x, y, r, c):
    d.ellipse([(x - r) * K, (y - r) * K, (x + r) * K, (y + r) * K], fill=c)


def bezier(p):
    out = [p[0]]
    for a, b, c in zip(p[1::3], p[2::3], p[3::3]):
        o = out[-1]
        for i in range(1, 41):
            t = i / 40
            u = 1 - t
            out.append(tuple(u**3 * o[k] + 3 * u * u * t * a[k] + 3 * u * t * t * b[k]
                             + t**3 * c[k] for k in (0, 1)))
    return [(x * K, y * K) for x, y in out]


def mark(paddle, line, ball, ring):
    """Das Zeichen auf durchsichtigem Grund."""
    im = Image.new('RGBA', (N * K, N * K), CLEAR)
    d = ImageDraw.Draw(im)
    d.polygon(bezier(BLADE), fill=paddle)
    d.polygon(bezier(HANDLE), fill=paddle)
    for (x0, y0), (x1, y1) in zip(LINE, LINE[1:]):
        n = int(math.hypot(x1 - x0, y1 - y0))
        for i in range(n + 1):
            dot(d, x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n, WIDTH / 2, line)
    for x, y in LINE[:-1]:
        dot(d, x, y, DOT, line)
    if ring:
        dot(d, *LINE[-1], BALL_R + RING, CLEAR)
    dot(d, *LINE[-1], BALL_R, ball)
    return im


def place(im, size, scale=1.0, background=None):
    """Mittig, bezogen auf den Schwerpunkt des Zeichens."""
    box = im.getbbox()
    part = im.crop(box)
    f = size * scale / (N * K)
    part = part.resize((round(part.width * f), round(part.height * f)), Image.LANCZOS)
    out = Image.new('RGBA', (size, size), background or CLEAR)
    out.alpha_composite(part, ((size - part.width) // 2, (size - part.height) // 2))
    return out


def save(im, *path):
    p = os.path.join(ROOT, *path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p, optimize=True)


def main():
    colour = mark(WHITE, BLUE, BALL, ring=False)
    mono = mark(WHITE, CLEAR, WHITE, ring=True)
    icon = place(colour, 1024, .96, BLUE)
    save(icon.convert('RGB'), 'assets', 'logo.png')

    ios = ('ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
    with open(os.path.join(ROOT, *ios, 'Contents.json')) as f:
        images = json.load(f)['images']
    for i in images:
        if 'filename' in i:
            px = round(float(i['size'].split('x')[0]) * float(i['scale'][:-1]))
            save(icon.resize((px, px), Image.LANCZOS).convert('RGB'), *ios, i['filename'])

    res = ('android', 'app', 'src', 'main', 'res')
    for name, f in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
        s = round(48 * f)
        mask = Image.new('L', (s * 4, s * 4))
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, s * 4 - 1, s * 4 - 1], s * .9, fill=255)
        old = icon.resize((s, s), Image.LANCZOS)
        old.putalpha(mask.resize((s, s), Image.LANCZOS))
        save(old, *res, 'mipmap-' + name, 'ic_launcher.png')
        # Adaptive Symbole: 108 dp, davon sind sicher nur 66 dp sichtbar.
        big = round(108 * f)
        save(place(colour, big, .6), *res, 'mipmap-' + name, 'ic_launcher_foreground.png')
        save(place(mono, big, .6), *res, 'mipmap-' + name, 'ic_launcher_monochrome.png')


if __name__ == '__main__':
    main()
