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
    "0.1.0": ("The first build", "Released as Pavo, Moyur’s first name. Build 202612031729, signed with a Developer ID and notarised by Apple."),
    "0.2.0": ("Moyur, and the feather", "Pavo became Moyur, and everything you had came across by itself: tabs, spaces, settings, passwords."),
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
     "Yes. Moyur is free to download and use, with no account, and its source is open under the MIT licence."),
    ("Which Macs does it run on?",
     "Any Mac on macOS 14 Sonoma or later. There is one download for Apple Silicon and one for Intel."),
    ("What engine does Moyur use?",
     "The WebKit that is already in macOS, the engine Safari uses. Sites behave as they do in Safari, and WebKit’s security fixes arrive with macOS updates."),
    ("Is it safe to install?",
     "Moyur is signed with a Developer ID and notarised by Apple, so macOS opens it without a warning. The SHA-256 of each download is beside its button, and the source is on GitHub to read or build yourself."),
    ("Can I bring my things from another browser?",
     "Yes. Passwords, bookmarks, history, open tabs, Arc’s and Zen’s spaces, and extensions can come across, each one yours to leave behind."),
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
        out.append({"id": m.group(1), "name": m.group(2), "group": m.group(3), "note": m.group(4),
                    "window": look.get("window"), "page": look.get("page"), "accent": look["accent"],
                    "eye": look.get("highlight")})
    # Plain is drawn in greys, with the accent colour chosen in System
    # Settings: shown here with the Mac's own blue, after Mor pankh, the default.
    m = re.search(r'MoyurTheme\("plain", "([^"]+)", group: "([^"]+)", note: "([^"]+)"', source)
    if m:
        out.insert(1, {"id": "plain", "name": m.group(1), "group": m.group(2), "note": m.group(3),
                       "window": "#f3f3f3", "page": "#ffffff", "accent": "#007aff", "eye": None})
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
      <p class="small">A calm, open source browser for the Mac. <span class="bn">ময়ূর</span>, Moyur, is the peacock in Bengali.</p>
      <p class="small">© 2026 Moyur · MIT licence</p>
    </div>
    <div><h5>Moyur</h5><ul><li><a href="/#download">Download</a></li><li><a href="/releases">Releases</a></li><li><a href="/#features">Features</a></li><li><a href="/#questions">Questions</a></li></ul></div>
    <div><h5>For agents</h5><ul><li><a href="/agents">Connect an agent</a></li><li><a href="/agents#safety">What waits for you</a></li><li><a href="/agents#tools">The tools</a></li></ul></div>
    <div><h5>About</h5><ul><li><a href="{SOURCE}">Source on GitHub</a></li><li><a href="/feedback">Feedback</a></li><li><a href="/privacy">Privacy</a></li><li><a href="/credits">Credits and licences</a></li></ul></div>
  </div>
