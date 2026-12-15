#!/usr/bin/env python3
"""The pictures on moyur.saswatasg.com, taken from a hidden probe.

Build first (`./build.sh`), then `python3 Tests/site_pictures.py [FOLDER]`
(default: a folder in the temp directory; the site's own are WebP copies in
site/src/img). A test world of its own, so nothing of anybody's own
browsing is in the pictures and nothing shows on a screen while they're
taken. The pages are real ones, fetched as the pictures are taken:

  lay-HOW-eo.png    NASA's Earth Observatory in front, in each way Moyur lays out
                    its tabs: side (a column), icons (a column of icons
                    only), top (across the top) and page (the column folded
                    away)
  dial-STOP.png     Wikipedia's Indian peafowl at each stop of the dial
  plain.png         a new tab in Plain, dark: Today on Moyur's own greys,
                    for the site's first screen
  night.png         a new tab in Mor pankh, dark: its art and Today
  hero.png          the same new tab in the light
  newtab-ID.png     a new tab in every theme, in the look its art is drawn
                    for: dark where it has one
  shield-NAME-on.png, shield-NAME-off.png
                    a news site as Moyur shows it, and with blocking paused
                    for that site and its banner left to you. Several are
                    tried; the site uses the one that shows it best.
  ask.png           an agent (./moyur-mcp, as Claude Code runs it) about to
                    press a button that could pay, on Wikimedia's donation
                    page: Moyur's question, waiting, over MDN's home page.
                    The answer is Don't.
  today.png         a new tab: Today, with the sites just visited

It writes facts.json beside them: what each shield page fetched both ways.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("site-pictures")
ROOT = Path(__file__).resolve().parent.parent
FOLDER = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(tempfile.gettempdir()) / "moyur-site-pictures"
WIDTH, HEIGHT = 1440, 900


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


# The tabs the column shows, first to last: public pages, nobody's own,
# chosen to look well and to differ. NASA's Earth Observatory is in front
# of the pictures of the tabs; Wikipedia's Indian peafowl, the bird Moyur
# is named for, is read at each stop of the dial.
TABS = [("peafowl", "https://en.wikipedia.org/wiki/Indian_peafowl"), ("eo", "https://earthobservatory.nasa.gov/"),
        ("swift", "https://www.swift.org/"), ("mdn", "https://developer.mozilla.org/en-US/docs/Web/HTML"),
        ("github", "https://github.com/saswatasg/moyur")]
FRONT = "eo"
DIAL_FRONT = "peafowl"
# Wikipedia as it reads: its search box let go of (focused, it opens its
# suggestions) and its Appearance panel kept in the toolbar, as its own
# Hide sets it, then the top.
READING = ("document.activeElement && document.activeElement.blur();"
           "window.mw && mw.user.clientPrefs.set('vector-feature-appearance-pinned', '0'); window.scrollTo(0, 0)")
STOPS = ["page", "calm", "balanced", "power", "everything"]
# The ways Moyur lays out its tabs, and what the bench is told for each.
# "page" is the row across the top folded away with ⌘S: only its chevron shows.
LAYOUTS = [("side", {"sidebar": True, "iconcolumn": False}),
           ("icons", {"sidebar": True, "iconcolumn": True}),
           ("top", {"sidebar": False, "iconcolumn": False}),
           ("page", {"sidebar": False, "iconcolumn": False})]
# A site's own question about analytics, answered no before its picture.
DECLINE = "[...document.querySelectorAll('button')].find(b => b.textContent.trim() === 'Decline')?.click()"
# News sites tried for the two shield pictures.
# Pages with no news on them: a picture on the site shouldn't carry the
# day's headlines.
NEWS = [("cricbuzz", "https://www.cricbuzz.com/"), ("mw", "https://www.merriam-webster.com/word-of-the-day")]


def themes():
    """Every theme, in the look its art is drawn in: dark where it has one."""
    source = (ROOT / "Sources/Moyur/MoyurTheme.swift").read_text()
    found = re.findall(r'MoyurTheme\("([a-z0-9-]+)", "[^"]+", group: "[^"]+", note: "[^"]+",\s*light: (nil|Tones[^\n]*?),\s*dark: (nil|Tones)', source)
    return [(id, "light" if dark == "nil" else "dark") for id, _, dark in found] + [("plain", "dark")]


DONATE = "https://donate.wikimedia.org/"
# The agent's question comes up over a page of its own.
ASK_FRONT = "https://developer.mozilla.org/en-US/"


def loaded(id, within=25):
    """The page has finished loading, and a moment for its pictures."""
    until(lambda: sv.ev(id, "document.readyState") == "complete", within)
    time.sleep(2.0)


def fetched(id):
    return sv.ev(id, "performance.getEntriesByType('resource').length")


def host(url):
    return url.split("/")[2]


class Enough(Exception):
    """Raised to stop early, when only some of the pictures were asked for."""


def layouts(t, tabs, which, only=None):
    """Each tab in front once, in each of these ways of laying out the tabs."""
    for how, told in which:
        ui(**told)
        if how == "page":
            sv.cmd({"do": "foldtime"})  # ⌘S
            time.sleep(1.2)
        for name, _ in TABS:
            if only and name not in only:
                continue
            sv.sp("focus", id=tabs[name])
            time.sleep(2.0)
            if how == "page" and name == "lintel":
                # Its first screen is drawn for the size it loaded at.
                sv.ev(tabs[name], "location.reload()")
                time.sleep(1.0)
                loaded(tabs[name])
                time.sleep(3.0)
            # Down the page and back, so what it loads as it's scrolled to
            # is there.
            sv.ev(tabs[name], "window.scrollTo(0, 1600)")
            time.sleep(2.0)
            sv.ev(tabs[name], "window.scrollTo(0, 0)")
            time.sleep(2.0)
            path, out = picture(f"lay-{how}-{name}")
            t.ok(f"{name} in front, tabs {how}", "saved" in out, out)
        if how == "page":
            sv.cmd({"do": "foldtime"})
            time.sleep(1.2)


def plain(t):
    """A new tab as Moyur comes, in its Plain greys, dark."""
    ui(theme="plain", look="dark")
    time.sleep(0.8)
    path, out = picture("plain", page=False)
    t.ok("a new tab in Plain, dark", "saved" in out, out)


def newtabs(t, tabs):
    """A new tab in every theme, its art behind Today."""
    found = themes()
    t.ok("the themes are read from the source", len(found) >= 18, found)
    tab = sv.sp("newTab")
    time.sleep(2.5)
    for theme, look in found:
        ui(theme=theme, look=look)
        time.sleep(0.8)
        path, out = picture(f"newtab-{theme}", page=False)
        t.ok(f"a new tab in {theme}", "saved" in out, out)
    plain(t)
    ui(theme="moyur", look="dark")
    time.sleep(0.8)
    path, out = picture("night", page=False)
    t.ok("a new tab in Mor pankh, dark", "saved" in out, out)
    ui(theme="moyur", look="light")
    time.sleep(0.8)
    path, out = picture("hero", page=False)
    t.ok("a new tab in Mor pankh, light", "saved" in out, out)
    return tab


def dial(t, tabs):
    """Wikipedia's Indian peafowl at each stop of the dial, then back to Balanced.
    The open pages are bookmarked first, so that the bookmarks bar, which
    Everything adds, has something on it."""
    for name, _ in TABS:
        sv.sp("focus", id=tabs[name])
        time.sleep(0.8)
        sv.cmd({"do": "keeppage"})
    sv.sp("focus", id=tabs[DIAL_FRONT])
    time.sleep(1.5)
    # Its preference set once and the page loaded again with it.
    sv.ev(tabs[DIAL_FRONT], READING)
    time.sleep(2.0)
    sv.ev(tabs[DIAL_FRONT], "location.reload()")
    time.sleep(1.0)
    loaded(tabs[DIAL_FRONT], 30)
    # Its icons come after the page: down it and back, and time for them.
    sv.ev(tabs[DIAL_FRONT], "window.scrollTo(0, 1600)")
    time.sleep(3.0)
    sv.ev(tabs[DIAL_FRONT], "window.scrollTo(0, 0)")
    time.sleep(6.0)
    for stop in STOPS:
        ui(dial=stop)
        time.sleep(1.2)
        sv.ev(tabs[DIAL_FRONT], READING)
        time.sleep(2.5)
        path, out = picture(f"dial-{stop}")
        t.ok(f"the dial at {stop}", "saved" in out, out)
    ui(dial="balanced")


def asked(t, facts):
    """An agent, let in, opens Wikimedia's donation page in a tab of its own
    and presses the button that would give: Moyur asks first, over the page
    you are reading, and the picture is of the question. The answer is Don't."""
    front = sv.sp("open", url=ASK_FRONT)["resultID"]
    loaded(front, 30)
    time.sleep(2.0)
    agent = Agent()
    try:
        n = agent.send("tools/call", {"name": "open_tab", "arguments": {"url": DONATE}})
        t.ok("the agent is asked about", until(lambda: agents().get("state") == "asking"), agents())
        agents("allow")
        agent.answer(n)
        sv.sp("focus", id=front)
        time.sleep(4.0)
        read, _ = agent.tool("read_page", page="p1")
        nodes = read.get("nodes", []) if isinstance(read, dict) else []
        names = [x.get("name", "") for x in nodes if x.get("role") in ("button", "link")]
        facts["donate_controls"] = names[:60]
        give = next((x for x in nodes if x.get("role") == "button" and "donate" in x.get("name", "").lower()), None)
        t.ok("the agent sees a button that would give", give, str(names)[:400])
        pressing = threading.Thread(target=lambda: agent.tool("click", element=give["element"]), daemon=True)
        pressing.start()
        waiting = until(lambda: agents("asked").get("pending"))
        t.ok("the press waits for the person", waiting, waiting)
        facts["asked"] = waiting
        sv.sp("focus", id=front)
        time.sleep(1.0)
        path, out = picture("ask")
        t.ok("the question, pictured", "saved" in out, out)
        agents("ask-no")
        pressing.join(20)
    finally:
        agent.close()
        (FOLDER / "facts.json").write_text(json.dumps(facts, indent=1, default=str))


