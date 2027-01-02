"""Settings › Advanced (AdvancedSettings.swift): each control does what it
says on a page already open, one list has every site with a choice of its
own, and a reset takes back what was chosen and nothing that was made.

Build first (`./build.sh debug`), then `python3 Tests/advanced_settings.py`.
"""
import http.server
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("advanced-settings")
PAGE = b"""<!DOCTYPE html><html lang=en><title>Tiny</title><body><span id=t style="font-size:6px">mmmmmmmmmm</span>
<script>document.title = 'Ran'</script></body></html>"""


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(PAGE)))
        self.end_headers()
        self.wfile.write(PAGE)

    def log_message(self, *a): pass


def adv(**f): return sv.cmd({"do": "advanced", **f})


def main():
    t = sv.T()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://localhost:{server.server_address[1]}/"
    try:
        sv.setup(**{"sidebar.roomy": True, "privacy.lock": False})
        sv.launch()
        a = adv()
        t.ok("nothing set to begin with", not a["changed"] and a["scripts"] and a["lock"] == 300 and a["engine"] == "duckduckgo", a)
        tab = sv.sp("open", url=base)["resultID"]
        sv.sp("select", id=tab)
        time.sleep(1.5)
        wide = lambda: sv.ev(tab, "document.getElementById('t').getBoundingClientRect().width")
        small = wide()
        adv(set={"text": 18}); time.sleep(0.6)
        big = wide()
        t.ok("smallest text reaches the page that is open", big > small * 2.5, [small, big])
        adv(set={"text": 0}); time.sleep(0.6)
        t.ok("and goes again", abs(wide() - small) < 1, wide())
        t.ok("scripts run", sv.ev(tab, "document.title") == "Ran")
        adv(set={"scripts": False})
        other = sv.sp("open", url=base + "still")["resultID"]
        time.sleep(1.2)
        name = next((x.get("title") for x in sv.sp("state")["tabs"] if x["id"] == other), None)
        t.ok("off, a page's own scripts don't", name == "Tiny", name)
        a = adv(set={"turns": 4, "lock": 0, "engine": "brave", "tab": True, "print": True})
        t.ok("how many load at once", a["turns"] == 4, a["turns"])
        t.ok("the private window locks only with the Mac", a["lock"] == -1, a["lock"])
        t.ok("and searches where it's told", a["engine"] == "brave")
        a = adv(set={"lock": 1})
        t.ok("or after a minute", a["lock"] == 60)
        a = adv(action="normal")
        t.ok("back to normal takes all of it back", not a["changed"] and a["scripts"] and a["lock"] == 300 and a["engine"] == "duckduckgo", a)

        # Sites
        sv.sp("select", id=tab)
        a = adv()
        t.ok("no site has anything of its own", a["sites"] == {}, a["sites"])
        t.ok("a reset names no lock, report or made thing",
             not {"privacy.lock", "usage.reports", "moyur.themes.custom", "search.keywords", "icloud.sync", "passwords.fill.prove"} & set(a["resets"]),
             a["resets"])
        t.ok("and does name what is chosen", {"look", "sidebar", "sidebar.roomy", "advanced.smallestText"} <= set(a["resets"]))
        t.ok("and the settings that lost their row, set long ago",
             {"links.show", "float.flicks", "foot.ask.hidden"} <= set(a["resets"]))

        # Reset, and the way back. The restart is this test's own.
        adv(set={"text": 14})
        a = adv(action="reset")
        t.ok("after a reset yours can be brought back", a["canBringBack"] and not a["changed"], a["canBringBack"])
        t.ok("choices are gone from the file", sv.cmd({"do": "settings"}) is not None and adv()["text"] == 0)
        a = adv(action="bringBack")
        t.ok("brought back as they were", a["text"] == 14 and not a["canBringBack"], a)

        # In Settings
        s = sv.cmd({"do": "settings", "find": "lighthouse"})
        t.ok("Page Check is found by the name people know", "advanced.check" in [f["id"] if isinstance(f, dict) else f for f in s["found"]], s["found"])
        sv.cmd({"do": "ui", "show": "moyur://settings/developer"}); time.sleep(0.6)
        t.ok("the old developer page opens Advanced", sv.cmd({"do": "settings"})["settingsPage"] == "advanced", sv.cmd({"do": "settings"})["settingsPage"])
    finally:
        sv.finish()
        server.shutdown()
    sites(t)
    t.done()


def sites(t):
    """Choices kept for single sites, written as Moyur writes them."""
    try:
        sv.setup()
        for args in (["zoom.big.example", "-float", "1.5"], ["autoplay.loud.example", "-bool", "true"], ["nofloat.loud.example", "-bool", "true"],
                     ["shield.paused", "-array", "ads.example"], ["tabs.awakeSites", "-array", "ads.example"],
                     ["passwords.never", "-array", "bank.example"], ["dusk.sites", "-dict", "big.example", "-bool", "true"]):
            subprocess.run(["defaults", "write", sv.SUITE, *args], check=True)
        sv.launch()
        a = adv()["sites"]
        t.ok("one list has every site and what is set there",
             a == {"big.example": ["Darkened", "Zoom 150%"], "loud.example": ["Plays sound by itself", "Videos don\u2019t float"],
                   "ads.example": ["Ads allowed", "Kept awake"], "bank.example": ["Passwords never saved"]}, a)
        a = adv(forget="big.example")["sites"]
        t.ok("Forget takes one site's away, and only its", set(a) == {"loud.example", "ads.example", "bank.example"}, a)
        for host in list(a): adv(forget=host)
        t.ok("and each of the others", adv()["sites"] == {}, adv()["sites"])
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
