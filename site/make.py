#!/usr/bin/env python3
"""Builds moyur.saswatasg.com into site/public from site/src.

    python3 site/make.py

Everything that can come from the app comes from it, so the site never
drifts from what Moyur says about itself:
- the release history, from WhatsNew.swift's notes (every version since 0.1.0);
- the theme swatches, from MoyurTheme.swift;
- the version, build, size and SHA-256 of each download, from the appcasts
  publish.sh copied in (public/appcast.json and public/intel/appcast.json).

What the app can't say — how each stage was built — is in STAGES below.
Nothing here fetches anything; the pages load nothing from elsewhere.
"""
import html
import json
import re
import hashlib
import shutil
from pathlib import Path

SITE = Path(__file__).resolve().parent
ROOT = SITE.parent
SRC = SITE / "src"
OUT = SITE / "public"
BRAND = ROOT / "Icon" / "brand"
ADDRESS = "https://moyur.saswatasg.com"

# What each stage was, and how it was built, beyond the app's own notes.
STAGES = {
    "0.1.0": ("The first build", "The first build to go out. Build 202612031729, signed with a Developer ID and notarised by Apple."),
    "0.2.0": ("Moyur, and the feather", "The browser took the name Moyur, and everything you had came across by itself: tabs, spaces, settings, passwords."),
    "0.3.0": ("Private by default", "EasyList and EasyPrivacy are turned into WebKit’s own rules when the app is built. The VPN runs in a helper written in Go on wireguard-go."),
    "0.3.1": ("Today", "Build 202612051845, signed with a Developer ID. Downloads became Moyur’s own, written in Swift with nothing from outside."),
    "0.3.2": ("The walk-through", "Build 202612061612. Before it went out, 151 hidden probe suites drove a real Moyur, and 1,633 unit tests ran."),
    "0.4.0": ("Agents", "Build 202612091350. A 30-task benchmark for agents, run after each change: a page’s first look takes half the words it did. 1,668 unit tests and 169 probe suites."),
    "1.0.1": ("Moyur 1.0", "Notarised by Apple, for Apple Silicon and for Intel, with updates served from this site."),
    "1.0.2": ("Feedback", "Send Feedback became a form on this site, passed on by its one small function; the first update to reach 1.0.1 by itself."),
}

PAGES = [("/#ai", "Moyur’s AI", False), ("/agents", "Agents", False), ("/releases", "Releases", True), ("https://github.com/saswatasg/moyur", "Source", False)]
SOURCE = "https://github.com/saswatasg/moyur"

# Where Moyur runs, in the order the versions come: the Mac now, then
# iPhone, Windows, Android and Linux last. No dates, only the order.
PLATFORMS = [("Mac", "Available now"), ("iPhone", "Coming soon"), ("Windows", "Coming soon"),
             ("Android", "Coming soon"), ("Linux", "Coming soon")]
PLATFORM_ITEMS = "".join(
    f'<li><span>{name}</span> <em{" class=" + chr(34) + "now" + chr(34) if status == "Available now" else ""}>{status}</em></li>'
    for name, status in PLATFORMS)


def platforms():
    return "\n".join(
        f'        <li{" class=" + chr(34) + "now" + chr(34) if status == "Available now" else ""}><span class="state">{status}</span>'
        f'<span class="name">{name}</span></li>' for name, status in PLATFORMS)


# What people ask before they download, answered here and in the page's data
# for search engines.
FAQ = [
    ("What is the Moyur browser?",
     "Moyur is a web browser for the Mac, built on the WebKit already in macOS. It has an AI of its own that answers questions and does jobs for you, stops ads and trackers before they load, and keeps your tabs in a sidebar you can read, or across the top. Moyur, ময়ূর, is the peacock in Bengali."),
    ("Is Moyur free?",
     "Yes, for personal use: Moyur is free to download and use, with no account, and all of its source is on GitHub. It is under the PolyForm Noncommercial licence, so using it to make money needs a commercial licence."),
    ("Which Macs does it run on?",
     "Any Mac on macOS 14 Sonoma or later. There is one download for Apple Silicon and one for Intel."),
    ("What engine does Moyur use?",
     "The WebKit that is already in macOS, the engine Safari uses. Sites behave as they do in Safari, and WebKit’s security fixes arrive with macOS updates."),
    ("Is it safe to install?",
     "Moyur is signed with a Developer ID and notarised by Apple, so macOS opens it without a warning. The SHA-256 of each download is beside its button, and the source is on GitHub to read or build yourself."),
    ("Can I bring my things from another browser?",
     "Yes. Passwords, bookmarks, history, open tabs, Arc’s and Zen’s spaces, and extensions can come across, each one yours to leave behind."),
    ("Do Chrome extensions work?",
     "Yes. Open the Chrome Web Store from a new tab and its Add button adds the extension to Moyur; ones you have in Chrome, Arc or Brave can come across when you switch. Extensions need macOS 15.4 or later."),
    ("Does Moyur have AI?",
     "Only if you want it. Set it up in the side panel with an AI on your Mac, a free account such as Gemini or Groq, or your own key. Ask about the page you’re on, or tell it to do something: it works in a tab of its own and asks before it buys, sends, posts, deletes or signs in. Until you set it up, nothing is sent."),
    ("What happens when I get a new Mac?",
     "Everything can come back. With Sync with iCloud on, a new Mac signed in to the same iCloud gets your spaces, pins, bookmarks, notes, saved tab groups, themes, settings and the last 90 days of history. Or use Back Up in Settings for one file with all of it, locked with a password if you like, and Restore it on the new Mac. Passwords come back through Apple Passwords."),
    ("Is there a version for iPhone, Windows, Android or Linux?",
     "Not yet. Moyur is for the Mac today. iPhone comes next, then Windows, then Android, and Linux last. Each is coming soon."),
]


