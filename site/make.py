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

PAGES = [("/agents", "Agents", False), ("/releases", "Releases", True), ("https://github.com/saswatasg/moyur", "Source", False)]
SOURCE = "https://github.com/saswatasg/moyur"

# The window as the home page shows it in some of its themes: the pictures
# Tests/site_pictures.py takes (img/theme-ID.webp), in the order of the chips.
PICTURED = ["moyur", "night", "shringara", "hasya", "karuna", "chai", "holi", "neem", "ajrakh", "kolam"]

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
def icon(paths):
    return ('<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" '
            f'stroke-linejoin="round" aria-hidden="true">{paths}</svg>')


DOWNLOAD_ICON = icon('<path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19.5h14"/>')
CHECK_ICON = icon('<path d="m5 12.5 4.5 4.5L19 7.5"/>')
GITHUB_ICON = icon('<path d="M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4"/>'
                   '<path d="M9 18c-4.51 2-5-2-7-2"/>')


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


def theme_demo(found):
    """The chips and the pictures of the window they show, first one on."""
    by = {t["id"]: t for t in found}
    night = dict(by["moyur"], id="night", name="Mor pankh, dark", window="#0c1f1c")
    chips, pictures = [], []
    for n, id in enumerate(PICTURED):
        t = night if id == "night" else by[id]
        note = "" if id in ("moyur", "night") else f'<small>{e(t["note"])}</small>'
        chips.append(f'        <button type="button" data-pick="{id}" data-tint="{t["accent"]}" aria-pressed="{"true" if n == 0 else "false"}">'
                     f'<i style="background:{t["accent"]}"></i>{e(t["name"])}{note}</button>')
        pictures.append(f'          <img{" class=on" if n == 0 else ""} data-pick="{id}" src="/assets/img/theme-{id}.webp" width="1600" height="1000" '
                        f'loading="lazy" alt="{"Moyur’s window in the " + e(t["name"]) + " theme." if n == 0 else ""}">')
    return "\n".join(chips), "\n".join(pictures)


# The small tools, as cards that pass by: an icon, a name and one line.
CARDS = [
    ("Today", "Each new tab: your sites, half-read pages, today’s to-dos.",
     '<circle cx="12" cy="12" r="3.5"/><path d="M12 3.5v2M12 18.5v2M3.5 12h2M18.5 12h2M6 6l1.4 1.4M16.6 16.6 18 18M18 6l-1.4 1.4M7.4 16.6 6 18"/>'),
    ("Todo", "Kept in Apple Reminders, so it’s on your iPhone too.",
     '<rect x="4" y="4" width="16" height="16" rx="3.5"/><path d="m8.5 12.2 2.4 2.4 4.6-5"/>'),
    ("Notes", "Beside the page you’re reading, synced with iCloud.",
     '<path d="M6.5 3.5h8l4 4v12a1 1 0 0 1-1 1h-11a1 1 0 0 1-1-1v-15a1 1 0 0 1 1-1Z"/><path d="M14.5 3.5v4h4M8.5 12h7M8.5 15.5h5"/>'),
    ("Downloads", "Several connections, and they resume after a dropped line.",
     '<path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19.5h14"/>'),
    ("Focus timer", "A session that keeps the sites you choose quiet.",
     '<circle cx="12" cy="13" r="7.5"/><path d="M12 9v4l2.5 2M9.5 2.5h5"/>'),
    ("Reading Mode", "The article alone, in type you choose.",
     '<path d="M12 6.5c-2-1.6-4.6-2-8-2v13c3.4 0 6 .4 8 2 2-1.6 4.6-2 8-2v-13c-3.4 0-6 .4-8 2ZM12 6.5v13"/>'),
    ("Read Aloud", "Any page, in the Mac’s own voices.",
     '<path d="M4 9.5v5h3.5l4.5 4v-13l-4.5 4H4ZM15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>'),
    ("Your own VPN", "Bring a WireGuard file. If it drops, nothing goes out.",
     '<path d="M12 3.5 5 6v5.5c0 4.200 2.800 7.6 7 9 4.200-1.4 7-4.800 7-9V6l-7-2.5Z"/><path d="m9 12 2.200 2.200L15 10.5"/>'),
    ("Touch ID lock", "Lock Moyur’s windows when you step away.",
     '<rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5M12 14.5v2"/>'),
    ("Lean to loaded", "One dial, from Just the Page to Everything.",
     '<path d="M4 7h9M17 7h3M4 12h3M11 12h9M4 17h11M19 17h1"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="17" r="2"/>'),
    ("Split view", "Two pages side by side in one tab.",
     '<rect x="3.5" y="5" width="17" height="14" rx="2.5"/><path d="M12 5v14"/>'),
    ("Spaces", "Work, home and the rest, each with its own tabs.",
     '<path d="m12 4 8 4-8 4-8-4 8-4ZM4 12l8 4 8-4M4 16l8 4 8-4"/>'),
    ("Keyboard shortcuts", "Press ⌘/ to see every one, and change any.",
     '<rect x="3" y="6.5" width="18" height="11" rx="2.5"/><path d="M7 10.5h.01M10.5 10.5h.01M14 10.5h.01M17.5 10.5h.01M8 14h8"/>'),
    ("Sync and Handoff", "Tabs, pins and notes through your own iCloud.",
     '<path d="M7 18.5a4 4 0 0 1-.6-7.96 5.5 5.5 0 0 1 10.700-1.200A4.5 4.5 0 0 1 17 18.5H7Z"/>'),
    ("Bring things over", "Passwords, bookmarks, tabs and extensions, item by item.",
     '<path d="M4 12h11m0 0-4-4m4 4-4 4M15 4.5h3.5a1.5 1.5 0 0 1 1.5 1.5v12a1.5 1.5 0 0 1-1.5 1.5H15"/>'),
    ("33 languages", "Twelve of them Indian, each named in its own script.",
     '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 2.300 3.800 5.200 3.800 8.5s-1.300 6.200-3.800 8.5c-2.5-2.300-3.800-5.200-3.800-8.5s1.300-6.200 3.800-8.5Z"/>'),
]

