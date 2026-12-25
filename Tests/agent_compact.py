#!/usr/bin/env python3
"""The bridge inside Moyur for coding agents (Sources/MoyurAgent), the short way
round, in a hidden probe: spoken to over stdio as Claude Code would.

Build first (`./build.sh`), then `python3 Tests/agent_compact.py`. A page is
served from 127.0.0.1; the window's questions are answered through the
bench's `agents` verb, which only a test run has.

Checked: the server's name and its short tools listed, the old names after
them; open answering with a look of one line per control, with refs, far
shorter than the long read_page; act typing and clicking in one call and
answering with the page after; read in sections within max_tokens, and
page_text, its old name, the same; changes; a press that could buy waiting
for the person's yes, refused on no and done on yes; ask_person waiting for
Done; refs lasting across looks and a redraw; find; the outline look;
extract_list's table and its refs; extract filling a schema; act's fuller
steps (select, check, the page's own dialogs, hover, double and right clicks,
a slow load waited for, wait gone, a frame, if, scroll more) and its errors
(disabled, not a text field, covered, no such ref, uploads off, a ref found
again after a reload).
"""
import json
import re
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-compact")
ROOT = Path(__file__).resolve().parent.parent
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"

PAGES = {
    "/shop": ("<!doctype html><title>Tea shop</title><h1>Tea shop</h1>"
              "<label>Name <input id=name></label> "
              "<button onclick=\"document.getElementById('said').textContent='Added '+document.getElementById('name').value\">Add to list</button> "
              "<button onclick=\"location.href='/thanks'\">Place order</button>"
              "<p id=said></p><p>" + "Steeped slowly in a clay pot. " * 120 + "</p>"),
    "/thanks": "<!doctype html><title>Thanks</title><h1>Thank you</h1>",
    # Redraws its buttons on every press, as a framework would: new elements,
    # the same names.
    "/live": ("<!doctype html><title>Live</title><h1>Live list</h1><p>A list that redraws itself.</p>"
              "<h2>Teas</h2><p>Darjeeling first flush is light and floral. Assam is malty and strong.</p>"
              "<div id=box></div><p id=out></p><script>"
              "function draw(){box.innerHTML='<button data-do=redraw>Redraw</button> <button data-do=pick>Pick tea</button>'}"
              "box.addEventListener('click',function(e){var d=e.target.dataset.do;if(d==='redraw')draw();if(d==='pick')out.textContent='Picked tea'});"
              "draw();</script>"),
    # A list of things, and one of them with its structured data.
    "/teas": ("<!doctype html><title>Teas</title><h1>Teas</h1><ul>" + "".join(
        f'<li><a href="/item">{t}</a> <span class=price>₹{p}</span> <span>{r} out of 5 stars</span></li>'
        for t, p, r in [("Assam gold", 450, 4.6), ("Darjeeling first flush", 820, 4.8), ("Nilgiri frost", 390, 4.2),
                        ("Kangra green", 510, 4.1), ("Dooars CTC", 180, 3.9)]) + "</ul>"),
    "/item": ('<!doctype html><title>Assam gold</title><script type="application/ld+json">{"@context": "https://schema.org", '
              '"@type": "Product", "name": "Assam gold", "offers": {"@type": "Offer", "price": "450", "priceCurrency": "INR", '
              '"availability": "https://schema.org/InStock"}}</script><h1>Assam gold</h1><table><tr><th>Origin</th><td>Dibrugarh</td></tr></table>'),
    # The fuller step language: a list, a box, the page's own dialogs, a
    # pointer over, a double and a right click, a slow load, a frame.
    "/forms": ("<!doctype html><title>Forms</title><h1>Forms</h1>"
               "<label>City <select><option value=''>Choose</option><option value=kol>Kolkata</option><option value=mum>Mumbai</option></select></label>"
               "<label><input type=checkbox> Agree to updates</label>"
               "<button onclick=\"out.textContent=confirm('Reset the view?')?'Reset':'Kept'\">Reset view</button>"
               "<button onclick=\"out.textContent=confirm('Delete this note?')?'Note gone':'Note kept'\">Clear note</button>"
               "<button onclick=\"out.textContent='Hello '+prompt('Your name?','')\">Say hello</button>"
               "<button onmouseenter=\"tip.hidden=false\">Hover me</button><p id=tip hidden>Menu opened</p>"
               "<button ondblclick=\"out.textContent='Double clicked'\">Double me</button>"
               "<button oncontextmenu=\"event.preventDefault();out.textContent='Menu asked'\">Right me</button>"
               "<button onclick=\"spin.hidden=false;fetch('/slow').then(function(r){return r.text()}).then(function(t){spin.hidden=true;out.textContent=t})\">Load slowly</button>"
               "<span id=spin class=spinner hidden>…</span>"
               "<button onclick=\"note.remove()\">Hide note</button><p id=note>A note to hide</p>"
               "<form onsubmit='return false'><label>Email <input required name=email></label> <button disabled>Continue</button></form>"
               "<p id=out></p><iframe src='/inner' title='Inner form' width=320 height=120></iframe>"
               "<label>CV <input type=file></label>"),
    "/inner": ("<!doctype html><title>Inner</title><label>Card name <input id=cn></label>"
               "<button onclick=\"parent.document.getElementById('out').textContent='Saved '+cn.value\">Save name</button>"),
    "/covered": ("<!doctype html><title>Covered</title><h1>News</h1><button onclick=\"out.textContent='Reading'\">Read more</button><p id=out></p>"
                 "<div role=dialog aria-modal=true style='position:fixed;inset:0;background:#fff'><h2>Sign up for news</h2>"
                 "<button onclick=\"this.parentNode.remove()\">No thanks</button></div>"),
    "/cookie": ("<!doctype html><title>Cookies</title><h1>Recipes</h1><div id=banner><p>Accept cookies?</p>"
                "<button onclick=\"banner.remove();out.textContent='Rejected'\">Reject all</button></div><p id=out></p>"),
    # The gate: a form with a password, a word in Hindi, an unnamed bin,
    # two deletes for the ten minutes on a site.
    "/gates": ("<!doctype html><title>Gates</title><h1>Gates</h1>"
               "<form action=/session onsubmit=\"out.textContent='Signed in';return false\"><label>Email <input name=email></label> "
               "<label>Password <input type=password name=pw></label> <label>PIN code <input name=pin autocomplete=postal-code></label>"
               "<button>Continue</button></form>"
               "<button onclick=\"out.textContent='Paid'\">भुगतान करें</button>"
               "<button class=icon-trash onclick=\"out.textContent='Binned'\"><svg width=12 height=12><use href='#trash'/></svg></button>"
               "<button onclick=\"out.textContent='Deleted one'\">Delete draft</button> <button onclick=\"out.textContent='Deleted two'\">Delete note</button>"
               "<p id=out></p>"),
    # Unnamed buttons whose icons say nothing: one in a form waits, one
    # outside doesn't.
    "/icons": ("<!doctype html><title>Icons</title><h1>Icons</h1>"
               "<form onsubmit='return false'><input name=q aria-label=Query>"
               "<button type=button onclick=\"out.textContent='Form icon'\"><svg width=12 height=12><use href='#x7'/></svg></button></form>"
               "<div><button onclick=\"out.textContent='Slide two'\"><svg width=12 height=12><use href='#c9'/></svg></button></div>"
               "<p id=out></p>"),
    "/feed": ("<!doctype html><title>Feed</title><h1>Feed</h1><ol id=list></ol><script>"
              "var n=0;function more(k){for(var i=0;i<k;i++){var li=document.createElement('li');li.textContent='Post '+(++n);li.style.height='60px';list.appendChild(li)}}"
              "more(30);addEventListener('scroll',function(){if(innerHeight+scrollY>=document.body.scrollHeight-50&&!window.busy){window.busy=true;"
              "setTimeout(function(){more(10);window.busy=false},300)}});</script>"),
}


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/slow":
            time.sleep(0.7)
        if self.path == "/slow":
            body = "Loaded late".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        body = PAGES.get(self.path.split("?")[0], "<!doctype html><title>Nothing</title>").encode()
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