# ——— reading the app ————————————————————————————————————————————————

def swift_strings(text):
    """Every string literal in `text`, unescaped."""
    out = []
    for raw in re.findall(r'"((?:[^"\\]|\\.)*)"', text):
        s = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda m: chr(int(m.group(1), 16)), raw)
        s = s.replace('\\"', '"').replace("\\\\", "\\").replace("\\n", "\n")
        out.append(s)
    return out


def notes():
    source = (ROOT / "Sources/Moyur/WhatsNew.swift").read_text()
    body = source[source.index("static let notes: [Notes] = ["):]
    found = []
    for block in re.split(r"\n\s*Notes\(\n", body)[1:]:
        def field(name):
            m = re.search(rf'{name}: "((?:[^"\\]|\\.)*)"', block)
            return swift_strings(f'"{m.group(1)}"')[0] if m else ""

        def items(name):
            # An empty list is "[]" on one line; otherwise up to its own "]".
            m = re.search(rf"{name}: \[(?:\]|(.*?)\n\s*\])", block, re.S)
            if not m or m.group(1) is None:
                return []
            return swift_strings(m.group(1))

        found.append({"version": field("version"), "date": field("date"), "headline": field("headline"),
                      "new": items("new"), "better": items("better"), "fixed": items("fixed")})
    return found


def themes():
    source = (ROOT / "Sources/Moyur/MoyurTheme.swift").read_text()

    def group(word):
        """A theme's group: written out, or by the name the file has for it
        (`static let art = "Art"`)."""
        if word.startswith('"'):
            return word.strip('"')
        m = re.search(rf'static let [^\n]*\b{word} = "([^"]+)"', source)
        if not m:
            raise SystemExit(f"make.py: MoyurTheme.swift doesn’t say what the group {word} is called")
        return m.group(1)

    out = []
    for m in re.finditer(r'MoyurTheme\("([a-z0-9-]+)", "([^"]+)", group: ("[^"]+"|\w+), note: "([^"]+)",\s*'
                         r'light: (nil|Tones\(([^)]*)\)),\s*dark: (nil|Tones\(([^)]*)\))', source):
        def tones(text):
            return dict(re.findall(r'(\w+): "(#[0-9a-fA-F]{6})"', text or ""))
        light, dark = tones(m.group(6)), tones(m.group(8))
        look = light or dark
        if not look.get("accent"):
            continue
        # The look a theme's art is drawn in: the dark one, where there is one.
        art = dark or light
        out.append({"id": m.group(1), "name": m.group(2), "group": group(m.group(3)),
                    "note": m.group(4).replace("'", "’"),
                    "window": look.get("window"), "page": look.get("page"), "accent": look["accent"],
                    "eye": look.get("highlight"),
                    "ground": art["page"], "ink": art["ink"], "glow": art["accent"], "dark": bool(dark)})
    return out


def download(folder, label):
    """What the appcast in `folder` says, and the file beside it."""
    feed = OUT / folder / "appcast.json"
    if not feed.exists():
        return None
    data = json.loads(feed.read_text())
    dmg = OUT / folder / "Moyur.dmg"
    size = dmg.stat().st_size if dmg.exists() else 0
    return {"label": label, "version": data.get("version", ""), "build": str(data.get("build", "")),
            "dmg": "/" + (folder + "/" if folder else "") + "Moyur.dmg", "sha": data.get("dmgSha256", ""),
            "size": f"{size / 1_000_000:.0f} MB" if size else ""}


# ——— drawing ————————————————————————————————————————————————————————

def svg(path, classes):
    """The brand file, inline, its fills turned into classes the CSS colours."""
    text = Path(path).read_text()
    text = re.sub(r"<title[^>]*>.*?</title>", "", text, flags=re.S)
    for colour, name in classes.items():
        text = text.replace(f'fill="{colour}"', f'class="{name}"')
    text = re.sub(r'\s(width|height)="\d+"', "", text, count=2)
    return text.replace("<svg ", '<svg aria-hidden="true" focusable="false" ', 1)


LOCKUP = svg(BRAND / "moyur-lockup.svg", {"#0b7a6e": "lk-mark", "#b8862c": "lk-eye", "#0e2a27": "lk-word"})

