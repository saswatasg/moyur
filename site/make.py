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

PAGES = [("/#tour", "Tour", False), ("/agents", "Agents", False), ("/releases", "Releases", True), ("https://github.com/saswatasg/moyur", "Source", False)]
SOURCE = "https://github.com/saswatasg/moyur"


# What people ask before they download, answered here and in the page's data
# for search engines.
FAQ = [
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
    ("What happens when I get a new Mac?",
     "Everything can come back. Turn on Sync with iCloud and a new Mac signed in to the same iCloud gets your spaces, pins, bookmarks, notes, saved tab groups, themes, settings and the last 90 days of history. Or use Back Up in Settings for one file with all of it, locked with a password if you like, and Restore it on the new Mac. Passwords come back through Apple Passwords."),
    ("Does Moyur collect anything about me?",
     "No. There is no account and nothing is measured. This site sets no cookies and keeps nothing; the feedback form sends only what you write on it."),
    ("Is there a version for iPhone or Android?",
     "Not yet. Moyur is for the Mac today, and a mobile version is coming soon."),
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
    out = []
    for m in re.finditer(r'MoyurTheme\("([a-z0-9-]+)", "([^"]+)", group: "([^"]+)", note: "([^"]+)",\s*'
                         r'light: (nil|Tones\(([^)]*)\)),\s*dark: (nil|Tones\(([^)]*)\))', source):
        def tones(text):
            return dict(re.findall(r'(\w+): "(#[0-9a-fA-F]{6})"', text or ""))
        light, dark = tones(m.group(6)), tones(m.group(8))
        look = light or dark
        if not look.get("accent"):
            continue
        # The look a theme's art is drawn in: the dark one, where there is one.
        art = dark or light
        out.append({"id": m.group(1), "name": m.group(2), "group": m.group(3), "note": m.group(4),
                    "window": look.get("window"), "page": look.get("page"), "accent": look["accent"],
                    "eye": look.get("highlight"),
                    "ground": art["page"], "ink": art["ink"], "glow": art["accent"], "dark": bool(dark)})
    # Plain is drawn in greys, with the accent colour chosen in System
    # Settings: shown here with the Mac's own blue, after Mor pankh, the default.
    m = re.search(r'MoyurTheme\("plain", "([^"]+)", group: "([^"]+)", note: "([^"]+)"', source)
    if m:
        out.insert(1, {"id": "plain", "name": m.group(1), "group": m.group(2), "note": m.group(3),
                       "window": "#f3f3f3", "page": "#ffffff", "accent": "#007aff", "eye": None,
                       "ground": "#1c1c1e", "ink": "#ededed", "glow": "#0a84ff", "dark": True})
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
<meta property="og:image" content="{ADDRESS}/assets/img/og.png">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<meta name="twitter:title" content="{e(full)}">
<meta name="twitter:description" content="{e(description)}">
<meta name="twitter:image" content="{ADDRESS}/assets/img/og.png">
<meta name="theme-color" content="#050d0b">
<meta name="color-scheme" content="dark">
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
    <a class="button small" href="/#download">Download</a>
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
      <p class="small">© 2026 Moyur · PolyForm Noncommercial licence</p>
    </div>
    <div><h2 class="foot">Moyur</h2><ul><li><a href="/#download">Download</a></li><li><a href="/releases">Releases</a></li><li><a href="/#features">Every day</a></li><li><a href="/#questions">Questions</a></li></ul></div>
    <div><h2 class="foot">For agents</h2><ul><li><a href="/agents">Connect an agent</a></li><li><a href="/agents#safety">What waits for you</a></li><li><a href="/agents#tools">The tools</a></li></ul></div>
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
        ("Spaces", "Work, home and the rest, each with its own tabs; ⌘1 to ⌘9", "layers"),
        ("Tab groups", "Fold, save and reopen them, or tidy loose tabs by site", "group"),
        ("Split view", "Drag a tab or a link to the page’s edge: two pages side by side", "columns"),
        ("Sites as apps", "Any site in your Dock, in a window of its own", "app-window"),
        ("Send Tab", "The page you’re on, sent to your other Mac", "send"),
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
        ("Keyboard shortcuts", "⌘/ shows every one, and any can be changed", "keyboard"),
    ]),
]

