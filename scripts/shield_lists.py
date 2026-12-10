#!/usr/bin/env python3
"""Shield's community lists: EasyList and EasyPrivacy, as WebKit rule lists.

    python3 -I scripts/shield_lists.py [--refresh] [SRC] [OUT]

Reads the two lists from SRC (build/lists-src; fetched there once if they
aren't, or again with --refresh) and writes OUT (build/ShieldLists): chunks
of at most 30,000 rules each and a manifest.json naming them, with each
chunk's rule count and SHA-256. build.sh runs this, then
scripts/shield_check.swift, which compiles every chunk with WebKit, takes out
any rule it won't take and any hiding selector a page can't parse, and
rewrites the chunk and the manifest; then copies the folder into the app.
ShieldLists.swift compiles the chunks at launch, beside Shield's own list.

Written for Moyur (MIT); no code from another blocker or converter. The
lists themselves are the EasyList authors' work, under CC BY-SA 3.0 (see
THIRD_PARTY_NOTICES.md): they ship as separate files, converted, never
linked into the app.

What is converted, and what is left out on purpose:

- Network rules (`||ads.example^`, `/banner/ad_`, `|https://…`) with
  `$third-party`, `$domain=`, resource types and `$match-case`: kept.
  WebKit's patterns have no "or", so `^` (a separator or the end) at the end
  of a path becomes two rules.
- Exceptions (`@@…`): kept, in every chunk, since an exception reaches only
  the rules before it in its own list. `@@||site^$document` lets a whole
  site be; `$generichide` and `$elemhide` turn off the general and all
  hiding on a site.
- Element hiding: the general rules whose selector is one class or one id
  (`##.ad-banner`, `###top-ad`) — matched by class and id, cheap on every
  page — batched; one with `#@#` exceptions on its own, unless on those
  sites; every site's own rule (`example.com##.promo`), grouped by sites.
  General rules with longer selectors are left out: each would be tested
  against every element of every page.
- Left out: regular-expression rules, `$redirect`, `$csp`, `$removeparam`,
  `$rewrite`, `$document` blocks, `$generichide` without `@@`, scriptlets
  (`##+js`), extended selectors (`#?#`, `:-abp-has`, `:has-text`…),
  wildcard-TLD domains (`example.*`), anything not plain ASCII, and a rule
  whose sites mix "on" and "not on". A rule left out leaves an ad in; it
  never takes a page apart.
- Never a top-level page: one rule in each network chunk lets a page that
  a person opens load whatever list names its address (a link to a tracker
  opens; its trackers don't).
"""
import hashlib
import json
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = [
    ("EasyList", "easylist.txt", "https://easylist.to/easylist/easylist.txt"),
    ("EasyPrivacy", "easyprivacy.txt", "https://easylist.to/easylist/easyprivacy.txt"),
]
CHUNK = 30_000
BATCH = 300  # general hiding selectors per rule

SEPARATOR = "[^a-zA-Z0-9_.%-]"
HOST_START = "^[a-z][a-z0-9.+-]*://([^/]+\\.)?"

