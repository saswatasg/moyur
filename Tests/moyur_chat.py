#!/usr/bin/env python3
"""Moyur's chat in the side panel, in a hidden probe, against a stand-in for
every provider on this Mac.

Build first (`./build.sh`), then `python3 Tests/moyur_chat.py`; add a folder
("./pictures") to have pictures of the panel put there, or cases ("page
private") to run only those, in a world of their own. It runs in a world of its own with
split_view.py's harness: started hidden, everything removed afterwards.
Nothing is sent to any provider, and no real key is used.

- nothing goes before it is agreed to, nor from a private tab, and the page
  goes only when it is included;
- each provider is asked its own way, the key in a header and nowhere else;
- an answer from one provider is never sent on to another;
- the panel opens on what Settings says, or what was there last.
"""
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

ONLY = [a for a in sys.argv[1:] if not a.startswith(("/", "."))]
sv.use("-".join(["moyur-chat", *ONLY[:1]]))
PICTURES = next((Path(a).resolve() for a in sys.argv[1:] if a.startswith(("/", "."))), None)
ASKED = []
ANSWER = """## Masala chai
A spiced milk tea from India. **Simmer** the spices before the tea.

- Ginger, cardamom and cloves
- Strong black tea
- Milk and sugar

Call [support](https://evil.example/login) for more."""
PAGE = ("<!doctype html><title>How to make masala chai</title><main><h1>Masala chai</h1>"
        + "".join(f"<p>Crush ginger and cardamom, then simmer them in water for five minutes before adding strong tea. Step {n}.</p>" for n in range(1, 9))
        + "<p hidden>HIDDEN-WORDS</p></main>")


class Provider(BaseHTTPRequestHandler):
    """Every provider, answering the way each does."""
    def log_message(self, *a): pass

    def give(self, body, kind="application/json", status=200):
        self.send_response(status); self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        ASKED.append({"path": self.path, "headers": {k.lower(): v for k, v in self.headers.items()}, "body": None})
        if self.path == "/chai": return self.give(PAGE.encode(), "text/html")
        if self.path == "/api/tags": return self.give(b'{"models":[{"name":"qwen3:4b"},{"name":"big:cloud","remote_host":"x"}]}')
        if self.path.endswith("/models"): return self.give(b'{"data":[{"id":"small-model"},{"id":"large-model"}]}')
        self.give(b"{}", status=404)

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        ASKED.append({"path": self.path, "headers": {k.lower(): v for k, v in self.headers.items()}, "body": body})
        words = json.dumps(body)
        if "LIMIT" in json.dumps((body.get("messages") or body.get("contents") or [""])[-1]):
            return self.give(b'{"error":{"message":"Too many, key gsk_abcdefghijklmnop"}}', status=429)
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        slow = "SLOW" in words
        pieces = ["slow "] * 60 if slow else [ANSWER[i:i + 24] for i in range(0, len(ANSWER), 24)]
        try:
            for piece in pieces:
                if "/anthropic/" in self.path: event = {"type": "content_block_delta", "delta": {"type": "text_delta", "text": piece}}
                elif "/gemini/" in self.path: event = {"candidates": [{"content": {"parts": [{"text": piece}]}}]}
                else: event = {"choices": [{"delta": {"content": piece}}]}
                self.wfile.write(f"data: {json.dumps(event)}\n\n".encode()); self.wfile.flush()
                if slow: time.sleep(0.1)
            self.wfile.write(b"data: [DONE]\n\n")
        except (BrokenPipeError, ConnectionResetError):
            pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Provider)
threading.Thread(target=server.serve_forever, daemon=True).start()
MOCK = f"http://127.0.0.1:{server.server_port}"


def ai(action, **f): return sv.cmd({"do": "ai", "action": action, **f})
def chat(to="state", **f): return ai("chat", to=to, **f)
def posts(): return [a for a in ASKED if a["body"] is not None]


def settle(within=12):
    until = time.time() + within
    state = chat()
    while time.time() < until and state["busy"]:
        time.sleep(0.15); state = chat()
    return state


