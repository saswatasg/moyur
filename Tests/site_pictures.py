#!/usr/bin/env python3
"""The pictures on moyur.saswatasg.com, taken from a hidden probe.

Build first (`./build.sh`), then `python3 Tests/site_pictures.py [FOLDER]`
(default: a folder in the temp directory; the site's own are WebP copies in
site/src/img). A test world of its own, so nothing of anybody's own
browsing is in the pictures and nothing shows on a screen while they're
taken. The pages are real ones, fetched as the pictures are taken:

  hero.png          Mor pankh, light: the tab column and Wikipedia's
                    article on the Indian peafowl
  night.png         the same window in the dark, for the site's first screen
  theme-ID.png      that window in some of the other themes
  site-NAME.png     the other tabs, each in front once
  shield-NAME-on.png, shield-NAME-off.png
                    a news site as Moyur shows it, and with blocking paused
                    for that site and its banner left to you. Several are
                    tried; the site uses the one that shows it best.
  ask.png           an agent (./moyur-mcp, as Claude Code runs it) about to
                    press a button that could pay, on Wikimedia's donation
                    page: Moyur's question, waiting. The answer is Don't.
  today.png         a new tab: Today, with the sites just visited

It writes facts.json beside them: what each shield page fetched both ways.
"""
import json
import os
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


WIKI = "https://en.wikipedia.org/wiki/Indian_peafowl"
# The tabs the column shows, first to last; the last is the one in front.
TABS = [("saswatasg", "https://saswatasg.com/"), ("growthbench", "https://thegrowthbench.com/"),
        ("dhanplan", "https://www.dhanplan.in/"), ("apple", "https://www.apple.com/in/mac/"),
        ("github", "https://github.com/saswatasg/moyur"), ("wiki", WIKI)]
# News sites tried for the two shield pictures.
NEWS = [("toi", "https://timesofindia.indiatimes.com/"), ("guardian", "https://www.theguardian.com/international"),
        ("ht", "https://www.hindustantimes.com/"), ("weather", "https://weather.com/en-IN/")]
# The other themes pictured, each in the look it is drawn for.
THEMES = [("shringara", "light"), ("hasya", "light"), ("karuna", "light"), ("chai", "light"),
          ("holi", "light"), ("neem", "light"), ("ajrakh", "dark"), ("kolam", "dark")]
DONATE = "https://donate.wikimedia.org/"


def loaded(id, within=25):
    """The page has finished loading, and a moment for its pictures."""
    until(lambda: sv.ev(id, "document.readyState") == "complete", within)
    time.sleep(2.0)


def fetched(id):
    return sv.ev(id, "performance.getEntriesByType('resource').length")


def host(url):
    return url.split("/")[2]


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
        for text in ["Reply to the Growth Bench enquiry", "Renew the domain", "Call Ma"]:
            sv.cmd({"do": "desk", "todo": text})
        sv.cmd({"do": "desk", "note": "Bhupali: Sa Re Ga Pa Dha. Listen for the long Ga.", "closeNote": True})
        time.sleep(0.8)

        for name, _ in TABS[:-1]:
            sv.sp("focus", id=tabs[name])
            time.sleep(2.0)
            path, out = picture(f"site-{name}")
            t.ok(f"{name}, in front", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)

        sv.sp("focus", id=tabs["wiki"])
        time.sleep(1.5)
        path, out = picture("hero")
        t.ok("the hero, light, with its article", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)
        for theme, look in THEMES:
            ui(theme=theme, look=look)
            path, out = picture(f"theme-{theme}")
            t.ok(f"the same window in {theme}", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)
        ui(theme="moyur", look="dark")
        path, out = picture("night")
        t.ok("night, dark, the same page", "saved" in out and not flat(path, out.get("page", [300, 60, 800, 600])), out)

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
                sv.sp("focus", id=tabs["wiki"]); time.sleep(0.6)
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

        # An agent, let in, opens Wikimedia's donation page in a tab of its
        # own and presses the button that would give: Moyur asks first, and
        # the picture is of the question. The answer is Don't.
        sv.sp("focus", id=tabs["wiki"])
        agent = Agent()
        try:
            n = agent.send("tools/call", {"name": "open_tab", "arguments": {"url": DONATE}})
            t.ok("the agent is asked about", until(lambda: agents().get("state") == "asking"), agents())
            agents("allow")
            agent.answer(n)
            sv.sp("focus", id=tabs["wiki"])
            time.sleep(4.0)
            read, _ = agent.tool("read_page", page="p1")
            nodes = read.get("nodes", []) if isinstance(read, dict) else []
            names = [x.get("name", "") for x in nodes if x.get("role") in ("button", "link")]
            facts["donate_controls"] = names[:60]
            (FOLDER / "facts.json").write_text(json.dumps(facts, indent=1))
            give = next((x for x in nodes if x.get("role") == "button" and "donate" in x.get("name", "").lower()), None)
            t.ok("the agent sees a button that would give", give, str(names)[:400])
            pressing = threading.Thread(target=lambda: agent.tool("click", element=give["element"]), daemon=True)
            pressing.start()
            asked = until(lambda: agents("asked").get("pending"))
            t.ok("the press waits for the person", asked, asked)
            facts["asked"] = asked
            time.sleep(1.0)
            path, out = picture("ask")
            t.ok("the question, pictured", "saved" in out, out)
            agents("ask-no")
            pressing.join(20)
        finally:
            agent.close()
            (FOLDER / "facts.json").write_text(json.dumps(facts, indent=1, default=str))

        # Today, with the sites just visited.
        ui(look="light")
        sv.sp("newTab")
        time.sleep(2.5)
        path, out = picture("today", page=False)
        t.ok("Today, on a new tab", "saved" in out, out)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
