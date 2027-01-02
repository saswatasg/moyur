"""A site known to be dangerous (DangerousSites.swift): not loaded, Moyur's
own warning in its place, a way back to the page before, and a way through.

Needs the network: the site is Google's own test page for these warnings,
harmless, and on every browser's list. Build first (`./build.sh debug`), then
`python3 Tests/dangerous_sites.py`.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("dangerous-sites")
BAD = "https://testsafebrowsing.appspot.com/s/phishing.html"
GOOD = "https://example.com/"


def wait(test, seconds=12):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if test(): return True
        except RuntimeError: pass
        time.sleep(0.3)
    return False


def quiet(tab):
    """The page there isn't the dangerous one, or no page answers at all."""
    try: return sv.ev(tab, "location.href") != BAD
    except Exception: return True


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        tab = sv.sp("open", url=GOOD)["resultID"]
        sv.sp("select", id=tab)
        wait(lambda: sv.ev(tab, "document.readyState + location.href") == "complete" + GOOD)
        danger = lambda **f: sv.cmd({"do": "danger", "id": tab, **f})
        t.ok("an ordinary page has no warning", not danger()["shown"], danger())
        sv.cmd({"do": "go", "id": tab, "url": BAD})
        t.ok("a dangerous one is stopped, with Moyur's own page", wait(lambda: danger()["shown"]), danger())
        time.sleep(2)
        t.ok("nothing of it is running", quiet(tab), "its page answers")
        t.ok("and nothing is on its way", not danger()["loading"], danger())
        t.ok("the tab says where it was going", danger()["address"] == BAD, danger())
        danger(action="back")
        wait(lambda: not danger()["shown"], 6); time.sleep(1)
        r = danger()
        t.ok("back is the page before, still there", not r["shown"] and r["address"] == GOOD and sv.ev(tab, "location.href") == GOOD, r)
        sv.cmd({"do": "go", "id": tab, "url": BAD})
        t.ok("warned about again", wait(lambda: danger()["shown"]), danger())
        danger(action="anyway")
        t.ok("Open Anyway opens it", wait(lambda: sv.ev(tab, "location.href") == BAD), danger())
        time.sleep(1)
        t.ok("and the next site is looked up as ever", danger()["checks"] and not danger()["shown"], danger())
        sv.cmd({"do": "go", "id": tab, "url": BAD.replace("phishing", "malware")})
        t.ok("that site isn't asked about twice", wait(lambda: sv.ev(tab, "location.href").endswith("malware.html")) and not danger()["shown"], danger())
        # Again and again: the site may answer before the lookup does.
        for n in range(4):
            sv.finish(); sv.setup(); sv.launch()
            tab = sv.sp("open", url=GOOD)["resultID"]
            sv.sp("select", id=tab)
            wait(lambda: sv.ev(tab, "document.readyState + location.href") == "complete" + GOOD)
            sv.cmd({"do": "go", "id": tab, "url": BAD})
            up = wait(lambda: danger()["shown"]); time.sleep(1.5)
            still = danger()["shown"] and quiet(tab)
            danger(action="back"); wait(lambda: not danger()["shown"], 6); time.sleep(1)
            t.ok(f"round {n + 1}: stopped, quiet, and back", up and still and sv.ev(tab, "location.href") == GOOD, [up, still, danger()])
        # A link in a new tab, with nothing behind it.
        sv.finish(); sv.setup(); sv.launch()
        tab = sv.sp("open", url=BAD)["resultID"]
        sv.sp("select", id=tab)
        t.ok("a tab opened at one is stopped too", wait(lambda: danger()["shown"]), danger())
        t.ok("with nothing to go back to", not danger()["hasBack"], danger())
        danger(action="back"); time.sleep(1)
        t.ok("so it closes", tab not in [x["id"] for x in sv.sp("state")["tabs"]])
    finally:
        sv.finish()
    t.done()


if __name__ == "__main__":
    main()
