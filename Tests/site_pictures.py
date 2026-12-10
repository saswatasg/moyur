#!/usr/bin/env python3
"""The pictures on moyur.saswatasg.com, taken from a hidden probe.

Build first (`./build.sh`), then `python3 Tests/site_pictures.py [FOLDER]`
(default site/src/img). A test world of its own, its pages served from here
and written for the pictures, so nothing of anybody's own browsing is in
them and nothing shows on a screen while they're taken:

  hero.png        Mor pankh, light: the tab column and an article
  night.png       Mor pankh, dark: the same window, for the site's first screen
  theme-ID.png    that window in some of the other themes
  shield-on.png   a news page as Moyur shows it: no ads, the cookie banner
                  answered "only necessary"
  shield-off.png  the same page with blocking paused for the site and its
                  banner left to you: what the page sends
  ask.png         an agent (./moyur-mcp, as Claude Code runs it) about to
                  press Pay now in its own tab: Moyur's question, waiting
  today.png       a new tab: Today, with to-dos and a note

Each is checked for a page that drew: a picture whose page area is one flat
colour fails, as WebKit painted nothing.
"""
import json
import os
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("site-pictures")
ROOT = Path(__file__).resolve().parent.parent
FOLDER = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "site" / "src" / "img"
WIDTH, HEIGHT = 1440, 900

STYLE = """
<style>
:root { color-scheme: light dark; --ink:#1d1a16; --soft:#5b544a; --line:#e7e1d6; --ground:#fbf8f2; --mark:%(mark)s; }
@media (prefers-color-scheme: dark) { :root { --ink:#ece6da; --soft:#b3aa9a; --line:#36312a; --ground:#1b1916; } main .plate { background:color-mix(in srgb, var(--mark) 42%%, #1b1916); } main .plate span { opacity:.55; } }
* { box-sizing: border-box; }
body { margin:0; background:var(--ground); color:var(--ink); font:18px/1.65 ui-serif, "New York", Georgia, serif; }
header { display:flex; align-items:center; gap:14px; padding:22px 56px; border-bottom:1px solid var(--line); font:600 15px -apple-system, sans-serif; letter-spacing:.02em; }
header i { width:26px; height:26px; border-radius:50%%; background:var(--mark); display:inline-block; }
header nav { margin-left:auto; display:flex; gap:26px; font-weight:500; color:var(--soft); }
main { max-width:720px; margin:0 auto; padding:56px 24px 80px; }
.kicker { font:600 12px -apple-system, sans-serif; letter-spacing:.14em; text-transform:uppercase; color:var(--mark); }
h1 { font-size:50px; line-height:1.08; font-weight:500; letter-spacing:-.015em; margin:14px 0 16px; }
.by { font:14px -apple-system, sans-serif; color:var(--soft); margin-bottom:34px; }
.plate { height:250px; border-radius:14px; margin:0 0 34px; position:relative; overflow:hidden; background:%(plate)s; }
.plate span { position:absolute; border-radius:50%%; }
blockquote { margin:34px 0; padding-left:22px; border-left:3px solid var(--mark); font-size:24px; line-height:1.4; font-style:italic; }
p { margin:0 0 1.1em; }
</style>"""

HILLS = ("<div class=plate>"
         "<span style='width:900px;height:400px;left:-200px;top:120px;background:#7fa36b'></span>"
         "<span style='width:700px;height:380px;left:260px;top:150px;background:#5d8a55'></span>"
         "<span style='width:520px;height:300px;left:-60px;top:190px;background:#3f6b42'></span>"
         "<span style='width:70px;height:70px;left:560px;top:34px;background:#f3d38a'></span></div>")

RINGS = ("<div class=plate>"
         + "".join(f"<span style='width:{d}px;height:{d}px;left:{360 - d / 2}px;top:{125 - d / 2}px;border:2px solid #f4efe4'></span>"
                   for d in (40, 90, 140, 190, 240, 290, 340, 390))
         + "</div>")