# One set of line icons: 18px, a 1.5 stroke, the colour of the words beside them.
ICONS = json.loads((SITE / "icons.json").read_text())["icons"]


def icon(name):
    """One of Lucide's icons (site/icons.json), drawn in the text's colour."""
    return ('<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" '
            f'stroke-linejoin="round" aria-hidden="true">{ICONS[name]}</svg>')


DOWNLOAD_ICON = icon("download")
SHARE_ICON = icon("share")
CHECK_ICON = icon("check")
GITHUB_ICON = icon("github")


def e(text):
    return html.escape(text, quote=True)


# Shows Bing Webmaster Tools the site is ours. Bing asks for it to stay.
BING_CHECK = '\n<meta name="msvalidate.01" content="D4ABE9AE8672394BE6CE539FC3157F4B">'


def page(path, title, description, body, home=False, data=""):
    canonical = ADDRESS + ("/" if path == "/" else path)
    nav = "".join(f'<a href="{href}"{" class=opt" if opt else ""}{" aria-current=page" if href == path else ""}>{name}</a>'
                  for href, name, opt in PAGES)
    full = f"{title} · Moyur" if path != "/" else title
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(full)}</title>
<meta name="description" content="{e(description)}">
<link rel="canonical" href="{canonical}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Moyur">
<meta property="og:title" content="{e(full)}">
<meta property="og:description" content="{e(description)}">
<meta property="og:url" content="{canonical}">
<meta property="og:image" content="{ADDRESS}/assets/img/og.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="A peacock’s train, open, behind the words: The browser that keeps its calm. Moyur.">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<meta name="twitter:title" content="{e(full)}">
<meta name="twitter:description" content="{e(description)}">
<meta name="twitter:image" content="{ADDRESS}/assets/img/og.jpg">
<meta name="theme-color" content="#050d0b">
<meta name="color-scheme" content="dark">{BING_CHECK if home else ''}
<link rel="stylesheet" href="/assets/site.css">
<script src="/assets/train.js" defer></script>
<script src="/assets/site.js" defer></script>{data}
</head>
<body{' class="home"' if home else ''}>
<a class="skip" href="#main">Skip to the page</a>
<header class="top{'' if home else ' solid'}"{'' if home else ' data-solid'}>
  <div class="wrap">
    <a class="lockup" href="/" aria-label="Moyur, home">{LOCKUP}</a>
    <nav aria-label="Site">{nav}</nav>
    <a class="button small get" href="/#download">Download</a>
  </div>
</header>
<main id="main">
{body}
</main>
<footer>
  <div class="wrap">
    <div>
      <a class="lockup" href="/" aria-label="Moyur, home">{LOCKUP}</a>
      <p class="small">A calm browser for the Mac, free for personal use. <span class="bn">ময়ূর</span>, Moyur, is the peacock in Bengali.</p>
      <p class="small">© 2026–2027 Moyur · PolyForm Noncommercial licence</p>
    </div>
    <div><h2 class="foot">Moyur</h2><ul><li><a href="/#download">Download</a></li><li><a href="/releases">Releases</a></li><li><a href="/#ai">Moyur’s AI</a></li><li><a href="/#features">Every day</a></li><li><a href="/#questions">Questions</a></li></ul></div>
    <div><h2 class="foot">For agents</h2><ul><li><a href="/agents">Connect an agent</a></li><li><a href="/agents#safety">What waits for you</a></li><li><a href="/agents#tools">The tools</a></li></ul></div>
    <div><h2 class="foot">Platforms</h2><ul class="platform-list">{PLATFORM_ITEMS}</ul></div>
    <div><h2 class="foot">About</h2><ul><li><a href="{SOURCE}">Source on GitHub</a></li><li><a href="/feedback">Feedback</a></li><li><a href="/privacy">Privacy</a></li><li><a href="/credits">Credits and licences</a></li></ul></div>
  </div>
