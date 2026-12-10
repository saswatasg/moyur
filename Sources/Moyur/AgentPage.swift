import Foundation

// How a coding agent reads a page (docs/AGENT_SPEC.md, sections 6 and 7):
// scripts run in Moyur's own content world, like PageScripts, and sharing
// its helpers (role, name, visible, secret). The bridge (moyur-agent) turns
// what they give back into the lines an agent sees; these only find things
// in the page.
//
// `markdown` is `read`: the page's main content as Markdown blocks, with
// the site's menus, footers and banners left out and tables kept as
// tables. Nothing here decides what an agent may read; AgentControl does.

enum AgentPage {
    /// The page as Markdown blocks, in order: [level, text], level 1–6 for a
    /// heading and 0 for anything else (a paragraph, list, table or code
    /// block, already in Markdown). `mode` "main" keeps to the main content;
    /// "all" reads the whole page. `links` "none" leaves link text plain,
    /// "inline" writes [text](address), "refs" adds the ref of the last look
    /// (text·e12) for links it had. Cached in the page until the page changes.
    static func markdown(key: String, mode: String, links: String) -> String {
        PageScripts.call(markdownBody, [key, ["mode": mode, "links": links]])
    }

    /// A look at the page: its controls and headings in order, as `read`
    /// gives them, each with the landmark it sits in (`lm`), and the
    /// landmarks (navigation, header, footer, sidebars, a table of
    /// contents) for the bridge to fold into a line each. A landmark's ref
    /// comes after every control's; it is for looking within (`within`, a
    /// ref of the last look), never for touching. Fields, and forms inside
    /// a landmark (a header's search), are marked `open`: never folded.
    /// Refs last: each element keeps its number (`e`) for as long as it is
    /// in the document, from look to look (`withinSnap` is the look the
    /// `within` ref came from). `outline` adds each heading's first
    /// sentence (`first`). `lists` "always" names the page's main list
    /// (`list`: its name and size), "new" only on a document no look has
    /// seen (after a navigation), in the same call.
    static func look(key: String, snap: Int, most: Int, within: Int?, withinSnap: Int, outline: Bool = false, lists: String = "") -> String {
        PageScripts.call(listFinder + lookBody, [key, snap, ["most": most, "within": within ?? -1, "withinSnap": withinSnap,
                                                             "outline": outline, "lists": lists]])
    }

    /// Where a link's address sits in a block written with links "inline".
    static let inlineLink = #"\]\((https?://[^)\s]+)\)"#

    /// The page's lists (`extract_list`): the largest as a table, a row an
    /// item, each with a ref for its link from the same store as a look's
    /// (so they last as those do); the next three by name and size, each
    /// with a ref to pick it by (`within`, a ref of a look or of these).
    static func lists(key: String, snap: Int, within: Int?, withinSnap: Int, offset: Int, limit: Int, fields: [String]) -> String {
        PageScripts.call(listFinder + listsBody, [key, snap, ["within": within ?? -1, "withinSnap": withinSnap, "offset": offset,
                                                             "limit": limit, "fields": fields]])
    }

