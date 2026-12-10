#!/usr/bin/env python3
"""Settings › Agents, the seventh page (0.4), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_settings.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio; the
window's question is answered through the bench's `agents` verb, which only
a test run has.

Checked: the page sits between Tools and Advanced with its three groups,
and Developer no longer holds the agent rows; Find a setting reaches them
there. The bridge, Moyur not listening, points the agent at the page. Clear
empties the agents' shared profile and nothing else; "Fresh each time"
gives each session a profile of its own. What agents did: a log per
session, the person's yes in it, tokens, card numbers and codes masked,
refusals kept, nothing older than 7 days, all of it exported as JSON.
"""
import os
import re
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-settings")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
SEEN = {}
# A cookie of this run's own: test stores outlive a run.
NAME = f"s{int(time.time())}"


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        headers = []
        if url.path == "/form":
            body = ('<!doctype html><title>Form</title><h1>Form</h1>'
                    '<label>Note <input name="note" type="text"></label>')
        elif url.path == "/set":
            who = parse_qs(url.query).get("who", [""])[0]
            headers.append(("Set-Cookie", f"{NAME}={who}; Path=/; Max-Age=3600"))
            body = f"<!doctype html><title>Set</title><h1>Signed in as {who}</h1>"
        else:
            cookie = self.headers.get("Cookie", "")
            SEEN[url.query or "-"] = "; ".join(c.strip() for c in cookie.split(";") if c.strip().startswith(NAME + "="))
            body = f"<!doctype html><title>Who {url.query}</title><h1>Who</h1>"
        data = body.encode()
        self.send_response(200)
        for k, v in headers:
            self.send_header(k, v)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


class Client:
    def __init__(self, name):
        self.p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}})

    def rpc(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        out = json.loads(self.p.stdout.readline())
        return out.get("result", out)

    def tool(self, name, **args):
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        content = out.get("content") or [{}]
        return content[0].get("text", ""), bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def waited(predicate, within=15):
    until = time.time() + within
    while time.time() < until:
        got = predicate()
        if got:
            return got
        time.sleep(0.2)
    return None


def let_in(client):
    """Its first call asks; allowed; the answer."""
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=client.tool("tabs")))
    thread.start()
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)
    return box.get("out", ("", True))