# The browsers Moyur brings things over from (Import.swift).
BROWSERS = ["Safari", "Chrome", "Arc", "Dia", "Zen", "Firefox", "Brave", "Edge", "Vivaldi", "Opera", "Orion", "Comet", "Helium"]

# The scenes after the first screen. Each holds Moyur's window still and
# changes it as the page is scrolled: a step has a name, a shorter one for
# the rail under the window, a picture (Tests/site_pictures.py) and a line.
SCENES = {
    "tabs": [
        ("Column", "Column", "w-balanced", "Every tab keeps its name, however many are open"),
        ("Icons", "Icons", "w-icons", "Fold the column to icons when the page needs room"),
        ("Top", "Top", "w-top", "Or keep the familiar row across the top"),
    ],
    "quiet": [
        ("As the site sends it", "As sent", "w-quiet-off", "Merriam-Webster’s word of the day arrives with two adverts"),
        ("In Moyur", "In Moyur", "w-quiet-on", "The same page in Moyur: the adverts were never fetched"),
    ],
    "agents": [
        ("In tabs of its own", "Own tabs", "w-agent", "An agent works in its own group of tabs, with sign-ins of its own"),
        ("It asks before it presses", "Asks first", "w-agent-ask", "Anything that could pay, send, post or delete waits for your yes"),
    ],
    "dial": [("Just the page", "Page", None, "No tabs and no tools: the page has the whole window"),
             ("Calm", "Calm", None, "Bookmarks, history, the focus timer, themes and shortcuts beside your tabs"),
             ("Balanced", "Balanced", None, "Reading Mode and Read Aloud join them"),
             ("Power", "Power", None, "Todo, Notes and Settings too: every tool beside the tabs"),
             ("Everything", "Everything", None, "And your bookmarks in a bar across the top")],
}
CURRENT = ' aria-current="step"'
# The pictures' widths: the large one and the small one (name-s).
WIDE = {"w-agent-ask": 1340}
# The dial's window is drawn on the page, not pictured. The tools beside
# the tabs, top to bottom as Moyur lists them, each with its icon and the
# stop of the dial it arrives at (1 Calm, 2 Balanced, 3 Power).
DIAL_TOOLS = [("Bookmarks", "bookmark", 1), ("History", "history", 1), ("Todo", "list-todo", 3), ("Notes", "sticky-note", 3),
              ("Focus Timer", "timer", 1), ("Theme", "palette", 1), ("Reading Mode", "book-open-text", 2),
              ("Read Aloud", "volume-2", 2), ("Keyboard Shortcuts", "keyboard", 1), ("Settings", "settings", 3)]
# Its tabs and its bookmarks: made-up names, each with a dot of colour.
DIAL_TABS = [("Morning paper", "#d4a84b"), ("Train times", "#5b8def"), ("Dal, slow-cooked", "#e0795a"),
             ("Trip to the hills", "#3cc2a8"), ("Field notes", "#b58ad9")]
DIAL_MARKS = [("News", "#d4a84b"), ("Mail", "#5b8def"), ("Maps", "#3cc2a8"), ("Recipes", "#e0795a"), ("Reading list", "#b58ad9")]


def dial_window():
    """Moyur's window, drawn: the column of tabs with the tools at its foot,
    the bookmarks bar, and a page. As it stands it shows everything; the
    page's script turns it back and brings each part in with the scroll."""
    here = ' class="here"'
    tabs = "".join(f'<li{here if n == len(DIAL_TABS) - 1 else ""}><i style="--dot:{dot}"></i>{e(name)}</li>'
                   for n, (name, dot) in enumerate(DIAL_TABS))
    tools = "".join(f'<li data-from="{start}">{icon(mark)}{e(name)}</li>' for name, mark, start in DIAL_TOOLS)
    marks = "".join(f'<span><i style="--dot:{dot}"></i>{e(name)}</span>' for name, dot in DIAL_MARKS)
    lines = "".join(f'<u style="--len:{n}%"></u>' for n in (100, 94, 62))
    more = "".join(f'<u style="--len:{n}%"></u>' for n in (97, 100, 88, 45))
    return ('<figure class="frame drawn" role="img" aria-label="Moyur’s window with all ten tools beside the tabs '
            'and the bookmarks bar across the top."><div class="win" data-dial aria-hidden="true">'
            f'<div class="win-col"><div class="win-lights"><i></i><i></i><i></i></div><ul class="win-tabs">{tabs}</ul>'
            f'<ul class="win-tools">{tools}</ul></div>'
            f'<div class="win-stage"><div class="win-bar">{marks}</div><div class="win-page"><div class="win-doc">'
            f'<small>Field notes</small><b>The morning the rain reached the hills</b>{lines}<s></s>{more}'
            '</div></div></div></div></figure>')
