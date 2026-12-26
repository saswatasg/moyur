#!/usr/bin/env python3
"""The other pictures on the site: `python3 Tests/site_pictures_more.py
dial|tabs|agent|quiet dark|themes K N|sites URL...`.

Build first (`./build.sh`). A hidden test world of its own; the pictures go
to site/raw, which git leaves out, and `python3 site/pictures.py` makes the site's WebP
copies of them.
"""
import sys, time, json, os
lane=sys.argv[1]; arg=sys.argv[2:]; OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "site", "raw"); os.makedirs(OUT, exist_ok=True)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import site_pictures as p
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
    if lane=="dial":
        ids=go([("a","https://en.wikipedia.org/wiki/Indian_peafowl"),("b","https://www.nps.gov/yose/index.htm"),("c","https://www.swift.org/"),("d","https://developer.mozilla.org/en-US/docs/Web/HTML"),("f","https://science.nasa.gov/mission/webb/")]); f=ids["f"]
        for i in ids.values(): sv.sp("focus",id=i); time.sleep(.8); sv.cmd({"do":"keeppage"})
        sv.ev(f,"window.scrollTo(0,1500)"); time.sleep(2); sv.ev(f,"window.scrollTo(0,0)"); time.sleep(2)
        for stop in p.STOPS: p.ui(dial=stop); time.sleep(1); sv.ev(f,"document.activeElement&&document.activeElement.blur();window.scrollTo(0,0)"); print(p.picture(f"dial-{stop}",settle=1.2)[1].get("error"))
    if lane=="tabs":
        ids=go([("a","https://en.wikipedia.org/wiki/Indian_peafowl"),("b","https://earthobservatory.nasa.gov/"),("c","https://www.getty.edu/"),("d","https://github.com/saswatasg/moyur"),("k","https://www.kew.org/")]); 
        for name,told,site,theme,look in (("side",p.LAYOUTS[0][1],"k","neem","light"),("icons",p.LAYOUTS[1][1],"b","midnight","dark"),("top",p.LAYOUTS[2][1],"c","chai","dark")):
            p.ui(theme=theme,look=look,**told); sv.sp("focus",id=ids[site]); time.sleep(4); sv.ev(ids[site],"[...document.querySelectorAll('button')].filter(b=>/close|dismiss/i.test((b.getAttribute('aria-label')||'')+b.textContent)).forEach(b=>b.click())") if site=="c" else None; time.sleep(1.5); print(p.picture(f"tabs-{name}",settle=1.2)[1].get("error"))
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
