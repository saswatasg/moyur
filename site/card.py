#!/usr/bin/env python3
"""Draws the card shown where a link to the site is shared (site/src/img/og.jpg,
1200 by 630): the first screen itself, its train open and its one line, with
nothing to press. Needs the site served (`python3 site/serve.py`) and Python's
playwright: `python3 site/card.py`."""
import io
import sys
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright

OUT = Path(__file__).resolve().parent / "src" / "img" / "og.jpg"
LOOK = """
.top nav, .top .button, .hero .actions, .hero .meta, .hero .lede, .hero .window, .hero .said, .pill, .floor { display: none !important; }
.top .wrap { justify-content: center; width: 100%; }
.top { height: 0; z-index: 50; }
.top .lockup { position: fixed; left: 0; right: 0; bottom: 64px; }
.top .lockup svg { height: 46px; margin: 0 auto; }
.hero .copy { top: 200px !important; }
.hero h1 { font-size: 92px !important; }
"""
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 1200, "height": 630}, device_scale_factor=1)
    page.add_init_script("addEventListener('DOMContentLoaded',()=>{const s=document.createElement('style');s.textContent=%r;document.head.append(s)})" % LOOK)
    page.goto(sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8642/")
    page.wait_for_timeout(5500)
    shot = page.screenshot()
    browser.close()
# Some apps show no picture over 300 KB.
Image.open(io.BytesIO(shot)).convert("RGB").save(OUT, quality=90, optimize=True, progressive=True, subsampling=0)
print(OUT.name, OUT.stat().st_size // 1024, "KB")