</footer>
</body>
</html>
"""


# Every day: each tool in Moyur, once, in four groups of what it is for:
# a group's name, then each tool's name, one line and its icon.
TOOLSET = [
    ("Your day", [
        ("Today", "Each new tab: your sites, today’s to-dos and what was blocked this week", "sunrise"),
        ("Todo", "Kept in Apple Reminders, so it’s on your iPhone too", "list-todo"),
        ("Notes", "Beside the page, synced through your iCloud", "sticky-note"),
        ("Focus timer", "The sites you choose wait until the session ends", "timer"),
    ]),
    ("Tabs and sites", [
        ("Spaces", "Work, home and the rest, each with its own tabs; ⌃1 to ⌃9", "layers"),
        ("Tab groups", "Fold, save and reopen them, or tidy loose tabs by site", "group"),
        ("Sites as apps", "Any site in your Dock, in a window of its own", "app-window"),
        ("Send Tab", "The page you’re on, sent to your other Mac", "send"),
        ("Page Check", "A page’s speed, accessibility and search readiness, worked out on your Mac", "check"),
    ]),
    ("Reading and keeping", [
        ("Reading Mode", "The article alone, in type you choose", "book-open-text"),
        ("Read Aloud", "Any page, in the Mac’s own voices", "volume-2"),
        ("Float video", "A video keeps playing over your other windows", "picture-in-picture-2"),
        ("Capture and record", "A whole page as one picture, or as a video with its sound", "video"),
        ("PDF markup", "Highlight, underline and note a PDF, then save a copy", "highlighter"),
    ]),
    ("Your Mac", [
        ("Downloads", "Several connections, resumed after a dropped line", "download"),
        ("Sync and backup", "Spaces, history and settings back on a new Mac", "refresh-cw"),
        ("Touch ID lock", "Lock Moyur’s windows when you step away", "fingerprint"),
        ("Leaked passwords", "A warning when one you save or fill in is known from a leak", "shield-check"),
        ("Keyboard shortcuts", "⌘/ shows every one, and any can be changed", "keyboard"),
        ("Chrome extensions", "Straight from the Chrome Web Store, on every new tab", "puzzle"),
    ]),
]

# The browsers Moyur brings things over from (Import.swift).
BROWSERS = ["Safari", "Chrome", "Arc", "Dia", "Zen", "Firefox", "Brave", "Edge", "Vivaldi", "Opera", "Orion", "Comet", "Helium"]

# The scenes after the first screen. Each holds Moyur's window still and
# changes it as the page is scrolled: a step has a name, a shorter one for
# the rail under the window, a picture (Tests/site_pictures.py) and a line.
SCENES = {
    "ai": [
        ("Ask about the page", "Ask", "w-ai-ask", "The answer comes from the page in front of you"),
        ("Give it a job", "Job", "w-ai-do", "It opens, presses and reads in its own tab, and lists each step as it goes"),
        ("Come back to the answer", "Answer", "w-ai-done", "Your page never moved, and what it did is there to check"),
        ("It asks before it matters", "Asks first", "w-ai-gate", "Anything that could buy, send, post, delete or sign in waits for your yes"),
    ],
    "quiet": [
        ("As the site sends it", "As sent", "w-quiet-off", "Merriam-Webster’s word of the day arrives with two adverts"),
        ("In Moyur", "In Moyur", "w-quiet-on", "The same page in Moyur: the adverts were never fetched"),
    ],
    "agents": [
        ("In tabs of its own", "Own tabs", "w-agent", "An agent works in its own group of tabs, with sign-ins of its own"),
        ("It asks before it presses", "Asks first", "w-agent-ask", "Anything that could pay, send, post or delete waits for your yes"),
    ],
    "calm": [
        ("At rest", "At rest", "w-calm-rest", "Your tabs, the page’s address and a few buttons"),
        ("The ⋮ menu", "⋮ menu", "w-calm-menu", "History, bookmarks, passwords, Todo, Notes, themes and Settings, all in one list"),
        ("Tabs hidden", "Tabs hidden", "w-calm-hidden", "⌃⌘S gives the page the whole window, and brings your tabs back"),
    ],
}
# Moyur's AI works in the side panel, too small to read in a picture of the
# whole window: the same part of the same picture, lifted out at its own size.
POPS = {"w-ai-ask": "p-ai-ask", "w-ai-do": "p-ai-do", "w-ai-done": "p-ai-done", "w-ai-gate": "p-ai-gate"}
# How the tabs sit: each way's name, picture, line, and what the picture shows.
TRIO = [("Sidebar", "w-tabs-side", "Every tab keeps its name", "Moyur with its tabs by name in a sidebar, the page’s address above them."),
        ("Icons", "w-tabs-icons", "Room for the page, every tab still there", "Moyur with its tabs as icons only, in a narrow sidebar."),
        ("Top", "w-tabs-top", "The row you know", "Moyur with its tabs across the top, the page’s address in a row under them.")]
CURRENT = ' aria-current="step"'
# The pictures' widths: the large one and the small one (name-s).
WIDE = {"w-agent-ask": 1340}
# The themes with art, in the order they pass: the eight arts, then the
# eight cities.
THEMED = ["moyur", "warli", "pattachitra", "madhubani", "kalamkari", "shatranj", "maya", "hasya",
          "kolkata", "delhi", "mumbai", "bengaluru", "chennai", "hyderabad", "ahmedabad", "pune"]
# The pictures the pages need that aren't in src/img: gathered as the pages
# are drawn, and all named at once before anything is written (see main).
MISSING = []


def asset(name):
    """The address of a picture, with a few letters of its hash (see stamped)."""
    file = SRC / "img" / f"{name}.webp"
    if not file.is_file():
        MISSING.append(file.name)
        return f"/assets/img/{name}.webp"
    return f"/assets/img/{name}.webp?v={hashlib.sha256(file.read_bytes()).hexdigest()[:8]}"


def picture(name, alt, big, small, sizes, tall=None, first=False):
    """A picture in two widths; the browser takes the one the screen needs."""
    wait = 'fetchpriority="high"' if first else 'loading="lazy" decoding="async"'
    return (f'<img src="{asset(name)}" srcset="{asset(name + "-s")} {small}w, {asset(name)} {big}w" sizes="{sizes}" '
            f'width="{big}" height="{tall or big * 5 // 8}" {wait} alt="{e(alt)}">')


def languages():
    """The languages Moyur speaks, each as it writes its own name."""
    source = (ROOT / "Sources" / "Moyur" / "MoyurText.swift").read_text()
    return re.findall(r'Language\(id: "([^"]+)", native: "([^"]+)", english: "([^"]+)"', source)


def scenes(found):
    """The scenes' steps and rails, the themes' strip, and the lists."""
    out = {}
    window = "(min-width: 1300px) 1240px, calc(100vw - 48px)"
    for key, steps in SCENES.items():
        items = []
        for n, (name, _, shot, line) in enumerate(steps):
            img = picture(shot, f"{name}. {line}.", WIDE.get(shot, 2000), 1100, window)
            if key == "quiet" and n:
                img = f'<span class="mask">{img}</span>'
            shown = f'<figure class="frame">{img}</figure>'
            if shot in POPS:
                close = picture(POPS[shot], "", 758, 480, "(min-width: 721px) 460px, 84vw", 794)
                shown = f'<div class="stage">{shown}<div class="pop" aria-hidden="true">{close}</div></div>'
            items.append(f'          <li class="step"><h3>{e(name)}</h3>{shown}<p>{e(line)}</p></li>')
        out[f"steps_{key}"] = "\n".join(items)
        out[f"rail_{key}"] = "\n".join(
            f'          <button type="button" data-go="{n}"{CURRENT if n == 0 else ""}>{e(short)}</button>'
            for n, (_, short, _, _) in enumerate(steps)) + '\n          <i class="mark" aria-hidden="true"></i>'
        out[f"count_{key}"] = str(len(steps))
    names = {t["id"]: t for t in found}
    cards = []
    for id in THEMED:
        if id not in names:
            raise SystemExit(f"make.py: MoyurTheme.swift has no theme {id}, which THEMED names")
        theme = names[id]
        shot = picture("t-" + id, "A new tab in Moyur in the " + theme["name"] + " theme.", 1280, 640, "(min-width: 1000px) 760px, 76vw")
        cards.append(f'          <li><figure class="frame">{shot}</figure><h3>{e(theme["name"])}</h3><p>{e(theme["note"])}</p></li>')
    out["strip"] = "\n".join(cards)
    spoken = languages()
    half = (len(spoken) + 1) // 2
    out["tongues"] = "\n".join(
        "    <p>" + "".join(f'<span lang="{e(id)}">{e(native)}</span>' for id, native, _ in row) + "</p>"
        for row in (spoken[:half], spoken[half:]))
    out["language_count"] = str(len(spoken))
    # Device Preview as it is: pictures of Moyur's own window from a
    # hidden test run, swift.org drawn by each device.
    out["devices_shot"] = picture(
        "d-pane", "Moyur with Device Preview open: swift.org in the window, and beside it the same page on an iPhone 16 "
        "and an iPad mini, each laid out for its own screen, with Smallest, Fit and 100% under each.",
        2240, 1100, "(min-width: 1168px) 1120px, calc(100vw - 48px)", 1361)
    out["inspect_shot"] = (
        f'<img src="{asset("d-inspect")}" srcset="{asset("d-inspect-s")} 700w, {asset("d-inspect")} 1200w" '
        'sizes="(min-width: 1168px) 500px, (min-width: 901px) 42vw, calc(100vw - 48px)" width="1200" height="1124" '
        'loading="lazy" decoding="async" alt="The Web Inspector docked under the devices, open on the iPhone 16\u2019s '
        'page, with the iPhone and the iPad mini still drawn above it.">')
    out["toolset"] = "\n".join(
        f'      <div class="set"><h3>{e(group)}</h3><ul>'
        + "".join(f'<li>{icon(mark)}<div><h4>{e(name)}</h4><p>{e(line)}</p></div></li>' for name, line, mark in tools)
        + '</ul></div>'
        for group, tools in TOOLSET)
    out["hero_shot"] = picture(
        "plain", "A new tab in Moyur’s Dark theme: a greeting, an address field, your sites and today’s to-dos, "
        "with the tabs in a sidebar on the left and a few buttons at its foot.", 2000, 1100, "(min-width: 1250px) 1100px, 92vw", first=True)
    out["trio"] = "\n".join(
        f'      <li><figure class="frame">{picture(shot, shows, 1100, 720, "(min-width: 901px) 380px, calc(100vw - 48px)", 688)}</figure>'
        f'<h4>{e(name)}</h4><p>{e(line)}</p></li>' for name, shot, line, shows in TRIO)
    full = "(min-width: 1168px) 1120px, calc(100vw - 48px)"
    out["split_shot"] = picture("w-split", "Two pages side by side in one Moyur window: Japan’s official travel guide, with boats under a waterfall, "
                                "and Lonely Planet’s page on Japan. The two share one place among the tabs.", 2000, 1100, full)
    out["private_shot"] = picture("s-private", "A private window’s new tab. It says “This window keeps nothing”, lists extensions off, no history, cookies blocked, "
                                  "trackers blocked, harder to recognise, secure pages only, no AI, agents or iCloud, and locks itself, and ends with who can still see what you do there.",
                                  1200, 700, "(min-width: 1168px) 600px, (min-width: 901px) 52vw, calc(100vw - 48px)", 622)
    out["agent_shot"] = picture("w-agent", "An agent at work in Moyur, in a tab group of its own with its name on it.", 2000, 1100, full, first=True)
    card = "(min-width: 1168px) 600px, (min-width: 901px) 52vw, calc(100vw - 48px)"
    out["look_shot"] = picture("s-look", "Moyur’s welcome, at the step for a look: the themes under Art, Cities and Plain, each a small picture of itself, four to a row.",
                               1200, 700, card, 870)
    out["settings_shot"] = picture("s-settings", "Moyur’s Settings on Passwords and autofill: the pages listed on the left with a search field, "
                                   "switches on the right, one of them for leaked passwords, and two rows that open more.", 1200, 700, card, 870)
    for mark in ("laptop", "gift", "key"):
        out[f"{mark}_icon"] = icon(mark)
    out["browsers"] = "".join(f"<span>{e(name)}</span>" for name in BROWSERS)
    return out


def faq():
    return "\n".join(f'      <div><h3>{e(q)}</h3><p>{e(a)}</p></div>' for q, a in FAQ)


def search_data(current, builds):
    """What the home page says about itself to search engines."""
    app = {
        "@context": "https://schema.org", "@type": "SoftwareApplication", "name": "Moyur", "alternateName": "Moyur Browser",
        "description": "A calm browser for the Mac, free for personal use: an AI that does jobs in a tab of its own, ads and cookie banners handled, a quiet sidebar of tabs, and coding agents that ask before they press.",
        "applicationCategory": "BrowserApplication", "operatingSystem": "macOS 14 or later",
        "softwareVersion": current["version"], "url": ADDRESS + "/", "downloadUrl": ADDRESS + "/Moyur.dmg",
        "image": ADDRESS + "/assets/img/og.jpg", "screenshot": ADDRESS + "/assets/img/plain.webp",
        "license": "https://polyformproject.org/licenses/noncommercial/1.0.0", "codeRepository": SOURCE, "isAccessibleForFree": True,
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
        "releaseNotes": ADDRESS + "/releases",
    }
    # The name to show for the site, and the one people search for.
    site = {"@context": "https://schema.org", "@type": "WebSite", "name": "Moyur",
            "alternateName": ["Moyur Browser", "moyur.saswatasg.com"], "url": ADDRESS + "/"}
    asked = {"@context": "https://schema.org", "@type": "FAQPage",
             "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in FAQ]}
    # "</" never appears inside the data, so nothing in it can end the element.
    def block(d):
        return '\n<script type="application/ld+json">' + json.dumps(d, ensure_ascii=False).replace("</", "<\\/") + "</script>"
    return block(site) + block(app) + block(asked)


def counted():
    """The source, counted: its lines of Swift and its unit tests."""
    lines = sum(len(f.read_text(errors="ignore").splitlines()) for f in (ROOT / "Sources").rglob("*.swift"))
    tests = sum(len(re.findall(r"^\s*func test\w*\(|^\s*@Test\b", f.read_text(errors="ignore"), re.M))
                for f in (ROOT / "Tests" / "MoyurTests").rglob("*.swift"))
    return f"{lines:,}", f"{tests:,}"


def downloads(builds):
    cards = []
    for b in builds:
        if not b:
            continue
        cards.append(f"""<div class="build">
  <h3>{e(b["label"])}</h3>
  <p class="for">{"For Macs with an M-series chip." if b["label"] == "Apple Silicon" else "For Macs with an Intel processor."}</p>
  <a class="button" href="{b["dmg"]}">{DOWNLOAD_ICON} Download Moyur {e(b["version"])}</a>
  <dl>
    <dt>Build</dt><dd>{e(b["build"])}</dd>
    {f'<dt>Size</dt><dd>{e(b["size"])}</dd>' if b["size"] else ""}
    <dt>SHA-256</dt><dd><code>{e(b["sha"])}</code></dd>
  </dl>
