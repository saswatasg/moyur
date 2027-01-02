#!/usr/bin/env python3
"""The other pictures on the site: `python3 Tests/site_pictures_more.py
tabs|calm [light]|split|private|pages|agent|quiet dark|themes K N|sites URL...`.

Build first (`./build.sh`). A hidden test world of its own; the pictures go
to site/raw, which git leaves out, and `python3 site/pictures.py` makes the site's WebP
copies of them.
"""
import sys, time, json, os
lane=sys.argv[1]; arg=sys.argv[2:]; OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "site", "raw"); os.makedirs(OUT, exist_ok=True)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import site_pictures as p
from pathlib import Path; p.FOLDER=Path(OUT)
sv=p.sv; sv.use(f"site-{lane}-{'-'.join(arg)[:3] if lane=='themes' else os.getpid()}"); t=sv.T()
def go(tabs,theme="moyur",look="dark"):
    sv.setup(sidebar=True,agents=True,**{"moyur.gestures":False}); sv.launch()
    blank=[x["id"] for x in sv.sp("state")["tabs"]]
    sv.cmd({"do":"windows","action":"frame","n":1,"frame":[80,80,1440,900]}); p.ui(theme=theme,look=look)
    ids={}
    for n,u in tabs: ids[n]=sv.sp("open",url=u)["resultID"]
    for i in ids.values(): p.loaded(i)
    for b in blank: sv.sp("close",id=b)
    return ids
