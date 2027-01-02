#!/usr/bin/env python3
"""Anonymous usage and crash reports (UsageReports.swift), checked in a
hidden probe, against a stand-in for the site's functions.

Build first (`./build.sh`), then `python3 Tests/usage_reports.py`. Needs
node. The app starts hidden in a world of its own, with MOYUR_USAGE_URL
naming Tests/usage_server.js on this Mac (a test world sends nowhere else),
is driven through ./bench's socket and quit; its world is removed afterwards.

Checks: nothing goes before Moyur has told the person; a page's address,
title and words appear nowhere in the report; counts are ranges; a report
sent is kept with its day and no internet address, and the week's counts
start again; turned off, what was counted is thrown away and nothing goes;
the server takes addresses, emails and home folders out of what it keeps;
the dashboard asks for its password, then draws, and hands the reports over
as JSON. `--pictures DIR` also saves the welcome's last page and the card
after the update, as they say it.
"""
import base64
import json
import os
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("usage-tests")
PORT = 8791
SERVER = f"http://127.0.0.1:{PORT}"
SECRET = "plover-quartz-7713"
PAGE_PORT = 8792


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        body = f"<!doctype html><title>{SECRET} title</title><p>{SECRET} words</p>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def launch():
    """sv.launch, with the reports' address handed over too."""
    if os.path.exists(sv.SOCK):
        os.remove(sv.SOCK)
    before = sv.running()
    subprocess.run(["open", "-n", "-g", "-j", "--env", f"MOYUR_PROBE={sv.W}",
                    "--env", f"MOYUR_USAGE_URL={SERVER}/api/usage", sv.APP])
    for _ in range(150):
        if os.path.exists(sv.SOCK):
            break
        time.sleep(0.1)
    time.sleep(2)
    sv.started.update((sv.running() - before) & sv.holding())


def kept():
    with urllib.request.urlopen(f"{SERVER}/lists") as answer:
        return json.load(answer)


def usage(**f):
    return sv.cmd({"do": "usage", **f})