class Client:
    def __init__(self):
        self.p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.lock = threading.Lock()

    def rpc(self, method, params=None):
        with self.lock:
            self.n += 1
            n = self.n
            self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params or {}}) + "\n")
            self.p.stdin.flush()
            out = json.loads(self.p.stdout.readline())
        assert out["id"] == n, out
        return out.get("result", out)

    def tool(self, name, **args):
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        content = out["content"]
        text = content[0]["text"] if content and content[0]["type"] == "text" else ""
        return text, bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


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


def ref(snapshot, pattern):
    m = re.search(r"^(e[0-9a-z]+) " + pattern, snapshot, re.M)
    return m.group(1) if m else None


def in_thread(fn):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=fn()))
    thread.start()
    return thread, box


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True, agentSiteAllowance=True)
        sv.launch()
        t.ok("the bridge is inside the app", BRIDGE.exists(), str(BRIDGE))
        a = Client()
        init = a.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "claude-code"}})
        said = init.get("instructions", "")
        t.ok("it is Moyur's", init["serverInfo"]["name"] == "moyur" and "help has the step language" in said, init)
        t.ok("its instructions: five lines, under 150 words", len(said.strip().splitlines()) == 5 and len(said.split()) < 150,
             (len(said.strip().splitlines()), len(said.split())))
        listed = a.rpc("tools/list")["tools"]
        names = [x["name"] for x in listed]
        t.ok("the short tools first", names[:6] == ["open", "look", "act", "read", "changes", "ask_person"], names)
        olds = [x["name"] for x in listed if x["description"].startswith("Old name")]
        t.ok("…the old names after the rest", olds and names[-len(olds):] == olds
             and {"open_tab", "snapshot", "page_text", "read_page", "click", "type"} <= set(olds), names)
        # 8 Dec 2026: 9,000 → 9,200 for fetch and open urls, both in the
        # spec's core tools. The spec's own budget, 1,800 tokens for the
        # core tools, is the bench's check (agentbench/run.py).
        t.ok("the whole list stays small", len(json.dumps(listed)) < 9200, len(json.dumps(listed)))
        long_ones = [x["name"] for x in listed if len(x["description"].split()) > 60]
        t.ok("each description under ~60 words but act's step list", long_ones in ([], ["act"]), long_ones)

        # help: answered by the bridge alone, before anyone's yes.
        topics, err = a.tool("help")
        t.ok("help names its topics, without asking the person",
             not err and "steps" in topics and "errors" in topics and agents("state").get("state") != "asking", topics)
        steps, err = a.tool("help", topic="act")
        t.ok("…the step language with examples", not err and "dialog accept" in steps and "Examples:" in steps, steps[:200])
        sig, err = a.tool("help", topic="extract_list")
        t.ok("…a topic by another name", not err and "fields=" in sig, sig[:200])
        sig, err = a.tool("help", topic="go")
        t.ok("…a tool by name, with its arguments", not err and sig.startswith("go(") and "url?" in sig, sig[:200])
        nothing, err = a.tool("help", topic="teleport")
        t.ok("…and says when it has nothing", err and "no_topic" in nothing, nothing)

        # The first call asks in the window; Allow, and it answers with a look.
        thread, box = in_thread(lambda: a.tool("open", url=f"{BASE}/shop"))
        t.ok("the window asks first", waited(lambda: agents("state").get("state") == "asking"))
        time.sleep(0.6)
        agents("allow")
        thread.join(60)
        snap, err = box.get("out", ("", True))
        t.ok("open answers with a look", not err and snap.startswith("p1 · Tea shop"), snap[:200])
        name, add, order = ref(snap, r'textbox "Name"'), ref(snap, r'button "Add to list"'), ref(snap, r'button "Place order"')
        t.ok("one line per control, with refs", name and add and order and "# Tea shop" in snap, snap)
        long_form, _ = a.tool("read_page", page="p1")
        print(f"  look {len(snap)} characters, read_page {len(long_form)}")
        t.ok("far shorter than read_page", len(snap) * 3 < len(long_form), (len(snap), len(long_form)))

        out, err = a.tool("act", page="p1", steps=f"type {name} Masala chai; click {add}")
        t.ok("act types and clicks in one call", not err and f"✓ type {name}" in out and f"✓ click {add}" in out, out)
        t.ok("…and answers with the page after", "p1 · Tea shop" in out, out)
        text, err = a.tool("read", page="p1", max_tokens=100)
        t.ok("read has the words", not err and "Added Masala chai" in text, text[:300])
        t.ok("…a slice at a time", "more: offset=1" in text.split("\n")[0], text[:200])
        rest, err = a.tool("read", page="p1", max_tokens=100, offset=1)
        t.ok("…and the next", not err and "Steeped slowly" in rest and "Added Masala chai" not in rest, rest[:200])
        again, err = a.tool("page_text", page="p1", max_tokens=100, offset=1)
        t.ok("page_text, its old name, the same", not err and again.split("\n", 1)[1] == rest.split("\n", 1)[1], again[:200])
        changed, err = a.tool("changes", page="p1")
        t.ok("changes since the last look", not err and changed.startswith("p1 · Tea shop"), changed)

        # Place order could buy: it waits for the person, and No stops it.
        thread, box = in_thread(lambda: a.tool("act", page="p1", steps=f"click {order}"))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("a press that could buy waits for a yes", asked and asked.get("kind") == "press" and asked.get("label") == "Place order", asked)
        agents("ask-no")
        thread.join(30)
        out, _ = box.get("out", ("", True))
        t.ok("…and no is no", "· denied by the person ·" in out and "Thank you" not in out, out)
        thread, box = in_thread(lambda: a.tool("act", page="p1", steps=f"click {order}"))
        waited(lambda: agents("asked").get("pending"))
        agents("ask-yes")
        thread.join(30)
        out, _ = box.get("out", ("", True))
        t.ok("…yes lets it press", f"✓ click {order} (approved by the person)" in out and "Thank you" in out, out)

        # Something only the person can do: it waits for Done.
        thread, box = in_thread(lambda: a.tool("ask_person", message="Please sign in to the shop, then press Done"))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("ask_person shows the person its words", asked and asked.get("kind") == "person" and "sign in" in asked.get("message", ""), asked)
        agents("ask-yes")
        thread.join(30)
        out, _ = box.get("out", ("", True))
        t.ok("…and hears Done", out == "The person pressed Done.", out)

        # Refs last while the page does: the same on a second look, and still
        # good after the page redraws the button.
        live, err = a.tool("open", url=f"{BASE}/live", look="interactive")
        page = live.split(" ", 1)[0]
        pick, redraw = ref(live, r'button "Pick tea"'), ref(live, r'button "Redraw"')
        again, _ = a.tool("look", page=page)
        t.ok("a ref is the same on the next look", pick and redraw and ref(again, r'button "Pick tea"') == pick, (live, again))
        found, err = a.tool("find", page=page, query="button:pick")
        t.ok("find gives the control by name", not err and re.search(r"^" + str(pick) + r' button "Pick tea"', found, re.M), found)
        out, err = a.tool("act", page=page, steps=f"click {redraw}; click {pick}")
        t.ok("…and the ref still works after a redraw", not err and f"✓ click {pick}" in out and "Picked tea" in a.tool("read", page=page)[0], out)
        outline, err = a.tool("look", page=page, mode="outline")
        t.ok("outline gives a heading's first sentence", not err and "Teas" in outline and "Darjeeling first flush is light and floral." in outline, outline)

        # A list as a table, a row an item with a ref; a schema filled.
        teas, err = a.tool("open", url=f"{BASE}/teas")
        page = teas.split(" ", 1)[0]
        t.ok("a brief look names the list", '[list "Teas" · 5 items · extract_list]' in teas, teas)
        table, err = a.tool("extract_list", page=page)
        row = re.search(r"^(e[0-9a-z]+) \| Assam gold \| ₹450 \| 4\.6$", table, re.M)
        t.ok("extract_list gives a row an item", not err and "5/5 items" in table.split("\n")[0]
             and "\nref | title | price | rating\n" in table and row, table)
        out, err = a.tool("act", page=page, steps=f"click {row.group(1) if row else 'e0'}; wait load")
        t.ok("…and its refs click", not err and "Assam gold" in out and "navigated" in out, out)
        got, err = a.tool("extract", page=page, schema={"name": "string", "price": "number", "in_stock": "boolean",
                                                        "origin": "string", "weight": "string"})
        data = re.search(r"^\{.*\}$", got, re.M)
        filled = json.loads(data.group(0)) if data else {}
        t.ok("extract fills a schema", not err and filled.get("name") == "Assam gold" and filled.get("price") == 450
             and filled.get("in_stock") is True and filled.get("origin") == "Dibrugarh", got)
        t.ok("…and says what it couldn't", "missing: weight" in got and "4/5 fields" in got.split("\n")[0], got)

        # The fuller step language.
        forms, err = a.tool("open", url=f"{BASE}/forms", look="full")
        page = forms.split(" ", 1)[0]
        city, agree = ref(forms, r'combobox "City"'), ref(forms, r'checkbox "Agree to updates"')
        out, err = a.tool("act", page=page, steps=f'select {city} Kolkata; check {agree}; check {agree}')
        t.ok("select by an option's words, and check", not err and f"✓ select {city} “Kolkata”" in out and f"✓ check {agree} (already)" in out, out)
        out, err = a.tool("act", page=page, steps='click "Reset view"')
        t.ok("a page's confirm is held and said", "dialog shown: confirm “Reset the view?”" in out, out)
        out, err = a.tool("act", page=page, steps="dialog dismiss")
        t.ok("…and dismissed by a step", "✓ dialog dismiss" in out and "Kept" in a.tool("read", page=page)[0], out)
        thread, box = in_thread(lambda: a.tool("act", page=page, steps='click "Clear note"; dialog accept'))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("OK on a confirm that deletes waits for a yes", asked and asked.get("kind") == "press" and "Delete this note" in asked.get("label", ""), asked)
        agents("ask-yes")
        thread.join(30)
        out, _ = box.get("out", ("", True))
        t.ok("…and yes says OK", "✓ dialog accept" in out and "Note gone" in a.tool("read", page=page)[0], out)
        out, err = a.tool("act", page=page, steps='click "Say hello"; dialog type Asha')
        t.ok("a prompt answered with words", "✓ dialog type" in out and "Hello Asha" in a.tool("read", page=page)[0], out)
        out, err = a.tool("act", page=page, steps='hover "Hover me"; dblclick "Double me"')
        text = a.tool("read", page=page)[0]
        t.ok("hover and a double click", not err and "Menu opened" in text and "Double clicked" in text, (out, text))
        out, err = a.tool("act", page=page, steps='rclick "Right me"')
        t.ok("a right click is the page's own menu", not err and "Menu asked" in a.tool("read", page=page)[0], out)
        out, err = a.tool("act", page=page, steps='click "Load slowly"')
        t.ok("a slow load is waited for, not slept through", "✓ settled" in out and "Loaded late" in a.tool("read", page=page)[0], out)
        out, err = a.tool("act", page=page, steps='click "Hide note"; wait gone "A note to hide"')
        t.ok("wait gone", "✓ wait gone" in out, out)
        out, err = a.tool("act", page=page, steps='click "Continue"')
        t.ok("a disabled button says what's empty", re.search(r'✗ click "Continue" · disabled · required empty: e[0-9a-z]+ textbox “Email”', out), out)
        out, err = a.tool("act", page=page, steps='type "Reset view" hi')
        t.ok("typing into a button says what it is", "· not a text field (it is button “Reset view”)" in out, out)
        out, err = a.tool("act", page=page, steps='frame "Inner form"; type "Card name" A Roy; click "Save name"')
        t.ok("steps within a frame of the same site", not err and "✓ frame" in out and "Saved A Roy" in a.tool("read", page=page)[0], out)
        out, err = a.tool("act", page=page, steps='click e9zz')
        t.ok("a ref never given says the closest", re.search(r"✗ click e9zz · no such ref · closest: e[0-9a-z]+ ", out), out)
        out, err = a.tool("act", page=page, steps=f'upload "CV" ~/Downloads/cv.pdf')
        t.ok("uploads are off until a folder is allowed", "· uploads are off · the person can allow a folder in Settings › AI and agents" in out, out)
        reset = ref(forms, r'button "Reset view"')
        out, err = a.tool("act", page=page, steps=f"reload; click {reset}")
        t.ok("a ref after a reload is found again", f"(re-found as" in out and "dialog shown" in out, out)
        a.tool("act", page=page, steps="dialog dismiss", look="none")

        covered, err = a.tool("open", url=f"{BASE}/covered", look="full")
        page = covered.split(" ", 1)[0]
        read_more = ref(covered, r'button "Read more"')
        out, err = a.tool("act", page=page, steps=f"click {read_more}")
        t.ok("a covered button says what covers it, and its close", re.search(r'· covered by dialog “Sign up for news” · close it: e[0-9a-z]+ button “No thanks”', out), out)
        cookie, err = a.tool("open", url=f"{BASE}/cookie")
        page = cookie.split(" ", 1)[0]
        out, err = a.tool("act", page=page, steps='if text "Accept cookies" click "Reject all"; if text "Accept cookies" click "Reject all"')
        t.ok("if: the step when the page shows it, skipped when not", "✓ if text “Accept cookies”: click" in out
             and "✓ if text “Accept cookies” (no, skipped)" in out, out)
        feed, err = a.tool("open", url=f"{BASE}/feed")
        page = feed.split(" ", 1)[0]
        out, err = a.tool("act", page=page, steps="scroll more", look="none")
        t.ok("scroll more waits for more to come", not err and out.startswith("✓ scroll more") and "nothing more" not in out
             and "Post 40" in a.tool("read", page=page, max_tokens=2000)[0], out)

        # The gates.
        gates, err = a.tool("open", url=f"{BASE}/gates", look="full")
        page = gates.split(" ", 1)[0]
        email, pw, pin = ref(gates, r'textbox "Email"'), ref(gates, r'textbox "Password"'), ref(gates, r'textbox "PIN code"')
        out, err = a.tool("act", page=page, steps=f"type {pw} hunter2")
        t.ok("a password is never typed by an agent", f"✗ type {pw} · sensitive field (password) · ask_person" in out and "hunter2" not in out, out)
        out, err = a.tool("act", page=page, steps=f"type {pin} 700016")
        t.ok("…a postal PIN code is", f"✓ type {pin}" in out, out)
        for steps, what in [(f"submit {email} ruma@example.com", "a submit"), (f"type {email} ruma@example.com; press Enter", "Enter")]:
            thread, box = in_thread(lambda: a.tool("act", page=page, steps=steps))
            asked = waited(lambda: agents("asked").get("pending"))
            t.ok(f"{what} on a form with a password waits for a yes", asked and "password" in asked.get("why", ""), asked)
            agents("ask-no")
            thread.join(30)
            out, _ = box.get("out", ("", True))
            t.ok("…and no is no", "denied by the person" in out and "Signed in" not in a.tool("read", page=page)[0], out)
        thread, box = in_thread(lambda: a.tool("act", page=page, steps='click "भुगतान करें"'))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("a word in Hindi waits for a yes, with no ten minutes for a payment", asked and asked.get("why") == "It could pay"
             and asked.get("siteOffer") is False, asked)
        agents("ask-no")
        thread.join(30)
        long_form, _ = a.tool("read_page", page=page)
        found = re.search(r"\{.*\}", long_form, re.S)
        nodes = json.loads(found.group(0)).get("nodes", []) if found else []
        bin_handle = next((n.get("element") for n in nodes if n.get("role") == "button" and not n.get("name")), None)
        thread, box = in_thread(lambda: a.tool("act", page=page, steps=f"click {bin_handle}"))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("an unnamed bin button waits for a yes", bin_handle and asked and asked.get("why") == "An unnamed button that looks like delete", (bin_handle, asked))
        agents("ask-no")
        thread.join(30)
        thread, box = in_thread(lambda: a.tool("act", page=page, steps='click "Delete draft"'))
        asked = waited(lambda: agents("asked").get("pending"))
        t.ok("…the ten minutes offered for a delete, once turned on", asked and asked.get("siteOffer") is True, asked)
        agents("ask-yes", site=True)
        thread.join(30)
        out, _ = box.get("out", ("", True))
        out2, _ = a.tool("act", page=page, steps='click "Delete note"')
        t.ok("…and with the tick, the next on the site goes without asking", "(approved by the person)" in out
             and "(allowed on this site for 10 minutes)" in out2 and "Deleted two" in a.tool("read", page=page)[0], (out, out2))

        # Into the gates page's tab: an agent has 8 tabs at most, and this
        # one has them all open by now. Under localhost, a site of its own:
        # 127.0.0.1 has the ten minutes ticked above.
        icons, err = a.tool("go", page=page, url=f"{BASE.replace('127.0.0.1', 'localhost')}/icons")
        def unnamed_buttons():
            # Refs belong to one look, so taken afresh before each press.
            long_form, _ = a.tool("read_page", page=page)
            found = re.search(r"\{.*\}", long_form, re.S)
            nodes = json.loads(found.group(0)).get("nodes", []) if found else []
            return [n.get("element") for n in nodes if n.get("role") == "button" and not n.get("name")]
        unnamed = unnamed_buttons()
        if len(unnamed) == 2:
            out, err = a.tool("act", page=page, steps=f"click {unnamed[1]}")
            t.ok("an unnamed button outside a form goes without asking", not err and "Slide two" in a.tool("read", page=page)[0], out)
            in_form = unnamed_buttons()[0]
            thread, box = in_thread(lambda: a.tool("act", page=page, steps=f"click {in_form}"))
            asked = waited(lambda: agents("asked").get("pending"))
            t.ok("…one in a form, its icon unreadable, waits for a yes", asked and asked.get("why") == "An unnamed button in a form", asked)
            agents("ask-no")
            thread.join(30)
            t.ok("…and no is no", "Form icon" not in a.tool("read", page=page)[0], box.get("out"))
        else:
            t.ok("the icons page has its two unnamed buttons", False, nodes)

        out, err = a.tool("disconnect")
        t.ok("disconnect", not err and out == "Disconnected.", out)
    finally:
        if a:
            a.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