TYPES = {
    "script": ["script"],
    "image": ["image"],
    "stylesheet": ["style-sheet"],
    "font": ["font"],
    "media": ["media"],
    "xmlhttprequest": ["raw"],
    "websocket": ["raw"],
    "other": ["raw"],
    "ping": ["ping"],
    "subdocument": ["document"],
    "popup": ["popup"],
}
EVERY_TYPE = ["script", "image", "style-sheet", "font", "media", "raw", "ping", "document", "svg-document"]
IGNORED = {"important", "all", "1p", "first-party", "3p"}
SKIP_OPTIONS = {
    "redirect", "redirect-rule", "csp", "removeparam", "rewrite", "document", "doc",
    "elemhide", "ehide", "generichide", "ghide", "specifichide", "shide", "genericblock",
    "header", "method", "to", "denyallow", "permissions", "replace", "urltransform",
    "urlskip", "object", "object-subrequest", "webrtc", "empty", "mp4", "inline-script",
    "inline-font", "strict1p", "strict3p", "cname", "jsonprune", "hls", "network", "app",
}
EXTENDED = re.compile(
    r":-abp-|:has-text\(|:contains\(|:xpath\(|:upward\(|:remove\(|:style\(|:matches-css|"
    r":min-text-length|:watch-attr|:matches-path|:matches-attr|:matches-media|:others\(|"
    r":if\(|:if-not\(|:-ext-|:nth-ancestor|:matches-prop|:shadow|:remove-attr|:remove-class"
)
# EasyPrivacy's first-party tracking names (`||smetrics.shop.example^`,
# about 35,000, each a tracker hidden under one site's own name): left out
# for size. They would add some 40% to what WebKit compiles on first launch
# and keeps in memory for every tab, and each catches one site's tracker.
# See NOTES.md.
LEFT_SECTIONS = ("easyprivacy_specific_cname",)
SIMPLE_GENERAL = re.compile(r"^[.#][A-Za-z_][A-Za-z0-9_-]*$")
DOMAIN = re.compile(r"^[a-z0-9.-]+$")


def fetch(src: Path, refresh: bool):
    src.mkdir(parents=True, exist_ok=True)
    for _, name, url in SOURCES:
        path = src / name
        if path.exists() and not refresh:
            continue
        request = urllib.request.Request(url, headers={"User-Agent": "Moyur list build"})
        with urllib.request.urlopen(request, timeout=60) as answer:
            path.write_bytes(answer.read())


def header(text: str, key: str) -> str:
    m = re.search(rf"^! {key}: (.+)$", text, re.M)
    return m.group(1).strip() if m else ""


def domain_name(raw: str):
    """A list's site name as WebKit wants it, or None."""
    raw = raw.strip().lower()
    if not raw or raw.endswith(".*") or "*" in raw or "/" in raw:
        return None
    try:
        raw = raw.encode("idna").decode("ascii")
    except Exception:
        return None
    return raw if DOMAIN.match(raw) and "." in raw else None


def sites(spec: str, sep: str):
    """`a.com|~b.com` → (on, off), or None when a name can't be used."""
    on, off = [], []
    for part in spec.split(sep):
        part = part.strip()
        if not part:
            continue
        negative = part.startswith("~")
        name = domain_name(part[1:] if negative else part)
        if name is None:
            if part.endswith(".*") or part[1:].endswith(".*"):
                continue  # a wildcard TLD: that one site is dropped, the rest kept
            return None
        (off if negative else on).append("*" + name)
    return sorted(set(on)), sorted(set(off))


def escape(text: str) -> str:
    out = []
    for ch in text:
        if ch in ".+?()[]\\$|":
            out.append("\\" + ch)
        else:
            out.append(ch)
    return "".join(out)


def patterns(pattern: str):
    """An ABP address pattern → one or two WebKit url-filters, or None."""
    if not pattern.isascii() or "{" in pattern or "}" in pattern:
        return None
    if len(pattern) > 2 and pattern.startswith("/") and pattern.endswith("/") and re.search(r"[\\^$()\[\]|?+{}]", pattern):
        return None  # a regular expression
    start = ""
    if pattern.startswith("||"):
        pattern = pattern[2:]
        start = HOST_START
        if not pattern or pattern[0] in "*^/.":
            return None
    elif pattern.startswith("|"):
        pattern = pattern[1:]
        start = "^"
    end = ""
    if pattern.endswith("|"):
        pattern = pattern[:-1]
        end = "$"
    pattern = pattern.strip("*") if not start else pattern.rstrip("*")
    if not pattern:
        return None
    trailing = pattern.endswith("^") and not end
    if trailing:
        pattern = pattern[:-1]
    body = ""
    for ch in pattern:
        if ch == "*":
            body += ".*"
        elif ch == "^":
            body += SEPARATOR
        else:
            body += escape(ch)
    while ".*.*" in body:
        body = body.replace(".*.*", ".*")
    if not start and not body.replace(".*", ""):
        return None
    # A host alone (`||ads.example^`) is always followed by ":" or "/".
    host_only = start == HOST_START and re.fullmatch(r"[a-z0-9\\.-]+", body or "")
    if trailing and host_only:
        return [start + body + "[:/]"]
    if trailing:
        return [start + body + SEPARATOR, start + body + "$"]
    return [start + body + end]


