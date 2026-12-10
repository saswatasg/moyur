#!/usr/bin/env python3
"""The optional tools (spec: network, console, recipes), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_tools.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio.

Checked: with the switches off, none is listed or answers. Turned on in
Settings › Agents: `network` lists what the tab fetched (fetch and XHR),
with a JSON answer's start and its token masked, and a filter; `console`
lists the page's messages and errors, and only errors when asked; recipes
are saved with each ref as its control's role and name, run again in a new
tab with their parameters, refuse to run with one missing, and are listed
and read as MCP resources. The switches are in Settings › Agents.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-tools")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"

APP = ("<!doctype html><title>App</title><h1>App</h1><p>Loading…</p><script>"
       "fetch('/api/items').then(r=>r.json()).then(d=>{document.querySelector('p').textContent=d.items.length+' items';});"
       "var x=new XMLHttpRequest();x.open('GET','/api/xhr?n=1');x.send();"
       "console.log('hello from page');console.error('boom');"
       "setTimeout(function(){ undefinedThing(); }, 50);"
       "</script>")
SEARCH = ("<!doctype html><title>Search</title><h1>Search</h1>"
          "<label>Query <input id=q></label> <button onclick=\"var v=document.getElementById('q').value;"
          "document.title='results for '+v;document.getElementById('out').textContent='Results for '+v;\">Search</button>"
          "<p id=out></p>")


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/api/items":
            body, kind = json.dumps({"items": [{"id": 1, "name": "Masala chai"}, {"id": 2, "name": "Filter coffee"}],
                                     "token": "abc123secret"}).encode(), "application/json"
        elif path == "/api/xhr":
            body, kind = b'{"ok": true}', "application/json"
        elif path == "/search":
            body, kind = SEARCH.encode(), "text/html; charset=utf-8"
        else:
            body, kind = APP.encode(), "text/html; charset=utf-8"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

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
        self.init = self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}})

    def rpc(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        out = json.loads(self.p.stdout.readline())
        return out.get("result", out)

    def tool(self, tool, **args):
        out = self.rpc("tools/call", {"name": tool, "arguments": args})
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
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=client.tool("tabs")))
    thread.start()
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)


def page_of(text):
    return json.loads(text)["page"] if text.startswith("{") else text.split(" ")[0]


def ref(text, words):
    return next((x for x in text.split("\n") if words in x), "").split(" ")[0]


OPTIONAL = {"network", "console", "recipe_save", "recipe_run"}


def main():
    t = sv.T()
    a = b = None
    try:
        sv.setup(agents=True)
        subprocess.run(["defaults", "delete", sv.SUITE, "agentTools"], stderr=subprocess.DEVNULL)
        sv.launch()

        # ---- off: not listed, not answered
        a = Client("alpha")
        names = {x["name"] for x in a.rpc("tools/list")["tools"]}
        t.ok("off, none of them is listed", not (OPTIONAL & names), OPTIONAL & names)
        out, err = a.tool("network")
        t.ok("…and calling one is refused", err and "no_tool" in out, out)
        t.ok("…and there are no resources", "resources" not in a.init.get("capabilities", {}), a.init.get("capabilities"))
        a.close()
        a = None

        # ---- on
        subprocess.run(["defaults", "write", sv.SUITE, "agentTools", "-array", "network", "console", "recipes"])
        b = Client("beta")
        names = {x["name"] for x in b.rpc("tools/list")["tools"]}
        t.ok("turned on, all four are listed", OPTIONAL <= names, names)
        t.ok("…and recipes are offered as resources", "resources" in b.init.get("capabilities", {}), b.init.get("capabilities"))
        let_in(b)
        page = page_of(b.tool("open", url=f"{BASE}/app", look="none")[0])
        time.sleep(1.5)

        out, err = b.tool("network", page=page)
        t.ok("network lists the page's fetch", not err and "GET 200 json" in out and "/api/items" in out and "Masala chai" in out, out)
        t.ok("…and its XHR", "/api/xhr?n=1" in out, out)
        t.ok("…with a secret's value masked", "abc123secret" not in out and '"token":"•••"' in out.replace(" ", ""), out)
        out, _ = b.tool("network", page=page, filter="xhr")
        t.ok("…and a filter keeps only what matches", "/api/xhr" in out and "/api/items" not in out, out)

        out, err = b.tool("console", page=page)
        t.ok("console lists the page's messages", not err and "log · hello from page" in out and "error · boom" in out, out)
        t.ok("…and its uncaught errors", "undefinedThing" in out, out)
        out, _ = b.tool("console", page=page, level="error")
        t.ok("…and only errors when asked", "boom" in out and "hello from page" not in out, out)

        # ---- recipes
        search = page_of(b.tool("open", url=f"{BASE}/search", look="none")[0])
        look, _ = b.tool("look", page=search)
        field, button = ref(look, 'textbox "Query"'), ref(look, 'button "Search"')
        out, err = b.tool("recipe_save", page=search, name="local-search", steps=f"type {field} {{query}}; click {button}")
        t.ok("a recipe is saved with role and name, not refs", not err and '"textbox:Query"' in out and '"button:Search"' in out
             and field not in out.split("\n", 1)[1], out)
        again = page_of(b.tool("open", url=f"{BASE}/search", look="none")[0])
        out, err = b.tool("recipe_run", page=again, name="local-search", params={"query": "chai"})
        t.ok("…and runs in a new tab with its parameters", not err and "results for chai" in out.lower(), out[:400])
        out, err = b.tool("recipe_run", page=again, name="local-search")
        t.ok("…not without them", err and "missing_params" in out and "query" in out, out)
        out, err = b.tool("recipe_run", page=again, name="nope")
        t.ok("an unknown one says which there are", err and "local-search" in out, out)
        listed = b.rpc("resources/list").get("resources", [])
        t.ok("recipes are listed as resources", any(r["uri"] == "moyur://recipes/local-search" for r in listed), listed)
        read = b.rpc("resources/read", {"uri": "moyur://recipes/local-search"}).get("contents", [{}])[0].get("text", "")
        t.ok("…and read", "params: query" in read and '"button:Search"' in read, read)

        for words in ("recipes", "console"):
            found = sv.cmd({"do": "settings", "find": words}).get("found", [])
            t.ok(f"Find a setting reaches the switches by \"{words}\"", any(f["id"] == "agents.tools" and f["page"] == "agents" for f in found), found)
    finally:
        for client in (a, b):
            if client:
                client.close()
        subprocess.run(["defaults", "delete", sv.SUITE, "agentTools"], stderr=subprocess.DEVNULL)
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