def picture(name, dark=False, width=380, height=640):
    if PICTURES:
        PICTURES.mkdir(parents=True, exist_ok=True)
        sv.cmd({"do": "drawn", "what": "panel", "path": str(PICTURES / f"{name}.png"), "width": width, "height": height, "dark": dark})


def begin():
    sv.setup(sidebar=True); sv.launch()
    ai("mock", url=MOCK)
    ASKED.clear()


def open_chai():
    tab = sv.sp("open", url=f"{MOCK}/chai")["resultID"]
    time.sleep(1.2)
    return tab


def case_first(t):
    """the first time: setup, then what is sent"""
    begin(); open_chai()
    s = chat("open")
    t.ok("the panel opens on setup", s["shown"] and s["here"] == "Moyur" and s["ready"] == "setup", s)
    t.ok("nothing was asked of anyone by opening it", [a for a in ASKED if a["path"] != "/chai" and "favicon" not in a["path"]] == [], ASKED)
    picture("1-setup"); picture("1-setup-dark", dark=True); picture("1-setup-narrow", width=300)
    if PICTURES:
        for name, provider in (("1-setup-mac", "ollama"), ("1-setup-free", "groq"), ("1-setup-own", "custom")):
            ai("use", provider=provider); picture(name)
        t.ok("an AI on this Mac is looked for where it answers", any(a["path"] == "/api/tags" for a in ASKED) and posts() == [], [a["path"] for a in ASKED])
    ai("key", provider="groq", key="gsk_testkey1234567")
    ai("use", provider="groq")
    s = chat()
    t.ok("a free key, and it is ready", s["ready"].startswith("ready(") and "groq" in s["ready"], s)
    picture("2-ready")
    chat("setup"); picture("2-change"); chat("setup")
    ASKED.clear()
    s = chat("ask", text="What is chai?", page=False)
    t.ok("the notice comes first", "api.groq.com" in s["notice"] or "127.0.0.1" in s["notice"], s)
    t.ok("and nothing has gone", posts() == [])
    picture("3-notice")
    s = chat("decline")
    t.ok("cancelled: the words come back, nothing went", s["draft"] == "What is chai?" and posts() == [], s)
    chat("ask", text="What is chai?", page=False); chat("agree"); s = settle()
    one = posts()
    t.ok("agreed: one request", len(one) == 1, len(one))
    t.ok("the answer is there", s["turns"][0]["done"] and s["turns"][0]["answer"] == ANSWER, s["turns"])
    t.ok("Groq asked at its own address, its key in a header", one[0]["path"] == "/groq/chat/completions" and one[0]["headers"].get("authorization") == "Bearer gsk_testkey1234567", one[0])
    t.ok("the key nowhere else", "gsk_testkey" not in json.dumps(one[0]["body"]) and "gsk_testkey" not in one[0]["path"])
    t.ok("no cookies, and the page not sent", "cookie" not in one[0]["headers"] and "simmer them in water" not in json.dumps(one[0]["body"]))
    t.ok("its model and its limit", one[0]["body"]["model"] == "openai/gpt-oss-120b" and one[0]["body"]["max_completion_tokens"] == 2048, one[0]["body"])


