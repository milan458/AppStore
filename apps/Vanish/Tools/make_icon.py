"""Draws Vanish's original app icon and packs it into Support/AppIcon.icns.
Run: python3 -I Tools/make_icon.py  (needs Pillow). Fully procedural, no assets."""
import io, math, random, struct, sys, os
from PIL import Image, ImageDraw, ImageFilter

S = 1024
random.seed(7)

def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))

def background():
    img = Image.new("RGBA", (S, S))
    px = img.load()
    c1, c2, c3 = (88, 70, 240), (226, 82, 150), (255, 170, 80)
    for y in range(S):
        for x in range(S):
            t = (x * 0.55 + y * 0.45) / S
            col = lerp(c1, c2, t / 0.6) if t < 0.6 else lerp(c2, c3, (t - 0.6) / 0.4)
            px[x, y] = col + (255,)
    mask = Image.new("L", (S, S), 0)
    m = 100
    ImageDraw.Draw(mask).rounded_rectangle([m, m, S - m, S - m], radius=185, fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out, mask

def window_layer():
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0, x1, y1 = 250, 330, 700, 690
    d.rounded_rectangle([x0, y0, x1, y1], radius=36, fill=(255, 255, 255, 240))
    d.rounded_rectangle([x0, y0, x1, y0 + 60], radius=36, fill=(236, 236, 242, 255))
    d.rectangle([x0, y0 + 30, x1, y0 + 60], fill=(236, 236, 242, 255))
    for i, col in enumerate([(255, 95, 87), (255, 189, 46), (40, 201, 64)]):
        cx = x0 + 40 + i * 34
        d.ellipse([cx - 11, y0 + 19, cx + 11, y0 + 41], fill=col + (255,))
    for i in range(4):
        w = 300 if i % 2 == 0 else 220
        d.rounded_rectangle([x0 + 40, y0 + 100 + i * 52, x0 + 40 + w, y0 + 122 + i * 52], radius=11, fill=(214, 214, 226, 255))
    # dissolve the right side into dust
    px = layer.load()
    for y in range(y0, y1 + 1):
        for x in range(500, x1 + 1):
            t = (x - 500) / (x1 - 500)
            if random.random() < t ** 0.8:
                px[x, y] = (0, 0, 0, 0)
    return layer

def dust_layer():
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(420):
        t = random.random()
        x = 560 + t * 330 + random.gauss(0, 25)
        y = 330 + random.random() * 360 - t * 180 + random.gauss(0, 20)
        r = max(2, (1 - t) * 13 * random.random() + 2)
        a = int(255 * (1 - t) ** 0.7)
        d.rounded_rectangle([x - r, y - r, x + r, y + r], radius=r * 0.3, fill=(255, 255, 255, a))
    return layer

def sparkle(layer, cx, cy, r):
    d = ImageDraw.Draw(layer)
    pts = []
    for i in range(8):
        ang = math.pi / 4 * i - math.pi / 2
        rad = r if i % 2 == 0 else r * 0.28
        pts.append((cx + rad * math.cos(ang), cy + rad * math.sin(ang)))
    d.polygon(pts, fill=(255, 255, 255, 255))

def main():
    bg, mask = background()
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([262, 350, 712, 712], radius=36, fill=(40, 10, 60, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    art = Image.alpha_composite(bg, shadow)
    art = Image.alpha_composite(art, window_layer())
    art = Image.alpha_composite(art, dust_layer())
    sp = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sparkle(sp, 770, 270, 80)
    sparkle(sp, 860, 380, 38)
    glow = sp.filter(ImageFilter.GaussianBlur(14))
    art = Image.alpha_composite(art, glow)
    art = Image.alpha_composite(art, sp)
    clipped = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    clipped.paste(art, (0, 0), mask)

    out_dir = sys.argv[1] if len(sys.argv) > 1 else "Support"
    entries = [(b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
    chunks = b""
    for code, size in entries:
        buf = io.BytesIO()
        clipped.resize((size, size), Image.LANCZOS).save(buf, format="PNG")
        data = buf.getvalue()
        chunks += code + struct.pack(">I", len(data) + 8) + data
    icns = b"icns" + struct.pack(">I", len(chunks) + 8) + chunks
    with open(os.path.join(out_dir, "AppIcon.icns"), "wb") as f:
        f.write(icns)
    clipped.resize((512, 512), Image.LANCZOS).save(os.path.join(out_dir, "..", "Tools", "icon-preview.png"))

main()