def main():
    t = sv.T()
    FOLDER.mkdir(parents=True, exist_ok=True)
    facts = {}
    try:
        sv.setup(sidebar=True, agents=True, **{"moyur.gestures": False})
        sv.launch()
        blank = [x["id"] for x in sv.sp("state")["tabs"]]
        sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [80, 80, WIDTH, HEIGHT]})
        ui(theme="moyur", look="light")

        tabs = {}
        for name, url in TABS:
            tabs[name] = sv.sp("open", url=url)["resultID"]
            loaded(tabs[name])
        for id in blank:
            sv.sp("close", id=id)
        for text in ["Book the train to Darjeeling", "Renew the domain", "Call Ma"]:
            sv.cmd({"do": "desk", "todo": text})
        sv.cmd({"do": "desk", "note": "Bhupali: Sa Re Ga Pa Dha. Listen for the long Ga.", "closeNote": True})
        time.sleep(0.8)

        # Each tab in front once before any picture: a page that has never
        # been shown has not fetched all it draws with.
        for name, _ in TABS:
            sv.sp("focus", id=tabs[name])
            time.sleep(1.5)
        time.sleep(2.0)
        only = os.environ.get("SITE_PICTURES_ONLY", "")
        # SITE_PICTURES_ONLY=newtabs, =plain, =dial, =layouts or =ask retakes one set.
        if only == "plain":
            sv.sp("newTab")
            time.sleep(2.5)
            plain(t)
        if only in ("", "newtabs"):
            newtabs(t, tabs)
        ui(theme="moyur", look="light")
        if only in ("", "layouts"):
            layouts(t, tabs, LAYOUTS, only=[FRONT])
            ui(**LAYOUTS[0][1])
        if only in ("", "dial"):
            dial(t, tabs)
        if only == "ask":
            asked(t, facts)
        if only and only != "shield":
            raise Enough()

        # Each news site as Moyur shows it, then with blocking paused for
        # the site (the card's Always) and its banner left to you.
        ui(look="light")
        for name, url in NEWS:
            try:
                news = sv.sp("open", url=url)["resultID"]
                loaded(news, 30)
                time.sleep(4.0)
                state = sv.cmd({"do": "shield", "id": news[:8]})
                on = fetched(news)
                path, out = picture(f"shield-{name}-on")
                t.ok(f"{name}, blocked", "saved" in out, out)
                subprocess.run(["defaults", "write", sv.SUITE, "consent.skip", "-array", host(url), state.get("site", "")])
                sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.2)
                sv.cmd({"do": "ui", "siteinfo": True, "siteinfoid": news[:8]}); time.sleep(0.8)
                sv.cmd({"do": "ui", "cardallow": "always"})
                time.sleep(3.0)
                loaded(news, 30)
                time.sleep(6.0)
                sv.cmd({"do": "ui", "finishedit": True})
                sv.sp("focus", id=tabs[FRONT]); time.sleep(0.6)
                sv.sp("focus", id=news); time.sleep(2.0)
                off = fetched(news)
                paused = sv.cmd({"do": "shield", "id": news[:8]})
                path, out = picture(f"shield-{name}-off")
                t.ok(f"{name}, as it comes", "saved" in out, out)
                facts[name] = {"url": url, "fetched_on": on, "fetched_off": off, "consent": state.get("consent", ""),
                               "state_off": paused.get("state", ""), "title": sv.ev(news, "document.title")}
                sv.cmd({"do": "shield", "remove": state.get("site", "") or host(url)})
                subprocess.run(["defaults", "delete", sv.SUITE, "consent.skip"], stderr=subprocess.DEVNULL)
                sv.sp("close", id=news)
                time.sleep(0.8)
            except Exception as error:  # one site failing leaves the others
                t.ok(f"{name} pictured", False, repr(error))
        (FOLDER / "facts.json").write_text(json.dumps(facts, indent=1))

        if only == "shield":
            raise Enough()
        asked(t, facts)
    except Enough:
        pass
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