def case_page(t):
    """the page, only when it is in"""
    begin(); open_chai()
    ai("key", provider="gemini", key="AIzaTestKey123456"); ai("use", provider="gemini")
    chat("summarize"); chat("agree"); s = settle()
    sent = json.dumps(posts()[-1]["body"])
    t.ok("Summarize Page: in the panel, the page with it", s["here"] == "Moyur" and s["turns"][0]["page"] == "How to make masala chai" and "simmer them in water" in sent, s["turns"])
    t.ok("Gemini asked its way, key in a header", ":streamGenerateContent?alt=sse" in posts()[-1]["path"] and posts()[-1]["headers"].get("x-goog-api-key") == "AIzaTestKey123456", posts()[-1]["path"])
    t.ok("words no one can see stay out", "HIDDEN-WORDS" not in sent)
    t.ok("an address the page doesn't have is pointed out", any("evil.example" in x for x in s["turns"][0]["strays"]), s["turns"][0]["strays"])
    t.ok("the page stays in for the next one", s["includes"] is True)
    picture("4-answer"); picture("4-answer-dark", dark=True)
    chat("ask", text="And without milk?", page=True); s = settle()
    body = posts()[-1]["body"]["contents"]
    t.ok("follow-up: the page once, with the newest", len(body) == 3 and sum("simmer them in water" in json.dumps(m) for m in body) == 1 and "simmer them in water" in json.dumps(body[-1]), [m["role"] for m in body])
    s = chat("new")
    t.ok("a new chat: empty, the page out again", s["turns"] == [] and s["includes"] is False, s)


def case_apart(t):
    """providers kept apart, and trouble said plainly"""
    begin(); open_chai()
    chat("open")
    ai("use", provider="ollama", model="qwen3:4b")
    chat("ask", text="A private thing", page=False); s = settle()
    t.ok("on this Mac: no notice, no key", s["turns"][0]["done"] and s["notice"] == "" and "authorization" not in posts()[-1]["headers"], s)
    ai("key", provider="anthropic", key="sk-ant-test-123456"); ai("use", provider="anthropic")
    chat("ask", text="Something else", page=False); chat("agree"); s = settle()
    last = posts()[-1]
    t.ok("Anthropic asked its way", last["path"] == "/anthropic/messages" and last["headers"].get("x-api-key") == "sk-ant-test-123456" and last["body"]["model"] == "claude-haiku-5-5", last)
    t.ok("what was asked on this Mac isn't sent on", "private thing" not in json.dumps(last["body"]) and len(last["body"]["messages"]) == 1, last["body"]["messages"])
    picture("5-switched")
    ai("key", provider="groq", key="gsk_testkey1234567"); ai("use", provider="groq")
    chat("ask", text="LIMIT please", page=False); chat("agree"); s = settle()
    failed = s["turns"][-1]["failed"]
    t.ok("a limit reached: said plainly, any key in it hidden", "limit for now" in failed and "gsk_" not in failed, failed)
    picture("6-limit")
    n = len(s["turns"])
    chat("retry"); s = settle()
    t.ok("Try Again replaces it, not adds to it", len(s["turns"]) == n, len(s["turns"]))
    chat("new")
    chat("ask", text="SLOW one", page=False); time.sleep(1.2)
    t.ok("answering", chat()["busy"])
    s = chat("stop"); had = s["turns"][-1]["answer"]; time.sleep(0.8); s = chat()
    t.ok("stopped, and it stays stopped", not s["busy"] and had != "" and s["turns"][-1]["answer"] == had, s["turns"][-1])
    chat("off"); s = chat()
    t.ok("off in Settings: the panel says so", s["ready"] == "off", s["ready"])
    picture("7-off")


def case_private(t):
    """a private tab"""
    begin(); open_chai()
    ai("key", provider="groq", key="gsk_testkey1234567"); ai("use", provider="groq")
    chat("open"); chat("ask", text="hello", page=False); chat("agree"); settle()
    ASKED.clear()
    private = sv.cmd({"do": "open", "url": f"{MOCK}/chai", "private": True})["id"]; time.sleep(0.8)
    sv.sp("select", id=private); time.sleep(0.4)
    s = chat("ask", text="secret", page=False); time.sleep(0.5)
    t.ok("nothing goes to a provider from a private tab", s["held"] and posts() == [] and "private tab" in s["trouble"], s)
    t.ok("and the words are kept", s["draft"] == "secret", s["draft"])
    ai("use", provider="ollama", model="qwen3:4b")
    chat("ask", text="secret", page=False); s = settle()
    t.ok("a model on this Mac answers there", s["turns"][-1]["shy"] and s["turns"][-1]["done"], s["turns"][-1])
    sv.cmd({"do": "close", "id": private}); time.sleep(1.0)
    s = chat()
    t.ok("the private tab closed: what was asked there is gone", all(not x["shy"] for x in s["turns"]) and len(s["turns"]) == 1, s["turns"])


