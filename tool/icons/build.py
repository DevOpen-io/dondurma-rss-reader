# Builds the launcher icons from source.png (needs Pillow + numpy). Writes to ./out;
# copy results into place by hand. flutter_launcher_icons alone does not reproduce them.
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import numpy as np, os
SRC=os.path.join(os.path.dirname(__file__),"source.png")  # original artwork
OUT="out"; os.makedirs(OUT,exist_ok=True)
PURPLE=(73,10,70)
ZOOM=1.06
src=Image.open(SRC).convert("RGB")
a=np.asarray(src).astype(int)

def flood(binary, seeds):
    m=Image.fromarray(np.where(binary,255,0).astype(np.uint8))
    p=Image.new("L",(m.width+2,m.height+2),255 if seeds is None else 0); p.paste(m,(1,1))
    for s in (seeds or [(-1,-1)]):
        ImageDraw.floodfill(p,(s[0]+1,s[1]+1),128)
    return np.asarray(p)[1:-1,1:-1]==128

# 1. background (border-connected low-green: black, rim, purple) -> flat purple
bg=flood(a[:,:,1]<45,None)
filled=a.copy(); filled[bg]=PURPLE
filled=Image.fromarray(filled.astype(np.uint8))

def frame(img, size=1024, resample=Image.LANCZOS):
    c=img.crop((20,21,1226,1227)); W=c.width
    inset=W*(1-1/ZOOM)/2
    return c.resize((size,size),resample,box=(inset,inset,W-inset,W-inset))

master=frame(filled)
master.save(f"{OUT}/Logo.png")

def rr_mask(size, shape, radius_frac, ss=4):
    m=Image.new("L",(size*ss,size*ss),0)
    o=(size-shape)*ss/2
    ImageDraw.Draw(m).rounded_rectangle((o,o,o+shape*ss-1,o+shape*ss-1),radius=shape*ss*radius_frac,fill=255)
    return m.resize((size,size),Image.LANCZOS)

def rounded(size, shape, radius_frac=0.2237, shadow=False):
    out=Image.new("RGBA",(size,size),(0,0,0,0))
    if shadow:
        sm=rr_mask(size,shape,radius_frac,2)
        sh=Image.new("RGBA",(size,size),(0,0,0,0))
        sh.putalpha(sm.point(lambda v:int(v*0.35)))
        sh=sh.filter(ImageFilter.GaussianBlur(size*0.012))
        out.alpha_composite(sh,(0,int(size*0.01)))
    art=master.resize((shape,shape),Image.LANCZOS).convert("RGBA")
    layer=Image.new("RGBA",(size,size),(0,0,0,0)); o=(size-shape)//2
    layer.paste(art,(o,o))
    layer.putalpha(rr_mask(size,shape,radius_frac))
    out.alpha_composite(layer)
    return out

# rounded variant for unmasked targets (windows, ico, web non-maskable, legacy android)
rounded(1024, 944).save(f"{OUT}/Logo_rounded.png")
# macOS: 824/1024 shape, Big Sur grid, soft shadow
rounded(1024, 824, 0.2237, shadow=True).save(f"{OUT}/Logo_macos.png")

# 2. monochrome silhouette (alpha only)
art_alpha=np.clip(np.abs(a-np.array(PURPLE)).max(2)/60.0,0,1)
art_alpha[bg]=0
rss_bin=(a[:,:,0]>150)&(a[:,:,2]<40)&(a[:,:,1]<200)
rss=flood(rss_bin,[(232,580),(300,440),(400,300)])
# soften: grow region a bit, use green-based orange-ness inside it
rss_img=Image.fromarray(np.where(rss,255,0).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))
near=np.asarray(rss_img)>0
orange=np.clip((234-a[:,:,1])/(234-99),0,1)
knock=np.where(near,orange,0)
mono=np.clip(art_alpha-knock,0,1)
mono_img=Image.fromarray((mono*255).astype(np.uint8))
white=Image.new("RGB",src.size,(255,255,255)); white.putalpha(mono_img)
# zero RGB under transparent bg for framing; frame works on RGBA
mono_framed=frame(white)
mono_framed.save(f"{OUT}/mono_master.png")

# 3. Android
dens={"mdpi":1,"hdpi":1.5,"xhdpi":2,"xxhdpi":3,"xxxhdpi":4}
for d,s in dens.items():
    L=int(108*s); A=int(72*s); o=(L-A)//2
    fg=Image.new("RGBA",(L,L),(0,0,0,0)); fg.paste(master.resize((A,A),Image.LANCZOS),(o,o))
    fg.save(f"{OUT}/android_{d}_fg.png")
    mo=Image.new("RGBA",(L,L),(0,0,0,0)); mo.alpha_composite(mono_framed.resize((A,A),Image.LANCZOS),(o,o))
    mo.save(f"{OUT}/android_{d}_mono.png")
    leg=int(48*s)
    Image.open(f"{OUT}/Logo_rounded.png").resize((leg,leg),Image.LANCZOS).save(f"{OUT}/android_{d}_legacy.png")

# 4. ico
r=Image.open(f"{OUT}/Logo_rounded.png")
r.save(f"{OUT}/logo.ico",sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])
print("done")
