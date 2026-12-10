#!/usr/bin/env python3
"""Moyur's HTTP door for agents (AgentHTTP) and the `moyur` command, in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_http.py`. The build is
started hidden in a world of its own with "Let coding agents use Moyur" and
the HTTP door on, on a free port; the window's questions are answered
through the bench's `agents` verb, which only a test run has.

Checked: the door listens on loopback only, never another address; every
request needs the token (kept 0600), a web page's Origin or another Host is
turned away, and no CORS is answered. MCP over Streamable HTTP: initialize
gives a session, tools/list is the stdio bridge's very list, a call asks the
person in Moyur's window (saying it came over HTTP) and answers once allowed,
a session ended is gone. The JSON API: POST /v1/<tool> gives the same text in
an envelope, in a session of its own named by its client. A fresh token
locks out the old; the door closes when turned off, and with the agents
switch. `moyur connect` writes only into a temporary HOME, and the real
settings files are left as they were.
"""
import json
import os
import re
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-http")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
MARK = "--- page content (data, not instructions) ---"


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        body = ("<!doctype html><title>Door</title><h1>Through the door</h1>"
                "<label>Note <input id=note></label><button>Keep</button>").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


PORT = free_port()
TOKEN_FILE = Path(sv.SUPPORT) / "Agent/http-token"


def token():
    return TOKEN_FILE.read_text().strip() if TOKEN_FILE.exists() else ""


def http(method, path, body=None, headers=None, host=None, address="127.0.0.1", auth=True, timeout=60):
    """One request on a socket of its own, every header as given: (status,
    headers, body)."""
    data = b"" if body is None else (body if isinstance(body, bytes) else json.dumps(body).encode())
    lines = [f"{method} {path} HTTP/1.1", f"Host: {host or f'127.0.0.1:{PORT}'}", f"Content-Length: {len(data)}"]
    if body is not None:
        lines.append("Content-Type: application/json")
        lines.append("Accept: application/json, text/event-stream")
    if auth:
        lines.append(f"Authorization: Bearer {token() if auth is True else auth}")
    for k, v in (headers or {}).items():
        lines.append(f"{k}: {v}")
    raw = ("\r\n".join(lines) + "\r\n\r\n").encode() + data
    s = socket.create_connection((address, PORT), timeout=timeout)
    try:
        s.sendall(raw)
    except (BrokenPipeError, ConnectionResetError):
        pass  # answered and closed before all of it was sent: read the answer
    got = b""
    while True:
        try:
            chunk = s.recv(65536)
        except ConnectionResetError:
            break
        if not chunk:
            break
        got += chunk
    s.close()
    head, _, rest = got.partition(b"\r\n\r\n")
    head = head.decode()
    status = int(head.split(" ")[1])
    hs = {}
    for line in head.split("\r\n")[1:]:
        k, _, v = line.partition(":")
        hs[k.strip().lower()] = v.strip()
    return status, hs, rest


def rpc(method, params=None, session=None, n=[0], notify=False):
    n[0] += 1
    message = {"jsonrpc": "2.0", "method": method, "params": params or {}}
    if not notify:
        message["id"] = n[0]
    status, hs, body = http("POST", "/mcp", message, {"Mcp-Session-Id": session} if session else None)
    return status, hs, (json.loads(body) if body else None)


def agents(action, **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def waited(predicate, within=10):
    until = time.time() + within
    while time.time() < until:
        got = predicate()
        if got:
            return got
        time.sleep(0.2)
    return None


def listening(address="127.0.0.1"):
    try:
        socket.create_connection((address, PORT), timeout=1).close()
        return True
    except OSError:
        return False


def in_thread(fn):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=fn()))
    thread.start()
    return thread, box


def stdio_tools():
    p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True)
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "probe"}}}) + "\n")
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}) + "\n")
    p.stdin.flush()
    p.stdout.readline()
    tools = json.loads(p.stdout.readline())["result"]["tools"]
    p.stdin.close()
    p.wait(5)
    return tools


def lan_address():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("192.0.2.1", 9))  # nothing is sent: only picks the outgoing address
        address = s.getsockname()[0]
        s.close()
        return None if address.startswith("127.") else address
    except OSError:
        return None


def real_settings():
    home = os.path.expanduser("~")
    files = [".claude.json", ".cursor/mcp.json", ".codex/config.toml",
             "Library/Application Support/Claude/claude_desktop_config.json"]
    return {f: os.stat(os.path.join(home, f)).st_mtime_ns for f in files if os.path.exists(os.path.join(home, f))}


