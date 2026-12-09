from PIL import Image, ImageDraw
O="out"; P=(73,10,70)
sheet=Image.new("RGB",(1300,900),(200,200,200))
def put(im,xy,size):
    im=im.convert("RGBA").resize((size,size),Image.LANCZOS); sheet.paste(im,xy,im)
put(Image.open(f"{O}/Logo.png"),(10,10),300)
put(Image.open(f"{O}/Logo_rounded.png"),(320,10),300)
put(Image.open(f"{O}/Logo_macos.png"),(630,10),300)
# android adaptive previews xxxhdpi
fg=Image.open(f"{O}/android_xxxhdpi_fg.png"); L=fg.width
comp=Image.new("RGBA",(L,L),P+(255,)); comp.alpha_composite(fg)
A=int(L*72/108); o=(L-A)//2; vis=comp.crop((o,o,o+A,o+A))
for i,(kind) in enumerate(["circle","squircle","rr"]):
    m=Image.new("L",(A*4,A*4),0); d=ImageDraw.Draw(m)
    if kind=="circle": d.ellipse((0,0,A*4-1,A*4-1),fill=255)
    elif kind=="squircle": d.rounded_rectangle((0,0,A*4-1,A*4-1),radius=A*4*0.35,fill=255)
    else: d.rounded_rectangle((0,0,A*4-1,A*4-1),radius=A*4*0.12,fill=255)
    m=m.resize((A,A),Image.LANCZOS); t=Image.new("RGBA",(A,A),(0,0,0,0)); t.paste(vis,(0,0),m)
    put(t,(10+i*210,330),200)
# monochrome themed preview: tint
mono=Image.open(f"{O}/android_xxxhdpi_mono.png").crop((o,o,o+A,o+A))
for i,sz in enumerate([200,48]):
    bgc=Image.new("RGBA",(A,A),(0,0,0,0)); m=Image.new("L",(A*4,A*4),0); ImageDraw.Draw(m).ellipse((0,0,A*4-1,A*4-1),fill=255); m=m.resize((A,A),Image.LANCZOS)
    circ=Image.new("RGBA",(A,A),(210,228,255,255)); bgc.paste(circ,(0,0),m)
    fgc=Image.new("RGBA",(A,A),(20,50,110,255)); fgc.putalpha(Image.fromarray(__import__('numpy').minimum(__import__('numpy').asarray(mono.split()[3]),__import__('numpy').asarray(m))))
    bgc.alpha_composite(fgc); put(bgc,(650+i*220,330),sz)
put(Image.open(f"{O}/android_xxxhdpi_legacy.png"),(10,560),192)
import PIL.IcoImagePlugin
ico=Image.open(f"{O}/logo.ico")
x=220
for s in [16,32,48,256]:
    ico.size=(s,s); im=ico.copy() if False else None
    i2=Image.open(f"{O}/logo.ico"); i2.size=(s,s); i2.load(); sheet.paste(i2.convert("RGBA"),(x,560),i2.convert("RGBA")); x+=s+20
sheet.save("sheet.png")
