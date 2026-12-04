"""Erzeugt das App-Icon (Buchstabe R aus bunten Buchrücken) und den AppIcon-Katalog. Aufruf: python3 tools/make_icon.py"""
import json, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math
S=2048; M=200; R=370
def vgrad(size, top, bot):
    w,h=size; img=Image.new("RGBA",size); d=ImageDraw.Draw(img)
    for y in range(h):
        t=y/(h-1); d.line([(0,y),(w,y)], fill=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3))+(255,))
    return img
def frame(top,bot,draw_art,name):
    canvas=Image.new("RGBA",(S,S),(0,0,0,0))
    sh=Image.new("RGBA",(S,S),(0,0,0,0))
    ImageDraw.Draw(sh).rounded_rectangle((M,M+28,S-M,S-M+28),R,fill=(0,0,0,110))
    canvas.alpha_composite(sh.filter(ImageFilter.GaussianBlur(30)))
    body=vgrad((S-2*M,S-2*M),top,bot)
    mask=Image.new("L",body.size,0); ImageDraw.Draw(mask).rounded_rectangle((0,0,body.width-1,body.height-1),R,fill=255)
    art=Image.new("RGBA",body.size,(0,0,0,0)); draw_art(art,body.size)
    body.alpha_composite(art)
    g=Image.new("RGBA",body.size,(0,0,0,0)); gd=ImageDraw.Draw(g); H=body.height
    for y in range(int(H*.45)): gd.line([(0,y),(body.width,y)],fill=(255,255,255,int(40*(1-y/(H*.45)))))
    body.alpha_composite(g)
    canvas.paste(body,(M,M),mask)
    return canvas.resize((1024,1024),Image.LANCZOS)

def shade(c,f): return tuple(max(0,min(255,int(v*f))) for v in c)


FONT = next(p for p in ("/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf",
                        "/System/Library/Fonts/Helvetica.ttc",
                        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf") if os.path.exists(p))
def art_b(img,size):
    W,H=size
    font=ImageFont.truetype(FONT,1250)
    m=Image.new("L",size,0); d=ImageDraw.Draw(m)
    bb=d.textbbox((0,0),"R",font=font)
    tw,th=bb[2]-bb[0],bb[3]-bb[1]
    d.text(((W-tw)/2-bb[0],(H-th)/2-bb[1]),"R",font=font,fill=255)
    fill=Image.new("RGBA",size,(0,0,0,0)); fd=ImageDraw.Draw(fill)
    cols=[(228,87,46),(243,167,18),(41,182,168),(74,163,223),(142,94,162),(232,119,140),(112,196,120)]
    x0=(W-tw)//2; sw=tw//len(cols)+1
    for i,c in enumerate(cols):
        fd.rectangle((x0+i*sw,0,x0+(i+1)*sw-8,H),fill=c+(255,))
    out=Image.new("RGBA",size,(0,0,0,0)); out.paste(fill,(0,0),m)
    s=Image.new("RGBA",size,(0,0,0,0)); s.paste((0,0,0,90),(0,22),m)
    img.alpha_composite(s.filter(ImageFilter.GaussianBlur(12))); img.alpha_composite(out)

icon = frame((250, 242, 226), (224, 205, 170), art_b, None)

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