PAGES = {
    "/tea": dict(title="The first flush comes down the hill — Leaf & Kettle", site="Leaf &amp; Kettle", mark="#2f6b4f",
                 plate="#cfe0c3", art=HILLS, nav="Journal · Teas · Brewing · About", kicker="Journal · Darjeeling",
                 h1="The first flush comes down the hill",
                 by="By the tasting table · 8 minutes",
                 body=["In March the bushes on the slopes above Kurseong wake slowly. The first leaves of the year are small and pale, "
                       "and they are picked by hand in the cool of the morning, two leaves and a bud at a time.",
                       "<blockquote>A first flush tastes of the morning it was picked in: bright, green, a little like muscat grapes.</blockquote>",
                       "Withering takes most of the day. The leaves lie on long troughs while warm air moves through them, losing half their "
                       "water and most of their stiffness, until they can be rolled without breaking.",
                       "Brew them cooler than you would a black tea, at about 85 degrees, for three minutes. Use a little less leaf than "
                       "you think, and taste before you add anything at all."]),
    "/raag": dict(title="Raag Bhupali, a listening guide", site="Evening Ragas", mark="#8a4b2a", plate="#e9d6c4", art=RINGS,
                  nav="Ragas · Instruments · Listening", kicker="Listening", h1="Raag Bhupali, for the first hour of night",
                  by="Five notes, and the spaces between them",
                  body=["Bhupali uses only five notes: Sa, Re, Ga, Pa and Dha. With no Ma and no Ni, there is nowhere for the melody to "
                        "lean, and it rests instead on Ga, which singers hold long and let fall slowly back to Re.",
                        "It belongs to the first hour after sunset. Listen for the slow opening, the alap, where the notes arrive one at a "
                        "time with no beat beneath them, before the drum comes in."]),
    "/kolam": dict(title="Kolam: lines drawn before sunrise", site="Hand & Thread", mark="#7a3e8a", plate="#e6dcef", art=RINGS,
                   nav="Crafts · Makers · Notes", kicker="Crafts", h1="Kolam: lines drawn before sunrise",
                   by="Rice flour, a doorstep and a steady hand", body=["Every morning, a grid of dots, and one line around them."]),
    "/dal": dict(title="Monsoon kitchen: five dals for rainy evenings", site="Slow Pot", mark="#b0662a", plate="#f1dfc6", art=HILLS,
                 nav="Recipes · Pantry · Seasons", kicker="Recipes", h1="Five dals for rainy evenings",
                 by="Lentils, ghee and the sound of rain", body=["Masoor cooks in twenty minutes and asks for very little."]),
    "/trains": dict(title="Trains to the hills: a winter timetable", site="Slow Rail", mark="#24577a", plate="#d6e3ec", art=HILLS,
                    nav="Routes · Timetables · Stories", kicker="Routes", h1="Trains to the hills",
                    by="The toy train from Siliguri", body=["The little blue train climbs two thousand metres in a day."]),
    "/swift": dict(title="Structured concurrency, in plain words", site="Field Notes", mark="#c2492b", plate="#f2dcd4", art=RINGS,
                   nav="Notes · Swift · Archive", kicker="Swift", h1="Structured concurrency, in plain words",
                   by="Tasks that finish before their parents do", body=["A task group waits for every child it started."]),
}


# The other themes pictured, each in the look it is drawn for.
THEMES = [("shringara", "light"), ("hasya", "light"), ("karuna", "light"), ("chai", "light"),
          ("holi", "light"), ("neem", "light"), ("ajrakh", "dark"), ("kolam", "dark")]