</div>""")
    if not cards:
        cards.append('<p class="note">The download is on its way here.</p>')
    return "\n".join(cards)


def releases(found):
    entries = []
    for i, n in enumerate(found):
        name, built = STAGES.get(n["version"], ("", ""))
        parts = []
        for key, title in (("new", "New"), ("better", "Better"), ("fixed", "Fixed")):
            if n[key]:
                parts.append(f"<h3>{title}</h3><ul>" + "".join(f"<li>{e(x)}</li>" for x in n[key]) + "</ul>")
        entries.append(f"""<article class="release" id="v{e(n["version"])}">
  <div class="when">
    <h2 class="v"><a href="#v{e(n["version"])}">{e(n["version"])}</a></h2>
    {f'<div class="stage-name">{e(name)}</div>' if name else ""}
    {'<div><span class="current">Current</span></div>' if i == 0 else ""}
  </div>
  <div>
    <p class="headline">{e(n["headline"])}</p>
    {"".join(parts)}
    {f'<p class="built">{e(built)}</p>' if built else ""}
  </div>
</article>""")
    first, last = found[-1], found[0]
    return f"""<div class="page-head"><div class="narrow">
  <p class="kicker">Releases</p>
  <h1>Every version, from the first</h1>
  <p class="lead">Moyur went from {e(first["version"])} to {e(last["version"])} in {len(found)} releases. Here is what each one brought, in Moyur’s own words, and how it was built.</p>