# The themes with art, in the order they pass.
THEMED = ["moyur", "warli", "kolam", "ajrakh", "shanta", "karuna", "hasya", "neem",
          "adbhuta", "chai", "holi", "midnight", "monsoon", "neon", "shringara", "veera"]


def asset(name):
    """The address of a picture, with a few letters of its hash (see stamped)."""
    file = SRC / "img" / f"{name}.webp"
    return f"/assets/img/{name}.webp?v={hashlib.sha256(file.read_bytes()).hexdigest()[:8]}"


def picture(name, alt, big, small, sizes):
    """A picture in two widths; the browser takes the one the screen needs."""
    return (f'<img src="{asset(name)}" srcset="{asset(name + "-s")} {small}w, {asset(name)} {big}w" sizes="{sizes}" '
            f'width="{big}" height="{big * 5 // 8}" loading="lazy" decoding="async" alt="{e(alt)}">')


def languages():
    """The languages Moyur speaks, each as it writes its own name."""
    source = (ROOT / "Sources" / "Moyur" / "MoyurText.swift").read_text()
    return re.findall(r'Language\(id: "([^"]+)", native: "([^"]+)", english: "([^"]+)"', source)


def scenes(found):
    """The scenes' steps and rails, the themes' strip, and the lists."""
    out = {}
    window = "(min-width: 1200px) 1040px, calc(100vw - 48px)"
    for key, steps in SCENES.items():
        items = []
        for n, (name, _, shot, line) in enumerate(steps):
            if shot is None:
                # The dial: one drawn window, kept in the last step, where
                # it shows what it is drawn as; the others hold its place.
                shown = dial_window() if n == len(steps) - 1 else '<div class="frame ghost" aria-hidden="true"></div>'
            else:
                img = picture(shot, f"{name}. {line}.", WIDE.get(shot, 2000), 1100, window)
                if key == "quiet" and n:
                    img = f'<span class="mask">{img}</span>'
                shown = f'<figure class="frame">{img}</figure>'
            items.append(f'          <li class="step"><h3>{e(name)}</h3>{shown}<p>{e(line)}</p></li>')
        out[f"steps_{key}"] = "\n".join(items)
        out[f"rail_{key}"] = "\n".join(
            f'          <button type="button" data-go="{n}"{CURRENT if n == 0 else ""}>{e(short)}</button>'
            for n, (_, short, _, _) in enumerate(steps)) + '\n          <i class="mark" aria-hidden="true"></i>'
        out[f"count_{key}"] = str(len(steps))
    names = {t["id"]: t for t in found}
    cards = []
    for id in THEMED:
        theme = names[id]
        shot = picture("t-" + id, "A new tab in Moyur in the " + theme["name"] + " theme.", 1280, 640, "(min-width: 860px) 640px, 76vw")
        cards.append(f'          <li><figure class="frame">{shot}</figure><h3>{e(theme["name"])}</h3><p>{e(theme["note"])}</p></li>')
    out["strip"] = "\n".join(cards)
    spoken = languages()
    half = (len(spoken) + 1) // 2
    out["tongues"] = "\n".join(
        "    <p>" + "".join(f'<span lang="{e(id)}">{e(native)}</span>' for id, native, _ in row) + "</p>"
        for row in (spoken[:half], spoken[half:]))
    out["language_count"] = str(len(spoken))
    # Device Preview as it is: pictures of Moyur's own window from a
    # hidden test run, the live Agents page drawn by each device.
    out["devices_shot"] = picture(
        "d-pane", "Moyur with Device Preview open: the Agents page in the window, and beside it the same page on an iPhone 16 "
        "and an iPad mini, each laid out for its own screen, with Smallest, Fit and 100% under each.",
        2240, 1100, "(min-width: 1168px) 1120px, calc(100vw - 48px)")
    out["inspect_shot"] = (
        f'<img src="{asset("d-inspect")}" srcset="{asset("d-inspect-s")} 700w, {asset("d-inspect")} 1200w" '
        'sizes="(min-width: 1168px) 500px, (min-width: 901px) 42vw, calc(100vw - 48px)" width="1200" height="1197" '
        'loading="lazy" decoding="async" alt="The Web Inspector docked under the devices, open on the iPhone 16\u2019s '
        'page, with the iPhone and the iPad mini still drawn above it.">')
    out["toolset"] = "\n".join(
        f'      <div class="set"><h3>{e(group)}</h3><ul>'
        + "".join(f'<li>{icon(mark)}<div><h4>{e(name)}</h4><p>{e(line)}</p></div></li>' for name, line, mark in tools)
        + '</ul></div>'
        for group, tools in TOOLSET)
    out["smartphone_icon"] = icon("smartphone")
    out["browsers"] = "".join(f"<span>{e(name)}</span>" for name in BROWSERS)
    return out