def main():
    t = sv.T()
    clients = []
    try:
        sv.setup(agents=True)
        subprocess.run(["defaults", "delete", sv.SUITE, "agentProfile"], stderr=subprocess.DEVNULL)

        # ---- Moyur not listening: the bridge says where to turn it on
        lone = Client("alpha")
        out, err = lone.tool("tabs")
        lone.close()
        t.ok("not listening, the bridge points at Settings › Agents", err and "Settings › Agents" in out, out)

        sv.launch()

        # ---- the page
        s = sv.cmd({"do": "settings"})
        rooms = [r["title"] for r in s["rooms"]]
        t.ok("Agents is a page of its own, between Tools and Advanced", rooms[-3:] == ["Tools", "Agents", "Advanced"], rooms)
        parts = next((r["parts"] for r in s["rooms"] if r["id"] == "agents"), [])
        t.ok("…with its three groups", parts == ["agentsin", "agentwork", "agentdoor"], parts)
        on_page = [i["id"] for i in s["items"] if i.get("room") == "agents"]
        t.ok("…holding every agent row",
             on_page == ["agents", "agents.connect", "agents.command", "agents.profile", "agents.light", "agents.allowance",
                         "agents.uploads", "agents.tools", "agents.activity", "agents.http"], on_page)
        dev = [i["id"] for i in s["items"] if i["group"] == "developer"]
        t.ok("Developer keeps its own rows only", not any(x.startswith("agents") for x in dev), dev)
        found = sv.cmd({"do": "settings", "find": "connect an agent"}).get("found", [])
        t.ok("Find a setting reaches Connect there", any(f["id"] == "agents.connect" and f["page"] == "agents" for f in found), found)
        found = sv.cmd({"do": "settings", "find": "upload folder"}).get("found", [])
        t.ok("…and the upload folders", any(f["id"] == "agents.uploads" for f in found), found)

        # ---- Clear empties the agents' profile
        a = Client("alpha"); clients.append(a)
        let_in(a)
        a.tool("open", url=f"{BASE}/set?who=agent", look="none")
        a.tool("open", url=f"{BASE}/who?before", look="none")
        t.ok("an agent signed in, in the shared profile", SEEN.get("before") == f"{NAME}=agent", SEEN)
        cleared = agents("clear-profile")
        t.ok("Clear answers once done", cleared.get("cleared") is True, cleared)
        a.tool("open", url=f"{BASE}/who?after", look="none")
        t.ok("…and the sign-in is gone", SEEN.get("after") == "", SEEN)
        sv.cmd({"do": "open", "url": f"{BASE}/set?who=person"})
        time.sleep(1)
        cleared = agents("clear-profile")
        sv.cmd({"do": "open", "url": f"{BASE}/who?yours"})
        t.ok("…yours untouched", waited(lambda: SEEN.get("yours") == f"{NAME}=person", 10), SEEN)
        a.close()

        # ---- Fresh each time
        b = Client("beta"); clients.append(b)
        let_in(b)
        b.tool("open", url=f"{BASE}/set?who=shared", look="none")
        b.close()
        waited(lambda: not agents().get("sessions"), 10)
        subprocess.run(["defaults", "write", sv.SUITE, "agentProfile", "ephemeral"])
        c = Client("gamma"); clients.append(c)
        let_in(c)
        out, err = c.tool("open", url=f"{BASE}/who?fresh", look="none")
        t.ok("Fresh each time: a session sees nothing kept", not err and SEEN.get("fresh") == "", (out[:120], SEEN))
        mine = next((x for x in agents().get("sessions", []) if x["client"] == "gamma"), {})
        t.ok("…its profile says so", mine.get("profile") == "ephemeral", mine)
        c.close()
        subprocess.run(["defaults", "delete", sv.SUITE, "agentProfile"])
        waited(lambda: not agents().get("sessions"), 10)
        d = Client("delta"); clients.append(d)
        let_in(d)
        d.tool("open", url=f"{BASE}/who?shared", look="none")
        t.ok("Shared again: the sign-in kept is there", SEEN.get("shared") == f"{NAME}=shared", SEEN)

        # ---- What agents did
        d.tool("open", url=f"{BASE}/who?token=abc123secret&lang=en", look="none")
        form, _ = d.tool("open", url=f"{BASE}/form")
        note = re.search(r"(e\w+) textbox", form)
        here = form.split(" ")[0]
        typed, err = d.tool("act", page=here, steps=f"type {note.group(1) if note else 'e1'} 4111 1111 1111 1111")
        t.ok("the agent types into a plain field", not err, (form[:200], typed[:200]))
        d.tool("act", page=here, steps=f"type {note.group(1) if note else 'e1'} 482913")
        refused, err = d.tool("open", url="file:///etc/hosts")
        old = Path(sv.SUPPORT) / "Agent/Activity/1000000000-s-old000.jsonl"
        old.parent.mkdir(parents=True, exist_ok=True)
        old.write_text('{"client":"old","program":"x","session":"s-old000","started":"2001-09-09T01:46:40Z"}\n')
        eight_days = time.time() - 8 * 86400
        os.utime(old, (eight_days, eight_days))
        time.sleep(1)
        log = agents("activity").get("sessions", [])
        names = [x["header"]["client"] for x in log]
        t.ok("a log per session, newest first", names[:4] == ["delta", "gamma", "beta", "alpha"], names)
        mine = log[0]["entries"] if log else []
        said = json.dumps(mine, ensure_ascii=False)
        t.ok("…the person's yes in it", any(e["tool"] == "connect" and e.get("approved") == "the person" for e in mine), mine[:2])
        t.ok("…each step with how it went", any(e["tool"] == "open" and e["result"] == "ok" for e in mine), mine)
        t.ok("…a sign-in token masked in an address", "abc123secret" not in said and "token=•••" in said and "lang=en" in said, said[:600])
        t.ok("…a card number all but its last four", "4111 1111 1111 1111" not in said and "•••• 1111" in said, said[-800:])
        t.ok("…a code masked", "482913" not in said, said[-400:])
        t.ok("…and a refusal kept", any(e["result"] != "ok" and "file" in e["args"].get("url", "") for e in mine), mine[-2:])
        t.ok("…nothing of the page's words", "Signed in as" not in json.dumps(log), "")
        t.ok("older than 7 days, gone", not old.exists() and "old" not in names, names)
    finally:
        for client in clients:
            client.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