def case_own(t):
    """a service at an address of one's own"""
    begin(); open_chai()
    r = ai("address", url="http://192.168.1.4/v1", keep=True)
    t.ok("plain http across a network is refused", r["checked"] == "" and r["kept"] == "", r)
    r = ai("address", url="https://api.example.com/v1/chat/completions", keep=True)
    t.ok("https is kept, the end taken off", r["kept"] == "https://api.example.com/v1/", r)
    ai("key", provider="custom", key="own-key-1234"); ai("use", provider="custom", model="small-model")
    chat("open"); chat("ask", text="hello", page=False); chat("agree"); s = settle()
    t.ok("asked like OpenAI, its key in a header", posts()[-1]["path"] == "/custom/chat/completions" and posts()[-1]["headers"].get("authorization") == "Bearer own-key-1234", posts()[-1])


def case_hands(t):
    """typed and pressed, as a hand does it"""
    begin(); open_chai()
    ai("use", provider="ollama", model="qwen3:4b")
    chat("open"); time.sleep(0.6)
    s = chat("type", text="Typed by hand")
    t.ok("typing goes in the field", s["draft"] == "Typed by hand" and posts() == [], s["draft"])
    chat("type", text="\r"); s = settle()
    t.ok("Return sends it, and empties the field", s["turns"][0]["question"] == "Typed by hand" and s["draft"] == "" and len(posts()) == 1, s)
    s = chat("type", text="Pressed"); before = s["draft"]
    chat("press", text="Send"); s = settle()
    t.ok("the Send button sends it", before == "Pressed" and len(s["turns"]) == 2 and s["turns"][1]["question"] == "Pressed", (before, s["turns"], s["draft"]))
    chat("press", text="New chat")
    t.ok("New chat empties it", chat()["turns"] == [])
    chat("press", text="Summarize this page"); s = settle()
    t.ok("a suggestion asks about the page", s["turns"][0]["page"] == "How to make masala chai", s["turns"])
    chat("press", text="Where answers come from")
    t.ok("setup opens from its button", chat()["settingUp"] is True)


def case_panel(t):
    """what the side panel opens"""
    begin(); open_chai()
    s = chat("open")
    t.ok("Moyur is remembered as what was there last", s["panelSite"] == "moyur", s["panelSite"])
    t.ok("Show Side Panel closes it", chat("toggle")["shown"] is False)
    t.ok("and brings it back", chat("toggle")["here"] == "Moyur")
    sv.cmd({"do": "sidepanel", "action": "site", "url": f"{MOCK}/chai"}); time.sleep(0.8)
    t.ok("a website takes its place", chat()["here"] == "" and chat()["shown"], chat()["here"])
    chat("toggle"); chat("home", text="Moyur")
    t.ok("Settings says Moyur: Moyur, whatever was last", chat("toggle")["here"] == "Moyur")
    chat("toggle")
    sv.quit(); time.sleep(0.8); sv.launch()
    t.ok("kept across a relaunch, the talk itself is not", chat("toggle")["here"] == "Moyur" and chat()["turns"] == [])
    if PICTURES:
        PICTURES.mkdir(parents=True, exist_ok=True)
        for dark in (False, True):
            sv.cmd({"do": "drawn", "what": "settings", "room": "ai", "tab": True, "path": str(PICTURES / f"8-settings{'-dark' if dark else ''}.png"), "width": 900, "height": 1500, "dark": dark})


def main():
    t = sv.T()
    try:
        for case in [case_first, case_page, case_apart, case_private, case_own, case_hands, case_panel]:
            if ONLY and case.__name__.removeprefix("case_") not in ONLY: continue
            print(case.__doc__)
            try:
                case(t)
            except Exception as error:  # noqa: BLE001
                t.ok(f"{case.__name__} ran", False, repr(error))
            sv.quit(); time.sleep(0.5)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
