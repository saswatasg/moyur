#!/usr/bin/env python3
"""Makes the site's WebP pictures, in two widths each, from the PNGs in site/raw
(Tests/site_pictures_ai.py and site_pictures_more.py take them): `python3 site/pictures.py [NAME...]`."""
import subprocess, os, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
os.chdir(os.path.dirname(os.path.abspath(__file__))); R='raw/'; N='raw/'; O='src/img/'; os.makedirs(O,exist_ok=True)
jobs=[]
def add(src,name,widths,crop=None,q=82): jobs.append((src,name,widths,crop,q))
for a in ('ask','do','done','gate'):
    add(R+f'ai-{a}.png',f'w-ai-{a}',(2000,1100)); add(R+f'ai-{a}.png',f'p-ai-{a}',(758,480),(2104,18,2862,812),86)
for a in ('page','calm','balanced','power','everything'): add(R+f'dial-{a}.png',f'w-dial-{a}',(2000,1100))
add(R+'quiet-off.png','w-quiet-off',(2000,1100)); add(R+'quiet-on.png','w-quiet-on',(2000,1100))
add(R+'agent-work.png','w-agent',(2000,1100)); add(R+'agent-ask-bare.png','w-agent-ask',(1340,900),(770,963,2110,1800),86)
for a in ('side','icons','top'): add(R+f'tabs-{a}.png',f'w-tabs-{a}',(1100,720))
add(R+'t-plain.png','plain',(2000,1100),None,86)
for t in ["moyur","warli","kolam","ajrakh","shanta","karuna","hasya","neem","adbhuta","chai","holi","midnight","monsoon","neon","shringara","veera"]: add(R+f't-{t}.png','t-'+t,(1280,640))
add(R+'d-pane.png','d-pane',(2240,1100))
add(N+'w2-dark.png','s-look',(1200,700),(500,290,1700,1160),86); add(N+'04-passwords-dark.png','s-settings',(1200,700),(0,0,1720,1247),86)
add(R+'d-inspect.png','d-inspect',(1200,700),(1360,105,3360,2100))
def one(j):
    src,name,ws,crop,q=j; m=Image.open(src).convert('RGB')
    if crop: m=m.crop(crop)
    out=[]
    for i,w in enumerate(ws):
        f=O+name+('-s' if i else '')+'.webp'; k=m.resize((w,round(m.height*w/m.width)),Image.LANCZOS); k.save(f,quality=q,method=5); out.append((f,k.size,os.path.getsize(f)//1024))
    return out
only=sys.argv[1:]
with ThreadPoolExecutor(4) as x:
    t=0
    for r in x.map(one,[j for j in jobs if not only or j[1] in only]):
        t+=sum(a[2] for a in r); print(r[0][0][4:],r[0][1],r[0][2],r[1][2])
print('KB',t)