TABS=[("peafowl","https://en.wikipedia.org/wiki/Indian_peafowl"),("swift","https://www.swift.org/"),("mdn","https://developer.mozilla.org/en-US/docs/Web/HTML"),("webb","https://science.nasa.gov/mission/webb/"),("nps","https://www.nps.gov/yose/index.htm")]
try:
    if lane=="themes":
        k,n=int(arg[0]),int(arg[1]); go(p.TABS,look="light")
        for text in ["Book the train to Darjeeling","Renew the domain","Call Ma"]: sv.cmd({"do":"desk","todo":text})
        sv.cmd({"do":"today","action":"blocked","count":1204})
        sv.sp("newTab"); time.sleep(2)
        for i,(th,look) in enumerate(p.themes()):
            if i%n!=k: continue
            p.ui(theme=th,look=look); p.picture(f"t-{th}",page=False,settle=1)
    if lane=="sites":
        ids=go([(str(i),u) for i,u in enumerate(arg)])
        for i,id in ids.items():
            sv.sp("focus",id=id); time.sleep(3); sv.ev(id,"window.scrollTo(0,1200)"); time.sleep(1.2); sv.ev(id,"window.scrollTo(0,0)"); time.sleep(1.2)
            print(i,p.picture(f"site-{i}",settle=1)[1].get("error"),sv.ev(id,"document.title"))
    if lane=="tabs":
        ids=go([("a","https://en.wikipedia.org/wiki/Indian_peafowl"),("b","https://earthobservatory.nasa.gov/"),("c","https://www.getty.edu/"),("d","https://github.com/saswatasg/moyur"),("k","https://www.kew.org/")]); 
        for name,told,site,theme,look in (("side",p.LAYOUTS[0][1],"k","bengaluru","light"),("icons",p.LAYOUTS[1][1],"b","mumbai","dark"),("top",p.LAYOUTS[2][1],"c","pattachitra","dark")):
            p.ui(theme=theme,look=look,**told); sv.sp("focus",id=ids[site]); time.sleep(4); sv.ev(ids[site],"[...document.querySelectorAll('button')].filter(b=>/close|dismiss/i.test((b.getAttribute('aria-label')||'')+b.textContent)).forEach(b=>b.click())") if site=="c" else None; time.sleep(1.5); print(p.picture(f"tabs-{name}",settle=1.2)[1].get("error"))
    if lane=="calm":
        # The third, w-calm-menu, is calm-rest with the ⋮ menu over it: macOS
        # draws that one, and only where somebody can see it
        # (Tests/site_picture_menu.swift).
        look=arg[0] if arg else "dark"
        ids=go([("a","https://www.montereybayaquarium.org/"),("c","https://www.getty.edu/"),("m","https://developer.mozilla.org/en-US/docs/Web/HTML"),("k","https://www.kew.org/")],look=look)
        p.ui(**p.LAYOUTS[2][1]); sv.sp("focus",id=ids["a"]); time.sleep(3)
        # The aquarium's notice about busy days, closed as a visitor would.
        sv.ev(ids["a"],"[...document.querySelectorAll('button')].filter(b=>/close|dismiss/i.test((b.getAttribute('aria-label')||'')+b.textContent+b.className)).forEach(b=>b.click());1"); time.sleep(1.5)
        p.picture("calm-rest",settle=1.2)
        sv.cmd({"do":"foldtime"}); time.sleep(1.5)
        # Taking the first picture put the cursor in the page's first field.
        sv.ev(ids["a"],"document.activeElement.blur();scrollTo(0,0);1"); time.sleep(1); p.picture("calm-hidden",settle=1.2)
    if lane=="split":
        # Two pages of one trip, side by side.
        ids=go([("j","https://www.japan.travel/en/"),("l","https://www.lonelyplanet.com/destinations/japan"),("k","https://www.kew.org/"),("c","https://www.getty.edu/")])
        sv.sp("focus",id=ids["j"]); time.sleep(2); sv.sp("pair",id=ids["l"],**{"with":ids["j"]},side="right"); sv.sp("focus",id=ids["j"]); time.sleep(4)
        for i in ("j","l"): sv.ev(ids[i],"document.activeElement&&document.activeElement.blur();scrollTo(0,0);1")
        time.sleep(1); print(p.picture("split",settle=1.2)[1].get("error"))
    if lane=="private":
        go([("a","https://www.swift.org/")])
        n=sv.cmd({"do":"private","action":"open"})["n"]; time.sleep(1)
        sv.cmd({"do":"windows","action":"frame","n":n,"frame":[80,80,1440,900]}); time.sleep(1.5)
        sv.cmd({"do":"pages","on":True}); print(sv.cmd({"do":"picture","window":n,"path":f"{OUT}/private.png","page":False,"settle":1.5}).get("error")); sv.cmd({"do":"pages","on":False})
    if lane=="pages":
        # Settings and the welcome's look step, cut to size by site/pictures.py.
        ids=go([("a","https://www.swift.org/")])
        print(sv.cmd({"do":"drawn","what":"settings","room":"passwords","path":f"{OUT}/settings.png","width":1000,"height":725,"dark":True,"tab":True}).get("error"))
        # Device Preview: an iPhone and an iPad beside the page, then the
        # iPhone's own page in the Web Inspector under them.
        sv.cmd({"do":"windows","action":"frame","n":1,"frame":[80,80,1680,1050]}); p.ui(sidebar=False); sv.cmd({"do":"desk","run":"view.devices"}); time.sleep(3)
        have=[d["id"] for d in sv.cmd({"do":"devices","action":"state"})["devices"]]
        for d in ("iphone-16","ipad-mini"):
            if d not in have: sv.cmd({"do":"devices","action":"open","id":d}); time.sleep(3)
        sv.cmd({"do":"devices","action":"width","value":1000}); time.sleep(4)
        # Drawn on screen first, or a device just opened is still empty; and
        # back at the top, as a picture leaves the page at its first field.
        def top(): time.sleep(2.5); sv.ev(ids["a"],"document.activeElement&&document.activeElement.blur();scrollTo(0,0)"); time.sleep(2)
        p.picture("d-pane",settle=4); top(); print(p.picture("d-pane",settle=4)[1].get("error")); top()
        sv.cmd({"do":"devices","action":"inspect","id":"iphone-16"}); time.sleep(5); top(); print(p.picture("d-inspect",settle=3)[1].get("error"))
        sv.cmd({"do":"desk","run":"view.devices"}); time.sleep(1); sv.cmd({"do":"windows","action":"frame","n":1,"frame":[80,80,1440,900]}); p.ui(sidebar=True)
        p.ui(welcomepage="3"); time.sleep(4); print(p.picture("welcome-look",page=False,settle=1.5)[1].get("error"))
    if lane=="agent":
        ids=go([("a","https://en.wikipedia.org/wiki/Indian_peafowl"),("b","https://www.nps.gov/yose/index.htm"),("c","https://www.swift.org/"),("m","https://developer.mozilla.org/en-US/")]); front=ids["m"]
        import threading
        a=p.Agent()
        n=a.send("tools/call",{"name":"open_tab","arguments":{"url":p.DONATE}}); p.until(lambda: p.agents().get("state")=="asking")
        sv.sp("focus",id=front); time.sleep(1); p.picture("agent-hello",settle=1); p.picture("agent-hello-bare",page=False,settle=1)
        p.agents("allow"); a.answer(n); sv.sp("focus",id=front); time.sleep(3)
        read,_=a.tool("read_page",page="p1"); p.picture("agent-work",settle=1)
        give=next(x for x in read["nodes"] if x.get("role")=="button" and "donate" in x.get("name","").lower())
        th=threading.Thread(target=lambda:a.tool("click",element=give["element"]),daemon=True); th.start()
        print(p.until(lambda: p.agents("asked").get("pending"))); sv.sp("focus",id=front); time.sleep(1.5)
        p.picture("agent-ask",settle=1); p.picture("agent-ask-bare",page=False,settle=1)
        p.agents("ask-no"); th.join(20); a.close()
    if lane=="quiet":
        import subprocess
        ids=go([("a","https://en.wikipedia.org/wiki/Indian_peafowl"),("b","https://www.nps.gov/yose/index.htm"),("c","https://www.swift.org/")],look=arg[0])
        url="https://www.merriam-webster.com/word-of-the-day"
        n=sv.sp("open",url=url)["resultID"]; p.loaded(n,30); time.sleep(4)
        st=sv.cmd({"do":"shield","id":n[:8]}); print(p.picture("quiet-on",settle=1.5)[1].get("error"))
        subprocess.run(["defaults","write",sv.SUITE,"consent.skip","-array",p.host(url),st.get("site","")])
        sv.cmd({"do":"ui","finishedit":True}); time.sleep(.2)
        sv.cmd({"do":"ui","siteinfo":True,"siteinfoid":n[:8]}); time.sleep(.8); sv.cmd({"do":"ui","cardallow":"always"}); time.sleep(3)
        p.loaded(n,30); time.sleep(8); sv.cmd({"do":"ui","finishedit":True}); sv.sp("focus",id=ids["a"]); time.sleep(.6); sv.sp("focus",id=n); time.sleep(3)
        print(p.picture("quiet-off",settle=1.5)[1].get("error"))
        subprocess.run(["defaults","delete",sv.SUITE,"consent.skip"],stderr=subprocess.DEVNULL)
finally: sv.finish()
