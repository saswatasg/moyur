#!/usr/bin/env python3
"""Choosing what comes over, one thing at a time, in a hidden probe.

Every kind starts with all of it ticked; its list (ImportPicks.swift) can
leave single bookmarks, folders, sites, passwords and open tabs behind, and
a file another browser exported is listed and chosen from the same way.

Build first (`./build.sh`), then `python3 Tests/import_picks.py`. A made-up
Chromium browser (Naver Whale) and a made-up bookmarks file are written into
this world's own folder, never a real browser's. Passwords are read from the
made-up profile's own "Safe Storage" file, as a test run does, and only
counted: none is saved.
"""
import json
import os
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
from imported_autofill import chromium_profile  # noqa: E402

sv.use("import-picks")

WHALE = "Naver Whale"


def whale():
    root = f"{sv.SUPPORT}/Import/Naver/Whale"
    chromium_profile(root, "probe-passphrase", [
        ("https://mail.example/login", "https://mail.example/", "me@mail.example", "one"),
        ("https://bank.example/", "https://bank.example/", "me", "two"),
        ("https://shop.example/", "https://shop.example/", "me", "three"),
    ])
    folder = f"{root}/Default"
    bar = {"type": "folder", "name": "Bar", "children": [
        {"type": "url", "name": "Whale page", "url": "https://whale-page.example/"},
        {"type": "folder", "name": "News", "children": [
            {"type": "url", "name": "Paper", "url": "https://paper.example/"},
            {"type": "url", "name": "Radio", "url": "https://radio.example/"}]},
        {"type": "folder", "name": "Work", "children": [
            {"type": "url", "name": "Wiki", "url": "https://wiki.example/"}]}]}
    Path(f"{folder}/Bookmarks").write_text(json.dumps({"roots": {"bookmark_bar": bar}}))
    db = sqlite3.connect(f"{folder}/History")
    db.execute("""CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, visit_count INTEGER,
        typed_count INTEGER, last_visit_time INTEGER, hidden INTEGER)""")
    db.executemany("INSERT INTO urls VALUES (?,?,?,?,0,?,0)", [
        (1, "https://often.example/a", "A", 9, 13370000000000000),
        (2, "https://often.example/b", "B", 3, 13370000000000000),
        (3, "https://rarely.example/", "R", 1, 13370000000000000),
        (4, "https://www.secret.example/", "S", 2, 13370000000000000),
    ])
    db.commit(); db.close()


def bookmarks_file():
    path = f"{sv.SUPPORT}/exported.html"
    Path(path).write_text("""<!DOCTYPE NETSCAPE-Bookmark-file-1>
<DL><p>
<DT><H3>Recipes</H3>
<DL><p>
<DT><A HREF="https://dal.example/">Dal</A>
<DT><A HREF="https://roti.example/">Roti</A>
</DL><p>
<DT><A HREF="https://alone.example/">Alone</A>
</DL><p>
""")
    return path


def titles(nodes):
    out = []
    for node in nodes:
        out.append(node["title"])
        out += titles(node.get("children") or [])
    return out


def main():
    t = sv.T()
    try:
        sv.setup()
        whale()
        sv.launch()

        # Bookmarks: the tree as the list shows it, keyed by where each stands.
        rows = sv.cmd({"do": "import-list", "from": WHALE, "kind": "bookmarks"})
        names = titles(rows["rows"])
        # The bar's own links and folders come at the top, as Chromium's reader brings them.
        t.ok("the bookmarks list holds folders and links", {"Whale page", "News", "Paper", "Work", "Wiki"} <= set(names), names)
        t.ok("…with a key for each link", len(rows["leaves"]) == 4, rows["leaves"])
        news = next(c for c in rows["rows"] if c["title"] == "News")
        t.ok("a folder lists its links", [c["title"] for c in news["children"]] == ["Paper", "Radio"], news)
        out = sv.cmd({"do": "import", "from": WHALE, "what": ["bookmarks"],
                      "leave": {"bookmarks": [c["id"] for c in news["children"]]}})
        added = (out.get("bookmarks") or {}).get("added")
        t.ok("leaving a whole folder out brings the rest", added == 2, out.get("bookmarks"))

        # History: by site, most visited first, www. dropped.
        rows = sv.cmd({"do": "import-list", "from": WHALE, "kind": "history"})
        sites = [r["title"] for r in rows["rows"]]
        t.ok("history is listed by site, busiest first", sites[:1] == ["often.example"] and "secret.example" in sites, sites)
        out = sv.cmd({"do": "import", "from": WHALE, "what": ["history"], "leave": {"history": ["h:secret.example"]}})
        t.ok("a site left out stays behind", out.get("places") == 3, out.get("places"))

        # Passwords: the sites are listed without asking for the key.
        before = sv.cmd({"do": "import-preview"}).get("keyAskedEver")
        rows = sv.cmd({"do": "import-list", "from": WHALE, "kind": "passwords"})
        hosts = [r["title"] for r in rows["rows"]]
        t.ok("password sites are listed", hosts == ["bank.example", "mail.example", "shop.example"], hosts)
        t.ok("…without the key being asked for", sv.cmd({"do": "import-preview"}).get("keyAskedEver") == before)

        # A file: listed, then brought in without what was unticked.
        path = bookmarks_file()
        listed = sv.cmd({"do": "import-file-list", "path": path})
        t.ok("a file's bookmarks are listed", len(listed["bookmarks"]) == 3, listed)
        took = sv.cmd({"do": "import-file", "path": path, "leave": {"bookmarks": [listed["bookmarks"][0]]}})
        t.ok("a file brings only what was ticked", took.get("bookmarks") == 2, took)

        # The sheet: everything on to begin with, a list open on Choose.
        sv.cmd({"do": "ui", "importlist": "bookmarks", "import": WHALE})
        t.ok("the sheet opens", sv.cmd({"do": "probe"}).get("import") is True)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