def split_options(line: str):
    at = line.rfind("$")
    if at <= 0:
        return line, []
    tail = line[at + 1:]
    if not re.fullmatch(r"[A-Za-z0-9_~,=.|*:/-]+", tail):
        return line, []
    if not re.match(r"~?[a-z-]+(=|,|$)", tail):
        return line, []
    return line[:at], tail.split(",")


class Rules:
    def __init__(self):
        self.blocks = []        # network blocks
        self.allows = []        # network exceptions
        self.whole = set()      # @@||site^$document: sites left alone
        self.no_general = set()  # @@…$generichide
        self.no_hiding = set()   # @@…$elemhide
        self.general = {}       # selector → set of sites it's excepted on
        self.general_off = {}   # selector → sites it's not for (~site##sel)
        self.specific = {}      # (on sites) → [selectors]
        self.unhide = {}        # selector → sites (`site#@#sel`)
        self.skipped = 0
        self.left = 0
        self.bad = set()

    def network(self, line: str):
        allow = line.startswith("@@")
        if allow:
            line = line[2:]
        pattern, options = split_options(line)
        trigger = {}
        types, not_types = [], []
        site_on, site_off = [], []
        whole = hide_general = hide_all = False
        for option in options:
            option = option.strip()
            negative = option.startswith("~")
            name, _, value = option.lstrip("~").partition("=")
            name = name.lower()
            if name in ("third-party", "3p"):
                trigger["load-type"] = ["first-party" if negative else "third-party"]
            elif name in ("first-party", "1p"):
                trigger["load-type"] = ["third-party" if negative else "first-party"]
            elif name == "domain":
                parsed = sites(value, "|")
                if parsed is None:
                    self.skipped += 1
                    return
                site_on, site_off = parsed
                if not site_on and not site_off:
                    self.skipped += 1
                    return
            elif name == "match-case":
                trigger["url-filter-is-case-sensitive"] = True
            elif name in TYPES:
                (not_types if negative else types).extend(TYPES[name])
            elif allow and name in ("document", "doc"):
                whole = True
            elif allow and name in ("generichide", "ghide"):
                hide_general = True
            elif allow and name in ("elemhide", "ehide"):
                hide_all = True
            elif name in IGNORED:
                continue
            elif name == "badfilter":
                return  # read() drops the rule this one names
            else:
                self.skipped += 1
                return
        if whole or hide_general or hide_all:
            # Only a site named by itself: `@@||site^$document`.
            m = re.fullmatch(r"\|\|([a-z0-9.-]+)\^?", pattern)
            name = domain_name(m.group(1)) if m else None
            if name is None:
                self.skipped += 1
                return
            if whole:
                self.whole.add("*" + name)
            if hide_all:
                self.no_hiding.add("*" + name)
            if hide_general:
                self.no_general.add("*" + name)
            if not (types or trigger):
                return
        if site_on and site_off:
            self.skipped += 1
            return
        if site_on:
            trigger["if-domain"] = site_on
        elif site_off:
            trigger["unless-domain"] = site_off
        if not_types and not types:
            types = [t for t in EVERY_TYPE if t not in set(not_types)]
        if types:
            resource = sorted(set(types))
            if resource == ["popup"] or "popup" not in resource:
                trigger["resource-type"] = resource
            else:
                trigger["resource-type"] = [t for t in resource if t != "popup"]
        filters = patterns(pattern) if pattern else [".*"] if site_on else None
        if not filters:
            self.skipped += 1
            return
        for url_filter in filters:
            rule = {"trigger": {"url-filter": url_filter, **trigger},
                    "action": {"type": "ignore-previous-rules" if allow else "block"}}
            (self.allows if allow else self.blocks).append(rule)

    def hiding(self, line: str):
        if "#?#" in line or "#$#" in line or "#%#" in line or "##+js" in line or "#@$#" in line or "#@?#" in line:
            self.skipped += 1
            return
        unhide = "#@#" in line
        where, _, selector = line.partition("#@#" if unhide else "##")
        selector = selector.strip()
        if not selector or not selector.isascii() or EXTENDED.search(selector) or selector.startswith("+js") or "{" in selector:
            self.skipped += 1
            return
        if not where:
            if unhide:
                self.skipped += 1
                return
            if SIMPLE_GENERAL.match(selector):
                self.general.setdefault(selector, set())
            else:
                self.skipped += 1
            return
        parsed = sites(where, ",")
        if parsed is None or (not parsed[0] and not parsed[1]):
            self.skipped += 1
            return
        on, off = parsed
        if unhide:
            if off:
                self.skipped += 1
                return
            self.unhide.setdefault(selector, set()).update(on)
            return
        if on and off:
            self.skipped += 1
            return
        if on:
            self.specific.setdefault(tuple(on), []).append(selector)
        elif SIMPLE_GENERAL.match(selector):
            self.general_off.setdefault(selector, set()).update(off)
        else:
            self.skipped += 1

    def read(self, text: str):
        lines = [raw.strip() for raw in text.splitlines()]
        # `rule$…,badfilter` takes `rule$…` out.
        for line in lines:
            if "badfilter" in line:
                self.bad.add(re.sub(r"[$,]badfilter$|badfilter,", "", line).rstrip("$"))
        section = ""
        for line in lines:
            if line.startswith("! *** "):
                section = line
            if not line or line.startswith("!") or line.startswith("[") or line in self.bad:
                continue
            if any(name in section for name in LEFT_SECTIONS):
                self.left += 1
                continue
            if re.search(r"#@?[$?%]?#", line) and not line.startswith("@@") and not line.startswith("|"):
                self.hiding(line)
            else:
                self.network(line)

    # ---- chunks ----

    def cosmetic(self):
        rules = []
        excepted = {}
        plain = []
        for selector in sorted(self.general):
            off = set(self.unhide.get(selector, set())) | self.general_off.get(selector, set())
            if off:
                excepted[selector] = sorted(off)
            else:
                plain.append(selector)
        for selector, off in self.general_off.items():
            if selector not in self.general:
                excepted[selector] = sorted(set(off) | self.unhide.get(selector, set()))
        for i in range(0, len(plain), BATCH):
            rules.append({"trigger": {"url-filter": ".*"},
                          "action": {"type": "css-display-none", "selector": ", ".join(plain[i:i + BATCH])}})
        for selector, off in sorted(excepted.items()):
            rules.append({"trigger": {"url-filter": ".*", "unless-domain": off},
                          "action": {"type": "css-display-none", "selector": selector}})
        if self.no_general:
            rules.append({"trigger": {"url-filter": ".*", "if-domain": sorted(self.no_general)},
                          "action": {"type": "ignore-previous-rules"}})
        for on, selectors in sorted(self.specific.items()):
            keep = [s for s in dict.fromkeys(selectors) if not (set(on) & self.unhide.get(s, set()))]
            for i in range(0, len(keep), BATCH):
                rules.append({"trigger": {"url-filter": ".*", "if-domain": list(on)},
                              "action": {"type": "css-display-none", "selector": ", ".join(keep[i:i + BATCH])}})
        quiet = sorted(self.no_hiding | self.whole)
        if quiet:
            rules.append({"trigger": {"url-filter": ".*", "if-domain": quiet},
                          "action": {"type": "ignore-previous-rules"}})
        return rules

    def tail(self):
        """What goes last in every network chunk."""
        rules = list(self.allows)
        if self.whole:
            rules.append({"trigger": {"url-filter": ".*", "if-domain": sorted(self.whole)},
                          "action": {"type": "ignore-previous-rules"}})
        rules.append({"trigger": {"url-filter": ".*", "resource-type": ["document"], "load-context": ["top-frame"]},
                      "action": {"type": "ignore-previous-rules"}})
        return rules