</div></div>
<div class="wrap timeline">
{"".join(entries)}
<p class="note" style="margin-top:40px">Only the current version is offered to download: it has everything the earlier ones had. Moyur updates itself from this site, so you only ever install it once.</p>
</div>"""


# ——— building ————————————————————————————————————————————————————————

def stamped(html):
    """Each link to the stylesheet, the script or a picture carries a few
    letters of that file's hash, so a new page never meets an old copy of
    them kept by a browser."""
    def stamp(found):
        file = OUT / found.group(1).lstrip("/")
        if not file.is_file():
            return found.group(0)
        return f'"{found.group(1)}?v={hashlib.sha256(file.read_bytes()).hexdigest()[:8]}"'
    return re.sub(r'"(/assets/(?:site\.css|site\.js|train\.js|img/[\w.-]+\.webp))"', stamp, html)


def fill(text, values):
    def one(m):
        key = m.group(1)
        if key not in values:
            raise SystemExit(f"make.py: nothing for {{{{{key}}}}}")
        return values[key]
    return re.sub(r"\{\{(\w+)\}\}", one, text)


# Pay what you like. Moyur is free; this only offers a way to give, through
# GitHub Sponsors, which takes the payment, once or monthly, at any amount.
# Off until the Sponsors profile is live, so the site never links to a
# page that isn't there.
SUPPORT_ON = False
SUPPORT_URL = "https://github.com/sponsors/saswatasg"


def support_values():
    if not SUPPORT_ON:
        return {"pay_nudge": "", "pay_privacy": ""}
    nudge = ('<div class="chip-in rise">\n      <p>Moyur is free and stays free, with nothing held back. '
             'If it’s useful to you, pay what you like, once or every month.</p>\n'
             f'      <a class="button quiet" href="{SUPPORT_URL}">{icon("heart")}Pay what you like</a>\n    </div>')
    privacy = ('<h2 id="paying">If you pay what you like</h2>\n'
               '<p>Paying is optional and happens on GitHub Sponsors, not on this site. What you enter there goes to GitHub, '
               'under <a href="https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement">GitHub’s privacy statement</a>. '
               'This site keeps no record of who paid.</p>')
    return {"pay_nudge": nudge, "pay_privacy": privacy}


def main():
    found = notes()
    assert found and found[0]["version"] == (ROOT / "VERSION").read_text().strip(), "WhatsNew's first notes aren't this VERSION's"
    builds = [download("", "Apple Silicon"), download("intel", "Intel")]
    current = found[0]
    all_themes = themes()
    swift_lines, unit_tests = counted()
    title = "The browser that keeps its calm"
    values = {
        "version": current["version"], "date": current["date"],
        "hero_title": " ".join(f'<span style="--i:{n}">{e(w)}</span>' for n, w in enumerate(title.split())),
        **scenes(all_themes),
        "licence_icon": icon("scroll-text"), "right_icon": icon("arrow-right"), "down_icon": icon("chevron-down"),
        "downloads": downloads(builds), "faq": faq(), "platforms": platforms(),
        "download_icon": DOWNLOAD_ICON, "share_icon": SHARE_ICON, "github_icon": GITHUB_ICON, "check_icon": CHECK_ICON,
        "arm_dmg": "/Moyur.dmg", "intel_dmg": "/intel/Moyur.dmg",
        "arm_mb": (builds[0]["size"].split()[0] if builds[0] and builds[0]["size"] else "15"),
        "swift_lines": swift_lines, "unit_tests": unit_tests,
        **support_values(),
    }
    if MISSING:
        raise SystemExit("make.py: nothing was made. These pictures aren’t in site/src/img:\n"
                         + "".join(f"  {name}\n" for name in dict.fromkeys(MISSING))
                         + "Put their PNGs in site/raw, then run python3 site/pictures.py.")

    # The pictures are copied fresh each time, so one taken out of src/img
    # never lingers in what is published.
    shutil.rmtree(OUT / "assets" / "img", ignore_errors=True)
    (OUT / "assets" / "img").mkdir(parents=True, exist_ok=True)
    shutil.copy(SRC / "site.css", OUT / "assets" / "site.css")
    shutil.copy(SRC / "site.js", OUT / "assets" / "site.js")
    shutil.copy(SRC / "train.js", OUT / "assets" / "train.js")
    for img in (SRC / "img").glob("*"):
        if img.suffix in (".webp", ".png", ".jpg", ".svg"):
            shutil.copy(img, OUT / "assets" / "img" / img.name)
    web = BRAND / "web"
    for name in ("favicon.ico", "favicon.svg", "apple-touch-icon.png", "icon-192.png", "icon-512.png", "maskable-512.png", "site.webmanifest"):
        if (web / name).exists():
            shutil.copy(web / name, OUT / name)
    for name in ("moyur-mark.svg", "moyur-lockup.svg", "moyur-lockup-white.svg"):
        shutil.copy(BRAND / name, OUT / "assets" / name)

    pages = [
        ("index.html", "/", "Moyur Browser: a calm browser for the Mac",
         "The Moyur browser is a calm browser for the Mac, free for personal use. Its own AI does jobs in a tab of its own and asks first, ads and trackers never load, and your tabs stay readable.",
         fill((SRC / "index.html").read_text(), values), True),
        ("releases.html", "/releases", "Releases",
         "Every Moyur release: what each one brought and how it was built.", releases(found), False),
        ("agents.html", "/agents", "Moyur for coding agents",
         "Let Claude Code, Codex, Claude or Cursor browse in Moyur, in tabs and sign-ins of their own, asking you before anything that matters.",
         fill((SRC / "agents.html").read_text(), values), False),
        ("privacy.html", "/privacy", "Privacy",
         "What Moyur and this site keep, send and never touch.", fill((SRC / "privacy.html").read_text(), values), False),
        ("credits.html", "/credits", "Credits and licences",
         "The work Moyur is built with, and the licences it comes under.", fill((SRC / "credits.html").read_text(), values), False),
        ("feedback.html", "/feedback", "Feedback",
         "Tell the person who makes Moyur what broke, which site doesn’t work, or what would help.",
         (SRC / "feedback.html").read_text(), False),
        ("feedback/sent.html", "/feedback/sent", "Sent",
         "Your feedback is on its way.",
         '<div class="page-head"><div class="narrow"><p class="kicker">Sent</p><h1>Thank you</h1>'
         '<p class="lead">It’s on its way. If you left your email, a reply will come there.</p>'
         '<p><a href="/">Back to Moyur’s home</a></p></div></div>', False),
        ("feedback/not-sent.html", "/feedback/not-sent", "Not sent",
         "Your feedback didn’t go through.",
         '<div class="page-head"><div class="narrow"><p class="kicker">Not sent</p><h1>That didn’t go through</h1>'
         '<p class="lead">The message may have been empty, the email may not have looked right, or too many were sent just now. '
         '<a href="/feedback">Go back</a> and try again in a minute.</p></div></div>', False),
        ("404.html", "/404", "Not here",
         "This page isn't on moyur.saswatasg.com.",
         '<div class="page-head"><div class="narrow"><p class="kicker">404</p><h1>Nothing here</h1>'
         '<p class="lead">This page isn’t on moyur.saswatasg.com. <a href="/">Go home</a> or <a href="/releases">see the releases</a>.</p></div></div>', False),
    ]
    (OUT / "feedback").mkdir(exist_ok=True)
    for name, path, title, description, body, home in pages:
        (OUT / name).write_text(stamped(page(path, title, description, body, home, search_data(current, builds) if home else "")))
    # For search engines: where the pages are, and that all of them may be read.
    listed = ["/", "/agents", "/releases", "/privacy", "/credits", "/feedback"]
    (OUT / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
                                     + "".join(f"  <url><loc>{ADDRESS}{path}</loc></url>\n" for path in listed)
                                     + "</urlset>\n")
    (OUT / "robots.txt").write_text(f"User-agent: *\nAllow: /\nDisallow: /api/\n\nSitemap: {ADDRESS}/sitemap.xml\n")
    # The site's functions, run by Vercel: the feedback form's, and Moyur's
    # usage reports (usage.js takes them, stats.js is the dashboard, and
    # _store.js, not a function of its own, keeps them; _events.js and
    # _posthog.js pass them on to PostHog).
    (OUT / "api").mkdir(exist_ok=True)
    for name in ("feedback.js", "usage.js", "stats.js", "_store.js", "_events.js", "_posthog.js"):
        shutil.copy(SITE / "api" / name, OUT / "api" / name)
    shutil.copy(SITE / "vercel.json", OUT / "vercel.json")
    # Never sent to Vercel: what its CLI leaves when it links the folder
    # (.env.local holds an access token) and this script's own leftovers.
    (OUT / ".vercelignore").write_text(".env*\n.gitignore\n.DS_Store\n")
    print(f"made {len(pages)} pages in {OUT.relative_to(ROOT)}: {len(found)} releases, "
          f"{sum(1 for b in builds if b)} downloads" + "".join(f", {b['label']} {b['version']} ({b['build']})" for b in builds if b))


if __name__ == "__main__":
    main()