def faq():
    return "\n".join(f'      <div><h3>{e(q)}</h3><p>{e(a)}</p></div>' for q, a in FAQ)


def search_data(current, builds):
    """What the home page says about itself to search engines."""
    app = {
        "@context": "https://schema.org", "@type": "SoftwareApplication", "name": "Moyur",
        "description": "A calm browser for the Mac, free for personal use: a quiet tab column, ads and cookie banners handled, your own VPN, and coding agents that ask before they press.",
        "applicationCategory": "BrowserApplication", "operatingSystem": "macOS 14 or later",
        "softwareVersion": current["version"], "url": ADDRESS + "/", "downloadUrl": ADDRESS + "/Moyur.dmg",
        "image": ADDRESS + "/assets/img/og.png", "screenshot": ADDRESS + "/assets/img/hero.webp",
        "license": "https://polyformproject.org/licenses/noncommercial/1.0.0", "codeRepository": SOURCE, "isAccessibleForFree": True,
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
        "releaseNotes": ADDRESS + "/releases",
    }
    asked = {"@context": "https://schema.org", "@type": "FAQPage",
             "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in FAQ]}
    # "</" never appears inside the data, so nothing in it can end the element.
    def block(d):
        return '\n<script type="application/ld+json">' + json.dumps(d, ensure_ascii=False).replace("</", "<\\/") + "</script>"
    return block(app) + block(asked)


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
        "downloads": downloads(builds), "faq": faq(),
        "download_icon": DOWNLOAD_ICON, "share_icon": SHARE_ICON, "github_icon": GITHUB_ICON, "check_icon": CHECK_ICON,
        "arm_dmg": "/Moyur.dmg", "intel_dmg": "/intel/Moyur.dmg",
        "arm_mb": (builds[0]["size"].split()[0] if builds and builds[0]["size"] else "15"),
        "swift_lines": swift_lines, "unit_tests": unit_tests,
        **support_values(),
    }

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
        ("index.html", "/", "Moyur: a calm browser for the Mac",
         "Moyur is a calm browser for the Mac, free for personal use. A quiet tab column, ads blocked, cookie banners answered “only necessary”, your own VPN, and coding agents that ask before they press.",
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
    # The site's one function: the feedback form's, run by Vercel.
    (OUT / "api").mkdir(exist_ok=True)
    shutil.copy(SITE / "api" / "feedback.js", OUT / "api" / "feedback.js")
    shutil.copy(SITE / "vercel.json", OUT / "vercel.json")
    # Never sent to Vercel: what its CLI leaves when it links the folder
    # (.env.local holds an access token) and this script's own leftovers.
    (OUT / ".vercelignore").write_text(".env*\n.gitignore\n.DS_Store\n")
    print(f"made {len(pages)} pages in {OUT.relative_to(ROOT)}: {len(found)} releases, "
          f"{sum(1 for b in builds if b)} downloads" + "".join(f", {b['label']} {b['version']} ({b['build']})" for b in builds if b))


if __name__ == "__main__":
    main()
