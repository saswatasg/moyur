#!/usr/bin/env python3
"""The pictures of Moyur's AI on the site: `python3 Tests/site_pictures_ai.py ask|do|gate`.
The pages are real and Moyur is the real app; the AI's part is played by the
scripted model of moyur_does.py, its answers written from what the pages say,
so check them against the pages when taking these again. Nothing is given or
submitted: the last question is answered Don't.

Build first (`./build.sh`). A hidden test world of its own; the pictures go
to site/raw, which git leaves out, and `python3 site/pictures.py` makes the site's WebP
copies of them.
"""
import sys, time, json, re, os, threading
lane=sys.argv[1]; OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "site", "raw"); os.makedirs(OUT, exist_ok=True)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import moyur_does as m
sv=m.sv; sv.use(f"site-ai-{lane}")
def pic(n,settle=2.0):
    sv.cmd({"do":"pages","on":True})
    try: r=sv.cmd({"do":"picture","path":f"{OUT}/{n}.png","page":True,"settle":settle,"scale":2})
    finally: sv.cmd({"do":"pages","on":False})
    print(n, r.get("saved") and r.get("pixels"), r.get("error"),flush=True)
def ui(**f): sv.cmd({"do":"ui",**f}); time.sleep(.8)
def loaded(id,within=25):
    end=time.time()+within
    while time.time()<end and sv.ev(id,"document.readyState")!="complete": time.sleep(.3)
    time.sleep(2)
def begin(urls):
    sv.setup(sidebar=True, **{"moyur.gestures":False}); sv.launch()
    blank=[x["id"] for x in sv.sp("state")["tabs"]]
    sv.cmd({"do":"windows","action":"frame","n":1,"frame":[80,80,1440,900]})
    ui(theme="moyur",look="dark")
    ids=[sv.sp("open",url=u)["resultID"] for u in urls]
    for i in ids: loaded(i)
    for b in blank: sv.sp("close",id=b)
    m.ai("mock",url=m.HERE); m.ai("key",provider="gemini",key="AIzaTestKey123456"); m.ai("key",provider="groq",key="gsk_testkey1234567"); m.ai("use",provider="groq")
    return ids
SIDE=["https://en.wikipedia.org/wiki/Indian_peafowl","https://www.nps.gov/yose/index.htm","https://www.swift.org/"]

def slow(said,secs=9):
    def go(shown):
        t=said(shown) if callable(said) else said
        hold.wait(secs); return t
    return go
hold=threading.Event()
def front(part):
    for name in ("Show Tab","Show what it did"):
        try: m.chat("press",text=name); time.sleep(.6)
        except Exception as e: print("press",name,str(e)[:300])
        if name=="Show Tab": break
    for x in sv.cmd({"do":"tabs"})["tabs"]:
        if x.get("active"): print("front",x.get("url")); return x["id"]
ANSWER="""You\u2019re looking at the **Pillars of Creation**, seen in near-infrared light by the James Webb Space Telescope.

- The pillars are gas and dust where new stars are forming
- The bright red orbs, some with eight spikes, are stars that have just formed
- The wavy edges that look like lava are jets thrown out by stars still taking shape

They stand in the Eagle Nebula, 6,500 light-years away."""
def cond(shown):
    import re
    f=re.findall(r'^(e[0-9a-z]+) link .*conditions.htm$',shown,re.M); print("COND",re.findall(r'.*onditions.*',shown)[:5]); return m.json.dumps({"do":"click","on":f[0] if f else "e0"})
def amount(shown):
    import re
    return m.json.dumps({"do":"type","on":re.findall(r"^(e[0-9a-z]+) textbox",shown,re.M)[0],"text":"200"})
DONE="""**Open:** the Wawona, El Portal and Big Oak Flat roads, and the roads in the Valley.

**Closed for the season:** Tioga Road, Glacier Point Road past Badger Pass, and Mariposa Grove Road.

**Campgrounds:** Upper Pines with a reservation. Camp 4, Hodgdon Meadow and Wawona are first come, first served."""
GIVE=("Give \u20b9200 to Wikipedia","https://donate.wikimedia.org/",[amount,m.ref("Donate by credit/debit card")])
try:
    if lane=="ask":
        ids=begin(SIDE+["https://science.nasa.gov/asset/webb/pillars-of-creation-nircam-image/"]); f=ids[-1]
        sv.sp("focus",id=f); time.sleep(2)
        txt=sv.ev(f,"document.body.innerText") or ""; print([x for x in txt.split("\n") if "light-year" in x])
        m.chat("open"); m.SCRIPT[:]=[ANSWER]; m.chat("ask",text="What am I looking at?",page=True); m.chat("agree"); s=m.done(); print(m.last(s)["answer"][:60])
        pic("ai-ask")
    else:
        J=m.json.dumps; P="https://www.nps.gov/yose/"
        ids=begin(["https://en.wikipedia.org/wiki/Indian_peafowl","https://science.nasa.gov/mission/webb/","https://www.swift.org/",P+"index.htm"]); f=ids[-1]
        sv.sp("focus",id=f); m.chat("open")
        end=time.time()+20
        while time.time()<end and any(x.get("loading") for x in sv.cmd({"do":"tabs"})["tabs"]): time.sleep(.5)
        for i in ids: sv.ev(i,"[...document.querySelectorAll('button,a')].filter(b=>/^No Thanks$/i.test(b.textContent.trim())).forEach(b=>b.click())")
        if lane=="do":
            m.tell("Which roads and campgrounds are open in Yosemite right now?", J({"do":"open","url":P+"planyourvisit/index.htm"}), cond, '{"do":"read"}', slow(DONE,9))
            time.sleep(2); sv.ev(f,"[...document.querySelectorAll('button,a')].filter(b=>/^No Thanks$/i.test(b.textContent.trim())).forEach(b=>b.click())")
            t0=time.time()
            while time.time()-t0<40 and len(m.last(m.chat())["steps"])<3: time.sleep(.2)
            pic("ai-do",.8); hold.set(); s=m.done(40); print(m.last(s)["steps"]); m.chat("press",text="Show what it did"); time.sleep(.6); pic("ai-done",1)
        if lane=="gate":
            pass
            m.tell(GIVE[0], J({"do":"open","url":GIVE[1]}), *GIVE[2], "You said no, so I stopped.")
            s=m.asks("press"); print(s["asks"], m.last(s)["steps"], m.last(s)["answer"]); 
            if not s["asks"]:
                for b in m.ASKED: print(b["messages"][-1]["content"][:3500],"\n#######")
            sv.ev(f,"(()=>{const b=[...document.querySelectorAll('button')].find(b=>/previous/i.test(b.getAttribute('aria-label')||b.textContent));b&&b.click()})()"); time.sleep(2.5); pic("ai-gate",1); m.answer(False); m.done()
finally: sv.finish()
