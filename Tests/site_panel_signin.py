#!/usr/bin/env python3
"""Signing in from a website in the side panel ("Popup was blocked. Allow
popups for this site and try again."), in a hidden probe.

Until 0.3.1 the panel's site never got the window it asked for: a click on
"Sign in with Google" in ChatGPT, Claude or Perplexity there made a plain tab
and handed the site nothing (window.open gave null), so the site said its
pop-up was blocked and the sign-in never came back to it.

Only local fixtures: the site is 127.0.0.1, its "identity provider" is
localhost (another site), and the provider signs in at once, as it does for
someone with a session. Each button is one shape of a real sign-in:

- google: window.open straight to the provider, sized, at the click; the
  provider posts the result back to window.opener and closes itself
  (Google Identity Services, Sign in with Apple's popup);
- async: some fetching first, then window.open (Firebase, MSAL's
  asyncPopups), read by polling the window until it is back on the site;
- blank: an empty window at the click, sent to the provider after (MSAL);
- tab: an unsized window.open, read the same way as google.

And: a window the site opens with no click gets nothing; the panel's page is
told what a tab's is about passkeys (FormRelay.withoutPasskeys); the panel
keeps its page throughout. Run with sized pop-ups in small windows on (the
default) and off.

Build first (`./build.sh`), then `python3 Tests/site_panel_signin.py`.
"""
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse, parse_qs

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("panel-signin")
PORT = sv.srv.server_port
APP = f"http://127.0.0.1:{PORT}"
IDP = f"http://localhost:{PORT}"

SITE = """<h1>Chat</h1>
<button id=google>Continue with Google</button> <button id=async>Sign in (async)</button>
<button id=blank>Sign in (blank first)</button> <button id=tab>Sign in (no size)</button>
<script>
window.result = 'idle';
const features = 'width=480,height=600';
const authorize = (state, how) => '%(idp)s/authorize?back=' + encodeURIComponent('%(app)s/back') + '&state=' + state + '&how=' + how;
addEventListener('message', (e) => {
  if (e.origin !== '%(idp)s') return;
  result = e.data && e.data.code === 'fake-code' ? 'signed in' : 'bad message';
});
function poll(popup, state) {
  const started = Date.now();
  const timer = setInterval(() => {
    if (!popup || popup.closed) { clearInterval(timer); if (result === 'waiting') result = 'closed early'; return; }
    let href = '';
    try { href = popup.location.href; } catch (e) { return; }
    if (href.startsWith('%(app)s/back') && href.includes('code=')) {
      clearInterval(timer);
      result = href.includes('state=' + state) ? 'signed in' : 'state mismatch';
      popup.close();
    } else if (Date.now() - started > 15000) { clearInterval(timer); result = 'timed out at ' + href; }
  }, 30);
}
const work = () => fetch('/delay').then(r => r.text());
document.getElementById('google').onclick = () => {
  result = 'waiting';
  const popup = window.open(authorize('g1', 'post'), 'g_signin', features);
  if (!popup) result = 'Popup was blocked';
};
document.getElementById('async').onclick = async () => {
  result = 'waiting';
  await work();
  const popup = window.open(authorize('a1', 'redirect'), 'a_signin', features);
  if (!popup) { result = 'Popup was blocked'; return; }
  poll(popup, 'a1');
};
document.getElementById('blank').onclick = async () => {
  result = 'waiting';
  const popup = window.open('about:blank', 'b_signin', features);
  if (!popup) { result = 'Popup was blocked'; return; }
  await work();
  popup.location.assign(authorize('b1', 'redirect'));
  poll(popup, 'b1');
};
document.getElementById('tab').onclick = () => {
  result = 'waiting';
  const popup = window.open(authorize('t1', 'post'));
  if (!popup) result = 'Popup was blocked';
};
</script>"""


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        q = parse_qs(url.query)
        if url.path == "/delay":
            time.sleep(0.5)
            body = "ok"
        elif url.path == "/chat":
            body = SITE % {"app": APP, "idp": IDP}
        elif url.path == "/authorize":
            how = q.get("how", [""])[0]
            state = q.get("state", [""])[0]
            if how == "post":
                # Google Identity Services' way: the answer posted to the
                # opener, for its origin only, then the window closes.
                body = ("<p>Signing you in…<script>setTimeout(() => {"
                        f" window.opener.postMessage({{code: 'fake-code', state: {state!r}}}, {APP!r});"
                        " window.close(); }, 400)</script>")
            else:
                back = q.get("back", [""])[0] + "#code=fake-code&state=" + state
                body = f"<p>Signing you in…<script>setTimeout(() => location.replace({back!r}), 400)</script>"
        else:
            body = url.path
        data = f"<!doctype html><meta charset=utf-8><title>{url.path}</title>{body}".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a): pass