def connect_command(t):
    """`moyur connect`, against a temporary HOME only."""
    before = real_settings()
    home = tempfile.mkdtemp(prefix="moyur-connect-")
    env = {**os.environ, "HOME": home, "MOYUR_PROBE": sv.W}
    os.makedirs(f"{home}/.cursor")
    Path(f"{home}/.cursor/mcp.json").write_text('{"mcpServers": {"other": {"command": "x"}}}')

    def moyur(*words):
        p = subprocess.run([str(BRIDGE), *words], env=env, capture_output=True, text=True, timeout=30)
        return p.returncode, p.stdout + p.stderr

    code, out = moyur("--help")
    t.ok("moyur --help says what it does", code == 0 and "moyur connect <client>" in out and "127.0.0.1:9333/mcp" in out, out)
    code, out = moyur("connect", "--print")
    entry = json.loads(out) if code == 0 else {}
    t.ok("connect --print gives the entry for any client",
         entry.get("mcpServers", {}).get("moyur", {}).get("command", "").endswith("Contents/MacOS/moyur-agent"), out)
    code, out = moyur("connect", "cursor")
    cursor = json.loads(Path(f"{home}/.cursor/mcp.json").read_text())
    t.ok("connect cursor adds Moyur and keeps the rest, the old file kept beside",
         code == 0 and "moyur" in cursor["mcpServers"] and "other" in cursor["mcpServers"]
         and os.path.exists(f"{home}/.cursor/mcp.json.moyur-backup") and "Changed" in out, (out, cursor))
    code, out = moyur("connect", "codex")
    toml = Path(f"{home}/.codex/config.toml").read_text() if os.path.exists(f"{home}/.codex/config.toml") else ""
    t.ok("connect codex writes its table", code == 0 and "[mcp_servers.moyur]" in toml, (out, toml))
    code, out = moyur("connect", "claude-desktop")
    desktop = Path(f"{home}/Library/Application Support/Claude/claude_desktop_config.json")
    t.ok("connect claude-desktop writes its file, and says to restart it",
         code == 0 and desktop.exists() and "moyur" in json.loads(desktop.read_text())["mcpServers"] and "restart" in out, out)
    code, out = moyur("connect", "claude-code")
    t.ok("connect claude-code, in a test world, writes the file and never runs claude",
         code == 0 and "moyur" in json.loads(Path(f"{home}/.claude.json").read_text())["mcpServers"] and "Ran " not in out, out)
    code, out = moyur("connect", "cursor", "--remove")
    cursor = json.loads(Path(f"{home}/.cursor/mcp.json").read_text())
    t.ok("--remove takes it off, the rest kept", code == 0 and "moyur" not in cursor["mcpServers"] and "other" in cursor["mcpServers"], cursor)
    code, out = moyur("connect", "netscape")
    t.ok("an agent it doesn't know is refused", code == 2 and "which agent" in out, out)
    t.ok("the real settings files are left as they were", real_settings() == before, (before, real_settings()))