def get(path, password=None):
    request = urllib.request.Request(SERVER + path)
    if password is not None:
        request.add_header("Authorization", "Basic " + base64.b64encode(f"me:{password}".encode()).decode())
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, answer.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def post(body):
    request = urllib.request.Request(f"{SERVER}/api/usage", data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status
    except urllib.error.HTTPError as error:
        return error.code


def wait_for(count, within=8):
    for _ in range(int(within * 10)):
        if kept()["requests"] >= count:
            return True
        time.sleep(0.1)
    return False


def reports(t):
    sv.setup()
    launch()
    first = usage()
    t.ok("on unless turned off", first["on"] is True, first)
    t.ok("a new world hasn't been told", first["told"] is False, first)
    t.ok("sends to the probe's own server", first["endpoint"] == f"{SERVER}/api/usage", first["endpoint"])

    tab = sv.cmd({"do": "open", "url": f"http://127.0.0.1:{PAGE_PORT}/{SECRET}/page?q={SECRET}"})
    time.sleep(2.5)
    usage(note="reader")
    usage(note="reader")
    usage(note="devicePreview")
    usage(agent="Claude Code 2.1")
    usage(agent="My own script")
    usage(movedFrom="Google Chrome")
    usage(movedFrom="Some Browser 3")
    usage(agentTool="click")
    usage(agentTool="not a tool!")
    usage(note="problem.update.Refused3")
    report = usage()["report"]
    text = json.dumps(report)
    t.ok("no page's address, title or words in the report", SECRET not in text and "127.0.0.1" not in text, tab)
    t.ok("uses counted", report["use"].get("reader") == 2 and report["use"].get("devicePreview") == 1, report["use"])
    t.ok("agents counted by kind only", report["agents"] == {"claude": 1, "other": 1}, report["agents"])
    ranges = {"0", "1", "2-4", "5-9", "10-19", "20-49", "50-99", "100-249", "250+"}
    t.ok("tab counts are ranges", all(v in ranges for v in report["tabs"].values()), report["tabs"])
    mac = report["mac"]
    t.ok("the Mac: kind, memory, storage", mac["family"] != "" and mac["memoryGB"] > 0 and mac["storage"].endswith(("GB", "TB", "TB+")), mac)
    t.ok("the layout and features are there", "address" in report["layout"] and "blocking" in report["features"], report.keys())
    t.ok("settings changed are switches or Moyur's own names",
         all(isinstance(v, bool) or (isinstance(v, str) and len(v) <= 16) for v in report["settings"].values()), report["settings"])
    t.ok("an identifier that is a random UUID", len(report["id"]) == 36, report["id"])
    # 1.7.0's fields.
    t.ok("schema 2", report.get("schema") == 2, report.get("schema"))
    install = report.get("install", {})
    t.ok("the month first set up, as YYYY-MM", len(install.get("month", "")) == 7 and install["month"][4] == "-", install)
    t.ok("brought over from: browsers by kind only", install.get("movedFrom") == ["chrome", "other"], install)
    activity = report.get("activity", {})
    t.ok("the page loaded counts, as a range", activity.get("pages") == "1-9", activity)
    t.ok("the week's use is all ranges", all(isinstance(v, str) for v in activity.values())
         and set(activity) == {"hoursOpen", "launches", "pages", "searches", "downloads", "blocked", "mostTabs"}, activity)
    t.ok("accessibility switches as true or false", report.get("accessibility") and all(isinstance(v, bool) for v in report["accessibility"].values()),
         report.get("accessibility"))
    t.ok("agent steps by Moyur's tool names only", report["use"].get("agent.tool.click") == 1
         and not any("not a tool" in k for k in report["use"]), report["use"])
    t.ok("extensions: store IDs only", isinstance(report.get("extensions"), list), report.get("extensions"))

    usage(send=True)
    time.sleep(2)
    t.ok("nothing goes before Moyur has said so", kept()["requests"] == 0, kept())

    usage(told=True, send=True)
    t.ok("told, the report goes", wait_for(1), kept())
    lists = kept()["lists"]
    stored = [json.loads(x) for key, items in lists.items() if key.startswith("usage:") for x in items]
    t.ok("kept once, in its month's list", len(stored) == 1, list(lists))
    if stored:
        one = stored[0]
        t.ok("kept with its day, not its time", len(one.get("day", "")) == 10, one.get("day"))
        t.ok("no internet address kept", "127.0.0.1" not in json.dumps(one) and "ip" not in one, [k for k in one])
        t.ok("kept as sent", one["use"].get("reader") == 2 and one["mac"]["memoryGB"] == mac["memoryGB"], one["use"])
        t.ok("kept with the country, not the address", one.get("country") == "IN", one.get("country"))
        sent = [e for b in kept()["posthog"] for e in b["batch"]]
        weekly = [e for e in sent if e["event"] == "weekly report"]
        t.ok("passed on to PostHog as events", len(weekly) == 1 and weekly[0]["distinct_id"] == one["id"], [e["event"] for e in sent])
        if weekly:
            p = weekly[0]["properties"]
            t.ok("PostHog gets the day at midnight, no time of sending", weekly[0]["timestamp"] == one["day"] + "T00:00:00Z", weekly[0]["timestamp"])
            t.ok("PostHog gets no address, makes no person, looks up no place",
                 "$ip" not in p and p.get("$process_person_profile") is False and p.get("$geoip_disable") is True
                 and "127.0.0.1" not in json.dumps(sent), sorted(p)[:8])
            t.ok("its properties: country, install month, the week", p.get("country") == "IN" and p.get("install.month") == one["install"]["month"]
                 and p.get("activity.pages") == "1-9", {k: p.get(k) for k in ("country", "install.month", "activity.pages")})
        uses = {e["properties"]["feature"]: e["properties"]["count"] for e in sent if e["event"] == "feature used"}
        t.ok("each feature used is an event with its count", uses.get("reader") == 2 and uses.get("devicePreview") == 1, uses)
        problems = [e["properties"] for e in sent if e["event"] == "problem"]
        t.ok("a failure is an event by area and code", any(p["area"] == "update" and p["code"] == "Refused3" for p in problems), problems)
        t.ok("nothing from the page reaches PostHog", SECRET not in json.dumps(sent), "")
    time.sleep(0.5)
    after = usage()["report"]
    t.ok("the week's counts start again", after["use"] == {} and after["agents"] == {}, after["use"])

    usage(note="split")
    usage(on=False)
    off = usage(note="split")
    t.ok("turned off, what was counted is thrown away", off["report"]["use"] == {}, off["report"]["use"])
    usage(send=True)
    time.sleep(2)
    t.ok("turned off, nothing goes", kept()["requests"] == 1, kept()["requests"])
    usage(on=True)
    sv.quit()


def server(t):
    """The server's own checks, without the app."""
    status = post({"kind": "diagnostic", "schema": 1, "id": "0" * 8 + "-0000-4000-8000-" + "0" * 12,
                   "report": {"crashDiagnostics": [{"diagnosticMetaData": {"exceptionType": 1, "signal": 11,
                              "note": "opened https://example.com/x", "mail": "someone@example.com",
                              "file": "/Users/someone/Desktop/a.pdf"},
                              "callStackTree": {"callStacks": [{"threadAttributed": True, "callStackRootFrames": [
                                  {"binaryName": "libsystem", "offsetIntoBinaryTextSegment": 10,
                                   "subFrames": [{"binaryName": "Moyur", "offsetIntoBinaryTextSegment": 4096}]}]}]}}]}})
    t.ok("a crash report is taken", status == 200, status)
    diag = [json.loads(x) for key, items in kept()["lists"].items() if key.startswith("diag:") for x in items]
    text = json.dumps(diag)
    t.ok("addresses, emails and home folders taken out", "example.com" not in text and "/Users/" not in text and "[removed]" in text, text[:300])
    t.ok("a report of another kind is refused", post({"kind": "pages", "schema": 1, "id": "x"}) == 400)

    status, _ = get("/api/stats")
    t.ok("the dashboard asks for its password", status == 401, status)
    status, _ = get("/api/stats", "wrong")
    t.ok("the wrong password is refused", status == 401, status)
    status, html = get("/api/stats", "probe")
    t.ok("the dashboard draws", status == 200 and "Moyur usage" in html and "Macs reporting this month" in html, html[:200])
    t.ok("its crash places name Moyur's frame", "Moyur+0x1000" in html, "")
    status, raw = get("/api/stats?format=json", "probe")
    data = json.loads(raw) if status == 200 else {}
    t.ok("the reports, as JSON", len(data.get("usage", [])) == 1 and len(data.get("diagnostics", [])) == 1, status)
    status, table = get("/api/stats?format=csv&table=features", "probe")
    t.ok("a CSV table of features used", status == 200 and table.startswith("event,mac_month_id,day") and "reader" in table, table[:200])
    status, table = get("/api/stats?format=csv&table=crashes", "probe")
    t.ok("a CSV table of crashes, by place", status == 200 and "Moyur+0x1000" in table, table[:300])
    status, _ = get("/api/stats?format=csv&table=nothing", "probe")
    t.ok("an unknown table is refused", status == 400, status)
    before = [e["uuid"] for b in kept()["posthog"] for e in b["batch"]]
    month = time.strftime("%Y-%m", time.gmtime())
    status, said = get(f"/api/stats?send={month}", "probe")
    after = [e["uuid"] for b in kept()["posthog"] for e in b["batch"]][len(before):]
    t.ok("a month sent to PostHog again, as the same events", status == 200 and after and set(after) <= set(before), (status, said, len(after)))
    status, said = get("/api/stats?check=posthog", "probe")
    t.ok("the key check says PostHog takes it, without showing it", status == 200 and "takes the key" in said and "phc_probe_only" not in said, said)
    status, _ = get("/api/stats?send=now", "wrong")
    t.ok("sending again needs the password", status == 401, status)
    if "--pictures" in sys.argv:
        folder = Path(sys.argv[sys.argv.index("--pictures") + 1])
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "dashboard.html").write_text(html)


