# Builds the native splash images from assets/Logo.png (needs Pillow + numpy).
# Writes assets/splash/{splash,android12}.png at 4x density; then run
# `dart run flutter_native_splash:create`.
# The art is cropped at its left/bottom edges, so it sits on a tile a step
# lighter than the #490A46 screen: the peek then reads as intentional.
from PIL import Image, ImageDraw
import numpy as np, os
ROOT=os.path.join(os.path.dirname(__file__),"..","..")
OUT=os.path.join(ROOT,"assets","splash"); os.makedirs(OUT,exist_ok=True)
PURPLE=np.array([73,10,70])
TILE=(92,24,88)
SS=4

# Mascot on transparency: only border-connected purple is keyed out (eyes and
# smile are purple too and must stay opaque).
src=np.asarray(Image.open(os.path.join(ROOT,"assets","Logo.png")).convert("RGB")).astype(float)
dist=np.abs(src-PURPLE).max(2)
near=Image.fromarray(np.where(dist<60,255,0).astype(np.uint8))
pad=Image.new("L",(near.width+2,near.height+2),255); pad.paste(near,(1,1))
ImageDraw.floodfill(pad,(0,0),128)
bg=np.asarray(pad)[1:-1,1:-1]==128
alpha=np.where(bg,dist/60.0,1.0)
rgb=(src-PURPLE*(1-alpha[...,None]))/np.maximum(alpha[...,None],1e-3)  # un-premultiply edges
mascot=Image.fromarray(np.dstack([np.clip(rgb,0,255),alpha*255]).astype(np.uint8),"RGBA")

def mask(size, draw):
    m=Image.new("L",(size*SS,size*SS),0); draw(ImageDraw.Draw(m),size*SS)
    return m.resize((size,size),Image.LANCZOS)

def tile(canvas, shape, draw):
    art=Image.new("RGBA",(shape,shape),TILE+(255,))
    art.alpha_composite(mascot.resize((shape,shape),Image.LANCZOS))
    art.putalpha(mask(shape,draw))
    out=Image.new("RGBA",(canvas,canvas),(0,0,0,0)); o=(canvas-shape)//2
    out.alpha_composite(art,(o,o)); return out

# Android <12, iOS, web: rounded-square tile (iOS corner ratio), 140dp in a 150dp image.
tile(600,560,lambda d,s: d.rounded_rectangle((0,0,s-1,s-1),radius=s*0.2237,fill=255)).save(os.path.join(OUT,"splash.png"))
# Android 12+: 240dp icon with icon_background_color; the system clips it to a
# 160dp circle. The disc sits just inside, so its edge is ours, not the clip's.
tile(960,624,lambda d,s: d.ellipse((0,0,s-1,s-1),fill=255)).save(os.path.join(OUT,"android12.png"))
print("done")