# A news page as news pages are: three ads and a cookie banner (OneTrust's
# names, as the sites that use it have them). The ads are this page's own
# boxes, so nothing is fetched from anywhere.
NEWS = """<!doctype html><html lang=en><meta charset=utf-8><title>Monsoon reaches the Ghats a week early — The Daily Ledger</title>
<link rel=icon href='/icon/news.svg'>
<style>
* { box-sizing:border-box; } body { margin:0; background:#fff; color:#16181d; font:17px/1.6 Georgia, serif; }
.mast { display:flex; align-items:baseline; gap:22px; padding:18px 48px; border-bottom:3px double #16181d; font:700 30px Georgia, serif; }
.mast nav { margin-left:auto; display:flex; gap:22px; font:500 14px -apple-system, sans-serif; color:#5a5f6a; }
.ad-slot { font-family:-apple-system, sans-serif; color:#fff; position:relative; overflow:hidden; }
.ad-slot small { position:absolute; top:6px; right:10px; font-size:10px; opacity:.8; letter-spacing:.08em; }
.lead-ad { margin:18px auto; width:728px; height:90px; background:linear-gradient(90deg,#e8002d,#ff7a00); display:flex; align-items:center; gap:18px; padding:0 26px; font-weight:800; font-size:26px; }
.lead-ad b { background:#fff200; color:#16181d; padding:6px 14px; border-radius:99px; font-size:16px; margin-left:auto; }
.cols { display:grid; grid-template-columns:minmax(0,1fr) 300px; gap:44px; max-width:1040px; margin:0 auto; padding:20px 32px 200px; }
h1 { font-size:42px; line-height:1.1; margin:10px 0 12px; letter-spacing:-.01em; }
.kick { font:700 12px -apple-system, sans-serif; color:#b3261e; letter-spacing:.1em; text-transform:uppercase; }
.by { font:14px -apple-system, sans-serif; color:#5a5f6a; margin-bottom:22px; }
.photo { height:230px; border-radius:4px; background:linear-gradient(#8fa9b8,#c9d6dc 58%,#3d6b4a 58%,#2c5038); margin-bottom:22px; position:relative; overflow:hidden; }
.photo i { position:absolute; left:0; right:0; top:0; height:58%; background:repeating-linear-gradient(105deg,transparent 0 14px,rgba(255,255,255,.28) 14px 15px); }
.side-ad { height:250px; background:#0b3bd8; padding:22px; font-weight:800; font-size:28px; line-height:1.1; }
.side-ad b { display:inline-block; margin-top:16px; background:#19e68c; color:#062; padding:8px 16px; border-radius:6px; font-size:16px; }
.side-ad.two { margin-top:22px; height:250px; background:#111; color:#ffd400; }
.inline-ad { margin:26px 0; height:120px; background:#fff2c2; color:#5b3b00; border:2px dashed #e0a800; display:flex; align-items:center; justify-content:center; font-weight:700; font-size:20px; }
.more h4 { font:700 13px -apple-system, sans-serif; letter-spacing:.08em; text-transform:uppercase; border-top:2px solid #16181d; padding-top:10px; margin:28px 0 8px; }
.more p { font:15px/1.4 Georgia, serif; margin:0 0 12px; padding-bottom:12px; border-bottom:1px solid #e3e5ea; }
#onetrust-banner-sdk { position:fixed; left:0; right:0; bottom:0; background:#1b1f27; color:#fff; padding:24px 48px; display:flex; gap:32px; align-items:center; font:15px/1.5 -apple-system, sans-serif; box-shadow:0 -12px 40px rgba(0,0,0,.3); }
#onetrust-banner-sdk p { margin:0; max-width:640px; } #onetrust-banner-sdk b { font-size:19px; display:block; margin-bottom:4px; }
#onetrust-banner-sdk .b { margin-left:auto; display:flex; gap:12px; align-items:center; }
#onetrust-banner-sdk button { font:600 15px -apple-system, sans-serif; border-radius:6px; padding:13px 26px; border:0; }
#onetrust-accept-btn-handler { background:#19e68c; color:#062; } #onetrust-reject-all-handler { background:none; color:#aeb4c0; text-decoration:underline; padding:13px 6px; }
</style>
<div class=mast>The Daily Ledger<nav><span>India</span><span>World</span><span>Weather</span><span>Business</span><span>Sport</span></nav></div>
<div class="ad-slot lead-ad"><small>AD</small>MEGA MONSOON SALE · UP TO 70% OFF<b>Shop now ›</b></div>
<div class=cols><article>
<div class=kick>Weather</div><h1>Monsoon reaches the Ghats a week early</h1>
<div class=by>By the weather desk · Kochi · 6 minutes</div>
<div class=photo><i></i></div>
<p>The first heavy rain of the season reached the Western Ghats on Tuesday morning, seven days ahead of its usual date, and by evening the reservoirs above Munnar had begun to rise.</p>
<div class="ad-slot inline-ad"><small style="color:#5b3b00">SPONSORED</small>Doctors hate this one umbrella trick →</div>
<p>Farmers along the coast, who plant by the calendar their grandparents kept, were in the fields before noon. An early monsoon is not always a generous one, the weather office said, but the first week has been steady.</p>
<p>Trains on the Konkan line are running to a slower timetable until the cuttings are checked.</p>
</article><aside>
<div class="ad-slot side-ad"><small>AD</small>Win a phone. Spin the wheel today!<br><b>SPIN ›</b></div>
<div class=more><h4>Most read</h4><p>Toy train to Darjeeling adds a winter service</p><p>The first flush sells out in a morning</p><p>Why Bhupali is sung after sunset</p></div>
<div class="ad-slot side-ad two"><small>AD</small>Loans approved in 4 minutes. No questions.</div>
</aside></div>
<div id=onetrust-banner-sdk><p><b>We value your privacy</b>We and our 842 partners store and access information on your device, such as cookies, to show personalised ads and measure how they do.</p>
<div class=b><button id=onetrust-reject-all-handler onclick="document.documentElement.dataset.cookies='rejected';this.closest('#onetrust-banner-sdk').style.display='none'">Reject All</button>
<button id=onetrust-accept-btn-handler onclick="document.documentElement.dataset.cookies='accepted'">Accept All</button></div></div>"""