# The tabs pictured in the column demo: the id of the picture, what the
# button says, and what the picture shows.
SITES = [
    ("hero", "Wikipedia", "en.wikipedia.org", "Wikipedia’s article on the Indian peafowl, open in Moyur with six tabs in the column."),
    ("site-apple", "Apple", "apple.com", "Apple’s Mac page in Moyur."),
    ("site-github", "GitHub", "github.com", "Moyur’s own repository on GitHub, open in Moyur."),
    ("site-saswatasg", "A portfolio", "saswatasg.com", "A portfolio site open in Moyur."),
    ("site-growthbench", "The Growth Bench", "thegrowthbench.com", "The Growth Bench’s home page in Moyur."),
    ("site-dhanplan", "DhanPlan", "dhanplan.in", "DhanPlan’s retirement calculator in Moyur."),
    ("today", "New tab", "Today", "A new tab in Moyur: Today, with the sites visited most and today’s to-dos."),
]


def cards(found):
    return "\n".join(f'        <li class="card">{icon(paths)}<h3>{e(name)}</h3><p>{e(line)}</p></li>' for name, line, paths in found)


def site_demo():
    """The tab buttons and the pictures of the window they show."""
    tabs, pictures = [], []
    for n, (id, name, host, alt) in enumerate(SITES):
        tabs.append(f'        <button type="button" data-pick="{id}" aria-pressed="{"true" if n == 0 else "false"}">'
                    f'{e(name)}<small>{e(host)}</small></button>')
        pictures.append(f'          <img{" class=on" if n == 0 else ""} data-pick="{id}" src="/assets/img/{id}.webp" width="1600" height="1000" '
                        f'loading="lazy" alt="{e(alt) if n == 0 else ""}">')
    return "\n".join(tabs), "\n".join(pictures)


def faq():
    return "\n".join(f'      <details><summary>{e(q)}</summary><p>{e(a)}</p></details>' for q, a in FAQ)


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
    chips, pictures = theme_demo(themes())
    swift_lines, unit_tests = counted()
    title = "The browser that keeps its calm"
    values = {
        "version": current["version"], "date": current["date"],
        "hero_title": " ".join(f'<span style="--i:{n}">{e(w)}</span>' for n, w in enumerate(title.split())),
        "theme_chips": chips, "theme_pictures": pictures, "theme_count": str(len(themes())),
        "cards_a": cards(CARDS[:8]), "cards_b": cards(CARDS[8:]),
        "site_tabs": site_demo()[0], "site_pictures": site_demo()[1],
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