    private static let listFinder = #"""
    // Lists on the page (spec section 7, extract_list): runs of four or more
    // siblings of one shape (tag and classes), an item being one of them and
    // the siblings up to the next (a story's title row and its points row).
    // Each item's words are cut into runs (a link's, a classed element's, a
    // block's), runs in the same place in every item make a column, and the
    // column is named by the table's header, a label before it (by), the
    // shape of its words (price, points, site) or a class (company). Lists
    // of one run an item (a menu's links) aren't lists of things; nor are
    // the site's menus, header and footer.
    function moyurLists(scope) {
      var root = scope || document.body;
      if (!root) return [];
      var SKIP = /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|SVG|HEAD|SELECT|OPTION|DATALIST|BUTTON|TEXTAREA|INPUT)$/;
      var CELL = /^(TD|TH|COL|COLGROUP|THEAD|TFOOT|CAPTION|BR|HR|IMG|PICTURE|SOURCE|TRACK|WBR|AREA|META|LINK|SCRIPT|STYLE|TEMPLATE|INPUT|OPTION)$/;
      function chrome(el) {
        for (var n = el; n && n !== document.body; n = n.parentElement) {
          var r = (n.getAttribute('role') || '').trim(), t = n.tagName;
          if (t === 'NAV' || r === 'navigation' || r === 'banner' || r === 'contentinfo' || r === 'menu' || r === 'menubar' || r === 'tablist') return true;
          if ((t === 'HEADER' || t === 'FOOTER') && !r && !(n.parentElement && n.parentElement.closest('article, main, [role=main], section'))) return true;
        }
        return false;
      }
      function shape(el) {
        var c = typeof el.className === 'string' ? el.className.trim().split(/\s+/).filter(function (w) { return w && !/\d{3}|active|selected|current|open|odd|even|first|last/i.test(w); }).sort().slice(0, 3).join('.') : '';
        return el.tagName + (c ? '.' + c : '');
      }
      var SHOWN = new WeakMap();
      function shown(el) {
        if (SHOWN.has(el)) return SHOWN.get(el);
        var out = true;
        if (el.hidden || el.getAttribute('aria-hidden') === 'true' || el.hasAttribute('inert')) out = false;
        else {
          var s = getComputedStyle(el);
          if (s.display === 'none' || s.visibility !== 'visible' || +s.opacity < 0.05 || parseFloat(s.fontSize) < 1) out = false;
          else if (s.display !== 'contents') {
            var r = el.getBoundingClientRect();
            if (offPage(r) || ((r.width < 1 || r.height < 1) && s.overflow !== 'visible')) out = false;
          }
        }
        SHOWN.set(el, out);
        return out;
      }
      // An item's runs of words, in order: [{el, text, cell, label}].
      function runs(item) {
        var out = [], last = null, label = '';
        function host(el, top) {
          for (var n = el; n && n !== top; n = n.parentElement) {
            if (n.tagName === 'A' || n.hasAttribute('itemprop') || (typeof n.className === 'string' && n.className.trim())) return n;
            var d = getComputedStyle(n).display;
            if (!/^inline/.test(d) && d !== 'contents') return n;
          }
          return top;
        }
        item.forEach(function (top) {
          (function go(n) {
            if (n.nodeType === 3) {
              var v = n.nodeValue;
              if (!v || !v.trim() || ghost(n.parentElement)) return;
              var h = host(n.parentElement, top);
              if (last && last.el === h && last.open) { last.text += v; return; }
              if (last) last.open = false;
              var cell = n.parentElement.closest('td, th');
              last = { el: h, text: v, cell: cell && top.contains(cell) ? cell.cellIndex : -1, open: true };
              out.push(last);
              return;
            }
            if (n.nodeType === 1 && n.tagName === 'BR') { if (last) last.open = false; return; }
            if (n.nodeType !== 1 || SKIP.test(n.tagName) || !shown(n)) return;
            var before = last;
            for (var c = n.firstChild; c; c = c.nextSibling) go(c);
            if (n.shadowRoot && n.shadowRoot.mode === 'open') for (var d = n.shadowRoot.firstChild; d; d = d.nextSibling) go(d);
            // Leaving an element ends a run in it: what follows is another.
            if (last && last !== before && last.el === n) last.open = false;
          })(top);
        });
        // Separators go; a short label (by, Posted:) names the run after it.
        var kept = [];
        out.forEach(function (r) {
          r.text = r.text.replace(/\s+/g, ' ').trim();
          // A table's dash is its value (none); elsewhere it separates.
          if (r.cell >= 0 && /^[-–—]$/.test(r.text)) { r.label = label; label = ''; kept.push(r); return; }
          r.text = r.text.replace(/^[\s|·•,;\-–—]+|[\s|·•,;\-–—]+$/g, '');
          if (/^[\s|·•,;\/\-–—:()\[\]]*$/.test(r.text)) return;
          var m = /^(by|from|in|at|on|posted( on| by)?|via|[\w ]{1,20}:)$/i.exec(r.text);
          if (m) { label = r.text.replace(/:$/, '').toLowerCase(); return; }
          r.label = label; label = '';
          kept.push(r);
        });
        return kept;
      }
      function where(el, top) {
        var path = [];
        for (var n = el; n && n !== top; n = n.parentElement) path.unshift(shape(n));
        return path.join('/');
      }
      var found = [];
      var all = [root].concat(Array.prototype.slice.call(root.querySelectorAll('*')));
      for (var i = 0; i < all.length && found.length < 40; i++) {
        var p = all[i];
        if (p.childElementCount < 4 || SKIP.test(p.tagName) || p.tagName === 'P' || (!scope && chrome(p)) || !shown(p)) continue;
        var kids = p.children, groups = {}, best = null;
        for (var k = 0; k < kids.length; k++) {
          if (CELL.test(kids[k].tagName)) continue;
          var s = shape(kids[k]);
          (groups[s] = groups[s] || []).push(k);
        }
        // Each shape of four or more, the first to come first: it starts
        // each item (a story's title row, not its points row), and a shape
        // already inside those items is part of them.
        var shapes = [];
        for (var g in groups) if (groups[g].length >= 4) shapes.push(groups[g]);
        shapes.sort(function (a, b) { return a[0] - b[0]; });
        var taken = [];
        for (var sh = 0; sh < shapes.length; sh++) {
          var best = shapes[sh];
          if (best.filter(function (at) { return taken[at]; }).length * 2 >= best.length) continue;
          var gaps = [];
          for (var j = 1; j < best.length; j++) gaps.push(best[j] - best[j - 1]);
          gaps.sort(function (a, b) { return a - b; });
          var span = gaps[gaps.length >> 1] || 1, items = [], spans = [];
          for (var j2 = 0; j2 < best.length; j2++) {
            var end = Math.min(j2 + 1 < best.length ? best[j2 + 1] : kids.length, best[j2] + span), item = [];
            // A row of headings in a table's body is its header, not an item.
            if (kids[best[j2]].tagName === 'TR' && !kids[best[j2]].querySelector('td')) continue;
            for (var x = best[j2]; x < end; x++) if (!CELL.test(kids[x].tagName)) item.push(kids[x]);
            if (shown(item[0])) { items.push(item); spans.push([best[j2], end]); }
          }
          if (items.length < 4 || items[0][0].tagName === 'P') continue;
          // Lists of things: a few runs of words an item, not pages of
          // them (an article's sections), and two columns or more that
          // line up from item to item (a menu's links have one).
          // Nor an article's paragraphs under their headings.
          var fields = 0, size = 0, prose = 0, sample = Math.min(items.length, 6);
          for (var y = 0; y < sample; y++) {
            fields += runs(items[y]).length;
            var all2 = 0, said = 0;
            items[y].forEach(function (e) {
              all2 += (e.textContent || '').length;
              (e.tagName === 'P' ? [e] : Array.prototype.slice.call(e.querySelectorAll('p'))).forEach(function (q) {
                var t = q.textContent || ''; if (t.split(/\s+/).length >= 12) said += t.length;
              });
            });
            size += all2;
            if (said > all2 / 2) prose++;
          }
          if (fields / sample < 2 || fields / sample > 25 || size / sample > 800 || prose * 2 >= sample) continue;
          var lined = align({ items: items.slice(0, 20), runs: runs, where: where }).length;
          if (lined < 2) continue;
          spans.forEach(function (sp) { for (var z = sp[0]; z < sp[1]; z++) taken[z] = true; });
          found.push({ el: p, items: items, fields: lined });
        }
      }
      // Not a list inside another's items (a comment's replies).
      found = found.filter(function (l) {
        return !found.some(function (o) { return o !== l && o.items.some(function (it) { return it.some(function (e) { return e !== l.el && e.contains(l.el); }); }); });
      });
      found.forEach(function (l) {
        // Things to open (items with links) first; a sidebar's, or a list
        // of citations, last.
        var linked = l.items.filter(function (it) { return it.some(function (e) { return e.matches('a[href]') || e.querySelector('a[href]'); }); }).length;
        l.score = l.items.length * Math.min(l.fields, 6) * (linked >= l.items.length * 0.8 ? 1.25 : 1) *
          (l.el.closest('aside, [role=complementary]') ? 0.5 : 1) *
          (l.el.closest('.references, .reflist, .footnotes, #references, [role=doc-endnotes], [role=doc-bibliography]') ? 0.02 : 1);
        l.name = listName(l.el);
        l.runs = runs;
        l.where = where;
      });
      found.sort(function (a, b) { return b.score - a.score; });
      return found;
    }
    function listName(c) {
      var s = squash(c.getAttribute('aria-label'));
      if (s) return s.slice(0, 40);
      var table = c.closest('table');
      if (table && table.caption && (s = squash(table.caption.textContent))) return s.slice(0, 40);
      for (var el = table && c.tagName !== 'TABLE' ? table : c, hops = 0; el && el !== document.body && hops < 4; el = el.parentElement, hops++) {
        for (var b = el.previousElementSibling, seen2 = 0; b && seen2 < 6; b = b.previousElementSibling, seen2++) {
          if (/^H[1-6]$/.test(b.tagName)) return squash(b.textContent).slice(0, 40);
          if (b.getAttribute('role') === 'heading') return squash(b.textContent).slice(0, 40);
        }
      }
      return 'items';
    }
    // A list's columns: a run's place in its item (the path to it, and
    // which of the runs with that path it is), kept when four in ten items
    // have it, in the order they come; not the same words in every item
    // (Apply, hide), nor a count of the items (1. 2. 3.), which # gives.
    function align(list) {
      var items = list.items, cols = {}, order = [];
      items.forEach(function (item, i) {
        var count = {};
        list.runs(item).forEach(function (r, at) {
          var w = (r.cell >= 0 ? 'c' + r.cell + ':' : '') + list.where(r.el, item[0].parentElement);
          count[w] = (count[w] || 0) + 1;
          var key = w + '#' + count[w];
          if (!cols[key]) { cols[key] = { key: key, at: 0, n: 0, vals: [], runs: [] }; order.push(key); }
          var c = cols[key];
          c.at += at; c.n++;
          c.vals[i] = r.text; c.runs[i] = r;
        });
      });
      var columns = order.map(function (k) { return cols[k]; }).filter(function (c) { return c.n >= Math.max(2, items.length * 0.4); });
      columns.sort(function (a, b) { return a.at / a.n - b.at / b.n; });
      return columns.filter(function (c) {
        var counted = true, v = null, same = c.n >= items.length * 0.8;
        for (var i = 0; i < items.length; i++) {
          if (c.vals[i] == null) continue;
          if (c.vals[i].replace(/[.)]$/, '') !== String(i + 1)) counted = false;
          if (v === null) v = c.vals[i]; else if (c.vals[i] !== v) same = false;
        }
        return !counted && !same;
      });
    }
    // A list as a table: its columns, named, and a row an item, with the
    // element each row's ref is for (its title link, or its first link).
    function listTable(list, offset, limit, keep) {
      var items = list.items, head = [];
      var table = list.el.closest('table');
      if (table) {
        var hr = table.tHead ? table.tHead.rows[0] : null;
        if (!hr) for (var q = 0; q < Math.min(table.rows.length, 3) && !hr; q++) if (!table.rows[q].querySelector('td')) hr = table.rows[q];
        if (hr) for (var h = 0; h < hr.cells.length; h++) head[h] = squash(hr.cells[h].textContent).toLowerCase().slice(0, 24);
      }
      var columns = align(list);
      var SHAPES = [
        ['points', /^[\d,]+\s*points?$/i, /\s*points?$/i],
        ['comments', /^([\d,]+\s*comments?|discuss)$/i, /\s*comments?$/i],
        ['replies', /^[\d,]+\s*repl(y|ies)$/i, /\s*repl(y|ies)$/i],
        ['salary', /\b(LPA|lakh|per (year|month|annum)|\/yr|\/mo|a year|an hour)\b/i],
        ['price', /^(from )?(₹|\$|€|£|¥|Rs\.?|INR|USD|EUR)\s?\d|^\d[\d,.]*\s?(₹|€|kr|zł)$/i],
        ['rating', /^(\d(\.\d)?)\s*(out of 5|\/\s?5|stars?|★)|^[★☆]{3,}/i, /\s*(out of 5|\/\s?5|stars?|★).*$/i],
        ['reviews', /^\([\d,]+\)$|^[\d,]+ (reviews?|ratings?)$/i, /^\(|\)$|\s*(reviews?|ratings?)$/gi],
        ['age', /\b(ago|yesterday|today|just now)$|^\d+\s?(s|m|h|d|w|mo|y|mins?|hrs?)$/i],
        ['date', /^\d{1,2} \w{3,9},? \d{4}|^\w{3,9} \d{1,2},? \d{4}|^\d{4}-\d\d-\d\d/],
        ['site', /^\(?([a-z0-9-]+\.)+[a-z][a-z0-9-]+\)?( › .*)?$/i, /^\(|\)$/g]
      ];
      var HINTS = [['title', /title|headline|heading/], ['price', /price|cost|amount/], ['rating', /rating|stars/], ['by', /author|byline|user|owner/],
        ['date', /date|time|posted/], ['company', /company|employer|org/], ['location', /location|place|city|address/], ['salary', /salary|wage|pay\b/],
        ['comments', /comment/], ['points', /points|score|votes/], ['site', /site|domain|source|host/], ['summary', /desc|summary|snippet|excerpt|teaser/],
        ['tags', /tag|categor|label/], ['status', /status|state/], ['views', /views/], ['name', /name/]];
      var named = {};
      function take(c, n) { if (named[n]) { var k = 2; while (named[n + ' ' + k]) k++; n = n + ' ' + k; } named[n] = 1; c.name = n; }
      // The title: a heading's words, else the link with the most words.
      var title = null, words = 0;
      columns.forEach(function (c) {
        var r = c.runs.filter(Boolean), heading = r.filter(function (x) { return x.el.closest('h1,h2,h3,h4,h5,h6,[role=heading]'); }).length;
        var w = r.reduce(function (s, x) { return s + x.text.split(' ').length; }, 0) / r.length;
        var link = r.filter(function (x) { return x.el.closest('a[href]'); }).length;
        var score = (heading >= r.length * 0.6 ? 100 : 0) + (link >= r.length * 0.6 ? w : 0);
        if (score > words && (heading || link >= r.length * 0.6) && w >= 2) { words = score; title = c; }
      });
      columns.forEach(function (c) {
        var r = c.runs.filter(Boolean), cell = r[0].cell;
        if (cell >= 0 && head[cell] && !named[head[cell]]) { take(c, head[cell]); return; }
        if (c === title) { take(c, 'title'); return; }
        var labels = {};
        r.forEach(function (x) { if (x.label) labels[x.label] = (labels[x.label] || 0) + 1; });
        for (var l in labels) if (labels[l] >= r.length * 0.6) { take(c, l); return; }
        for (var s = 0; s < SHAPES.length; s++) {
          var fit = r.filter(function (x) { return SHAPES[s][1].test(x.text); }).length;
          if (fit >= r.length * 0.6) { c.trim = SHAPES[s][2]; take(c, SHAPES[s][0]); return; }
        }
        var cls = '';
        for (var n = r[0].el; n && n !== items[0][0].parentElement; n = n.parentElement) cls += ' ' + (typeof n.className === 'string' ? n.className : '') + ' ' + (n.getAttribute('itemprop') || '');
        cls = cls.toLowerCase();
        for (var hh = 0; hh < HINTS.length; hh++) if (HINTS[hh][1].test(cls)) { take(c, HINTS[hh][0]); return; }
        take(c, 'text');
      });
      if (keep && keep.length) {
        var want = keep.map(function (k) { return String(k).toLowerCase(); });
        columns = columns.filter(function (c) { return want.indexOf(c.name) >= 0; });
      }
      var rows = [], refs = [];
      for (var i = offset; i < items.length && rows.length < limit; i++) {
        rows.push(columns.map(function (c) {
          var v = c.vals[i];
          if (v == null) return '';
          if (c.trim) v = v.replace(c.trim, '');
          return v.length > 80 ? v.slice(0, 79) + '…' : v;
        }));
        var to = title && title.runs[i] && title.runs[i].el.closest('a[href]');
        if (!to) for (var t = 0; t < items[i].length && !to; t++) to = items[i][t].matches('a[href]') ? items[i][t] : items[i][t].querySelector('a[href]');
        refs.push(to || null);
      }
      return { columns: columns.map(function (c) { return c.name; }), rows: rows, refs: refs, total: items.length };
    }
    ;
    """#

    /// `extract`: a schema's fields (30 at most) filled from the page,
    /// structured data first (JSON-LD, microdata, meta tags), then the
    /// words near a label that is the field's name; within one element if
    /// `within` is a ref. What it can't place comes back as `missing`.
    static func extract(key: String, schema: [String: Any], within: Int?, withinSnap: Int) -> String {
        PageScripts.call(extractBody, [key, schema, ["within": within ?? -1, "withinSnap": withinSnap]])
    }

    private static let extractBody = #"""
    (function (key, schema, opts) {
    // Fills a schema from the page (spec section 7, extract): structured
    // data first (JSON-LD, microdata, OpenGraph and other meta tags), then
    // words a person sees near a label that matches the field's name. No
    // guessing beyond that: a field it can't place is listed as missing,
    // for the agent to read for.
    function moyurExtract(schema, scope) {
      var root = scope || document;
      var props = schema && schema.properties ? schema.properties : schema || {};
      var fields = Object.keys(props).slice(0, 30);
      function norm(s) { return String(s || '').toLowerCase().replace(/[^a-z0-9]/g, ''); }
      function typeOf(p) { return typeof p === 'string' ? p : p && (Array.isArray(p.type) ? p.type[0] : p.type) || 'string'; }
      // Structured data, each source as a list of objects.
      var ld = [];
      if (!scope) document.querySelectorAll('script[type="application/ld+json"]').forEach(function (s) {
        try {
          (function add(o) {
            if (Array.isArray(o)) { o.forEach(add); return; }
            if (!o || typeof o !== 'object') return;
            if (o['@graph']) add(o['@graph']);
            if (o['@type']) ld.push(o);
          })(JSON.parse(s.textContent));
        } catch (e) {}
      });
      var micro = [];
      (scope && scope.matches('[itemscope]') ? [scope] : []).concat(Array.prototype.slice.call(root.querySelectorAll('[itemscope]'))).forEach(function (s) {
        if (s.parentElement && s.parentElement.closest('[itemscope]') && micro.length) return;
        micro.push(itemOf(s));
      });
      function itemOf(s) {
        var o = { '@type': (s.getAttribute('itemtype') || '').split('/').pop() };
        s.querySelectorAll('[itemprop]').forEach(function (p) {
          if (p.parentElement.closest('[itemscope]') !== s) return;
          var v = p.hasAttribute('itemscope') ? itemOf(p) : p.getAttribute('content') || p.getAttribute('datetime') ||
            (p.tagName === 'META' ? '' : p.href || p.src || squash(p.textContent));
          p.getAttribute('itemprop').split(/\s+/).forEach(function (k) { if (!(k in o)) o[k] = v; });
        });
        return o;
      }
      var meta = {};
      if (!scope) {
        document.querySelectorAll('meta[property], meta[name]').forEach(function (m) {
          var k = (m.getAttribute('property') || m.getAttribute('name') || '').toLowerCase(), v = m.getAttribute('content');
          if (k && v && !(k in meta)) meta[k] = v;
        });
        var canon = document.querySelector('link[rel=canonical]');
        if (canon) meta.canonical = canon.href;
      }
      // Other names a field goes by in structured data.
      var SAME = {
        title: ['name', 'headline', 'og:title', 'twitter:title'], name: ['name', 'headline', 'og:title'], headline: ['headline', 'name', 'og:title'],
        price: ['offers.price', 'offers.lowPrice', 'price', 'lowPrice', 'product:price:amount', 'og:price:amount'],
        currency: ['offers.priceCurrency', 'priceCurrency', 'product:price:currency', 'og:price:currency'],
        rating: ['aggregateRating.ratingValue', 'ratingValue'], stars: ['aggregateRating.ratingValue'],
        reviews: ['aggregateRating.reviewCount', 'aggregateRating.ratingCount'], ratings: ['aggregateRating.ratingCount', 'aggregateRating.reviewCount'],
        reviewcount: ['aggregateRating.reviewCount', 'aggregateRating.ratingCount'], ratingcount: ['aggregateRating.ratingCount', 'aggregateRating.reviewCount'],
        instock: ['offers.availability', 'availability'], available: ['offers.availability', 'availability'], availability: ['offers.availability', 'availability'],
        brand: ['brand.name', 'brand', 'manufacturer.name'], author: ['author.name', 'author', 'creator.name', 'article:author'], by: ['author.name', 'author'],
        date: ['datePublished', 'startDate', 'datePosted', 'article:published_time', 'dateCreated'], published: ['datePublished', 'article:published_time'],
        datepublished: ['datePublished', 'article:published_time'], updated: ['dateModified', 'article:modified_time'], modified: ['dateModified'],
        image: ['image.url', 'image', 'og:image', 'twitter:image'], description: ['description', 'og:description', 'twitter:description'],
        summary: ['description', 'og:description'], url: ['url', 'og:url', 'canonical'], link: ['url', 'og:url', 'canonical'],
        site: ['og:site_name', 'publisher.name'], publisher: ['publisher.name', 'og:site_name'],
        totaltime: ['totalTime'], time: ['totalTime'], preptime: ['prepTime'], cooktime: ['cookTime'], servings: ['recipeYield'], yield: ['recipeYield'],
        ingredients: ['recipeIngredient', 'ingredients'], steps: ['recipeInstructions'], instructions: ['recipeInstructions'],
        company: ['hiringOrganization.name'], employer: ['hiringOrganization.name'], salary: ['baseSalary.value.value', 'baseSalary.value.minValue', 'baseSalary'],
        location: ['jobLocation.address.addressLocality', 'location.name', 'location.address.addressLocality', 'address.addressLocality'],
        city: ['address.addressLocality', 'jobLocation.address.addressLocality'], start: ['startDate'], end: ['endDate'], venue: ['location.name']
      };
      function path(o, p) {
        var parts = p.split('.'), v = o;
        for (var i = 0; i < parts.length && v != null; i++) {
          if (Array.isArray(v)) v = v[0];
          v = typeof v === 'object' ? v[parts[i]] : undefined;
        }
        return v;
      }
      // A key anywhere in an object whose name is the field's.
      function deep(o, want, depth) {
        if (!o || typeof o !== 'object' || depth > 3) return undefined;
        for (var k in o) if (norm(k) === want && o[k] != null && o[k] !== '') return o[k];
        for (var k2 in o) if (o[k2] && typeof o[k2] === 'object') { var v = deep(o[k2], want, depth + 1); if (v !== undefined) return v; }
        return undefined;
      }
      function structured(f) {
        var want = norm(f), names = (SAME[want] || []).concat([f]);
        var objects = ld.concat(micro);
        objects.sort(function (a, b) { return score(b) - score(a); });
        for (var i = 0; i < objects.length; i++) {
          for (var n = 0; n < names.length; n++) {
            var v = names[n].indexOf(':') > 0 ? undefined : path(objects[i], names[n]);
            if (v != null && v !== '') return { v: v, from: ld.indexOf(objects[i]) >= 0 ? 'json-ld' : 'microdata' };
          }
          var d = deep(objects[i], want, 0);
          if (d !== undefined) return { v: d, from: ld.indexOf(objects[i]) >= 0 ? 'json-ld' : 'microdata' };
        }
        for (var m = 0; m < names.length; m++) {
          var k = names[m].toLowerCase();
          if (meta[k]) return { v: meta[k], from: 'meta' };
        }
        if (meta['og:' + want]) return { v: meta['og:' + want], from: 'meta' };
        return null;
      }
      // How many of the fields an object can fill: the page's main thing
      // (its Product, Article, Recipe) before its breadcrumbs.
      var SCORES = new WeakMap();
      function score(o) {
        if (SCORES.has(o)) return SCORES.get(o);
        var n = 0;
        fields.forEach(function (f) {
          var want = norm(f), names = (SAME[want] || []).concat([f]);
          if (names.some(function (p) { var v = p.indexOf(':') > 0 ? undefined : path(o, p); return v != null && v !== ''; }) || deep(o, want, 0) !== undefined) n++;
        });
        SCORES.set(o, n);
        return n;
      }
      // Words on the page: a label (a table's heading cell, a <dt>, a
      // <label>, "Price:") that is the field's name, and what follows it;
      // an element whose class or id names it; for a title, the h1.
      function words(f) { return String(f).replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_\-]+/g, ' ').toLowerCase().trim(); }
      var LIKE = {
        title: ['title', 'name'], name: ['name', 'title'], price: ['price', 'our price', 'sale price', 'mrp'], rating: ['rating', 'stars', 'average rating'],
        instock: ['availability', 'stock', 'in stock'], brand: ['brand', 'manufacturer', 'make'], author: ['author', 'by', 'written by'],
        date: ['date', 'published', 'posted'], specs: ['product details', 'specifications', 'specs', 'technical details', 'details', 'features'],
        specifications: ['specifications', 'product details', 'technical details'], details: ['details', 'product details'],
        totaltime: ['total time', 'total'], preptime: ['prep time', 'prep'], cooktime: ['cook time', 'cook'], servings: ['servings', 'serves', 'yield']
      };
      function labels(f) { return (LIKE[norm(f)] || []).concat([words(f)]); }
      function shownEl(el) { return el && visible(el) && !ghost(el); }
      function near(f) {
        var said = labels(f), base = scope || document;
        function matches(t) { t = squash(t).toLowerCase().replace(/[:：]\s*$/, ''); return said.indexOf(t) >= 0; }
        var cells = base.querySelectorAll('th, dt, label, td:first-child, b, strong');
        for (var i = 0; i < cells.length; i++) {
          var c = cells[i];
          if (!shownEl(c) || !matches(c.textContent)) continue;
          var v = c.tagName === 'DT' ? c.nextElementSibling : c.tagName === 'LABEL' ? (c.control || c.nextElementSibling) :
            /^T[HD]$/.test(c.tagName) ? c.nextElementSibling : c.nextSibling;
          var text = v ? squash(v.nodeType === 3 ? v.nodeValue : v.value != null && v.tagName !== 'LI' ? v.value : v.textContent) : '';
          if (text) return text;
        }
        // "Price: ₹3,499" in one line of a short element.
        var re = new RegExp('(?:^|\\n)\\s*(?:' + said.map(function (s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }).join('|') + ')\\s*[:：]\\s*([^\\n]{1,120})', 'i');
        var blocks = base.querySelectorAll('p, li, div, span, dd, td');
        for (var b = 0; b < blocks.length; b++) {
          var el = blocks[b];
          if (el.childElementCount > 6 || !shownEl(el)) continue;
          var m = re.exec(el.innerText || '');
          if (m) return squash(m[1]);
        }
        // "482 stars", "1,290 ratings": a number and the field's name.
        var counted = new RegExp('(\\d[\\d,.]*\\s*[kKmM]?)\\s+(?:' + said.map(function (s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }).join('|') + ')\\b', 'i');
        for (var b2 = 0; b2 < blocks.length; b2++) {
          var el2 = blocks[b2];
          if (el2.childElementCount > 3 || !shownEl(el2)) continue;
          var m2 = counted.exec(el2.innerText || '');
          if (m2) return squash(m2[1]);
        }
        var key = norm(f);
        var named = base.querySelectorAll('[class], [id]');
        for (var n = 0; n < named.length; n++) {
          var e = named[n], cls = norm((typeof e.className === 'string' ? e.className : '') + ' ' + e.id);
          if (key.length >= 4 && cls.indexOf(key) >= 0 && shownEl(e) && e.childElementCount <= 3) { var t = squash(e.innerText); if (t) return t; }
        }
        if (key === 'title' || key === 'name' || key === 'headline') { var h = base.querySelector('h1'); if (h && shownEl(h)) return squash(h.innerText); }
        return null;
      }
      // A key–value table or list under a heading that names the field.
      function pairs(f) {
        var said = labels(f), base = scope || document, heads = base.querySelectorAll('h1, h2, h3, h4, caption, summary');
        for (var i = 0; i < heads.length; i++) {
          if (said.indexOf(squash(heads[i].textContent).toLowerCase()) < 0) continue;
          var at = heads[i].tagName === 'CAPTION' ? heads[i].parentElement : heads[i].nextElementSibling;
          for (var hops = 0; at && hops < 3; at = at.nextElementSibling, hops++) {
            var o = {}, n = 0;
            at.querySelectorAll('tr').forEach(function (tr) { if (tr.cells.length === 2) { o[squash(tr.cells[0].textContent)] = squash(tr.cells[1].textContent); n++; } });
            at.querySelectorAll('dt').forEach(function (dt) { if (dt.nextElementSibling) { o[squash(dt.textContent)] = squash(dt.nextElementSibling.textContent); n++; } });
            if (n) return o;
          }
        }
        return null;
      }
      function onPage(f, type) {
        var key = norm(f);
        if (type === 'object') return pairs(f);
        if (type === 'boolean' && /stock|avail/.test(key)) {
          var all = (scope || document.body).innerText || '';
          if (/\b(out of stock|sold out|unavailable|currently unavailable)\b/i.test(all)) return 'out of stock';
          if (/\bin stock\b|\bavailable\b/i.test(all)) return 'in stock';
          return null;
        }
        if (type === 'array') {
          var list = pairsList(f);
          if (list) return list;
        }
        // A byline and the time it was written, as articles mark them.
        var base = scope || document;
        if (/^(author|by|byline|writer)$/.test(key)) {
          var who = base.querySelector('[rel=author], .author, .byline a, a[href*="/author/"], [class*=author] a');
          if (who && shownEl(who) && squash(who.innerText)) return squash(who.innerText);
          var by = /(?:^|\n)\s*by\s+([A-Z][^·|\n,]{1,60})/.exec((scope || document.body).innerText || '');
          if (by) return squash(by[1]);
        }
        if (/^(date|published|datepublished|posted|time|updated)$/.test(key)) {
          var when = base.querySelector('time[datetime], time');
          if (when && shownEl(when)) return when.getAttribute('datetime') || squash(when.innerText);
        }
        var v = near(f);
        if (v == null && key === 'price') { var p = (scope || document).querySelector('.price, [class*=price]'); if (p && shownEl(p)) v = squash(p.innerText); }
        if (v == null && key === 'rating') { var r = /(\d(?:\.\d)?)\s*(?:out of 5|\/\s?5|★)/.exec((scope || document.body).innerText || ''); if (r) v = r[1]; }
        return v;
      }
      // A list under a heading that names the field (Ingredients).
      function pairsList(f) {
        var said = labels(f), heads = (scope || document).querySelectorAll('h1, h2, h3, h4');
        for (var i = 0; i < heads.length; i++) {
          if (said.indexOf(squash(heads[i].textContent).toLowerCase()) < 0) continue;
          for (var at = heads[i].nextElementSibling, hops = 0; at && hops < 3; at = at.nextElementSibling, hops++) {
            var lis = at.matches('ul, ol') ? at.children : at.querySelectorAll('li');
            if (lis.length) return Array.prototype.slice.call(lis, 0, 50).map(function (li) { return squash(li.textContent); });
          }
        }
        return null;
      }
      function number(v) {
        if (typeof v === 'number') return v;
        var m = /(-?\d[\d,]*(?:\.\d+)?)\s*([kKmM](?![a-z]))?/.exec(String(v));
        if (!m) return null;
        var n = parseFloat(m[1].replace(/,/g, ''));
        return m[2] ? n * (/k/i.test(m[2]) ? 1e3 : 1e6) : n;
      }
      function coerce(v, p) {
        var type = typeOf(p);
        if (v == null) return null;
        if (type === 'number' || type === 'integer') {
          if (typeof v === 'object') v = v.value || v['@value'] || v.price || v.name;
          var n = number(v);
          return n == null ? null : type === 'integer' ? Math.round(n) : n;
        }
        if (type === 'boolean') {
          if (typeof v === 'boolean') return v;
          var s = String(v);
          if (/OutOfStock|SoldOut|Discontinued|out of stock|sold out|unavailable|^false$|^no$/i.test(s)) return false;
          if (/InStock|InStoreOnly|OnlineOnly|LimitedAvailability|PreOrder|in stock|available|^true$|^yes$/i.test(s)) return true;
          return null;
        }
        if (type === 'array') {
          var arr = Array.isArray(v) ? v : [v];
          return arr.slice(0, 50).map(function (x) { return typeof x === 'object' && x ? x.text || x.name || x['@value'] || JSON.stringify(x).slice(0, 200) : squash(x); });
        }
        if (type === 'object') {
          if (typeof v !== 'object' || Array.isArray(v)) return null;
          var sub = p && p.properties, out = {};
          if (sub) { var inner = moyurFill(v, sub); return inner; }
          for (var k in v) if (k.charAt(0) !== '@') out[k] = typeof v[k] === 'object' ? (v[k] && (v[k].name || v[k]['@value'])) || JSON.stringify(v[k]).slice(0, 200) : v[k];
          return out;
        }
        if (typeof v === 'object') v = Array.isArray(v) ? v.map(function (x) { return x && typeof x === 'object' ? x.name || x.text || '' : x; }).join(', ') : v.name || v.text || v['@value'] || v.url || '';
        return String(v).replace(/\s+/g, ' ').trim().slice(0, 500);
      }
      // Nested properties of an object found in structured data.
      function moyurFill(o, sub) {
        var out = {};
        Object.keys(sub).forEach(function (k) { var v = o[k] !== undefined ? o[k] : deep(o, norm(k), 0); out[k] = coerce(v, sub[k]); });
        return out;
      }
      var data = {}, missing = [], from = {};
      fields.forEach(function (f) {
        var p = props[f], type = typeOf(p), got = structured(f), v = got ? coerce(got.v, p) : null;
        if (v == null || (type === 'object' && !Object.keys(v).length)) {
          var seen2 = onPage(f, type);
          v = coerce(seen2, p);
          if (v != null) from[f] = 'page';
        } else from[f] = got.from;
        if (v == null || v === '' || (Array.isArray(v) && !v.length)) { data[f] = null; missing.push(f); delete from[f]; }
        else data[f] = v;
      });
      return { data: data, missing: missing, from: from };
    }
      var store = globalThis[key], scope = null;
      if (opts.within >= 0) {
        if (!store || !store.ids || opts.withinSnap < store.from || opts.withinSnap > store.snap)
          return JSON.stringify({ error: 'stale_element', message: 'That ref is from before the page changed' });
        scope = store.els[opts.within];
        if (!scope || !scope.isConnected) return JSON.stringify({ error: 'detached', message: 'That element is no longer in the page' });
      }
      var out = moyurExtract(schema, scope);
      out.url = location.href;
      out.title = document.title;
      return JSON.stringify(out);
    })
    """#

    private static let listsBody = #"""
    (function (key, snap, opts) {
      var store = globalThis[key];
      if (store && !store.ids) store = null;
      var scope = null;
      if (opts.within >= 0) {
        if (!store || opts.withinSnap < store.from || opts.withinSnap > store.snap)
          return JSON.stringify({ error: 'stale_element', message: 'That ref is from before the page changed' });
        scope = store.els[opts.within];
        if (!scope || !scope.isConnected) return JSON.stringify({ error: 'detached', message: 'That element is no longer in the page' });
      }
      // Within a part of the page, its lists; within an item, its list.
      var found = moyurLists(scope);
      if (scope && !found.length) found = moyurLists(null).filter(function (l) { return l.el.contains(scope) || scope.contains(l.el); });
      if (!globalThis.__moyurDoc) globalThis.__moyurDoc = Math.random().toString(36).slice(2, 10);
      var doc = globalThis.__moyurDoc;
      if (!store) store = globalThis[key] = { ids: new WeakMap(), els: [], sig: [], next: 36, from: snap, snap: snap };
      store.snap = snap;
      // Numbered as a look numbers them (an element keeps its number), with
      // the gate's name for each.
      var names = [];
      function idOf(el, sig, label) {
        var id = store.ids.get(el);
        if (id == null) { id = store.next++; store.ids.set(el, id); store.sig[id] = sig; }
        store.els[id] = el;
        names.push([id, label]);
        return id;
      }
      var out = { url: location.href, title: document.title, doc: doc, names: names, lists: [] };
      if (!found.length) return JSON.stringify(out);
      var main = found[0], t = listTable(main, Math.max(0, opts.offset || 0), Math.min(Math.max(opts.limit || 50, 1), 200), opts.fields);
      out.name = main.name; out.columns = t.columns; out.rows = t.rows; out.total = t.total;
      out.e = idOf(main.el, 'list\u0001' + main.name, '');
      out.refs = t.refs.map(function (el) {
        if (!el) return -1;
        var nm = name(el);
        return idOf(el, (wanted(el) || 'link') + '\u0001' + nm + '\u0001', nm);
      });
      out.lists = found.slice(1, 4).map(function (l) { return { name: l.name, items: l.items.length, e: idOf(l.el, 'list\u0001' + l.name, '') }; });
      return JSON.stringify(out);
    })
    """#

    private static let lookBody = #"""
    (function (key, snap, opts) {
      var most = opts.most || 400, vw = innerWidth, vh = innerHeight;
      // Refs that last: an element keeps its number for as long as it is in
      // this document, look after look, and a new one takes the next. The
      // store goes with the document, so after a navigation they start
      // again; `from` is this document's first look, and a ref of a look
      // before it is stale.
      var store = globalThis[key];
      if (store && !store.ids) store = null;
      var fresh = !store, scope = null, inside = null;
      if (opts.within >= 0) {
        if (!store || opts.withinSnap < store.from || opts.withinSnap > store.snap)
          return JSON.stringify({ error: 'stale_element', message: 'That ref is from before the page changed' });
        scope = store.els[opts.within];
        if (!scope || !scope.isConnected) return JSON.stringify({ error: 'detached', message: 'That element is no longer in the page' });
        // Within a frame: its document, when it is the same site's. Another
        // site's frame is its own business.
        if (/^(IFRAME|FRAME)$/.test(scope.tagName)) {
          try { inside = scope.contentDocument; } catch (e) {}
          if (!inside || !inside.body) return JSON.stringify({ error: 'cross_origin', message: 'another site\u2019s frame',
            hint: 'its inside can\u2019t be read or used here; open its address in a tab of your own if it matters' });
        }
      }
      // Ids from 36, so every ref is a digit and a letter or two (e1k), never
      // a word (eh, em).
      if (!store) store = globalThis[key] = { ids: new WeakMap(), els: [], sig: [], next: 36, from: snap, snap: snap };
      store.snap = snap;
      // The same look again, while nothing in the page has changed: kept
      // for its version (moyurMarks), where it is scrolled to, its size,
      // what has focus, and five seconds at most.
      var marks = moyurMarks(), version = marks.v, focus = document.activeElement;
      var lookKey = JSON.stringify([key, opts.most, opts.within, opts.withinSnap, !!opts.outline,
        opts.lists === 'new' ? (fresh ? 'new' : 'old') : opts.lists || '', location.href, vw, vh,
        Math.round(scrollX), Math.round(scrollY), document.readyState]);
      var keptLook = globalThis.__moyurLookKept;
      if (!fresh && keptLook && keptLook.v === version && keptLook.k === lookKey && keptLook.focus === focus && Date.now() - keptLook.t < 5000) {
        return keptLook.out.slice(0, -1) + ',"cached":true}';
      }
      var DIALOG = 'dialog, [role=dialog], [role=alertdialog], [aria-modal=true]';
      // Landmarks a look can fold into one line: the site's navigation,
      // header, footer and sidebars, and lists of links into the page itself
      // (a table of contents). The outermost of nested ones; none inside a
      // dialog, which is always shown whole.
      var lmEls = [];
      document.querySelectorAll('nav, header, footer, aside, [role=navigation], [role=banner], [role=contentinfo], [role=complementary], [role=search]').forEach(function (el) {
        var t = el.tagName, r = (el.getAttribute('role') || '').trim();
        if ((t === 'HEADER' || t === 'FOOTER') && !r && el.parentElement && el.parentElement.closest('article, main, [role=main], section')) return;
        if (el.closest(DIALOG) || !visible(el)) return;
        lmEls.push(el);
      });
      var here = location.href.split('#')[0];
      document.querySelectorAll('ul, ol').forEach(function (el) {
        var links = el.querySelectorAll('a[href]');
        if (links.length < 4 || el.closest(DIALOG) || !visible(el)) return;
        var inside = 0;
        links.forEach(function (a) { if (a.hash && a.href.split('#')[0] === here) inside++; });
        if (inside >= 0.7 * links.length) { el.__moyurContents = true; lmEls.push(el); }
      });
      lmEls = lmEls.filter(function (el) {
        for (var i = 0; i < lmEls.length; i++) if (lmEls[i] !== el && lmEls[i].contains(el)) return false;
        return true;
      });
      function kind(el) {
        if (el.__moyurContents) return 'nav';
        var r = (el.getAttribute('role') || '').trim(), t = el.tagName;
        if (r === 'search') return 'search';
        if (r === 'navigation' || (!r && t === 'NAV')) return 'nav';
        if (r === 'banner' || (!r && t === 'HEADER')) return 'header';
        if (r === 'contentinfo' || (!r && t === 'FOOTER')) return 'footer';
        return 'aside';
      }
      function lmName(el) {
        var s = squash(el.getAttribute('aria-label'));
        if (s) return s;
        var by = el.getAttribute('aria-labelledby');
        if (by) { var n = document.getElementById(by.split(/\s+/)[0]); if (n && (s = squash(n.innerText))) return s; }
        var h = el.querySelector('h1, h2, h3, h4, h5, h6');
        if (h && visible(h) && (s = seen(h, squash(h.innerText)))) return s.slice(0, 60);
        return el.__moyurContents ? 'Contents' : '';
      }
      // Never folded: search, and the ways through a sequence (pages,
      // breadcrumbs, steps), which are what an agent came for.
      function keepOpen(el, k) {
        if (k === 'search') return true;
        var said = lmName(el) + ' ' + (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '');
        return /paginat|pager|breadcrumb|\bsteps?\b|progress/i.test(said);
      }
      function lmOf(el) { for (var i = 0; i < lmEls.length; i++) if (lmEls[i].contains(el)) return i; return -1; }

      // A control with no name of its own gets one to be shown by, never
      // to be judged by (the gate keeps `name`): its title or a title
      // inside it, an SVG's <title>, or a word for a known icon.
      var ICONS = [[/up-?vote|votearrow|how=up/i, 'upvote'], [/down-?vote|how=down/i, 'downvote'],
        [/\bclose\b|dismiss|x-?mark/i, 'close'], [/hamburger|burger|\bmenu\b|nav-?toggle/i, 'menu'],
        [/kebab|ellipsis|\bdots\b|\bmore\b|overflow/i, 'more'], [/\bcart\b|basket|shopping-?bag/i, 'cart'],
        [/search|magnif/i, 'search'], [/avatar|\buser\b|account|profile/i, 'account'],
        [/notif|\bbell\b/i, 'notifications'], [/setting|\bgear\b|\bcog\b/i, 'settings'], [/share/i, 'share'],
        [/print/i, 'print'], [/\bprev|chevron-?left|arrow-?left/i, 'previous'], [/\bnext\b|chevron-?right|arrow-?right/i, 'next'],
        [/\bplay\b/i, 'play'], [/\bpause\b/i, 'pause'], [/logo|\bhome\b/i, 'home'], [/thumb/i, 'thumbnail'],
        [/\bhelp\b|question/i, 'help'], [/expand|collapse|toggle|caret|chevron/i, 'toggle']];
      function classOf(el) { return typeof el.className === 'string' ? el.className : (el.getAttribute && el.getAttribute('class')) || ''; }
      // Where a link goes says less: only these, never a file's name.
      var BY_ADDRESS = /^(upvote|downvote|cart|search|notifications|print|share)$/;
      function iconWord(el) {
        var said = [el.id, classOf(el), el.getAttribute('data-icon')];
        Array.prototype.slice.call(el.querySelectorAll('[class], use, [data-icon]'), 0, 8).forEach(function (c) {
          said.push(classOf(c), c.getAttribute('href') || c.getAttribute('xlink:href'), c.getAttribute('data-icon'));
        });
        var text = said.filter(Boolean).join(' '), i;
        for (i = 0; i < ICONS.length; i++) if (ICONS[i][0].test(text)) return ICONS[i][1];
        if (el.tagName === 'A' && el.href) {
          var path = el.pathname + el.search;
          if (!/\.(png|jpe?g|gif|svg|webp|pdf)$/i.test(el.pathname))
            for (i = 0; i < ICONS.length; i++) if (BY_ADDRESS.test(ICONS[i][1]) && ICONS[i][0].test(path)) return ICONS[i][1];
        }
        var popup = el.getAttribute('aria-haspopup');
        if (popup === 'menu' || popup === 'true') return 'menu';
        return el.hasAttribute('aria-expanded') ? 'toggle' : '';
      }
      // A name from the words inside, as a person sees them: without words
      // hidden in it (off the page, the colour of what's behind them).
      function shown(el, nm) {
        if (!nm || /^(INPUT|TEXTAREA|SELECT|IFRAME|AREA)$/.test(el.tagName) || nm !== squash(el.innerText)) return nm;
        return seen(el, nm);
      }
      function shownName(el) {
        var s = squash(el.getAttribute('title'));
        if (s) return s;
        var t = el.querySelector('[title]');
        if (t && (s = squash(t.getAttribute('title')))) return s;
        var svg = el.querySelector('svg title');
        if (svg && (s = squash(svg.textContent))) return s;
        return iconWord(el);
      }
      // A footnote or citation marker: [1], [a], ^, a link in <sup>, into
      // this page.
      function footnote(el) {
        if (el.tagName !== 'A' || !el.hash || el.href.split('#')[0] !== here) return false;
        if (el.closest('sup, .reference, .mw-ref, .footnote-ref, .mw-cite-backlink, [role=doc-noteref], [role=doc-backlink]')) return true;
        var words = (el.textContent || '').trim();
        return /^\[\s*[\w]{1,3}\s*\]$|^\d{1,3}$|^[a-z]$|^[\^↩↑*†‡]+$/i.test(words);
      }
      var ADS = /doubleclick|googlesyndication|googleadservices|adservice|adnxs|amazon-adsystem|taboola|outbrain|criteo|adsrvr|moatads|scorecardresearch|facebook\.com\/tr|\/ads?\//i;

      // Every look numbers the page's controls the same way, whatever it
      // shows (the first `most`, or those within one element), so a ref
      // means the same element from look to look of an unchanged page. The
      // gate's name for each comes back too (`names`): a ref of any of
      // them can be pressed, so each needs its name.
      // One the page re-rendered since the last look (gone, and a new
      // element with its role and name in the same part of the page) takes
      // its number back. Others gone stay gone after this look.
      var orphans = {};
      store.els.forEach(function (el, id) {
        if (el && !el.isConnected && store.sig[id]) (orphans[store.sig[id]] = orphans[store.sig[id]] || []).push(id);
      });
      function lmKey(el) { var i = lmOf(el); return i < 0 ? '' : kind(lmEls[i]) + ' ' + lmName(lmEls[i]); }
      function idOf(el, sig) {
        var id = store.ids.get(el);
        if (id == null) {
          var back = orphans[sig];
          id = back && back.length ? back.shift() : store.next++;
          store.ids.set(el, id);
        }
        store.els[id] = el;
        store.sig[id] = sig;
        return id;
      }
      // For an outline: the first words after a heading, up to the next
      // heading or the end of the first block that has any, their first
      // sentence, 25 words at most. Not a menu's or a button's words, not
      // code, nor hidden ones.
      function after(n) { while (n && !n.nextSibling) n = n.parentNode; return n ? n.nextSibling : null; }
      function firstSentence(h) {
        // A heading in a wrapper of its own (Wikipedia's, with its [edit]
        // link): start after the wrapper.
        var from = h, up = h.parentElement;
        if (up && up !== document.body && !up.querySelector('p') &&
            squash(up.textContent).length - squash(h.textContent).length < 30) from = up;
        // Words that are all a link's (an author's name, "Edit this page")
        // aren't a sentence: the next block's are.
        var text = '', plain = false, n = after(from);
        while (n && text.length < 400) {
          if (n.nodeType === 3) {
            if (!ghost(n.parentElement)) {
              text += n.nodeValue;
              if (n.nodeValue.trim() && !n.parentElement.closest('a')) plain = true;
            }
            n = after(n); continue;
          }
          if (n.nodeType !== 1) { n = after(n); continue; }
          if (/^H[1-6]$/.test(n.tagName) || n.getAttribute('role') === 'heading') break;
          if (/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|NAV|ASIDE|FOOTER|HEADER|BUTTON|SELECT|TEXTAREA|SVG|FORM|FIGURE|TABLE|PRE)$/i.test(n.tagName) ||
              n.getAttribute('aria-hidden') === 'true' || !visible(n)) { n = after(n); continue; }
          if (/^(P|DIV|LI|UL|OL|DL|SECTION|ARTICLE|MAIN|BLOCKQUOTE)$/.test(n.tagName)) {
            if (text.trim() && plain) break;
            text = ' ';
          } else if (/^(DT|DD|TD|TH|BR|LABEL)$/.test(n.tagName)) text += ' ';
          n = n.firstChild || after(n);
        }
        if (!plain) return '';
        text = squash(text.replace(/\s+/g, ' ').trim().slice(0, 400));
        // The first sentence ends at . ! or ? and a space, but not after an
        // initial or a short title (W. Shakespeare, Dr. Roy).
        var stop = /[.!?](?=\s|$)/g, m, end = text.length;
        while ((m = stop.exec(text))) {
          var before = text.slice(0, m.index).split(' ').pop();
          if (text[m.index] === '.' && /^([A-Z]|Mr|Mrs|Ms|Dr|St|Sr|Jr|No|Prof|vs|approx|e\.g|i\.e)$/.test(before)) continue;
          end = m.index + 1; break;
        }
        var words = text.slice(0, end).split(' ');
        return words.length > 25 ? words.slice(0, 25).join(' ') + '…' : words.join(' ');
      }
      var found = candidates(inside || undefined), count = 0, names = [], nodes = [], cut = false, all = 2000;
      for (var i = 0; i < found.length; i++) {
        var el = found[i], r0 = wanted(el);
        if (!r0 || !visible(el)) continue;
        if (count >= all) { cut = true; break; }
        count++;
        var nm = name(el), index = idOf(el, r0 + '\u0001' + nm + '\u0001' + (inside ? 'frame' : lmKey(el)));
        names.push([index, nm]);
        if (scope ? !inside && !scope.contains(el) : nodes.length >= most) { if (!scope) cut = true; continue; }
        // Shown by the words a person sees in it; judged by all of them.
        var r = el.getBoundingClientRect(), n = { e: index, role: r0, name: shown(el, nm) };
        if (r0 === 'heading') {
          n.level = +(el.getAttribute('aria-level') || el.tagName.slice(1)) || 2;
          if (opts.outline && n.level <= 4) { var said = firstSentence(el); if (said) n.first = said; }
        }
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
        n.inView = r.bottom > 0 && r.right > 0 && r.top < vh && r.left < vw;
        if (!n.name) { var dn = shownName(el); if (dn) n.dn = dn; }
        if (el.closest('form')) n.form = true;
        if (footnote(el)) n.note = true;
        // Kept off the page on purpose (a skip link until it's focused), a
        // pixel in size, or an advert's frame.
        if (offPage(r) || (r.width <= 1 && r.height <= 1)) n.away = true;
        if (r0 === 'iframe' && (ADS.test(el.src || '') || (r.width <= 2 && r.height <= 2))) n.away = true;
        if (el.closest(DIALOG)) n.dialog = true;
        // A form's own button, or one the page marks as the main one: a
        // brief look keeps these.
        if (r0 === 'button' && ((el.form && (el.tagName === 'BUTTON' ? (el.getAttribute('type') || 'submit').toLowerCase() === 'submit'
            : /^(submit|image)$/i.test(el.type || ''))) || /primary|\bcta\b|call-to-action/i.test(classOf(el)))) n.primary = true;
        var lm = scope ? -1 : lmOf(el);
        if (lm >= 0) {
          n.lm = lm;
          // A form inside a landmark (the site's search in its header)
          // stays open when the rest folds.
          var form = el.closest('form, [role=search]');
          if (form && form !== lmEls[lm] && lmEls[lm].contains(form)) n.open = true;
          if (/^(textbox|searchbox|combobox)$/.test(r0)) n.open = true;
        }
        nodes.push(n);
      }
      // The landmarks after every control, in every look: their refs stay
      // put too. Within one element, none are folded.
      var landmarks = lmEls.map(function (el, i) {
        var k = kind(el), out = { e: idOf(el, 'landmark\u0001' + k + ' ' + lmName(el)), kind: k, name: lmName(el), links: 0, controls: 0, inView: false };
        if (keepOpen(el, k)) out.keepOpen = true;
        nodes.forEach(function (n) {
          if (n.lm !== i || n.open || n.role === 'heading') return;
          if (n.role === 'link') out.links++; else out.controls++;
          if (n.inView) out.inView = true;
        });
        names.push([out.e, '']);
        return out;
      });
      for (var gone in orphans) orphans[gone].forEach(function (id) { store.els[id] = null; });
      // Messages the page shows about what just happened: alerts, status
      // lines, a form's errors, toasts. Shown text only, ten at most.
      var texts = [], taken = [];
      document.querySelectorAll('[role=alert], [role=alertdialog], [role=status], [aria-live=assertive], [aria-live=polite], ' +
          '.toast, .snackbar, .flash, .notice, .error, .err, .invalid-feedback, .field-error').forEach(function (el) {
        if (texts.length >= 10 || !visible(el)) return;
        for (var i = 0; i < taken.length; i++) if (taken[i].contains(el) || el.contains(taken[i])) return;
        var t = seen(el, squash(el.innerText));
        if (!t) return;
        var role = el.getAttribute('role') || '';
        taken.push(el);
        texts.push({ text: t, kind: /alert/.test(role) || el.getAttribute('aria-live') === 'assertive' ? 'alert' : role === 'status' || el.hasAttribute('aria-live') ? 'status' : 'message' });
      });
      // This document's mark: another after a navigation or a reload.
      if (!globalThis.__moyurDoc) globalThis.__moyurDoc = Math.random().toString(36).slice(2, 10);
      // Its main list, by name and size, when asked.
      var list = null;
      if (!scope && (opts.lists === 'always' || (opts.lists === 'new' && fresh))) {
        var ls = moyurLists(null);
        if (ls.length) list = { name: ls[0].name, items: ls[0].items.length };
      }
      var lookOut = JSON.stringify({ url: location.href, title: document.title, nodes: nodes, landmarks: scope ? [] : landmarks, names: names,
        texts: texts, doc: globalThis.__moyurDoc, list: list, nodesTruncated: cut, within: !!scope,
        viewport: { width: vw, height: vh, scrollY: Math.round(scrollY),
          scrollHeight: document.documentElement ? document.documentElement.scrollHeight : 0 } });
      globalThis.__moyurLookKept = { v: version, k: lookKey, focus: focus, t: Date.now(), out: lookOut };
      return lookOut;
    })

    """#

    private static let markdownBody = #"""
    (function (key, opts) {
      var mode = opts.mode === 'all' ? 'all' : 'main', linkMode = opts.links || 'none';
      var kept = globalThis[key];
      // The page's version: anything changing in it starts it over.
      var marks = moyurMarks();
      var cacheKey = [mode, linkMode, kept ? kept.snap : 0, location.href, innerWidth].join('|');
      var cached = globalThis.__moyurMarkdown;
      if (cached && cached.v === marks.v && cached.k === cacheKey) return cached.out;

      var refOf = null;
      if (linkMode === 'refs' && kept && kept.els) {
        refOf = new Map();
        kept.els.forEach(function (el, i) { if (el) refOf.set(el, i); });
      }
      var SKIP = /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|SVG|CANVAS|IFRAME|FRAME|OBJECT|EMBED|BUTTON|SELECT|TEXTAREA|INPUT|OPTION|FORM|DIALOG|MAP|AUDIO|VIDEO|HEAD|META|LINK)$/;
      var CHROME_ROLES = /^(navigation|banner|contentinfo|complementary|search|dialog|alertdialog|menu|menubar|toolbar|tablist)$/;
      var NOISE = /(^|[\s_-])(cookies?|consent|gdpr|newsletter|subscribe|share|sharing|social|related|recommended|promo|advert|advertisement|ads|sponsored|outbrain|taboola|breadcrumbs?|skip-?link|jump-?link|mw-jump-link|mw-editsection|navbox|vector-toc|toc|sidebar|catlinks|printfooter|noprint|comment-?form|reply-?form|share-?bar)([\s_-]|$)/i;
      var BLOCK = /^(block|flex|grid|list-item|table|table-row|table-row-group|table-header-group|table-footer-group|table-caption|flow-root|ruby-base-container)$/;

      // A sidebar of facts about the page's subject (a repository's stars
      // and latest release, an order's summary) is kept, after the main
      // content: words of its own, not a list of links or a filter form.
      var factsSeen = new Map();
      function facts(el) {
        if (factsSeen.has(el)) return factsSeen.get(el);
        var yes = false, r = (el.getAttribute('role') || '').trim();
        if (el.tagName === 'ASIDE' || r === 'complementary') {
          var hint = (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '') + ' ' + (el.getAttribute('aria-label') || '');
          var all = (el.innerText || '').replace(/\s+/g, ' ').trim().length, linked = 0;
          el.querySelectorAll('a').forEach(function (a) { linked += (a.innerText || '').replace(/\s+/g, ' ').trim().length; });
          yes = !NOISE.test(hint) && el.querySelectorAll('input:not([type=hidden]), select, textarea').length <= 2 &&
            all - linked >= 40 && linked < 0.7 * all;
        }
        factsSeen.set(el, yes);
        return yes;
      }
      function chrome(el) {
        var t = el.tagName;
        if (t === 'NAV') return true;
        if (t === 'ASIDE') return !facts(el);
        if ((t === 'HEADER' || t === 'FOOTER') && !el.parentElement.closest('article, main, [role=main], section')) return true;
        var r = (el.getAttribute('role') || '').trim();
        if (r === 'complementary' && facts(el)) return false;
        if (r && CHROME_ROLES.test(r)) return true;
        var hint = (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '') + ' ' + (el.getAttribute('aria-label') || '');
        return hint.length > 1 && NOISE.test(hint);
      }
      // Not shown: no box, hidden by CSS, see-through, aria-hidden, so
      // small nothing in it can be read, or off the page.
      function hidden(el, s) {
        if (el.hidden || el.getAttribute('aria-hidden') === 'true' || el.hasAttribute('inert')) return true;
        if (s.display === 'none' || s.visibility === 'hidden' || s.visibility === 'collapse' || +s.opacity < 0.05) return true;
        if (s.display === 'contents') return false;
        if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return true;
        if (parseFloat(s.fontSize) < 1) return true;
        var r = el.getBoundingClientRect();
        if (offPage(r)) return true;
        if (r.width < 1 && r.height < 1) return !el.childElementCount || s.overflow !== 'visible';
        if ((r.width < 1 || r.height < 1) && s.overflow !== 'visible') return true;
        return false;
      }
      function footnote(el) {
        var t = el.tagName, cls = el.classList;
        if (cls && (cls.contains('reference') || cls.contains('mw-ref') || cls.contains('footnote-ref') || cls.contains('mw-cite-backlink'))) return true;
        if (t === 'SUP' && el.querySelector('a[href^="#"]')) return true;
        if (t === 'A') {
          var h = el.getAttribute('href') || '', words = (el.textContent || '').trim();
          if (h.charAt(0) === '#' && (/^\[?[\w\d]{1,3}\]?$/.test(words) || /^[\^↩↑]+$/.test(words))) return true;
        }
        return false;
      }
      function cap(t, most) { return t.length > most ? t.slice(0, most - 1) + '…' : t; }

      var out = [], para = '', skipLists = false;
      function flush() {
        var t = para.replace(/[ \t ]+/g, ' ').replace(/ *\n */g, '\n').trim();
        if (t) out.push([0, cap(t, 1200)]);
        para = '';
      }
      function heading(level, text) { flush(); text = text.replace(/\s+/g, ' ').trim(); if (text) out.push([level, cap(text, 200)]); }
      // An element's words alone, on one line: for headings, cells, items.
      function plain(el) {
        var keepOut = out, keepPara = para;
        out = []; para = '';
        for (var c = el.firstChild; c; c = c.nextSibling) walk(c);
        flush();
        var t = out.map(function (b) { return b[1]; }).join(' ');
        out = keepOut; para = keepPara;
        return t.replace(/\s+/g, ' ').trim();
      }
      // Inside a cell, lists and tables flatten to one line.
      var inCell = false;
      function cell(el) {
        var was = inCell; inCell = true;
        var t = plain(el);
        inCell = was;
        return cap(t, 120).replace(/\|/g, '\\|');
      }
      function flat(el) {
        if (el.tagName === 'TABLE') {
          var rows = [];
          Array.prototype.forEach.call(el.rows, function (r) {
            var bits = [];
            Array.prototype.forEach.call(r.cells, function (c) { var t = plain(c); if (t) bits.push(t); });
            if (bits.length) rows.push(bits.join(' · '));
          });
          return rows.join('; ');
        }
        var items = [];
        Array.prototype.forEach.call(el.children, function (li) {
          if (li.tagName !== 'LI' || hidden(li, getComputedStyle(li))) return;
          var t = plain(li); if (t) items.push(t);
        });
        return items.join('; ');
      }

      function table(el) {
        flush();
        var rows = Array.prototype.filter.call(el.rows, function (r) {
          var s = getComputedStyle(r); return !hidden(r, s);
        });
        if (!rows.length) return;
        var data = el.querySelector('th') || el.caption || /^(table|grid|treegrid)$/.test(el.getAttribute('role') || '');
        if (!data) {
          // A table used for layout: each row a line, its cells side by side.
          rows.forEach(function (r) {
            var bits = [];
            Array.prototype.forEach.call(r.cells, function (c) {
              if (c.querySelector('table')) { flush(); walk(c); flush(); return; }
              var t = plain(c);
              if (t) bits.push(t);
            });
            if (bits.length) out.push([0, cap(bits.join(' · '), 1200)]);
          });
          return;
        }
        var lines = [];
        if (el.caption) { var cap0 = plain(el.caption); if (cap0) lines.push('Table: ' + cap0); }
        var cells = rows.map(function (r) { return Array.prototype.map.call(r.cells, cell); });
        // Label and value down the side, as an infobox is.
        var pairs = rows.filter(function (r) { return r.cells.length === 2 && r.cells[0].tagName === 'TH'; }).length;
        if (pairs >= Math.max(2, rows.length / 2) && rows.every(function (r) { return r.cells.length <= 2; })) {
          lines.push('| | |', '| --- | --- |');
          cells.forEach(function (c) {
            if (!c.join('')) return;
            lines.push('| ' + c[0] + ' | ' + (c.length > 1 ? c[1] : '') + ' |');
          });
        } else {
          var width = Math.max.apply(null, cells.map(function (c) { return c.length; }));
          cells = cells.filter(function (c) { return c.join('').trim(); });
          cells.forEach(function (c, i) {
            while (c.length < width) c.push('');
            lines.push('| ' + c.join(' | ') + ' |');
            if (i === 0) lines.push('|' + new Array(width + 1).join(' --- |'));
          });
        }
        out.push([0, lines.join('\n')]);
      }
      function definitions(el) {
        flush();
        var lines = ['| | |', '| --- | --- |'], term = null;
        Array.prototype.forEach.call(el.children, function (c) {
          if (hidden(c, getComputedStyle(c))) return;
          if (c.tagName === 'DT') { if (term !== null) lines.push('| ' + term + ' | |'); term = cell(c); }
          else if (c.tagName === 'DD') { lines.push('| ' + (term || '') + ' | ' + cell(c) + ' |'); term = null; }
          else if (c.tagName === 'DIV') Array.prototype.forEach.call(c.children, function (d) {
            if (d.tagName === 'DT') term = cell(d);
            else if (d.tagName === 'DD') { lines.push('| ' + (term || '') + ' | ' + cell(d) + ' |'); term = null; }
          });
        });
        if (term !== null) lines.push('| ' + term + ' | |');
        if (lines.length > 2) out.push([0, lines.join('\n')]);
      }
      function list(el, depth, lines) {
        var n = 0, ordered = el.tagName === 'OL';
        Array.prototype.forEach.call(el.children, function (li) {
          if (li.tagName !== 'LI' || hidden(li, getComputedStyle(li)) || (mode === 'main' && chrome(li))) return;
          n++;
          var was = skipLists; skipLists = true;
          var text = plain(li);
          skipLists = was;
          if (text) lines.push(new Array(Math.min(depth, 2) + 1).join('  ') + (ordered ? n + '. ' : '- ') + cap(text, 600));
          li.querySelectorAll(':scope > ul, :scope > ol, :scope > div > ul, :scope > div > ol').forEach(function (sub) {
            if (!hidden(sub, getComputedStyle(sub))) list(sub, depth + 1, lines);
          });
        });
      }
      function walk(n) {
        // Words the colour of what's behind them are left out.
        if (n.nodeType === 3) { if (!ghost(n.parentElement)) para += n.nodeValue.replace(/\s+/g, ' '); return; }
        if (n.nodeType !== 1) return;
        var el = n, t = el.tagName;
        if (SKIP.test(t) || (t.indexOf('-') > 0 && !el.childNodes.length)) return;
        if (mode === 'main' && el !== root && chrome(el)) return;
        if (footnote(el)) return;
        var s = getComputedStyle(el);
        if (hidden(el, s)) return;
        if (/^H[1-6]$/.test(t)) { heading(+t.charAt(1), plain(el)); return; }
        if (t === 'BR') { para += '\n'; return; }
        if (t === 'HR') { flush(); return; }
        if (t === 'PRE') { flush(); var code = shownText(el).replace(/^\n+/, '').replace(/\s+$/, ''); if (code) out.push([0, '```\n' + cap(code, 4000) + '\n```']); return; }
        if (inCell && /^(TABLE|UL|OL)$/.test(t)) { var f = flat(el); if (f) para += ' ' + f + ' '; return; }
        if (t === 'TABLE') { table(el); return; }
        if (t === 'DL') { definitions(el); return; }
        if (t === 'UL' || t === 'OL') {
          if (skipLists) return;
          flush();
          var lines = [];
          list(el, 0, lines);
          if (lines.length) out.push([0, lines.join('\n')]);
          return;
        }
        if (t === 'IMG') {
          var alt = (el.getAttribute('alt') || '').replace(/\s+/g, ' ').trim();
          if (!alt || el.getAttribute('role') === 'presentation') return;
          // Not when the words beside it already say it (a card's title).
          for (var up = el.parentElement, k = 0; up && k < 3; up = up.parentElement, k++)
            if ((up.innerText || '').replace(/\s+/g, ' ').indexOf(alt) >= 0) return;
          para += ' [img: ' + cap(alt, 120) + '] ';
          return;
        }
        if (t === 'CODE' && !el.closest('pre')) { var bit = shownText(el).replace(/\s+/g, ' ').trim(); if (bit) para += '`' + bit + '`'; return; }
        if (t === 'A' && el.hasAttribute('href') && !el.querySelector('h1,h2,h3,h4,h5,h6,p,div,li,table,ul,ol')) {
          var before = para; para = '';
          for (var c = el.firstChild; c; c = c.nextSibling) walk(c);
          var words = para.replace(/\s+/g, ' ').trim();
          para = before;
          if (!words) return;
          var href = el.href || '';
          // Links laid out as blocks (in a flex row, say) kept apart.
          if (BLOCK.test(s.display) && para && !/\s$/.test(para)) para += ' ';
          if (linkMode === 'inline' && /^https?:/i.test(href)) para += ' [' + words + '](' + href + ') ';
          else if (linkMode === 'refs' && refOf && refOf.has(el)) para += ' ' + words + '·e' + refOf.get(el).toString(36) + ' ';
          else para += words;
          return;
        }
        if (t === 'BLOCKQUOTE') {
          flush();
          var keep = out; out = [];
          for (var q = el.firstChild; q; q = q.nextSibling) walk(q);
          flush();
          var quoted = out; out = keep;
          quoted.forEach(function (b) { out.push([0, b[1].split('\n').map(function (l) { return '> ' + l; }).join('\n')]); });
          return;
        }
        var block = BLOCK.test(s.display) || t === 'P' || t === 'DIV' || t === 'LI' || t === 'FIGCAPTION' || t === 'SUMMARY';
        if (block) flush();
        if (/^(TD|TH)$/.test(t)) para += ' ';
        for (var k = el.firstChild; k; k = k.nextSibling) walk(k);
        if (el.shadowRoot && el.shadowRoot.mode === 'open') for (var m = el.shadowRoot.firstChild; m; m = m.nextSibling) walk(m);
        if (block) flush();
        else if (/^(TD|TH|SPAN|LABEL)$/.test(t)) para += ' ';
      }

      // 1. The main content: <main> when it holds most of the words, else
      // the block the most sentences sit in, else the body.
      var body = document.body, root = body, how = 'body';
      if (!body) return JSON.stringify({ url: location.href, title: document.title, how: 'empty', blocks: [] });
      if (mode === 'main') {
        var total = (body.innerText || '').length || 1;
        var main = document.querySelector('main, [role=main]');
        if (main && (main.innerText || '').length >= 0.4 * total) { root = main; how = 'main'; }
        else {
          var scores = new Map();
          var add = function (el, n) { if (el && el !== document.documentElement) scores.set(el, (scores.get(el) || 0) + n); };
          body.querySelectorAll('p, pre, td, li, blockquote, dd, article').forEach(function (p) {
            if (p.closest('nav, aside, footer, header:not(article header), [role=navigation], [role=complementary], [role=contentinfo], [role=banner], form')) return;
            var text = (p.textContent || '').replace(/\s+/g, ' ').trim();
            if (text.length < 25) return;
            var n = 1 + text.split(',').length - 1 + Math.min(3, Math.floor(text.length / 100));
            // An item or a cell counts for what holds the list or table,
            // not the list itself.
            var home = p.parentElement;
            while (home && home !== body && /^(UL|OL|DL|TABLE|TBODY|THEAD|TFOOT|TR)$/.test(home.tagName)) home = home.parentElement;
            add(home, n);
            add(home && home !== body && home.parentElement, n / 2);
          });
          var best = null, bestScore = 0;
          scores.forEach(function (n, el) {
            var words = (el.textContent || '').length || 1, linked = 0;
            el.querySelectorAll('a').forEach(function (a) { linked += (a.textContent || '').length; });
            var score = n * (1 - Math.min(0.9, linked / words));
            if (score > bestScore) { best = el; bestScore = score; }
          });
          if (best && bestScore >= 3) { root = best; how = 'scored'; }
        }
      }
      // The page's title heading, when the main content starts below it.
      var h1 = document.querySelector('h1');
      if (root !== body && h1 && !root.contains(h1) && !hidden(h1, getComputedStyle(h1))) heading(1, plain(h1));
      walk(root);
      flush();
      // Sidebars of facts beside the main content, after it.
      if (mode === 'main' && root !== body) {
        body.querySelectorAll('aside, [role=complementary]').forEach(function (el) {
          if (root.contains(el) || el.contains(root) || !facts(el) || hidden(el, getComputedStyle(el))) return;
          for (var up = el.parentElement; up && up !== body; up = up.parentElement) if (up !== el && chrome(up)) return;
          var keep = root; root = el; walk(el); flush(); root = keep;
        });
      }
      // 4. A line the page repeats (a sticky header's copy) once.
      var seen = new Set(), blocks = [];
      out.forEach(function (b) {
        if (b[0] === 0 && b[1].length < 300) { if (seen.has(b[1])) return; seen.add(b[1]); }
        blocks.push(b);
      });
      var result = JSON.stringify({ url: location.href, title: document.title, how: how, blocks: blocks });
      globalThis.__moyurMarkdown = { v: marks.v, k: cacheKey, out: result };
      return result;
    })
    """#
}