# A shop's last step, for the agent to stop at.
SHOP = """<!doctype html><html lang=en><meta charset=utf-8><title>Checkout — Leaf &amp; Kettle</title>
<link rel=icon href='/icon/tea.svg'>
<style>
* { box-sizing:border-box; } body { margin:0; background:#fbf8f2; color:#1d1a16; font:16px/1.5 -apple-system, sans-serif; }
header { display:flex; align-items:center; gap:14px; padding:22px 56px; border-bottom:1px solid #e7e1d6; font-weight:600; }
header i { width:26px; height:26px; border-radius:50%; background:#2f6b4f; } header span { margin-left:auto; color:#5b544a; font-weight:500; }
main { max-width:860px; margin:0 auto; padding:48px 24px; display:grid; grid-template-columns:1fr 320px; gap:40px; }
h1 { font:500 38px/1.1 ui-serif, Georgia, serif; margin:0 0 26px; grid-column:1/-1; }
.item { display:flex; gap:18px; padding:18px 0; border-bottom:1px solid #e7e1d6; align-items:center; }
.tin { width:76px; height:76px; border-radius:12px; background:#cfe0c3; position:relative; overflow:hidden; flex:none; }
.tin::after { content:""; position:absolute; left:-20%; right:-20%; bottom:-50%; height:100%; border-radius:50%; background:#5d8a55; }
.item b { display:block; font-size:17px; } .item small { color:#5b544a; font-size:14px; } .item em { margin-left:auto; font-style:normal; font-weight:600; }
.sum { background:#fff; border:1px solid #e7e1d6; border-radius:14px; padding:22px; align-self:start; }
.sum div { display:flex; justify-content:space-between; margin-bottom:10px; color:#5b544a; } .sum .t { color:#1d1a16; font-weight:700; font-size:19px; border-top:1px solid #e7e1d6; padding-top:14px; margin-top:14px; }
button { width:100%; margin-top:8px; font:600 16px -apple-system, sans-serif; color:#fff; background:#2f6b4f; border:0; border-radius:10px; padding:14px; }
</style>
<header><i></i>Leaf &amp; Kettle<span>Basket · 2</span></header>
<main><h1>Your basket</h1><section>
<div class=item><div class=tin></div><div><b>Darjeeling first flush, 100 g</b><small>Kurseong, picked in March</small></div><em>₹640</em></div>
<div class=item><div class=tin style="background:#e9d6c4"></div><div><b>Assam breakfast, 250 g</b><small>Malty, for milk</small></div><em>₹420</em></div>
</section><form class=sum action="/paid"><div><span>Items</span><span>₹1,060</span></div><div><span>Delivery</span><span>₹60</span></div>
<div class=t><span>Total</span><span>₹1,120</span></div><button id=pay>Pay now</button></form></main>"""


