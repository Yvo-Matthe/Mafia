#!/usr/bin/env python3
"""Draws the game icon (icon.png for the window, icon.ico for Mafia.exe).

Run from the repo root:  python3 tools/make_icon.py
Needs Pillow. Everything is drawn in code, like the rest of the game.
"""
import math
import random
from PIL import Image, ImageDraw, ImageFilter

S = 1024  # master size, scaled down for each icon size


def bez(p0, p1, p2, p3, n=40):
    pts = []
    for i in range(n + 1):
        t = i / n
        a = (1 - t) ** 3
        b = 3 * (1 - t) ** 2 * t
        c = 3 * (1 - t) * t * t
        d = t ** 3
        pts.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0],
                    a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return pts


def rounded_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius, fill=255)
    return m


def background():
    img = Image.new("RGBA", (S, S))
    px = img.load()
    cx, cy = S * 0.5, S * 0.38
    for y in range(S):
        for x in range(S):
            d = math.hypot(x - cx, y - cy) / (S * 0.75)
            d = min(1.0, d)
            # deep crimson glow behind the hat fading to near black
            r = int(140 * (1 - d) ** 1.6 + 14)
            g = int(18 * (1 - d) ** 1.6 + 8)
            b = int(24 * (1 - d) ** 1.6 + 12)
            px[x, y] = (r, g, b, 255)
    return img


def skyline(img, detail):
    d = ImageDraw.Draw(img)
    rnd = random.Random(7)
    base = S
    x = -10
    buildings = []
    while x < S:
        w = rnd.randint(70, 150)
        h = rnd.randint(150, 330)
        if S * 0.38 < x < S * 0.55:
            h += 90  # a taller tower in the middle
        buildings.append((x, base - h, x + w, base))
        x += w - rnd.randint(0, 12)
    for b in buildings:
        d.rectangle(b, fill=(10, 6, 9, 255))
    if detail:
        for (x0, y0, x1, y1) in buildings:
            for wy in range(int(y0) + 22, int(y1) - 10, 34):
                for wx in range(int(x0) + 16, int(x1) - 20, 30):
                    if rnd.random() < 0.2:
                        d.rectangle((wx, wy, wx + 12, wy + 16), fill=(236, 186, 92, 255))


def hat_layer():
    """Fedora: pinched crown, crimson band, wide curved brim."""
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = S / 2
    # brim: upper edge curves up at the sides, lower edge sags
    brim_top = bez((cx - 430, 560), (cx - 300, 640), (cx + 300, 640), (cx + 430, 560))
    brim_bot = bez((cx + 430, 560), (cx + 330, 760), (cx - 330, 760), (cx - 430, 560))
    brim = brim_top + brim_bot
    # crown: tapered sides, rounded top with a centre pinch
    left = bez((cx - 250, 630), (cx - 270, 470), (cx - 240, 330), (cx - 190, 255))
    top_l = bez((cx - 190, 255), (cx - 120, 205), (cx - 60, 250), (cx, 275))
    top_r = bez((cx, 275), (cx + 60, 250), (cx + 120, 205), (cx + 190, 255))
    right = bez((cx + 190, 255), (cx + 240, 330), (cx + 270, 470), (cx + 250, 630))
    crown = left + top_l + top_r + right
    hat_fill = (24, 22, 26, 255)
    rim = (226, 178, 84, 255)

    # gold rim light: draw everything slightly larger in gold first
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.polygon(crown, fill=rim)
    gd.polygon(brim, fill=rim)
    glow = glow.filter(ImageFilter.MaxFilter(23))
    layer.alpha_composite(glow)

    d.polygon(crown, fill=hat_fill)
    d.polygon(brim, fill=hat_fill)
    # crown crease highlight
    d.line(bez((cx, 290), (cx - 14, 360), (cx - 10, 420), (cx, 470), 30), fill=(48, 44, 52, 255), width=14)
    # band: a strip following the crown just above the brim
    band_top = bez((cx - 262, 530), (cx - 120, 555), (cx + 120, 555), (cx + 262, 530))
    band_bot = bez((cx + 255, 625), (cx + 120, 655), (cx - 120, 655), (cx - 255, 625))
    d.polygon(band_top + band_bot, fill=(176, 22, 36, 255))
    # brim highlight along the upper edge
    d.line(bez((cx - 400, 585), (cx - 280, 655), (cx + 280, 655), (cx + 400, 585)), fill=(52, 48, 56, 255), width=10)
    return layer.transform(layer.size, Image.AFFINE, (1, 0, 0, 0, 1, -HAT_DROP))


HAT_DROP = 70  # hat sits down over the skyline


def master(detail=True):
    img = background()
    hat = hat_layer()
    if detail:
        skyline(img, True)
    else:
        # small sizes: no city, bigger hat so it still reads at 16 px
        k = 1.22
        c = S / 2
        hat = hat.transform(hat.size, Image.AFFINE, (1 / k, 0, c - c / k, 0, 1 / k, c - c / k + 40),
                            resample=Image.BICUBIC)
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow.putalpha(hat.getchannel("A").filter(ImageFilter.GaussianBlur(28)).point(lambda a: a * 0.7))
    img.alpha_composite(shadow, (0, 26))
    img.alpha_composite(hat)
    # thin gold frame
    d = ImageDraw.Draw(img)
    w = 18 if detail else 40
    d.rounded_rectangle((w, w, S - w - 1, S - w - 1), 170, outline=(196, 150, 70, 255), width=w)
    img.putalpha(rounded_mask(S, 190))
    return img


def main():
    big = master(True)
    small = master(False)  # no lit windows: they turn to noise at 16-32 px
    big.resize((256, 256), Image.LANCZOS).save("icon.png")
    sizes = [16, 32, 48, 64, 128, 256]  # the sizes Godot keeps in the .exe
    imgs = [(small if s <= 32 else big).resize((s, s), Image.LANCZOS) for s in sizes]
    imgs[-1].save("icon.ico", sizes=[(s, s) for s in sizes], append_images=imgs[:-1])
    print("wrote icon.png, icon.ico")


if __name__ == "__main__":
    main()