sv.srv.RequestHandlerClass = H


def panel(action="state", **f): return sv.cmd({"do": "sidepanel", "action": action, **f})
def peval(js): return panel("eval", js=js).get("value")
def windows(): return len(sv.cmd({"do": "windows"})["windows"])
def tabs(): return [x["url"] for x in sv.cmd({"do": "tabs", "window": 1})["tabs"]]


def wait(cond, within=8.0):
    end = time.time() + within
    while time.time() < end:
        if cond(): return True
        time.sleep(0.2)
    return cond()


def result(within=10.0):
    end = time.time() + within
    value = peval("result")
    while value in ("idle", "waiting") and time.time() < end:
        time.sleep(0.25)
        value = peval("result")
    return value


def run(t, small, report):
    sv.setup(sidebar=True, **{"panel.sites": True, "tabs.popupWindows": small})
    sv.launch()
    label = "small windows" if small else "tabs"
    tab = sv.page("a")
    panel("site", url=f"{APP}/chat")
    wait(lambda: panel()["title"] == "/chat")
    t.ok(f"{label}: the site is in the panel", panel()["page"].endswith("/chat"), panel())

    # The same answers about passkeys as a tab's page gets.
    q = ("(window.PublicKeyCredential && PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable"
         " ? PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable().then(String) : Promise.resolve('none'))"
         ".then(v => window.__pk = v); 1")
    peval(q); sv.ev(tab, q); time.sleep(0.6)
    in_panel, in_tab = peval("window.__pk"), sv.ev(tab, "window.__pk")
    t.ok(f"{label}: the panel's page hears what a tab's does about passkeys ({in_panel})", in_panel == in_tab, (in_panel, in_tab))

    # No click, no window.
    before = (windows(), len(tabs()))
    peval("window.__auto = String(!!window.open('/authorize?how=post&state=x', 'auto', 'width=400,height=400')); 1")
    time.sleep(1.0)
    t.ok(f"{label}: no click: the site gets no window", peval("window.__auto") == "false", peval("window.__auto"))
    t.ok(f"{label}: no click: nothing opened", (windows(), len(tabs())) == before, (before, windows(), len(tabs())))

    for button in ("google", "async", "blank", "tab"):
        before = (windows(), len(tabs()))
        r = panel("tap", selector="#" + button)
        got = result()
        peval("result = 'idle', 1")
        settled = wait(lambda: (windows(), len(tabs())) == before, within=4)
        after = (windows(), len(tabs()))
        report.append((f"{label}: {button}", r, got, before, after))
        t.ok(f"{label}: {button}: signed in through the window, back in the panel", got == "signed in", (r, got))
        t.ok(f"{label}: {button}: the window closed after", settled, (before, after))
        t.ok(f"{label}: {button}: the panel kept its page", panel()["shown"] and panel()["page"].endswith("/chat"), panel()["page"])
    sv.quit()


def main():
    t = sv.T()
    report = []
    try:
        run(t, True, report)
        run(t, False, report)
    finally:
        sv.finish()
    return t, report


if __name__ == "__main__":
    t, report = main()
    print("\nwhat it saw:")
    for line in report:
        print("  ", line)
    t.done()
    sys.exit(1 if t.failed else 0)