def pictures(t):
    folder = Path(sys.argv[sys.argv.index("--pictures") + 1]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    sv.setup()
    launch()
    out = sv.cmd({"do": "news", "path": str(folder / "card.png")})
    t.ok("the card after the update, drawn", (folder / "card.png").exists(), out)
    t.ok("the card said so", usage()["told"] is True, "")
    sv.cmd({"do": "ui", "welcomepage": "4"})
    time.sleep(3)
    sv.cmd({"do": "picture", "path": str(folder / "welcome.png"), "page": False, "settle": 1.5})
    t.ok("the welcome's last page, drawn", (folder / "welcome.png").exists(), "")
    sv.quit()


def main():
    node = subprocess.Popen(["node", str(Path(__file__).resolve().parent / "usage_server.js"), str(PORT)],
                            stdout=subprocess.PIPE, text=True)
    pages = ThreadingHTTPServer(("127.0.0.1", PAGE_PORT), Page)
    threading.Thread(target=pages.serve_forever, daemon=True).start()
    t = sv.T()
    try:
        if node.stdout.readline().strip() != "ready":
            sys.exit("Tests/usage_server.js didn't start")
        reports(t)
        server(t)
        if "--pictures" in sys.argv:
            pictures(t)
    finally:
        t.done()
        sv.finish()
        node.terminate()
        pages.shutdown()
    return 1 if t.failed else 0


if __name__ == "__main__":
    if sys.platform != "darwin":
        sys.exit("Tests/usage_reports.py requires macOS and a built Moyur.app")
    sys.exit(main())
