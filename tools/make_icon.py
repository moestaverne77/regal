"""Erzeugt das App-Icon (Bücherregal mit Buchrücken) und den AppIcon-Katalog. Aufruf: python3 tools/make_icon.py"""
import json, os
from PIL import Image, ImageDraw, ImageFilter

S = 2048                      # Arbeitsfläche (2x), wird auf 1024 verkleinert
M, R = 200, 370               # Rand und Eckenradius des Icon-Körpers (macOS-Raster: 824 von 1024)

def vgrad(size, top, bottom):
    w, h = size
    img = Image.new("RGBA", size)
    px = img.load()
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        for x in range(w):
            px[x, y] = c
    return img

canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# Schatten unter dem Icon
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle((M, M + 28, S - M, S - M + 28), R, fill=(0, 0, 0, 110))
canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(30)))

# Körper
body = vgrad((S - 2 * M, S - 2 * M), (52, 70, 128), (24, 28, 58))
mask = Image.new("L", body.size, 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, body.width - 1, body.height - 1), R, fill=255)

art = Image.new("RGBA", body.size, (0, 0, 0, 0))
d = ImageDraw.Draw(art)
W, H = body.size

# Bücher
shelf_y = int(H * 0.74)
books = [  # (Breite, Höhe, Farbe)
    (190, 640, (228, 87, 46)), (150, 520, (243, 167, 18)), (210, 700, (41, 182, 168)),
    (140, 560, (241, 233, 218)), (200, 620, (74, 163, 223)), (160, 690, (142, 94, 162)),
    (180, 540, (232, 119, 140)),
]
gap = 14

def draw_book(img, x, y_bottom, w, h, color):
    top = y_bottom - h
    ImageDraw.Draw(img).rounded_rectangle((x, top, x + w, y_bottom), 16, fill=color + (255,))
    dark = tuple(int(c * 0.72) for c in color)
    light = tuple(min(255, int(c * 1.18)) for c in color)
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))     # Überlagerungen werden gemischt, nicht überschrieben
    ld = ImageDraw.Draw(layer)
    ld.rectangle((x, top + 16, x + 20, y_bottom), fill=dark + (150,))
    ld.rectangle((x + w - 12, top + 16, x + w, y_bottom), fill=light + (110,))
    for off in (40, 58):
        ld.rectangle((x + 8, top + off, x + w - 8, top + off + 9), fill=(255, 255, 255, 80))
    ld.rectangle((x + 8, y_bottom - 80, x + w - 8, y_bottom - 71), fill=(255, 255, 255, 80))
    ld.rounded_rectangle((x + w * 0.22, top + 110, x + w * 0.78, top + 110 + h * 0.2), 10, fill=(255, 255, 255, 60))
    img.alpha_composite(layer)

LEAN_W, LEAN_H, LEAN_ANGLE = 150, 560, 14
tmp = Image.new("RGBA", (LEAN_W + 20, LEAN_H + 20), (0, 0, 0, 0))
draw_book(tmp, 10, LEAN_H + 10, LEAN_W, LEAN_H, (112, 196, 120))
tmp = tmp.rotate(LEAN_ANGLE, resample=Image.BICUBIC, expand=True)

books = [(w * 0.76, h, c) for w, h, c in books]
total = sum(b[0] for b in books) + gap * len(books) + tmp.width - 30
x = int((W - total) / 2)
for w, h, color in books:
    draw_book(art, int(x), shelf_y, int(w), h, color)
    x += w + gap
art.alpha_composite(tmp, (int(x - 10), shelf_y - tmp.height + 10))

# Regalbrett
d = ImageDraw.Draw(art)
d.rounded_rectangle((int(W * 0.08), shelf_y, int(W * 0.92), shelf_y + 78), 22, fill=(232, 213, 176, 255))
d.rounded_rectangle((int(W * 0.08), shelf_y + 60, int(W * 0.92), shelf_y + 78), 10, fill=(190, 165, 125, 255))

body.alpha_composite(art)

# sanfter Glanz oben
gloss = Image.new("RGBA", body.size, (0, 0, 0, 0))
gp = gloss.load()
for yy in range(int(H * 0.5)):
    a = int(46 * (1 - yy / (H * 0.5)))
    for xx in range(W):
        gp[xx, yy] = (255, 255, 255, a)
body.alpha_composite(gloss)

canvas.paste(body, (M, M), mask)
icon = canvas.resize((1024, 1024), Image.LANCZOS)

out = "Regal/Assets.xcassets"
iconset = f"{out}/AppIcon.appiconset"
os.makedirs(iconset, exist_ok=True)
json.dump({"info": {"version": 1, "author": "xcode"}}, open(f"{out}/Contents.json", "w"), indent=2)

images = []
for pt in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        px = pt * scale
        name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
        icon.resize((px, px), Image.LANCZOS).save(f"{iconset}/{name}")
        images.append({"idiom": "mac", "size": f"{pt}x{pt}", "scale": f"{scale}x", "filename": name})
json.dump({"images": images, "info": {"version": 1, "author": "xcode"}}, open(f"{iconset}/Contents.json", "w"), indent=2)
icon.save("tools/icon_preview.png")
print("ok")