def covered(rules):
    """Drops a host rule when a rule for a host it is under, with the same
    conditions, is there: `||ads.example^` makes `||x.ads.example^` moot."""
    hosts = {}
    for rule in rules:
        uf = rule["trigger"]["url-filter"]
        if rule["action"]["type"] == "block" and uf.startswith(HOST_START) and uf.endswith("[:/]"):
            host = uf[len(HOST_START):-4].replace("\\.", ".")
            if re.fullmatch(r"[a-z0-9.-]+", host):
                rest = json.dumps({k: v for k, v in rule["trigger"].items() if k != "url-filter"}, sort_keys=True)
                hosts.setdefault(rest, set()).add(host)
    out = []
    for rule in rules:
        uf = rule["trigger"]["url-filter"]
        if rule["action"]["type"] == "block" and uf.startswith(HOST_START) and uf.endswith("[:/]"):
            host = uf[len(HOST_START):-4].replace("\\.", ".")
            rest = json.dumps({k: v for k, v in rule["trigger"].items() if k != "url-filter"}, sort_keys=True)
            names = hosts.get(rest, set())
            parts = host.split(".")
            if any(".".join(parts[i:]) in names for i in range(1, len(parts) - 1)):
                continue
        out.append(rule)
    return out


def unique(rules):
    seen, out = set(), []
    for rule in rules:
        key = json.dumps(rule, sort_keys=True)
        if key not in seen:
            seen.add(key)
            out.append(rule)
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    src = Path(args[0]) if args else ROOT / "build" / "lists-src"
    out = Path(args[1]) if len(args) > 1 else ROOT / "build" / "ShieldLists"
    fetch(src, "--refresh" in sys.argv)

    rules = Rules()
    versions = []
    for title, name, url in SOURCES:
        text = (src / name).read_text(encoding="utf-8", errors="replace")
        versions.append({"name": title, "version": header(text, "Version"), "home": "https://easylist.to/",
                         "licence": "CC BY-SA 3.0", "authors": "The EasyList authors"})
        rules.read(text)
    blocks = covered(unique(rules.blocks))
    tail = unique(rules.tail())
    room = CHUNK - len(tail) - 64  # Moyur adds its own few at the end (ShieldLists.swift)
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("*.json"):
        old.unlink()
    chunks = []

    def write(name, body):
        data = json.dumps(body, sort_keys=True, separators=(",", ":")).encode()
        (out / name).write_bytes(data)
        chunks.append({"file": name, "rules": len(body), "sha256": hashlib.sha256(data).hexdigest()})

    for n, i in enumerate(range(0, len(blocks), room), 1):
        write(f"network-{n}.json", blocks[i:i + room] + tail)
    hiding = unique(rules.cosmetic())
    for n, i in enumerate(range(0, len(hiding), CHUNK - 64), 1):
        write(f"hiding-{n}.json", hiding[i:i + CHUNK - 64])

    manifest = {"format": 1, "sources": versions, "chunks": chunks}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n")
    total = sum(c["rules"] for c in chunks)
    print(f"shield lists: {len(blocks)} blocks, {len(tail)} exceptions per network chunk, "
          f"{len(hiding)} hiding rules ({len(rules.general)} general selectors), {total} rules in "
          f"{len(chunks)} chunks; {rules.skipped} lines not convertible, {rules.left} left out by section")


if __name__ == "__main__":
    main()
