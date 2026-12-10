#!/usr/bin/env python3
"""Several agents in Moyur at once (AgentControl sessions), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_sessions.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on and session_resume among its optional tools; each agent is the bridge
inside the app, spoken to over stdio; the window's questions are answered
through the bench's `agents` verb, which only a test run has.

Checked: four agents at once, a fifth turned away; each in a tab group of
its own, named for it, in a colour no other wears; none sees another's
tabs, even one allowed to see yours. Profiles: the agent profile is apart
from yours and shared by every agent; an ephemeral one is apart from both;
your own only with your yes, each session, its tab bordered. One profile a
session; eight tabs a session. Resume: a restarted client takes back its
tabs by the id `tabs` gave, under its own name only; the tool listed only
when turned on.
"""
import json
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-sessions")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
AGENT_SOCK = f"{sv.SUPPORT}/Agent/agent.sock"
SEEN = {}
# A cookie of this run's own: test stores outlive a run.
NAME = f"w{int(time.time())}"


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        cookie = self.headers.get("Cookie", "")
        headers = []
        if url.path == "/set":
            who = parse_qs(url.query).get("who", [""])[0]
            headers.append(("Set-Cookie", f"{NAME}={who}; Path=/; Max-Age=3600"))
            body = f"<!doctype html><title>Set</title><h1>Signed in as {who}</h1>"
        else:
            SEEN[url.query or "-"] = "; ".join(c.strip() for c in cookie.split(";") if c.strip().startswith(NAME + "="))
            body = f"<!doctype html><title>Who {url.query}</title><h1>Who</h1><p>cookie: {cookie or 'none'}</p>"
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
        self.lock = threading.Lock()
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}})

    def rpc(self, method, params=None):
        with self.lock:
            self.n += 1
            n = self.n
            self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params or {}}) + "\n")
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


def in_thread(fn):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=fn()))
    thread.start()
    return thread, box


def asking():
    return waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))


def let_in(client, tool="tabs", tabs=False, **args):
    """The first call asks; allowed; its answer."""
    thread, box = in_thread(lambda: client.tool(tool, **args))
    asking()
    agents("allow", tabs=tabs)
    thread.join(60)
    return box.get("out", ("", True))


def bench_tabs():
    return sv.cmd({"do": "tabs"})["tabs"]


def tab_at(fragment):
    return next((x for x in bench_tabs() if fragment in x["url"]), {})


