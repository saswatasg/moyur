#!/usr/bin/env python3
"""Makes the site's WebP pictures, in two widths each, from the PNGs in site/raw
(Tests/site_pictures_ai.py and site_pictures_more.py take them): `python3 site/pictures.py [NAME...]`."""
import subprocess, os, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
os.chdir(os.path.dirname(os.path.abspath(__file__))); R='raw/'; O='src/img/'; os.makedirs(O,exist_ok=True)
jobs=[]
def add(src,name,widths,crop=None,q=82): jobs.append((src,name,widths,crop,q))
for a in ('ask','do','done','gate'):
    add(R+f'ai-{a}.png',f'w-ai-{a}',(2000,1100)); add(R+f'ai-{a}.png',f'p-ai-{a}',(758,480),(2104,18,2862,812),86)
for a in ('rest','menu','hidden'): add(R+f'calm-{a}.png',f'w-calm-{a}',(2000,1100))
add(R+'quiet-off.png','w-quiet-off',(2000,1100)); add(R+'quiet-on.png','w-quiet-on',(2000,1100))
add(R+'agent-work.png','w-agent',(2000,1100)); add(R+'agent-ask-bare.png','w-agent-ask',(1340,900),(770,963,2110,1800),86)
for a in ('side','icons','top'): add(R+f'tabs-{a}.png',f'w-tabs-{a}',(1100,720))
add(R+'t-ink.png','plain',(2000,1100),None,86)
for t in ["moyur","warli","pattachitra","madhubani","kalamkari","shatranj","maya","hasya","kolkata","delhi","mumbai","bengaluru","chennai","hyderabad","ahmedabad","pune"]: add(R+f't-{t}.png','t-'+t,(1280,640))
add(R+'d-pane.png','d-pane',(2240,1100))
add(R+'welcome-look.png','s-look',(1200,700),(560,60,2320,1336),86); add(R+'settings.png','s-settings',(1200,700),None,86)
add(R+'split.png','w-split',(2000,1100)); add(R+'private.png','s-private',(1200,700),(690,130,2650,1146),88)
add(R+'d-inspect.png','d-inspect',(1200,700),(1352,160,3344,2026))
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