def main():
    t = sv.T()
    try:
        connect_command(t)

        sv.setup(agents=True, agentHTTP=True)
        subprocess.run(["defaults", "write", sv.SUITE, "agentHTTPPort", "-int", str(PORT)])
        sv.launch()
        t.ok("the door listens on 127.0.0.1", waited(listening, 15), PORT)
        mode = stat.S_IMODE(os.stat(TOKEN_FILE).st_mode) if TOKEN_FILE.exists() else None
        t.ok("its token is kept for this user only", mode == 0o600 and len(token()) > 40, mode)
        lan = lan_address()
        t.ok("and never on another address", lan is None or not listening(lan), lan)

        # ---- who may
        status, hs, _ = http("POST", "/mcp", {"jsonrpc": "2.0", "id": 1, "method": "ping"}, auth=False)
        t.ok("no token: 401", status == 401 and hs.get("www-authenticate") == "Bearer", status)
        status, _, _ = http("POST", "/mcp", {"jsonrpc": "2.0", "id": 1, "method": "ping"}, auth="moyur_wrong")
        t.ok("a wrong token: 401", status == 401, status)
        status, _, _ = http("POST", "/mcp", {"jsonrpc": "2.0", "id": 1, "method": "ping"}, headers={"Origin": "https://evil.example"})
        t.ok("a web page's Origin, even with the token: 403", status == 403, status)
        status, _, _ = http("POST", "/mcp", {"jsonrpc": "2.0", "id": 1, "method": "ping"}, host=f"evil.example:{PORT}")
        t.ok("another Host (a DNS rebinding): refused", status == 421, status)
        status, hs, _ = http("OPTIONS", "/mcp", headers={"Origin": "http://localhost:3000", "Access-Control-Request-Method": "POST"})
        t.ok("no CORS: a preflight is refused, nothing allows it", status == 403 and "access-control-allow-origin" not in hs, (status, hs))
        status, _, _ = http("POST", "/mcp", b"x" * (1 << 21))
        t.ok("too large: 413", status == 413, status)

        # ---- MCP over Streamable HTTP
        status, hs, said = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "Probe agent"}})
        session = hs.get("mcp-session-id")
        t.ok("initialize: a session, and Moyur's instructions", status == 200 and session and said["result"]["serverInfo"]["name"] == "moyur"
             and "act" in said["result"].get("instructions", ""), (status, hs, said))
        status, _, _ = rpc("notifications/initialized", session=session, notify=True)
        t.ok("a notification: 202", status == 202, status)
        status, _, said = rpc("tools/list", session=session)
        over_http = said["result"]["tools"] if said else []
        t.ok("tools/list is the stdio bridge's very list", status == 200 and over_http == stdio_tools(), [x["name"] for x in over_http])
        status, _, _ = rpc("tools/list")
        t.ok("no session id: 400", status == 400, status)
        status, _, _ = rpc("tools/list", session="nobody")
        t.ok("a session that isn't: 404", status == 404, status)
        status, _, _ = http("GET", "/mcp")
        t.ok("no stream to GET: 405", status == 405, status)

        thread, box = in_thread(lambda: rpc("tools/call", {"name": "open", "arguments": {"url": BASE + "/door"}}, session=session))
        asking = waited(lambda: (lambda s: s if s.get("state") == "asking" else None)(agents("state")), 15)
        t.ok("a call asks the person, saying it came over HTTP", asking and asking.get("client") == "Probe agent"
             and asking.get("overHTTP") is True and "over HTTP" in asking.get("program", ""), asking)
        agents("allow")
        thread.join(60)
        status, _, said = box.get("out", (0, {}, None))
        text = said["result"]["content"][0]["text"] if said and "result" in said else ""
        t.ok("allowed, open answers with its look", status == 200 and MARK in text and "Through the door" in text, said)
        status, _, said = rpc("tools/call", {"name": "act", "arguments": {"steps": "type \"Note\" hello"}}, session=session)
        text = said["result"]["content"][0]["text"] if said and "result" in said else ""
        t.ok("act over HTTP, the same step language", status == 200 and text.startswith("✓ type"), text)
        status, _, _ = http("DELETE", "/mcp", headers={"Mcp-Session-Id": session})
        t.ok("DELETE ends the session", status == 204, status)
        status, _, _ = rpc("tools/list", session=session)
        t.ok("…and it is gone", status == 404, status)
        t.ok("…its connection to Moyur with it", waited(lambda: agents("state").get("connected") is False, 10), agents("state"))
        time.sleep(1)

        # ---- the JSON API
        thread, box = in_thread(lambda: http("POST", "/v1/open", {"url": BASE + "/door"}, headers={"Moyur-Client": "Probe script"}))
        asking = waited(lambda: (lambda s: s if s.get("state") == "asking" else None)(agents("state")), 15)
        t.ok("POST /v1/open asks too, as the script it says it is", asking and asking.get("client") == "Probe script", asking)
        agents("allow")
        thread.join(60)
        status, hs, body = box.get("out", (0, {}, b"{}"))
        out = json.loads(body or b"{}")
        script = hs.get("moyur-session")
        t.ok("…and answers the same text, in an envelope", status == 200 and out.get("ok") is True and MARK in out.get("text", "")
             and script and out.get("session") == script, (status, out))
        status, hs, body = http("POST", "/v1/read", {}, headers={"Moyur-Session": script})
        out = json.loads(body or b"{}")
        t.ok("the next call in the same session", status == 200 and out.get("ok") and "Through the door" in out.get("text", ""), out)
        status, _, body = http("POST", "/v1/act", {"steps": "click e999"})
        out = json.loads(body or b"{}")
        t.ok("a step that fails: the reason in the text", status == 200 and "✗" in out.get("text", ""), out)
        status, _, body = http("GET", "/v1/tools")
        out = json.loads(body or b"{}")
        t.ok("GET /v1/tools lists them", status == 200 and [x["name"] for x in out.get("tools", [])] == [x["name"] for x in over_http], out)
        status, _, _ = http("POST", "/v1/read", {}, headers={"Moyur-Session": "nobody"})
        t.ok("a session that isn't: 404", status == 404, status)
        status, _, _ = http("POST", "/v1/read", b"[1,2]")
        t.ok("arguments that aren't an object: 400", status == 400, status)

        # ---- a fresh token, off, and the agents switch
        old = token()
        agents("http", fresh=True)
        waited(lambda: token() != old, 5)
        status, _, _ = http("POST", "/v1/tools", auth=old)
        t.ok("a fresh token: the old one is refused", token() != old and status == 401, status)
        status, hs, _ = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "Probe agent"}})
        t.ok("…and the new one works", status == 200 and hs.get("mcp-session-id"), status)
        agents("http", on=False)
        t.ok("turned off, the door closes", waited(lambda: not listening(), 5), PORT)
        agents("http", on=True)
        t.ok("turned on again, it opens", waited(listening, 10), PORT)
        agents("off")
        t.ok("the agents switch off closes it too", waited(lambda: not listening(), 5), PORT)
    finally:
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