def main():
    t = sv.T()
    clients = []
    try:
        sv.setup(agents=True)
        subprocess.run(["defaults", "write", sv.SUITE, "agentTools", "-array", "session_resume"])
        sv.launch()
        # The person signed in, in a tab of theirs.
        sv.cmd({"do": "open", "url": f"{BASE}/set?who=person"})
        time.sleep(1.5)

        # ---- several at once
        a = Client("alpha"); clients.append(a)
        out, err = let_in(a, tabs=True)
        out, err = a.tool("open", url=f"{BASE}/who?a")
        t.ok("the agent profile is apart from yours", not err and SEEN.get("a") == "", SEEN)
        out, err = a.tool("act", steps=f"go {BASE}/set?who=agent")
        b = Client("beta"); clients.append(b)
        let_in(b)
        out, err = b.tool("open", url=f"{BASE}/who?b")
        t.ok("…and shared by every agent: a sign-in one made is there for the next", SEEN.get("b") == f"{NAME}=agent", SEEN)
        c = Client("gamma"); clients.append(c)
        let_in(c)
        out, err = c.tool("open", url=f"{BASE}/who?c", profile="ephemeral")
        t.ok("an ephemeral session is apart from both", not err and SEEN.get("c") == "", SEEN)
        st = agents()
        allowed = [s for s in st.get("sessions", []) if s["state"] == "allowed"]
        t.ok("three agents allowed at once", len(allowed) == 3, st.get("sessions"))
        colours = [s["colour"] for s in allowed]
        t.ok("each in a colour of its own", len(set(colours)) == 3 and all(1 <= x <= 5 for x in colours), colours)
        t.ok("profiles as asked", [s["profile"] for s in allowed] == ["agent", "agent", "ephemeral"], allowed)
        tb, tc = tab_at("/who?b"), tab_at("/who?c")
        t.ok("each in a tab group named for it", tb.get("group") == "beta" and tc.get("group") == "gamma", (tb.get("group"), tc.get("group")))
        t.ok("its tabs wear its colour", tb.get("agentColour") == allowed[1]["colour"] and tc.get("agentColour") == allowed[2]["colour"],
             (tb.get("agentColour"), tc.get("agentColour")))

        # ---- your own profile, only with your yes
        d = Client("delta"); clients.append(d)
        let_in(d)
        thread, box = in_thread(lambda: d.tool("open", url=f"{BASE}/who?d", profile="personal"))
        pending = waited(lambda: agents("asked").get("pending"), 15)
        t.ok("your own profile is asked for", pending and pending.get("kind") == "personal", pending)
        agents("ask-no")
        thread.join(30)
        out, err = box.get("out", ("", False))
        t.ok("…and refused on no", err and "declined" in out and "d" not in SEEN, out)
        thread, box = in_thread(lambda: d.tool("open", url=f"{BASE}/who?d", profile="personal"))
        waited(lambda: agents("asked").get("pending"), 15)
        agents("ask-yes")
        thread.join(30)
        out, err = box.get("out", ("", True))
        t.ok("…with your yes, its tab has your sign-ins", not err and SEEN.get("d") == f"{NAME}=person", (out[:200], SEEN))
        td = tab_at("/who?d")
        t.ok("…and a border in its colour", td.get("agentPersonal") is True and not tb.get("agentPersonal"), td)
        out, err = d.tool("open", url=f"{BASE}/who?d2", profile="agent")
        t.ok("one profile a session", err and "profile_fixed" in out, out)

        # ---- a fifth is turned away
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as e:
            e.settimeout(5)
            e.connect(AGENT_SOCK)
            e.sendall(b'{"do":"hello","client":"epsilon"}\n')
            said = json.loads(e.recv(4096).split(b"\n")[0] or b"{}")
        t.ok("a fifth agent is turned away", said.get("error", {}).get("code") == "busy", said)

        # ---- none sees another's tabs
        out, err = a.tool("tabs")
        listed = json.loads(out) if not err else {}
        urls = [x.get("url", "") for x in listed.get("tabs", [])]
        t.ok("allowed to see your tabs, it sees yours", any("who=person" in u for u in urls), urls)
        t.ok("…but never another agent's", not any(q in u for u in urls for q in ("?b", "?c", "?d")), urls)
        session = listed.get("session", "")
        t.ok("tabs says which session it is", session.startswith("s-"), listed.get("session"))

        # ---- eight tabs a session
        for n in range(7):
            a.tool("open", url=f"{BASE}/who?a{n}", look="none")
        out, err = a.tool("open", url=f"{BASE}/who?a9", look="none")
        t.ok("eight tabs a session, the ninth refused", err and "too_many_tabs" in out, out)

        # ---- resume
        listed_tools = [x["name"] for x in a.rpc("tools/list")["tools"]]
        t.ok("session_resume listed once turned on", "session_resume" in listed_tools, listed_tools)
        a.close()
        t.ok("its client gone, the session rests", waited(lambda: session in agents().get("resting", []), 10), agents().get("resting"))
        b.close(); c.close()
        time.sleep(1)
        imposter = Client("beta"); clients.append(imposter)
        out, err = let_in(imposter, tool="session_resume", id=session)
        t.ok("another agent can't take it", err and "not_yours" in out, out)
        out, err = imposter.tool("session_resume", id="s-nothing")
        t.ok("nor an id that isn't", err and "no_session" in out, out)
        a2 = Client("alpha"); clients.append(a2)
        out, err = let_in(a2, tool="session_resume", id=session)
        t.ok("the restarted client takes back its tabs", not err and out.startswith(f"Resumed {session}: 8 tabs"), out)
        page = out.split("\n")[1].split(" ")[0] if "\n" in out else "p2"
        out, err = a2.tool("look", page=page)
        t.ok("…and looks at them as before", not err and "page content" in out, (page, out[:200]))
        st = agents()
        mine = next((s for s in st.get("sessions", []) if s["client"] == "alpha"), {})
        t.ok("…in its colour and group", mine.get("own") == 8 and tab_at("/who?a0").get("group") == "alpha", mine)
        subprocess.run(["defaults", "delete", sv.SUITE, "agentTools"])
        fresh = Client("zeta"); clients.append(fresh)
        t.ok("turned off, it isn't listed", "session_resume" not in [x["name"] for x in fresh.rpc("tools/list")["tools"]])
    finally:
        for client in clients:
            client.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
