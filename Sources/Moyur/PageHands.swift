import AppKit
import WebKit

// What the bench (Bench.swift) and coding agents (AgentControl.swift) share
// for working a page: the scripts that read it and touch one element of a
// read, real clicks and keys handed to its view, a picture of it, a window
// off every screen for a page nobody is looking at, and the keychain mark a
// switch in Settings leaves. Nothing here decides who may do what: each of
// the two callers does that for itself, and the agent's rules are the
// stricter ones.

// MARK: - the scripts

/// Scripts run in Moyur's own content world (Web.world): the page's DOM,
/// none of its globals, so the elements kept between calls are out of the
/// page's reach. They came from bench-mcp, which now asks the bench to run
/// them, so the two speak of a page in the same words. Every value given
/// to one goes in as JSON, never as script.
enum PageScripts {
    /// Shared by every script below.
    static let helpers = #"""
    // The page's version: one more for anything that could change what a
    // look or a read shows (its elements, text or attributes; a field
    // typed in or changed; a click or a key; something loaded; an
    // animation ending). What is kept of a look or a read is for one
    // version (agent pages' caches).
    function moyurMarks() {
      var marks = globalThis.__moyurMarks;
      if (marks && marks.events) return marks;
      if (!marks) marks = globalThis.__moyurMarks = { v: 0 };
      marks.events = true;
      try {
        if (!marks.watching) {
          marks.watching = true;
          new MutationObserver(function () { marks.v++; })
            .observe(document, { subtree: true, childList: true, characterData: true, attributes: true });
        }
        ['input', 'change', 'toggle', 'click', 'keyup', 'pointerup', 'submit', 'reset', 'load', 'transitionend', 'animationend']
          .forEach(function (type) { document.addEventListener(type, function () { marks.v++; }, true); });
      } catch (e) {}
      return marks;
    }
    var ROLES = {button:1, link:1, checkbox:1, radio:1, switch:1, tab:1, menuitem:1, menuitemcheckbox:1,
      menuitemradio:1, option:1, combobox:1, textbox:1, searchbox:1, slider:1, spinbutton:1, listbox:1,
      heading:1, dialog:1, alertdialog:1, alert:1, treeitem:1, gridcell:1, iframe:1};
    var SEL = 'a[href],area[href],button,input:not([type=hidden]),select,textarea,summary,[contenteditable],' +
      '[role],[tabindex],h1,h2,h3,h4,h5,h6,iframe';
    // Fields once seen as secret stay secret: a "show password" button
    // turning one into a text field doesn't hand its value over.
    var SECRETS = globalThis.__searchSecrets || (globalThis.__searchSecrets = new WeakSet());
    function squash(s) { return String(s == null ? '' : s).replace(/\s+/g, ' ').trim().slice(0, 160); }
    function visible(el) {
      var r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) return false;
      if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return false;
      return !el.closest('[aria-hidden=true],[inert]');
    }
    // Text a person can't see is left out of what an agent is shown:
    // planted instructions hide this way. Off the page (left of it, above
    // it, past its right edge), pushed out by its indent, or the colour of
    // what's behind it. A screen reader's pixel-sized label stays: icon
    // buttons are named that way.
    function offPage(r) {
      var right = Math.max(document.documentElement ? document.documentElement.scrollWidth : 0, innerWidth);
      // Past an edge, not on it: a collapsed box at the top holds what floats in it.
      return r.right + scrollX < 0 || r.bottom + scrollY < 0 || r.left + scrollX >= right;
    }
    function rgba(c) {
      var m = /rgba?\(([^)]+)\)/.exec(c || '');
      if (!m) return null;
      var p = m[1].split(/[\s,\/]+/).filter(Boolean).map(parseFloat);
      return p.length >= 3 ? [p[0], p[1], p[2], p.length > 3 ? p[3] : 1] : null;
    }
    function luminance(c) {
      var v = c.slice(0, 3).map(function (x) { x /= 255; return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); });
      return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
    }
    // The colour behind an element's text: the nearest solid background
    // under it, or null when that can't be told (a picture, a see-through
    // layer, or something placed over other things on the way).
    function backdrop(el) {
      for (var a = el; a && a.nodeType === 1; a = a.parentElement) {
        var s = getComputedStyle(a);
        if (s.backgroundImage && s.backgroundImage !== 'none') return null;
        var c = rgba(s.backgroundColor);
        if (c && c[3] >= 0.95) return c;
        if (c && c[3] > 0.02) return null;
        if (s.position !== 'static' || s.transform !== 'none') return null;
      }
      return null;
    }
    // Whether an element's own text can't be seen: see-through, or the
    // colour of its background. Not text painted with a picture, an
    // outline or a shadow.
    var GHOSTS = new WeakMap();
    function ghost(el) {
      if (!el) return false;
      if (GHOSTS.has(el)) return GHOSTS.get(el);
      var s = getComputedStyle(el), out = false;
      if (parseFloat(s.textIndent) <= -999) out = true;
      else if (!/text/.test((s.webkitBackgroundClip || '') + ' ' + (s.backgroundClip || '')) && (!s.textShadow || s.textShadow === 'none') &&
               !(parseFloat(s.webkitTextStrokeWidth) > 0)) {
        var fill = rgba(s.webkitTextFillColor) || rgba(s.color);
        if (fill && fill[3] < 0.05) out = true;
        else if (fill && fill[3] >= 0.95) {
          var back = backdrop(el);
          if (back) { var a = luminance(fill), b = luminance(back); out = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05) < 1.1; }
        }
      }
      GHOSTS.set(el, out);
      return out;
    }
    // An element's words as a person sees them, a line break between blocks.
    function shownText(root) {
      var out = '';
      (function go(n) {
        if (n.nodeType === 3) { if (!ghost(n.parentElement)) out += n.nodeValue; return; }
        if (n.nodeType !== 1) return;
        if (n !== root) {
          var t = n.tagName;
          if (/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(t)) return;
          if (t === 'BR') { out += '\n'; return; }
          if (n.hidden || n.getAttribute('aria-hidden') === 'true' || n.hasAttribute('inert')) return;
          var s = getComputedStyle(n);
          if (s.display === 'none' || s.visibility !== 'visible' || +s.opacity < 0.05 || parseFloat(s.fontSize) < 1) return;
          if (s.display !== 'contents') {
            var r = n.getBoundingClientRect();
            if (offPage(r) || ((r.width < 1 || r.height < 1) && s.overflow !== 'visible')) return;
          }
          if (!/^inline/.test(s.display) && s.display !== 'contents') out += '\n';
        }
        for (var c = n.firstChild; c; c = c.nextSibling) go(c);
        if (n.shadowRoot && n.shadowRoot.mode === 'open') for (var d = n.shadowRoot.firstChild; d; d = d.nextSibling) go(d);
      })(root);
      return out;
    }
    // Words read as a person sees them (`said` is what innerText gave):
    // the same, unless some of them were hidden.
    function seen(el, said) {
      if (!said) return said;
      var s = squash(shownText(el));
      return s.toLowerCase() === said.toLowerCase() ? said : s;
    }
    function role(el) {
      var r = (el.getAttribute('role') || '').trim().split(/\s+/)[0];
      if (r && r !== 'none' && r !== 'presentation') return r;
      var t = el.tagName.toLowerCase();
      if (t === 'a' || t === 'area') return el.hasAttribute('href') ? 'link' : 'generic';
      if (t === 'button' || t === 'summary') return 'button';
      if (t === 'select') return el.multiple || el.size > 1 ? 'listbox' : 'combobox';
      if (t === 'textarea') return 'textbox';
      if (/^h[1-6]$/.test(t)) return 'heading';
      if (t === 'iframe') return 'iframe';
      if (t === 'input') {
        return {checkbox: 'checkbox', radio: 'radio', range: 'slider', number: 'spinbutton', search: 'searchbox',
          submit: 'button', button: 'button', reset: 'button', image: 'button', file: 'button',
          color: 'button'}[(el.type || 'text').toLowerCase()] || 'textbox';
      }
      if (el.isContentEditable) return 'textbox';
      return 'generic';
    }
    // A label's own words: not those of a list or a field inside it (a
    // select's every option), nor hidden ones.
    function labelText(l) {
      var out = '';
      (function go(n) {
        if (n.nodeType === 3) { out += n.nodeValue; return; }
        if (n.nodeType !== 1 || /^(SELECT|TEXTAREA|INPUT|OPTION|DATALIST|SCRIPT|STYLE)$/.test(n.tagName) || n.hidden) return;
        if (n !== l && getComputedStyle(n).display === 'none') return;
        for (var c = n.firstChild; c; c = c.nextSibling) go(c);
      })(l);
      return out;
    }
    function name(el) {
      var by = el.getAttribute('aria-labelledby'), t = el.tagName.toLowerCase(), s;
      if (by) {
        s = squash(by.split(/\s+/).map(function (id) {
          var n = (el.ownerDocument || document).getElementById(id); return n ? n.innerText || n.textContent : '';
        }).join(' '));
        if (s) return s;
      }
      if ((s = squash(el.getAttribute('aria-label')))) return s;
      if (/^(input|textarea|select)$/.test(t) && el.labels && el.labels.length &&
          (s = squash(Array.prototype.map.call(el.labels, labelText).join(' ')))) return s;
      if (t === 'input' && /^(submit|button|reset)$/i.test(el.type)) return squash(el.value || el.type);
      if (t === 'input' && /^image$/i.test(el.type)) return squash(el.alt || el.value);
      if (t === 'area') return squash(el.alt);
      if (t === 'iframe') return squash(el.title || el.src);
      if (!/^(input|textarea|select)$/.test(t)) {
        if ((s = squash(el.innerText))) return s;
        var img = el.querySelector('img[alt]');
        if (img && (s = squash(img.alt))) return s;
      }
      return squash(el.getAttribute('placeholder') || el.getAttribute('title'));
    }
    // A password, a card's number or code, a one-time code: by its type,
    // its autocomplete, or what its name and label say it is. Wrong the
    // safe way: a "passport" field is kept back too.
    function secret(el) {
      if (el.tagName !== 'INPUT' && el.tagName !== 'TEXTAREA') return false;
      if (SECRETS.has(el)) return true;
      var ac = (el.getAttribute('autocomplete') || '').toLowerCase();
      var said = [el.name, el.id, el.getAttribute('aria-label'), el.getAttribute('placeholder'),
        el.labels && el.labels.length ? el.labels[0].innerText : ''].join(' ');
      var yes = (el.type || '').toLowerCase() === 'password' ||
        /(^|\s)(cc-|one-time-code|current-password|new-password)/.test(ac) ||
        /pass|pwd|otp|one.?time|2fa|totp|verification.?code|security.?code|cvc|cvv|csc|card.?(number|num|no)|cc.?num|\bpin\b/i.test(said);
      if (yes) SECRETS.add(el);
      return yes;
    }
    // The kind of secret a field asks for, for the gate: a password, a
    // card's number or code, a one-time code or a PIN, which an agent never
    // types; an IBAN or a UPI ID, whose form waits for the person's yes.
    // Narrower than secret(), which hides more: a postal PIN code is none.
    function secretKind(el) {
      if (!el || (el.tagName !== 'INPUT' && el.tagName !== 'TEXTAREA')) return '';
      var ac = (el.getAttribute('autocomplete') || '').toLowerCase();
      if (/postal-code|address|cc-name/.test(ac)) return '';
      var said = [el.name, el.id, el.getAttribute('aria-label'), el.getAttribute('placeholder'),
        el.labels && el.labels.length ? labelText(el.labels[0]) : ''].join(' ').toLowerCase();
      if ((el.type || '').toLowerCase() === 'password' || /current-password|new-password/.test(ac) || /password|passwd|passcode|\bpwd\b/.test(said)) return 'password';
      if (/cc-number/.test(ac) || /card.?(number|num|no)\b|cc.?num/.test(said)) return 'card';
      if (/cc-csc/.test(ac) || /\bcvv|\bcvc|\bcsc\b|security.?code/.test(said)) return 'cvv';
      if (/one-time-code/.test(ac) || /\botp\b|one.?time|verification.?code|\b2fa\b|totp/.test(said)) return 'otp';
      if (/\bpin\b/.test(said) && !/pin.?code|pincode|postal|zip/.test(said)) return 'pin';
      if (/\biban\b/.test(said)) return 'iban';
      if (/\bupi\b|\bvpa\b/.test(said)) return 'upi';
      return '';
    }
    // A form as the gate sees it: where it goes, its secret fields, and
    // what its own button is called.
    function formInfo(form) {
      var kinds = [], button = null;
      Array.prototype.forEach.call(form.elements, function (f) {
        var k = secretKind(f);
        if (k && kinds.indexOf(k) < 0) kinds.push(k);
        if (!button && ((f.tagName === 'BUTTON' && (f.getAttribute('type') || 'submit').toLowerCase() === 'submit') ||
            (f.tagName === 'INPUT' && /^(submit|image)$/i.test(f.type || '')))) button = f;
      });
      return { action: form.getAttribute('action') != null ? String(form.action) : '', secrets: kinds, button: button ? name(button) : '' };
    }
    // A box for writing with a send button near it, as a chat's or a
    // comment's is: Enter in it sends.
    function composer(el) {
      if (!(el.tagName === 'TEXTAREA' || el.isContentEditable)) return false;
      var names = [];
      for (var a = el.parentElement, k = 0; a && k < 5; a = a.parentElement, k++) {
        var bs = a.querySelectorAll('button, [role=button], input[type=submit]');
        for (var i = 0; i < bs.length && i < 20; i++) {
          var said = (name(bs[i]) + ' ' + (bs[i].getAttribute('class') || '') + ' ' + (bs[i].getAttribute('data-testid') || '')).toLowerCase();
          if (/\b(send|post|reply|tweet|comment|publish)\b/.test(said)) return true;
          var said1 = squash(name(bs[i])).slice(0, 40);
          if (said1 && names.length < 40 && names.indexOf(said1) < 0) names.push(said1);
        }
      }
      // In another language: AgentRules.composes knows the words.
      return names;
    }
    // Where a press goes, for the gate: a link's address, the form a
    // button sends, the page it's on; and for a control with no name, what
    // its icon says it is.
    function gateInfo(el) {
      var out = { role: wanted(el) || role(el), name: name(el) }, a = el.closest('a[href]');
      if (a) out.href = String(a.href);
      var form = el.form || el.closest('form'), t = el.tagName, type = (el.getAttribute('type') || '').toLowerCase();
      if (form && ((t === 'BUTTON' && (type || 'submit') === 'submit') || (t === 'INPUT' && /^(submit|image)$/.test(type)))) out.form = formInfo(form);
      if (!name(el)) {
        var hint = [typeof el.className === 'string' ? el.className : el.getAttribute('class'), el.id, el.getAttribute('data-icon'),
          el.getAttribute('data-testid'), el.getAttribute('title')];
        Array.prototype.slice.call(el.querySelectorAll('use, svg, i, span, img, title'), 0, 8).forEach(function (n) {
          hint.push(n.getAttribute('href'), n.getAttribute('xlink:href'), n.getAttribute('class'), n.getAttribute('alt'), n.getAttribute('data-icon'),
            /^(I|SPAN|TITLE|title)$/.test(n.tagName) ? squash(n.textContent).slice(0, 30) : '');
        });
        out.icon = squash(hint.filter(Boolean).join(' ')).toLowerCase().slice(0, 300);
        // Where it sits, for an icon nothing can read: a form, a dialog,
        // a page that asks for a password.
        if (form) out.inForm = true;
        if (el.closest('dialog, [role=dialog], [role=alertdialog], [aria-modal=true]')) out.inDialog = true;
        if (document.querySelector('input[type=password]')) out.signIn = true;
      }
      return out;
    }
    function editable(el) {
      if (el.isContentEditable) return true;
      if (el.tagName === 'TEXTAREA') return true;
      return el.tagName === 'INPUT' &&
        !/^(checkbox|radio|submit|button|reset|image|file|range|color|hidden)$/i.test(el.type || 'text');
    }
    function wanted(el) {
      var r = role(el);
      if (ROLES[r]) return r;
      var ti = el.getAttribute('tabindex');
      return ti !== null && +ti >= 0 ? r : null;
    }
    function candidates(start) {
      // The document's (or a same-site frame's), then each open shadow
      // root's: a closed one is the page's own business.
      var out = [], roots = [start || document];
      while (roots.length) {
        var root = roots.shift();
        Array.prototype.push.apply(out, root.querySelectorAll(SEL));
        var all = root.querySelectorAll('*');
        for (var i = 0; i < all.length; i++) if (all[i].shadowRoot) roots.push(all[i].shadowRoot);
      }
      return out;
    }
    // Where an element's frame sits in the top page, in CSS pixels: each
    // frame's box, border and padding on the way up; [0, 0] in the top
    // document, null in a frame of another site's.
    function frameOffset(el) {
      var x = 0, y = 0, d = el.ownerDocument;
      while (d && d !== document) {
        var f = null;
        try { f = d.defaultView && d.defaultView.frameElement; } catch (e) {}
        if (!f) return null;
        var r = f.getBoundingClientRect(), s = getComputedStyle(f);
        x += r.left + f.clientLeft + (parseFloat(s.paddingLeft) || 0);
        y += r.top + f.clientTop + (parseFloat(s.paddingTop) || 0);
        d = f.ownerDocument;
      }
      return [x, y];
    }
    // The document's changes and network, timed (performance clock), for
    // whether it has settled after something was done to it.
    function quietOn() {
      var q = globalThis.__moyurQuiet;
      if (q && q.doc === document) return q;
      var now = performance.timeOrigin + performance.now();
      var nav = performance.getEntriesByType('navigation')[0];
      var loaded = nav && nav.loadEventEnd > 0 ? performance.timeOrigin + nav.loadEventEnd : 0;
      // Whatever changed before now wasn't seen: since the load, or a moment.
      q = globalThis.__moyurQuiet = { doc: document, last: loaded ? Math.max(loaded, now - 200) : now, net: 0, seen: 0 };
      // Beacons, pictures and media don't hold a page up; nor do the usual
      // analytics.
      q.count = function (e) {
        if (/^(beacon|img|image|video|audio|track|ping)$/.test(e.initiatorType || '')) return;
        if (/google-analytics|googletagmanager|doubleclick|facebook\.com\/tr|hotjar|segment\.io|mixpanel|sentry|newrelic|nr-data|clarity\.ms/.test(e.name || '')) return;
        var end = performance.timeOrigin + (e.responseEnd || e.startTime + e.duration);
        if (end > q.net) q.net = end;
      };
      try {
        new MutationObserver(function (list) {
          for (var k = 0; k < list.length; k++) {
            var m = list[k];
            if (m.type !== 'childList' || m.addedNodes.length || m.removedNodes.length) { q.last = performance.timeOrigin + performance.now(); return; }
          }
        }).observe(document, { subtree: true, childList: true, characterData: true, attributes: true,
          attributeFilter: ['hidden', 'open', 'disabled', 'aria-hidden', 'aria-busy', 'aria-expanded'] });
      } catch (e) {}
      try { new PerformanceObserver(function (l) { l.getEntries().forEach(q.count); }).observe({ type: 'resource', buffered: true }); } catch (e) {}
      return q;
    }
    function described(el) {
      var s = el.tagName.toLowerCase();
      if (el.id) s += '#' + el.id;
      if (typeof el.className === 'string' && el.className.trim()) s += '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.');
      return s;
    }

    """#

    private static let readBody = #"""
    (function (key, snap, most, longest, withText) {
      var found = candidates(), els = [], nodes = [], cut = false, vw = innerWidth, vh = innerHeight;
      for (var i = 0; i < found.length; i++) {
        var el = found[i], r0 = wanted(el);
        if (!r0 || !visible(el)) continue;
        if (nodes.length >= most) { cut = true; break; }
        var r = el.getBoundingClientRect(), n = { e: els.length, role: r0, name: name(el) };
        if (r0 === 'heading') n.level = +(el.getAttribute('aria-level') || el.tagName.slice(1)) || 2;
        if (/^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName) && !/^(submit|button|reset|image|checkbox|radio)$/i.test(el.type || '')) {
          if (secret(el)) { n.redacted = true; n.filled = !!el.value; } else n.value = String(el.value).slice(0, 500);
        } else if (el.isContentEditable) n.value = String(el.innerText).slice(0, 500);
        if (/^(checkbox|radio)$/i.test(el.type || '') && el.tagName === 'INPUT') n.checked = el.checked;
        ['checked', 'expanded', 'selected', 'pressed'].forEach(function (k) {
          var v = el.getAttribute('aria-' + k); if (v === 'true' || v === 'false') n[k] = v === 'true';
        });
        if (el.disabled || el.getAttribute('aria-disabled') === 'true') n.disabled = true;
        if (el.readOnly) n.readonly = true;
        if (el.tagName === 'A' && el.href) n.href = String(el.href).slice(0, 300);
        if (el.getRootNode() !== document) n.shadow = true;
        n.box = [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)];
        n.inView = r.bottom > 0 && r.right > 0 && r.top < vh && r.left < vw;
        els.push(el); nodes.push(n);
      }
      globalThis[key] = { snap: snap, els: els };
      var out = { url: location.href, title: document.title, nodes: nodes, nodesTruncated: cut,
        viewport: { width: vw, height: vh, scrollY: Math.round(scrollY),
          scrollHeight: document.documentElement ? document.documentElement.scrollHeight : 0 } };
      if (withText) {
        // What a person sees of it: hidden words left out.
        var text = document.body ? shownText(document.body).replace(/[ \t\u00a0]+/g, ' ').replace(/ ?\n\s*/g, '\n').trim() : '';
        out.textTruncated = text.length > longest;
        out.text = text.slice(0, longest);
      }
      return JSON.stringify(out);
    })
    """#

    private static let touchBody = #"""
    (function (key, snap, i, how, text, replace, strict) {
      // Refs this names in its answer (a close button, a field left empty),
      // in the look's numbering, with what each is called, for the gate.
      var names = [];
      function no(code, message, hint) {
        var o = { error: code, message: message };
        if (hint) o.hint = hint;
        if (names.length) o.names = names;
        return JSON.stringify(o);
      }
      function yes(o) { o.ok = true; if (names.length) o.names = names; return JSON.stringify(o); }
      var kept = globalThis[key];
      // A look's refs last as long as the document (any look of it since
      // `from`); a read_page's, until the next read.
      var lasting = kept && kept.ids;
      if (!kept || (lasting ? snap < kept.from || snap > kept.snap : kept.snap !== snap))
        return no('stale_element', lasting || !kept ? 'stale (the page changed)' : 'The page has changed since that read_page');
      var el = kept.els[i];
      // Re-rendered by the page since the look: the one element with its
      // role and name takes its ref; more than one, and it's left to a look.
      if ((!el || !el.isConnected) && lasting && kept.sig[i]) {
        var said = kept.sig[i].split('\u0001'), same = [];
        candidates().forEach(function (c) { if (wanted(c) === said[0] && visible(c) && name(c) === said[1]) same.push(c); });
        if (same.length === 1) { el = kept.els[i] = same[0]; kept.ids.set(el, i); }
      }
      if (!el || !el.isConnected) return no('detached', 'no longer in the page');
      quietOn();
      function ref(e) {
        if (!lasting || !e) return '';
        var id = kept.ids.get(e), nm = name(e);
        if (id == null) { id = kept.next++; kept.ids.set(e, id); kept.sig[id] = (wanted(e) || role(e)) + '\u0001' + nm + '\u0001'; }
        kept.els[id] = e;
        names.push([id, nm]);
        return 'e' + id.toString(36);
      }
      function called(e) { var r = wanted(e) || role(e), nm = name(e); return r + (nm ? ' “' + nm.slice(0, 60) + '”' : ''); }
      // What covers a point: the dialog or the fixed bar it is in, and a
      // button that would close it.
      function cover(hit) {
        if (!hit) return { what: 'nothing at its middle' };
        var box = hit.closest('dialog, [role=dialog], [role=alertdialog], [aria-modal=true]'), modal = !!box;
        for (var a = hit; !box && a && a.nodeType === 1 && a !== a.ownerDocument.body; a = a.parentElement) {
          var p = getComputedStyle(a).position;
          if (p === 'fixed' || p === 'sticky') box = a;
        }
        if (!box) return { what: described(hit) };
        var head = box.querySelector('h1, h2, h3, h4, [role=heading]'), by = box.getAttribute('aria-labelledby');
        var byEl = by ? box.ownerDocument.getElementById(by.split(/\s+/)[0]) : null;
        var nm = squash(box.getAttribute('aria-label')) || (byEl ? squash(byEl.innerText) : '') || squash(head ? head.innerText : box.innerText).slice(0, 60);
        var close = null, best = 0;
        box.querySelectorAll('button, a[href], [role=button], input[type=button], input[type=submit]').forEach(function (b) {
          if (!visible(b)) return;
          var n = name(b).toLowerCase(), s = 0;
          if (/^(close|dismiss|x|×|✕|✖)$|\bclose\b|dismiss/.test(n)) s = 3;
          else if (/no,? thanks|not now|maybe later|skip|reject|decline|continue without/.test(n)) s = 2;
          if (s > best) { best = s; close = b; }
        });
        return { what: (modal ? 'dialog' : 'a bar') + (nm ? ' “' + nm + '”' : ''), close: close };
      }
      // Choosing a file is a person's to do: never from here.
      if (strict && el.tagName === 'INPUT' && /^file$/i.test(el.type || '')) return no('file_input', 'Choosing files is left to you');
      var doc = el.ownerDocument || document, win = doc.defaultView || window;
      if (how === 'click' || how === 'hover' || how === 'menu') {
        if (how === 'click' && el.disabled) {
          var empty = [], form = el.form || el.closest('form');
          if (form) Array.prototype.forEach.call(form.elements, function (f) {
            if (empty.length >= 3 || !f.required || f.disabled || !visible(f)) return;
            if (/^(checkbox|radio)$/i.test(f.type || '') ? !f.checked : !String(f.value || '').trim()) empty.push(ref(f) + ' ' + called(f));
          });
          return no('disabled', 'disabled', empty.length ? 'required empty: ' + empty.join(', ') : '');
        }
        var outer = null;
        for (var d = doc; d && d !== document; ) {
          var f0 = null;
          try { f0 = d.defaultView && d.defaultView.frameElement; } catch (e) {}
          if (!f0) return no('cross_origin', 'in another site’s frame');
          outer = f0; d = f0.ownerDocument;
        }
        if (outer) outer.scrollIntoView({ block: 'center', inline: 'center' });
        el.scrollIntoView({ block: 'center', inline: 'center' });
        var r = el.getBoundingClientRect();
        if (!r.width || !r.height || !visible(el)) return no('not_visible', 'hidden', 'open what holds it, or find another');
        var ix = r.left + r.width / 2, iy = r.top + r.height / 2, off = frameOffset(el);
        if (!off) return no('cross_origin', 'in another site’s frame');
        var x = ix + off[0], y = iy + off[1];
        if (ix < 0 || iy < 0 || ix >= win.innerWidth || iy >= win.innerHeight || x < 0 || y < 0 || x >= innerWidth || y >= innerHeight)
          return no('out_of_view', 'cannot be scrolled into view');
        var hit = doc.elementFromPoint(ix, iy);
        while (hit && hit.shadowRoot) {
          var deeper = hit.shadowRoot.elementFromPoint(ix, iy);
          if (!deeper || deeper === hit) break;
          hit = deeper;
        }
        var label = hit && hit.closest ? hit.closest('label') : null;
        if (outer) { var top = document.elementFromPoint(x, y); if (top !== outer) hit = top; }
        if (!hit || !(hit === el || el.contains(hit) || (label && label.control === el))) {
          var c = cover(hit);
          return no('obscured', 'covered by ' + c.what, c.close ? 'close it: ' + ref(c.close) + ' ' + called(c.close) : '');
        }
        if (strict && label && label.control && label.control.tagName === 'INPUT' && /^file$/i.test(label.control.type || ''))
          return no('file_input', 'Choosing files is left to you');
        // The page's own context menu, and a pointer come over: told to the
        // page as the events a hand's would fire (a window off screen hears
        // no pointer of its own).
        if (how === 'menu') {
          el.dispatchEvent(new win.MouseEvent('contextmenu', { bubbles: true, cancelable: true, composed: true, view: win,
            clientX: ix, clientY: iy, button: 2, buttons: 2 }));
          return yes({ at: [Math.round(x), Math.round(y)] });
        }
        if (how === 'hover') {
          var at = { bubbles: true, cancelable: true, composed: true, view: win, clientX: ix, clientY: iy };
          var still = { bubbles: false, cancelable: false, composed: true, view: win, clientX: ix, clientY: iy };
          if (win.PointerEvent) { el.dispatchEvent(new win.PointerEvent('pointerover', at)); el.dispatchEvent(new win.PointerEvent('pointerenter', still)); }
          el.dispatchEvent(new win.MouseEvent('mouseover', at));
          el.dispatchEvent(new win.MouseEvent('mouseenter', still));
          if (win.PointerEvent) el.dispatchEvent(new win.PointerEvent('pointermove', at));
          el.dispatchEvent(new win.MouseEvent('mousemove', at));
          return yes({ at: [Math.round(x), Math.round(y)] });
        }
        // A selector naming exactly this element, for the bench's real click;
        // none inside a shadow root or a frame, which a selector can't reach.
        var q = null;
        if (el.getRootNode() === document) {
          var parts = [];
          for (var n = el; n && n !== document.documentElement; n = n.parentElement) {
            var k = 1;
            for (var p = n.previousElementSibling; p; p = p.previousElementSibling) if (p.tagName === n.tagName) k++;
            parts.unshift(n.tagName.toLowerCase() + ':nth-of-type(' + k + ')');
          }
          parts.unshift('html');
          q = parts.join(' > ');
          if (document.querySelector(q) !== el) q = null;
        }
        return yes({ selector: q, at: [Math.round(x), Math.round(y)], gate: gateInfo(el) });
      }
      // The form a field sends, for the gate before a submit or an Enter.
      if (how === 'about') {
        var f1 = el.form || el.closest('form');
        return yes({ form: f1 ? formInfo(f1) : null, composer: composer(el), field: el.tagName === 'INPUT' });
      }
      if (how === 'press') { el.click(); return yes({}); }
      if (how === 'scroll') {
        el.scrollIntoView({ block: 'center', inline: 'nearest' });
        return yes({ scrollY: Math.round(scrollY) });
      }
      if (how === 'state') {
        var on = null, radio = wanted(el) === 'radio';
        if (el.tagName === 'INPUT' && /^(checkbox|radio)$/i.test(el.type || '')) on = el.checked;
        else {
          var a1 = el.getAttribute('aria-checked') || el.getAttribute('aria-pressed') || el.getAttribute('aria-selected');
          if (a1 === 'true' || a1 === 'false' || a1 === 'mixed') on = a1 === 'true';
        }
        if (on === null) return no('not_checkable', 'not a checkbox (it is ' + called(el) + ')', 'click it instead');
        return yes({ on: on, radio: radio, disabled: !!el.disabled });
      }
      if (how === 'select') {
        if (el.tagName !== 'SELECT') return no('not_select', 'not a list of options (it is ' + called(el) + ')', 'click it, then click the option');
        if (el.disabled) return no('disabled', 'disabled');
        var want = squash(text).toLowerCase(), pick = null, opts = Array.prototype.slice.call(el.options);
        [function (o) { return squash(o.text).toLowerCase() === want || String(o.value).toLowerCase() === want; },
         function (o) { return squash(o.text).toLowerCase().indexOf(want) === 0; },
         function (o) { return squash(o.text).toLowerCase().indexOf(want) !== -1; }].forEach(function (test) {
          if (!pick) opts.forEach(function (o) { if (!pick && !o.disabled && test(o)) pick = o; });
        });
        if (!pick) return no('no_option', 'no option “' + squash(text).slice(0, 40) + '”', 'options: ' +
          opts.slice(0, 8).map(function (o) { return '“' + squash(o.text).slice(0, 30) + '”'; }).join(', ') + (opts.length > 8 ? ', …' : ''));
        el.focus();
        el.value = pick.value;
        pick.selected = true;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
        return yes({ chose: squash(pick.text).slice(0, 80) });
      }
      if (!editable(el)) return no('not_editable', 'not a text field (it is ' + called(el) + ')',
        el.tagName === 'SELECT' ? 'select it by an option’s words' : /^(checkbox|radio)$/i.test(el.type || '') ? 'check or uncheck it' : '');
      if (el.disabled || el.readOnly) return no('not_editable', el.disabled ? 'disabled' : 'read-only');
      // A password, a card's number or code, a one-time code, a PIN: the
      // person's to type, never an agent's.
      var kind = strict && text ? secretKind(el) : '';
      if (/^(password|card|cvv|otp|pin)$/.test(kind) && (how === 'set' || how === 'focus'))
        return no('secret_field', 'sensitive field (' + kind + ')', 'ask_person to type it in Moyur');
      var before = el.isContentEditable ? el.textContent : el.value;
      var want = replace ? text : before + text;
      if (how === 'focus') {
        el.scrollIntoView({ block: 'center', inline: 'nearest' });
        el.focus();
        if (replace) {
          if (el.isContentEditable) getSelection().selectAllChildren(el);
          else if (el.select) el.select();
        } else if (!el.isContentEditable && el.setSelectionRange) {
          try { el.setSelectionRange(el.value.length, el.value.length); } catch (e) {}
        }
        // What the field should hold once typed into, kept here when it is
        // secret: what it held before is not for whoever asked.
        if (secret(el)) { kept.want = want; return yes({ want: null }); }
        return yes({ want: want });
      }
      if (how === 'set') {
        el.focus();
        // Through the field's own setter, with the events a keystroke fires,
        // as ./bench type does, so frameworks notice.
        if (el.isContentEditable) {
          el.textContent = want;
          el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
        } else {
          var proto = el.tagName === 'TEXTAREA' ? win.HTMLTextAreaElement.prototype : win.HTMLInputElement.prototype;
          var setter = Object.getOwnPropertyDescriptor(proto, 'value');
          if (setter && setter.set) setter.set.call(el, want); else el.value = want;
          el.dispatchEvent(new Event('input', { bubbles: true }));
          el.dispatchEvent(new Event('change', { bubbles: true }));
        }
      }
      if (how === 'submit') {
        var form1 = el.form || el.closest('form');
        if (!form1) return no('no_form', 'in no form', 'press Enter, or click its button');
        if (form1.requestSubmit) form1.requestSubmit(); else form1.submit();
        return yes({});
      }
      var got = el.isContentEditable ? el.textContent : el.value;
      var expected = how === 'verify' ? (text === null ? kept.want : text) : want;
      var out = { verified: got === expected };
      if (!out.verified && !secret(el)) out.holds = String(got).slice(0, 500);
      return yes(out);
    })
    """#

    private static let checkBody = #"""
    (function (c) {
      var ok = true;
      try {
        if (c.text != null) ok = ok && !!document.body && document.body.innerText.indexOf(c.text) !== -1;
        if (c.url != null) ok = ok && location.href.indexOf(c.url) !== -1;
        if (c.selector != null) { var e = document.querySelector(c.selector); ok = ok && !!e && visible(e); }
        if (c.ref != null) {
          var kept = globalThis[c.ref[0]], e = kept && kept.els ? kept.els[c.ref[1]] : null;
          ok = ok && !!e && e.isConnected && visible(e);
        }
        if (c.role != null || c.name != null) {
          var want = c.name == null ? null : String(c.name).toLowerCase();
          ok = ok && candidates().some(function (el) {
            var r = wanted(el);
            return r && (c.role == null || r === c.role) &&
              (want == null || name(el).toLowerCase().indexOf(want) !== -1) && visible(el);
          });
        }
      } catch (e) {
        return JSON.stringify({ error: 'bad_condition', message: String(e && e.message || e) });
      }
      var out = { met: c.gone ? !ok : ok, url: location.href, title: document.title };
      // Not met: what the page says instead, an alert or an error of its own.
      if (!out.met) {
        var said = document.querySelector('[role=alert], [role=alertdialog], [aria-live=assertive], .error, .alert, .flash, .toast');
        if (said && visible(said)) out.shows = squash(shownText(said)).slice(0, 120);
      }
      return JSON.stringify(out);
    })
    """#

    /// What a picture of the page must not show: every secret field (by
    /// what it says it is, or because Moyur filled it or saw it as a
    /// password: the shared secret set), and everything whose inside isn't
    /// read here and so can't be vouched for — every frame, whoever's it
    /// is, every embed and object, and an element that draws something but
    /// shows no inside to read, as one with a closed shadow root does. A
    /// custom element that does so is always counted; a standard one that
    /// can carry a shadow root (div, span, section…) only up to a field's or
    /// a widget's size, or every empty background would go too. A closed
    /// root on a standard element larger than that, or one whose host also
    /// has children of its own, is not told apart from an ordinary element.
    private static let maskedHelper = #"""
    function masked() {
      var out = [], roots = [document];
      var hosts = /^(ARTICLE|ASIDE|BLOCKQUOTE|DIV|FOOTER|H[1-6]|HEADER|MAIN|NAV|P|SECTION|SPAN)$/;
      while (roots.length) {
        var root = roots.shift(), all = root.querySelectorAll('*');
        for (var i = 0; i < all.length; i++) {
          var el = all[i], t = el.tagName;
          if (el.shadowRoot) roots.push(el.shadowRoot);
          if (/^(IFRAME|FRAME|EMBED|OBJECT|PORTAL|FENCEDFRAME)$/.test(t)) { out.push(el); continue; }
          if ((t === 'INPUT' || t === 'TEXTAREA') && secret(el)) { out.push(el); continue; }
          if (el.shadowRoot || el.children.length || (el.textContent || '').trim()) continue;
          var r = el.getBoundingClientRect();
          if (!r.width || !r.height) continue;
          if (t.indexOf('-') > 0 || (hosts.test(t) && r.width <= 800 && r.height <= 300)) out.push(el);
        }
      }
      return out;
    }
    function boxes(els) {
      var out = [];
      els.forEach(function (el) {
        var r = el.getBoundingClientRect();
        if (r.width && r.height) out.push([r.left - 2, r.top - 2, r.width + 4, r.height + 4]);
      });
      return out;
    }

    """#

    /// Where a picture must be blacked out, in CSS pixels of the viewport.
    static var secrets: String {
        helpers + maskedHelper
            + "JSON.stringify({ boxes: boxes(masked()), width: innerWidth, height: innerHeight })"
    }

    /// What a picture must not show, made invisible for the time the picture
    /// is taken (opacity, which nothing inside can undo), and where it was.
    /// Kept under `key` for `shown`, which puts each back as it was.
    static func hidden(key: String) -> String {
        call(maskedHelper + #"""
        (function (key) {
          var els = masked(), kept = [];
          els.forEach(function (el) {
            kept.push([el, el.style.getPropertyValue('opacity'), el.style.getPropertyPriority('opacity')]);
            el.style.setProperty('opacity', '0', 'important');
          });
          globalThis[key] = kept;
          return JSON.stringify({ boxes: boxes(els), width: innerWidth, height: innerHeight });
        })
        """#, [key])
    }

    static func shown(key: String) -> String {
        call(#"""
        (function (key) {
          var kept = globalThis[key] || [];
          kept.forEach(function (k) {
            if (k[1]) k[0].style.setProperty('opacity', k[1], k[2]); else k[0].style.removeProperty('opacity');
          });
          globalThis[key] = null;
          return JSON.stringify({ shown: kept.length });
        })
        """#, [key])
    }

    static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.fragmentsAllowed]),
              let text = String(data: data, encoding: .utf8) else { return "null" }
        return String(text.dropFirst().dropLast())
    }

    static func call(_ body: String, _ args: [Any]) -> String {
        helpers + body + "(" + args.map(json).joined(separator: ", ") + ")"
    }

    /// The page's visible controls and headings, with the element list kept
    /// under `key` for touch.
    static func read(key: String, snap: Int, most: Int, longest: Int, text: Bool) -> String {
        call(readBody, [key, snap, most, longest, text])
    }

    /// One element of the last read under `key`: "click", "press", "scroll",
    /// "focus", "set", "submit", "verify" or "check". `strict` refuses file
    /// fields. A nil text for "verify" checks against what "focus" kept.
    static func touch(key: String, snap: Int, index: Int, how: String, text: String?,
                      replace: Bool, strict: Bool = false) -> String {
        call(touchBody, [key, snap, index, how, text ?? NSNull(), replace, strict])
    }

    static func check(_ condition: [String: Any]) -> String {
        call(checkBody, [condition])
    }

    /// What has the focus, for the gate before a key that could press it:
    /// a field's form, whether it is a box with a send button near it, a
    /// button or link as a click would find it, what secret it is for, or
    /// that it is in another site's frame, where nothing can be asked.
    static var focused: String {
        call(#"""
        (function () {
          var el = document.activeElement;
          for (var k = 0; k < 5 && el; k++) {
            if (el.shadowRoot && el.shadowRoot.activeElement) { el = el.shadowRoot.activeElement; continue; }
            var inner = null, framed = /^(IFRAME|FRAME)$/.test(el.tagName);
            try { inner = /^(IFRAME|FRAME)$/.test(el.tagName) && el.contentDocument ? el.contentDocument.activeElement : null; } catch (e) {}
            if (inner) { el = inner; continue; }
            if (framed) {
              var seen = false;
              try { seen = !!el.contentDocument; } catch (e) {}
              if (!seen) return JSON.stringify({ field: false, foreign: true });
            }
            break;
          }
          if (!el || el === document.body || el === document.documentElement) return JSON.stringify({ field: false });
          var f = el.form || el.closest('form');
          var gate = editable(el) ? null : gateInfo(el);
          // The page's own column with the focus (a skip link's target):
          // all its text isn't a button's name.
          if (gate && !ROLES[role(el)] && gate.name.length > 80) gate.name = '';
          return JSON.stringify({ field: el.tagName === 'INPUT', form: f ? formInfo(f) : null, composer: composer(el),
            writes: editable(el), secret: editable(el) ? secretKind(el) || '' : '', gate: gate });
        })
        """#, [])
    }

    /// Whether the page has settled `elapsed` ms after something was done
    /// to it: loaded, no change to the document for 300 ms and nothing
    /// fetched for 500 (beacons, pictures and media aside), and nothing
    /// showing it is busy. After two seconds a page that keeps changing,
    /// or keeps fetching, counts as settled once the other has stopped.
    static func quiet(elapsed: Double) -> String {
        call(#"""
        (function (elapsed) {
          var q = quietOn(), now = performance.timeOrigin + performance.now(), since = now - elapsed;
          var es = performance.getEntriesByType('resource');
          for (var k = q.seen; k < es.length; k++) q.count(es[k]);
          q.seen = es.length;
          var dom = now - Math.max(q.last, since), net = now - q.net, busy = false;
          var bs = document.querySelectorAll('[aria-busy=true], [role=progressbar]:not([aria-valuenow]), .spinner, .loader, .loading, [class*=skeleton]');
          for (var j = 0; j < bs.length && j < 40; j++) if (visible(bs[j])) { busy = true; break; }
          var ready = document.readyState !== 'loading';
          var settled = ready && ((dom >= 300 && net >= 500 && !busy) || (elapsed >= 2000 && (dom >= 300 || (net >= 500 && !busy))));
          return JSON.stringify({ settled: settled, dom: Math.round(dom), net: Math.round(net), busy: busy });
        })
        """#, [elapsed])
    }


    /// The page scrolled by so many CSS pixels, or to its "top" or "bottom".
    static func scroll(dx: Double, dy: Double, to end: String?) -> String {
        call(#"""
        (function (dx, dy, to) {
          if (to === 'top') scrollTo(scrollX, 0);
          else if (to === 'bottom') scrollTo(scrollX, document.documentElement.scrollHeight);
          else scrollBy(dx, dy);
          return JSON.stringify({ scrollX: Math.round(scrollX), scrollY: Math.round(scrollY), height: innerHeight,
            scrollHeight: document.documentElement ? document.documentElement.scrollHeight : 0 });
        })
        """#, [dx, dy, end ?? NSNull()])
    }
}

// MARK: - hands

/// Input handed straight to a page's view, as the hand's would be: never
/// through the app's own event queue, so none of Moyur's shortcuts or
/// menus hears it, and never moving the pointer.
@MainActor
enum PageHands {
    /// A click at a point in the view's own top-left points. "middle" for
    /// the middle button.
    @discardableResult
    static func click(_ view: WKWebView, at point: [Double], held: NSEvent.ModifierFlags = [], middle: Bool = false,
                      count: Int = 1) -> Bool {
        guard let window = view.window, let spot = spot(view, point) else { return false }
        let types: [NSEvent.EventType] = middle ? [.otherMouseDown, .otherMouseUp] : [.leftMouseDown, .leftMouseUp]
        // A double click is two, the second counted as such.
        for (n, type) in (1...max(1, min(count, 3))).flatMap({ n in types.map { (n, $0) } }) {
            guard var event = NSEvent.mouseEvent(
                with: type, location: spot, modifierFlags: held,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: n, pressure: type == types[0] ? 1 : 0
            ) else { continue }
            if middle, let raw = event.cgEvent {
                raw.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                if let again = NSEvent(cgEvent: raw) { event = again }
            }
            switch type {
            case .leftMouseDown: view.mouseDown(with: event)
            case .otherMouseDown: view.otherMouseDown(with: event)
            case .otherMouseUp: view.otherMouseUp(with: event)
            default: view.mouseUp(with: event)
            }
        }
        return true
    }

    /// A point of the page (top-left CSS pixels) in its window. The page
    /// measures in its own CSS pixels; zoomed (View › Zoom In, a site's own
    /// zoom, Settings' page zoom) each is that many of the view's points.
    /// Taken as points, a click at 125% landed a quarter short, above most
    /// links (#1464).
    private static func spot(_ view: WKWebView, _ point: [Double]) -> NSPoint? {
        guard point.count == 2 else { return nil }
        let zoom = view.pageZoom > 0 ? Double(view.pageZoom) : 1
        let x = point[0] * zoom, y = point[1] * zoom
        return view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
    }

    /// One key, down and up. Returns the key-down event handed over;
    /// `before` hears it just before the view does.
    @discardableResult
    static func key(_ view: WKWebView, code: UInt16, characters: String, flags: NSEvent.ModifierFlags = [],
                    before: (NSEvent) -> Void = { _ in }) -> NSEvent? {
        var down: NSEvent?
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: view.window?.windowNumber ?? 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code
            ) else { continue }
            if type == .keyDown { down = event; before(event); view.keyDown(with: event) } else { view.keyUp(with: event) }
        }
        return down
    }

    /// Text typed a character at a time. Returns the key-down events.
    @discardableResult
    static func type(_ text: String, into view: WKWebView, before: (NSEvent) -> Void = { _ in }) -> [NSEvent] {
        text.compactMap { character in
            key(view, code: Bench.keyCode(for: character), characters: String(character), before: before)
        }
    }

    /// A picture of the page as it is laid out.
    static func snapshot(_ web: WKWebView, width: Double?, _ done: @escaping (Result<NSBitmapImageRep, Error>) -> Void) {
        let shot = WKSnapshotConfiguration()
        shot.afterScreenUpdates = true
        if let width { shot.snapshotWidth = NSNumber(value: width) }
        web.takeSnapshot(with: shot) { image, error in
            MainActor.assumeIsolated {
                guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
                    done(.failure(error ?? NSError(domain: "Moyur", code: 1, userInfo: [NSLocalizedDescriptionKey: "no picture"])))
                    return
                }
                done(.success(rep))
            }
        }
    }
}

// MARK: - a room off every screen

/// A page nobody is looking at has to be somewhere to be laid out at all:
/// WebKit lays out and paints a page only when it has a size and a window.
/// The stage takes it back the moment you pick its tab, and it comes here
/// again when the bench or an agent next needs it.
@MainActor
final class PageRoom {
    static let shared = PageRoom()
    private(set) var window: NSWindow?

    /// The room, made the first time it is needed.
    func made() -> NSWindow {
        if let window { return window }
        // Off every screen, and never key or main: it exists so that a web
        // view has a window, and for nothing else.
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 1280, height: 800),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.transient, .ignoresCycle, .stationary]
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        window.hasShadow = false
        // Clicks reach its pages straight from Moyur (PageHands.click):
        // the window itself never takes one, even if it is ever seen.
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        self.window = window
        // A screen plugged in or out moves windows that are off every
        // screen, and pulls them onto the one left: the room showed as a
        // grey rectangle on the desktop until Moyur quit (#1421). Put back
        // far off each time the screens change.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PageRoom.shared.putBack() }
            // And once the window server has settled the new layout.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PageRoom.shared.putBack() }
        }
        return window
    }

    static let far = NSPoint(x: -20000, y: -20000)

    /// The room off every screen again, where it was made.
    func putBack() {
        guard let window, window.frame.origin != Self.far else { return }
        window.setFrameOrigin(Self.far)
    }

    /// Only a script's or an agent's tab, and only while it has no window.
    func house(_ tab: Tab) {
        guard tab.bench, tab.web.window == nil else { return }
        let window = made()
        tab.web.frame = window.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        tab.web.autoresizingMask = [.width, .height]
        window.contentView?.addSubview(tab.web)
    }
}

// MARK: - a switch's mark

/// The mark a switch in Settings leaves, beside the setting itself. The
/// setting lives in the defaults, which any program you run can write; the
/// mark is in the keychain's data protection half, where only apps signed
/// as Search with its profile can read or write, under the app's own access
/// group. A setting found on at launch without its mark is put back to off.
@MainActor
struct SwitchMark {
    let service: String

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: Store.world.map { "consent (\($0))" } ?? "consent"]
    }

    /// The mark is there — or there is nowhere to keep one: a copy built
    /// without Moyur's provisioning profile has no access group, and
    /// keeps the switch as it always was.
    var given: Bool {
        var asked = query
        asked[kSecReturnAttributes as String] = true
        let status = SecItemCopyMatching(asked as CFDictionary, nil)
        return status == errSecSuccess || status == errSecMissingEntitlement
    }

    func grant() {
        var item = query
        item[kSecValueData as String] = Data("on".utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess, status != errSecDuplicateItem, status != errSecMissingEntitlement {
            NSLog("%@: the switch left no mark (%d)", service, status)
        }
    }

    func revoke() {
        SecItemDelete(query as CFDictionary)
    }
}