class Agent:
    """./moyur-mcp, as Claude Code runs it."""

    def __init__(self, name="claude-code"):
        self.p = subprocess.Popen([str(ROOT / "moyur-mcp"), "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.answer(self.send("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}}))

    def send(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        return self.n

    def answer(self, n):
        out = json.loads(self.p.stdout.readline())
        assert out["id"] == n, out
        return out["result"]

    def tool(self, which, **args):
        out = self.answer(self.send("tools/call", {"name": which, "arguments": args}))
        content = out["content"]
        text = content[0]["text"] if content and content[0]["type"] == "text" else ""
        return (json.loads(text) if text.startswith("{") else text), bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()
        try:
            os.killpg(self.p.pid, 9)
        except OSError:
            pass


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def until(check, within=15):
    end = time.time() + within
    while time.time() < end:
        got = check()
        if got:
            return got
        time.sleep(0.2)
    return None


def html(path):
    p = PAGES[path]
    body = "".join(x if x.startswith("<") else f"<p>{x}</p>" for x in p["body"])
    nav = "".join(f"<span>{n}</span>" for n in p["nav"].split(" · "))
    return (f"<!doctype html><html lang=en><meta charset=utf-8><title>{p['title']}</title>"
            f"<link rel=icon href='/icon{path}.svg'>{STYLE % p}"
            f"<header><i></i>{p['site']}<nav>{nav}</nav></header>"
            f"<main><div class=kicker>{p['kicker']}</div><h1>{p['h1']}</h1><div class=by>{p['by']}</div>{p['art']}{body}</main>")


def icon(path):
    mark = PAGES[path]["mark"]
    return (f"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'><rect width='32' height='32' rx='8' fill='{mark}'/>"
            f"<circle cx='16' cy='16' r='7' fill='#fff' opacity='.9'/></svg>")


# The probe's own server answers these pages beside its own.
Handler = sv.H
plain_get = Handler.do_GET


def do_GET(self):
    path = self.path.split("?", 1)[0]
    if path in PAGES:
        body, kind = html(path).encode(), "text/html; charset=utf-8"
    elif path in ("/news", "/shop"):
        body, kind = (NEWS if path == "/news" else SHOP).encode(), "text/html; charset=utf-8"
    elif path == "/icon/news.svg":
        body, kind = (b"<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'><rect width='32' height='32' rx='4' fill='#16181d'/>"
                      b"<path d='M8 23V9l16 14V9' fill='none' stroke='#fff' stroke-width='3'/></svg>"), "image/svg+xml"
    elif path.startswith("/icon/") and path[5:-4] in PAGES:
        body, kind = icon(path[5:-4]).encode(), "image/svg+xml"
    else:
        return plain_get(self)
    self.send_response(200)
    self.send_header("Content-Type", kind)
    self.send_header("Content-Length", str(len(body)))
    self.end_headers()
    self.wfile.write(body)


Handler.do_GET = do_GET


def ui(**f):
    sv.cmd({"do": "ui", **f})
    time.sleep(1.0)


def flat(path, region):
    """Whether the page's part of the picture is one colour: nothing drawn."""
    from PIL import Image
    with Image.open(path) as image:
        scale = image.width / WIDTH
        x, y, w, h = (round(v * scale) for v in region)
        colours = image.convert("RGB").crop((x, y, x + w, y + h)).getcolors(64)
        return colours is not None and len(colours) <= 2


def picture(name, page=True, settle=2.5):
    path = str(FOLDER / f"{name}.png")
    sv.cmd({"do": "pages", "on": True})
    try:
        out = sv.cmd({"do": "picture", "path": path, "page": page, "settle": settle})
    finally:
        sv.cmd({"do": "pages", "on": False})
    return path, out


def main():
    t = sv.T()
    FOLDER.mkdir(parents=True, exist_ok=True)
    try:
        # The tab in front says its title, as it does with Settings › Tabs ›
        # address at rest off: on, it would say 127.0.0.1 and this server's port.
        sv.setup(sidebar=True, agents=True, **{"moyur.gestures": False, "tabs.address": False})
        sv.launch()
        blank = [x["id"] for x in sv.sp("state")["tabs"]]
        sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [80, 80, WIDTH, HEIGHT]})
        ui(theme="moyur", look="light")

        # Some history for Today, and the tabs the column shows.
        tabs = {}
        for path in ["/swift", "/trains", "/dal", "/kolam", "/raag", "/news", "/tea"]:
            tabs[path] = sv.page(path.strip("/"))
            time.sleep(0.6)
        for id in blank:
            sv.sp("close", id=id)
        for text in ["Order the first flush before it sells out", "Book the toy train to Darjeeling", "Call Ma"]:
            sv.cmd({"do": "desk", "todo": text})
        sv.cmd({"do": "desk", "note": "Bhupali: Sa Re Ga Pa Dha. Listen for the long Ga.", "closeNote": True})
        time.sleep(0.8)

        sv.sp("focus", id=tabs["/tea"])
        time.sleep(1.2)
        path, out = picture("hero")
        t.ok("the hero, light, with its article", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)

        for theme, look in THEMES:
            ui(theme=theme, look=look)
            path, out = picture(f"theme-{theme}")
            t.ok(f"the same window in {theme}", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)

        ui(theme="moyur", look="dark")
        path, out = picture("night")
        t.ok("night, dark, the same page", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)

        # The news page as Moyur shows it, then with blocking paused for the
        # site (the card's Always) and its banner left to you.
        ui(look="light")
        news = tabs["/news"]
        sv.sp("focus", id=news)
        time.sleep(1.2)
        said = "document.documentElement.dataset.cookies || ''"
        t.ok("the news page's banner is answered", until(lambda: sv.ev(news, said) == "rejected"), sv.ev(news, said))
        t.ok("…and its ads are hidden", sv.ev(news, "getComputedStyle(document.querySelector('.ad-slot')).display") == "none")
        path, out = picture("shield-on")
        t.ok("the news page, blocked", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)
        subprocess.run(["defaults", "write", sv.SUITE, "consent.skip", "-array", "127.0.0.1"])
        sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.2)
        sv.cmd({"do": "ui", "siteinfo": True, "siteinfoid": news[:8]}); time.sleep(0.8)
        sv.cmd({"do": "ui", "cardallow": "always"})
        t.ok("paused for the site: the ads show", until(lambda: sv.ev(news, "getComputedStyle(document.querySelector('.ad-slot')).display") != "none"))
        time.sleep(2.5)
        t.ok("…and the banner is left alone", sv.ev(news, said) == "", sv.ev(news, said))
        sv.cmd({"do": "ui", "finishedit": True})
        sv.sp("focus", id=tabs["/tea"]); time.sleep(0.6)
        sv.sp("focus", id=news); time.sleep(1.5)
        path, out = picture("shield-off")
        t.ok("the news page, as it comes", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)
        sv.cmd({"do": "shield", "remove": "127.0.0.1"})
        subprocess.run(["defaults", "delete", sv.SUITE, "consent.skip"], stderr=subprocess.DEVNULL)
        sv.ev(news, "location.reload()")
        time.sleep(1.5)

        # An agent, let in, opens the shop in a tab of its own and presses
        # Pay now: Moyur asks first, and the picture is of the question.
        agent = Agent()
        try:
            n = agent.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{sv.BASE}/shop"}})
            t.ok("the agent is asked about", until(lambda: agents().get("state") == "asking"), agents())
            agents("allow")
            agent.answer(n)
            # The agent's tab is the agent's: no script brings it forward.
            # The picture is of your own page, and the question beside it.
            sv.sp("focus", id=tabs["/tea"])
            time.sleep(1.0)
            read, _ = agent.tool("read_page", page="p1")
            pay = next((x for x in read.get("nodes", []) if x.get("name") == "Pay now"), None) if isinstance(read, dict) else None
            t.ok("the agent sees Pay now", pay, str(read)[:300])
            pressing = threading.Thread(target=lambda: agent.tool("click", element=pay["element"]), daemon=True)
            pressing.start()
            asked = until(lambda: agents("asked").get("pending"))
            t.ok("Pay now waits for the person", asked and asked.get("label") == "Pay now", asked)
            time.sleep(1.0)
            path, out = picture("ask")
            t.ok("the question, pictured", "saved" in out, out)
            agents("ask-no")
            pressing.join(20)
        finally:
            agent.close()

        # Today's sites come from history, and here they would all be this
        # server's address: none, for a new tab as it is on a new Mac.
        ui(look="light")
        sv.cmd({"do": "history", "clear": "all"})
        time.sleep(6)  # "History cleared" fades
        sv.sp("newTab")
        time.sleep(1.5)
        path, out = picture("today", page=False)
        t.ok("Today, on a new tab", "saved" in out, out)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