</footer>
</body>
</html>
"""


# The small tools, as cards that pass by: an icon, a name and one line.
CARDS = [
    ("Today", "Each new tab: your sites, half-read pages, today’s to-dos.", "sunrise"),
    ("Todo", "Kept in Apple Reminders, so it’s on your iPhone too.", "list-todo"),
    ("Notes", "Beside the page you’re reading, synced with iCloud.", "sticky-note"),
    ("Downloads", "Several connections, and they resume after a dropped line.", "download"),
    ("Focus timer", "A session that keeps the sites you choose quiet.", "timer"),
    ("Reading Mode", "The article alone, in type you choose.", "book-open-text"),
    ("Read Aloud", "Any page, in the Mac’s own voices.", "volume-2"),
    ("Your own VPN", "Bring a WireGuard file. If it drops, nothing goes out.", "shield-check"),
    ("Touch ID lock", "Lock Moyur’s windows when you step away.", "fingerprint"),
    ("Lean to loaded", "One dial, from Just the Page to Everything.", "sliders-horizontal"),
    ("Split view", "Two pages side by side in one tab.", "columns"),
    ("Spaces", "Work, home and the rest, each with its own tabs.", "layers"),
    ("Keyboard shortcuts", "Press ⌘/ to see every one, and change any.", "keyboard"),
    ("Sync and Handoff", "Tabs, pins and notes through your own iCloud.", "refresh-cw"),
    ("Bring things over", "Passwords, bookmarks, tabs and extensions, item by item.", "import"),
    ("33 languages", "Twelve of them Indian, each named in its own script.", "languages"),
]

# The ways Moyur lays out its tabs: the id in the pictures' names, the
# button, its icon, what is said beside it, and how the picture's alt ends.
# "page" is the row across the top folded away with ⌘S.
LAYOUTS = [
    ("side", "Column", "panel-left",
     "Tabs run down the side, left or right, with your tools at the foot.",
     "with its tabs in a column down the left"),
    ("icons", "Icons only", "panel-left-inactive",
     "A narrow column of icons. Each tab’s title shows in a tooltip, and nothing grows under the pointer.",
     "with its tabs as a narrow column of icons"),
    ("top", "Across the top", "panel-top",
     "The familiar row of tabs. ⇧⌘S switches between this and the column.",
     "with its tabs in a row across the top"),
    ("page", "Just the page", "rectangle-horizontal",
     "⌘S folds the tabs away and the page takes the whole window. One small chevron stays at the top to bring them back.",
     "with its tabs folded away and only a small chevron at the top"),
]

# The tabs pictured: the id in the pictures' names, the button, the host
# under it, and how the picture's alt begins.
SITES = [
    ("wiki", "Wikipedia", "en.wikipedia.org", "Wikipedia’s article on the Indian peafowl in Moyur"),
    ("apple", "Apple", "apple.com", "Apple’s Mac page in Moyur"),
    ("github", "GitHub", "github.com", "Moyur’s own repository on GitHub, open in Moyur"),
    ("lintel", "Lintel", "lintel.saswatasg.com", "Lintel’s home page in Moyur"),
    ("meldstead", "Meldstead", "meldstead.com", "Meldstead’s home page in Moyur"),
    ("saswatasg", "A portfolio", "saswatasg.com", "A portfolio site in Moyur"),
]

# The short tour: each scene's name on its button, the caption's two lines
# (they are also what Read aloud says), and its steps in turn. A "live" step
# presses the stage's own buttons (a layout, and the tab in front); a "frame"
# step shows one more picture, zoomed toward its foot if it says so.
TOUR = [
    ("The window", "A quiet window",
     "Your tabs sit in a column with your tools at the foot, and the page gets the rest.",
     [("live", "side", "wiki"), ("live", "side", "github")]),
    ("Layouts", "Tabs where you want them",
     "A column of icons, a row across the top, or folded away so there is only the page.",
     [("live", "icons", "apple"), ("live", "top", "apple"), ("live", "page", "lintel")]),
    ("Ads", "Ads and trackers, gone",
     "A real front page as the site sends it, then as Moyur shows it.",
     [("frame", "shield-off", ""), ("frame", "shield-on", "")]),
    ("Agents", "Agents ask before they press",
     "Coding agents browse in tabs of their own. A press that could pay, send or delete waits for your yes.",
     [("frame", "ask", "zoom")]),
    ("Themes", "Yours to colour",
     "Twenty themes, from Mor pankh to Holi and Ajrakh, or four colours of your own.",
     [("frame", "theme-holi", ""), ("frame", "theme-ajrakh", ""), ("frame", "theme-chai", "")]),
    ("Today", "Today, on every new tab",
     "Your sites, your to-dos and what you were reading. Moyur is free, and its source is open.",
     [("frame", "today", "")]),
]


def asset(name):
    """The address of a picture, with a few letters of its hash (see stamped)."""
    file = SRC / "img" / f"{name}.webp"
    return f"/assets/img/{name}.webp?v={hashlib.sha256(file.read_bytes()).hexdigest()[:8]}"


def cards(found):
    return "\n".join(f'        <li class="card">{icon(mark)}<h3>{e(name)}</h3><p>{e(line)}</p></li>' for name, line, mark in found)


def stage():
    """The tour and the window's own buttons, on one stage.

    The layout buttons and the tab buttons, the pictures (two layers the
    window is shown in, then the tour's other frames), the chapter buttons,
    every caption, and what the script needs: each scene's steps and which
    picture each layout and tab add up to.
    """
    hows = "\n".join(
        f'          <button type="button" data-value="{id}" data-alt="{e(alt)}" '
        f'aria-pressed="{"true" if n == 0 else "false"}">{icon(mark)}{e(name)}</button>'
        for n, (id, name, mark, says, alt) in enumerate(LAYOUTS))
    sites = "\n".join(
        f'          <button type="button" data-value="{id}" data-alt="{e(alt)}" aria-pressed="{"true" if n == 0 else "false"}">'
        f'{e(name)}<small>{e(host)}</small></button>'
        for n, (id, name, host, alt) in enumerate(SITES))
    pictures = {f"{how[0]}-{site[0]}": asset(f"lay-{how[0]}-{site[0]}") for how in LAYOUTS for site in SITES}
    first = f"{SITES[0][3]}, {LAYOUTS[0][4]}."
    frames = [f'          <img class="on" data-live src="/assets/img/lay-{LAYOUTS[0][0]}-{SITES[0][0]}.webp" width="1600" height="1000" alt="{e(first)}">',
              '          <img data-live width="1600" height="1000" alt="">']
    chapters, captions = [], []
    for n, (short, title, line, steps) in enumerate(TOUR):
        for kind, name, how in steps:
            if kind == "frame":
                frames.append(f'          <img data-frame="{name}"{f" data-how={how}" if how else ""} '
                              f'src="/assets/img/{name}.webp" width="1600" height="1000" loading="lazy" alt="">')
        # Every caption lies in the same place and only one shows, so a
        # longer one never changes the page's length.
        captions.append(f'        <p data-key="scene-{n}"{" class=on" if n == 0 else ""}><b>{e(title)}</b><span>{e(line)}</span></p>')
        chapters.append(f'          <li><button type="button" data-scene="{n}" data-title="{e(title)}" data-line="{e(line)}"'
                        f'{" aria-current=true" if n == 0 else ""}><i></i>{e(short)}</button></li>')
    for id, name, mark, says, alt in LAYOUTS:
        captions.append(f'        <p data-key="how-{id}"><b>{e(name)}</b><span>{e(says)}</span></p>')
    scenes = {"scenes": [[list(step[:3]) if step[0] == "live" else [step[0], step[1]] for step in steps] for _, _, _, steps in TOUR],
              "pictures": pictures}
    return {"stage_hows": hows, "stage_sites": sites, "stage_frames": "\n".join(frames), "stage_chapters": "\n".join(chapters),
            "stage_captions": "\n".join(captions), "stage_scenes": json.dumps(scenes, separators=(",", ":"))}


def theme_demo(found):
    """A chip for every theme, and the small sample of the window each shows."""
    chips = "\n".join(
        f'        <button type="button" data-value="{t["id"]}" data-tint="{t["accent"]}" data-says="{e(t["name"])}: {e(t["note"][0].lower() + t["note"][1:])}" '
        f'data-alt="Moyur’s window in the {e(t["name"])} theme" aria-pressed="{"true" if n == 0 else "false"}">'
        f'<i style="background:{t["accent"]}"></i>{e(t["name"])}</button>'
        for n, t in enumerate(found))
    pictures = {t["id"]: asset(f'sample-{t["id"]}') for t in found}
    notes = "\n".join(
        f'          <span data-for="{t["id"]}"{" class=on" if n == 0 else ""}>{e(t["name"])}: {e(t["note"][0].lower() + t["note"][1:])}</span>'
        for n, t in enumerate(found))
    return chips, json.dumps(pictures, separators=(",", ":")), notes


def faq():
    return "\n".join(f'      <div><h3>{e(q)}</h3><p>{e(a)}</p></div>' for q, a in FAQ)


def search_data(current, builds):
    """What the home page says about itself to search engines."""
    app = {
        "@context": "https://schema.org", "@type": "SoftwareApplication", "name": "Moyur",
        "description": "A calm, open source browser for the Mac: a quiet tab column, ads and cookie banners handled, your own VPN, and coding agents that ask before they press.",
        "applicationCategory": "BrowserApplication", "operatingSystem": "macOS 14 or later",
        "softwareVersion": current["version"], "url": ADDRESS + "/", "downloadUrl": ADDRESS + "/Moyur.dmg",
        "image": ADDRESS + "/assets/img/og.png", "screenshot": ADDRESS + "/assets/img/hero.webp",
        "license": "https://opensource.org/license/mit", "codeRepository": SOURCE, "isAccessibleForFree": True,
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


def stages(found):
    out = []
    for n in reversed(found):
        name = STAGES.get(n["version"], ("", ""))[0]
        now = n is found[0]
        out.append(f'<a href="/releases#v{n["version"]}"{" class=now" if now else ""}><i class="pip"></i>'
                   f'<b>{e(n["version"])}</b><small>{e(short_date(n["date"]))}</small><span>{e(name)}</span></a>')
    return "\n".join(out)


def short_date(date):
    parts = date.split()
    return f"{parts[0]} {parts[1][:3]}" if len(parts) >= 2 else date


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
                parts.append(f"<h4>{title}</h4><ul>" + "".join(f"<li>{e(x)}</li>" for x in n[key]) + "</ul>")
        entries.append(f"""<article class="release" id="v{e(n["version"])}">
  <div class="when">
    <a class="v" href="#v{e(n["version"])}">{e(n["version"])}</a>
    <div class="date">{e(n["date"])}</div>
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
  <p class="lead">Moyur went from its first build on {e(first["date"])} to {e(last["version"])} on {e(last["date"])}, in {len(found)} releases. Here is what each one brought, in Moyur’s own words, and how it was built.</p>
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
    return re.sub(r'"(/assets/(?:site\.css|site\.js|img/[\w.-]+\.webp))"', stamp, html)


def fill(text, values):
    def one(m):
        key = m.group(1)
        if key not in values:
            raise SystemExit(f"make.py: nothing for {{{{{key}}}}}")
        return values[key]
    return re.sub(r"\{\{(\w+)\}\}", one, text)


def main():
    found = notes()
    assert found and found[0]["version"] == (ROOT / "VERSION").read_text().strip(), "WhatsNew's first notes aren't this VERSION's"
    builds = [download("", "Apple Silicon"), download("intel", "Intel")]
    current = found[0]
    chips, samples, theme_notes = theme_demo(themes())
    swift_lines, unit_tests = counted()
    title = "The browser that keeps its calm"
    values = {
        "version": current["version"], "date": current["date"],
        "hero_title": " ".join(f'<span style="--i:{n}">{e(w)}</span>' for n, w in enumerate(title.split())),
        "theme_chips": chips, "theme_notes": theme_notes, "theme_samples": samples, "theme_count": str(len(themes())),
        "cards_a": cards(CARDS[:8]), "cards_b": cards(CARDS[8:]),
        **stage(),
        "play_icon": icon("play"), "pause_icon": icon("pause"), "again_icon": icon("rotate-ccw"),
        "voice_icon": icon("volume-2"), "licence_icon": icon("scroll-text"), "right_icon": icon("chevron-right"),
        "stages": stages(found), "downloads": downloads(builds), "faq": faq(),
        "download_icon": DOWNLOAD_ICON, "github_icon": GITHUB_ICON, "check_icon": CHECK_ICON,
        "arm_dmg": "/Moyur.dmg", "intel_dmg": "/intel/Moyur.dmg",
        "arm_mb": (builds[0]["size"].split()[0] if builds and builds[0]["size"] else "15"),
        "swift_lines": swift_lines, "unit_tests": unit_tests,
        "release_count": str(len(found)), "first_date": found[-1]["date"],
    }

    (OUT / "assets" / "img").mkdir(parents=True, exist_ok=True)
    shutil.copy(SRC / "site.css", OUT / "assets" / "site.css")
    shutil.copy(SRC / "site.js", OUT / "assets" / "site.js")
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
        ("index.html", "/", "Moyur: a calm, open source browser for the Mac",
         "Moyur is a free, open source browser for the Mac. A quiet tab column, ads blocked, cookie banners answered “only necessary”, your own VPN, and coding agents that ask before they press.",
         fill((SRC / "index.html").read_text(), values), True),
        ("releases.html", "/releases", "Releases",
         f"Every Moyur release since {found[-1]['date']}: what each one brought and how it was built.", releases(found), False),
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
                                     + "".join(f"  <url><loc>{ADDRESS}{'' if path == '/' else path}</loc></url>\n" for path in listed)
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
