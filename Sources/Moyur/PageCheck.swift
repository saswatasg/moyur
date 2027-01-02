import AppKit
import SwiftUI
import WebKit

// Page Check: how the page in front does on speed, accessibility, good
// practice and being found in a search, worked out here on this Mac. No AI
// and no service: a script reads the page once, in Moyur's own world where
// the page can't see it, and the words for each thing found, why it matters
// and how to put it right are the ones written below.
//
// It is Moyur's own check, not a copy of another tool's: a score here is for
// comparing a page with itself after a change. Speed is what this Mac and
// this connection saw as the page last loaded.
//
// The only request it makes is for the site's own robots.txt. Nothing is
// kept: a report goes with the panel.

@MainActor
@Observable
final class PageCheck {
    enum Area: String, CaseIterable, Identifiable {
        case speed, access, practice, search
        var id: String { rawValue }
        var title: String {
            switch self {
            case .speed: return "Speed"
            case .access: return "Accessibility"
            case .practice: return "Good practice"
            case .search: return "Search"
            }
        }
    }

    /// One thing looked at: what is said when it is wrong, why it matters
    /// and what to do. `weight`: how much of its area's score it is.
    struct Rule {
        let id: String
        let area: Area
        let weight: Double
        let wrong: String
        let right: String
        let why: String
        let fix: String
    }

    struct Spot: Hashable {
        /// Which of the page's elements it is, for Show; nil when it is a
        /// file or a word rather than a place on the page.
        let node: Int?
        let text: String
    }

    struct Finding: Identifiable {
        let rule: Rule
        let count: Int
        let spots: [Spot]
        var id: String { rule.id }
    }

    struct Measure: Identifiable {
        let id: String
        let title: String
        let value: Double
        let good: Double
        let poor: Double
        let share: Double
        /// 1 up to `good`, a half at `poor`, nothing at twice that.
        var score: Double {
            if value <= good { return 1 }
            if value <= poor { return 1 - 0.5 * (value - good) / (poor - good) }
            return max(0, 0.5 * (1 - (value - poor) / poor))
        }
        var said: String { value < 1000 ? "\(Int(value.rounded())) ms" : String(format: "%.1f s", value / 1000) }
    }

    struct Report {
        let tab: Tab.ID
        let url: URL
        let host: String
        let measures: [Measure]
        let findings: [Finding]
        let passed: [Rule]
        let notes: [String]
        /// Which page load it read: Show does nothing once that page is gone.
        let mark: String

        func findings(in area: Area) -> [Finding] {
            findings.filter { $0.rule.area == area }.sorted { $0.rule.weight > $1.rule.weight }
        }
        func passed(in area: Area) -> [Rule] { passed.filter { $0.area == area } }

        /// Out of 100; nil for speed when the load couldn't be timed.
        func score(_ area: Area) -> Int? {
            let right = passed(in: area).reduce(0) { $0 + $1.weight }
            let wrong = findings(in: area).reduce(0) { $0 + $1.rule.weight }
            let rules = right + wrong > 0 ? right / (right + wrong) : 1
            guard area == .speed else { return Int((rules * 100).rounded()) }
            let share = measures.reduce(0) { $0 + $1.share }
            guard share > 0 else { return nil }
            let timed = measures.reduce(0) { $0 + $1.score * $1.share } / share
            return Int(((timed * 0.7 + rules * 0.3) * 100).rounded())
        }

        /// The report as text, for a task or a message.
        var words: String {
            var out = ["Page Check: \(url.absoluteString)", ""]
            out.append(Area.allCases.map { "\($0.title) \(score($0).map(String.init) ?? "not measured")" }.joined(separator: " · "))
            if !measures.isEmpty { out.append(measures.map { "\($0.title) \($0.said)" }.joined(separator: " · ")) }
            for area in Area.allCases {
                let found = findings(in: area)
                guard !found.isEmpty else { continue }
                out += ["", "## \(area.title)"]
                for finding in found {
                    out.append("- \(finding.rule.wrong)\(finding.count > 1 ? " (\(finding.count))" : "")")
                    out.append("  Fix: \(finding.rule.fix)")
                    out += finding.spots.map { "  - \($0.text)" }
                }
            }
            if !notes.isEmpty { out += [""] + notes }
            return out.joined(separator: "\n") + "\n"
        }
    }

    private(set) var report: Report?
    private(set) var running = false
    private(set) var trouble: String?
    /// The rows opened in the panel.
    var open: Set<String> = []
    private var turn = 0

    /// Reads the page as it stands, or, `fresh`, loads it again first
    /// without the cache, so the speed is a first visit's.
    func run(on tab: Tab?, fresh: Bool = false) {
        turn += 1
        let mine = turn
        guard let tab, let web = tab.built, let url = tab.pageAddress,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            report = nil
            running = false
            trouble = "Open a website to check it."
            return
        }
        running = true
        trouble = nil
        Task { @MainActor in
            if fresh {
                tab.reload(fromOrigin: true)
                try? await Task.sleep(for: .milliseconds(300))
            }
            // Until it has loaded, half a minute at most: a page that never
            // stops loading is read as it is.
            for _ in 0..<150 where web.isLoading { try? await Task.sleep(for: .milliseconds(200)) }
            // What it draws just after loading counts too.
            try? await Task.sleep(for: .milliseconds(fresh ? 900 : 100))
            guard mine == self.turn else { return }
            let answer: Any? = await withCheckedContinuation { done in
                web.callInSearch(Self.script, arguments: ["dusked": tab.dusked]) { done.resume(returning: $0) }
            }
            guard mine == self.turn else { return }
            self.running = false
            guard let made = Self.read(answer, tab: tab.id, url: tab.pageAddress ?? url) else {
                self.report = nil
                self.trouble = "This page couldn\u{2019}t be read. Load it again and try once more."
                return
            }
            self.report = made
        }
    }

    func forget() {
        turn += 1
        open = []
        report = nil
        running = false
        trouble = nil
    }

    /// Scrolls to a place in the page and rings it for a moment, changing
    /// nothing in the page.
    func show(_ spot: Spot, in tab: Tab?) {
        guard let node = spot.node, let report, let tab, tab.id == report.tab else { return }
        tab.built?.callInSearch("""
        const kept = window.__moyurCheck, el = kept && kept.mark === mark && kept.nodes[node];
        if (!el || !el.isConnected) return false;
        const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
        el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: calm ? 'auto' : 'smooth' });
        const ring = { outline: '3px solid #6d5bd0', outlineOffset: '3px' };
        el.animate([ring, ring, { outline: '3px solid transparent', outlineOffset: '3px' }], { duration: 2600 });
        return true;
        """, arguments: ["node": node, "mark": report.mark])
    }

    static func read(_ answer: Any?, tab: Tab.ID, url: URL) -> Report? {
        guard let all = answer as? [String: Any], let looked = all["looked"] as? [String: Any], let mark = all["mark"] as? String else { return nil }
        var findings: [Finding] = [], passed: [Rule] = []
        for rule in rules {
            guard let one = looked[rule.id] as? [String: Any], let count = (one["count"] as? NSNumber)?.intValue else { continue }
            if count == 0 { passed.append(rule); continue }
            let spots = (one["spots"] as? [[String: Any]] ?? []).compactMap { spot -> Spot? in
                guard let text = spot["text"] as? String, !text.isEmpty else { return nil }
                return Spot(node: (spot["node"] as? NSNumber)?.intValue, text: String(text.prefix(160)))
            }
            findings.append(Finding(rule: rule, count: count, spots: spots))
        }
        let times = all["times"] as? [String: Any] ?? [:]
        let measures = kinds.compactMap { kind -> Measure? in
            guard let value = (times[kind.id] as? NSNumber)?.doubleValue, value > 0 else { return nil }
            return Measure(id: kind.id, title: kind.title, value: value, good: kind.good, poor: kind.poor, share: kind.share)
        }
        // Without a first paint there is nothing honest to say about speed:
        // the page loaded in a tab nobody was looking at.
        let timed = measures.contains { $0.id == "paint" } ? measures : []
        var notes = all["notes"] as? [String] ?? []
        if timed.isEmpty { notes.insert("Speed wasn\u{2019}t timed, as this page loaded out of sight. Load it again to measure it.", at: 0) }
        return Report(tab: tab, url: url, host: Address.withoutWWW(url.host() ?? url.absoluteString),
                      measures: timed, findings: findings, passed: passed, notes: notes, mark: mark)
    }

    // The limits are the published ones for a good and a poor page.
    private static let kinds: [(id: String, title: String, good: Double, poor: Double, share: Double)] = [
        ("answer", "Server answers", 800, 1800, 0.15),
        ("paint", "First thing drawn", 1800, 3000, 0.30),
        ("main", "Main content drawn", 2500, 4000, 0.40),
        ("done", "Fully loaded", 4000, 8000, 0.15),
    ]

    static let rules: [Rule] = [
        // Speed
        .init(id: "blocking", area: .speed, weight: 3, wrong: "Scripts hold up the first draw", right: "No script holds up the first draw",
              why: "The browser stops to fetch and run each of these before it can draw anything.",
              fix: "Add defer to each script tag in the head, or async if nothing else depends on it."),
        .init(id: "bigimages", area: .speed, weight: 3, wrong: "Pictures much larger than they are shown", right: "Pictures are about the size they are shown",
              why: "The extra pixels are downloaded and thrown away.",
              fix: "Save each picture at about twice the size it is shown, and offer sizes with srcset."),
        .init(id: "lazyfirst", area: .speed, weight: 2, wrong: "A picture at the top waits to load", right: "Pictures at the top load at once",
              why: "loading=\"lazy\" on something in view from the start only makes it appear later.",
              fix: "Take loading=\"lazy\" off pictures at the top. Add fetchpriority=\"high\" to the main one."),
        .init(id: "offscreen", area: .speed, weight: 2, wrong: "Pictures far down the page load at once", right: "Pictures far down the page wait",
              why: "They compete with what is on the screen for the connection.",
              fix: "Add loading=\"lazy\" to pictures below the first screen."),
        .init(id: "nosize", area: .speed, weight: 2, wrong: "Pictures without a size", right: "Pictures say their size",
              why: "The page jumps as each one arrives, because no room was kept for it.",
              fix: "Give each img its width and height, or an aspect-ratio in CSS."),
        .init(id: "heavy", area: .speed, weight: 2, wrong: "Large files", right: "No very large files",
              why: "Each of these is over half a megabyte, slow on a phone or a weak connection.",
              fix: "Compress it, use WebP or AVIF for pictures, or load it only when it is needed."),
        .init(id: "plain", area: .speed, weight: 2, wrong: "Text files sent uncompressed", right: "Text files are compressed",
              why: "Scripts, styles and pages shrink to about a quarter when compressed.",
              fix: "Turn on Brotli or gzip on the server for HTML, CSS, JavaScript, JSON and SVG."),
        .init(id: "crowded", area: .speed, weight: 1, wrong: "A very large page structure", right: "The page structure is a sensible size",
              why: "Over 1,500 elements make every change to the page slower.",
              fix: "Draw long lists a part at a time, and remove wrappers that do nothing."),

        // Accessibility
        .init(id: "alt", area: .access, weight: 10, wrong: "Pictures without a description", right: "Pictures have a description",
              why: "Someone using a screen reader hears nothing, or the file\u{2019}s name.",
              fix: "Add alt text saying what the picture shows. For pure decoration, use alt=\"\"."),
        .init(id: "fields", area: .access, weight: 10, wrong: "Fields without a label", right: "Fields have a label",
              why: "Nobody using a screen reader can tell what to type there.",
              fix: "Add a label with for= set to the field\u{2019}s id, or an aria-label."),
        .init(id: "buttons", area: .access, weight: 10, wrong: "Buttons without a name", right: "Buttons have a name",
              why: "A button that is only an icon is read out as just \u{201C}button\u{201D}.",
              fix: "Put text in the button, or add an aria-label saying what it does."),
        .init(id: "links", area: .access, weight: 7, wrong: "Links without a name", right: "Links have a name",
              why: "A link that is only a picture or an icon is read out as just \u{201C}link\u{201D}.",
              fix: "Put text in the link, describe the picture inside it, or add an aria-label."),
        .init(id: "contrast", area: .access, weight: 7, wrong: "Text too faint to read easily", right: "Text stands out from its background",
              why: "It is hard to read in sunlight or with weaker eyesight.",
              fix: "Darken the text or lighten what is behind it, to at least 4.5 to 1, or 3 to 1 for large text."),
        .init(id: "lang", area: .access, weight: 7, wrong: "The page doesn\u{2019}t say its language", right: "The page says its language",
              why: "Screen readers and translators have to guess how to read it.",
              fix: "Add lang to the html tag, such as <html lang=\"en\">."),
        .init(id: "zoom", area: .access, weight: 7, wrong: "Zooming in is turned off", right: "Zooming in is allowed",
              why: "People who need larger text can\u{2019}t pinch to make it bigger.",
              fix: "Take user-scalable=no and maximum-scale out of the viewport tag."),
        .init(id: "hidden", area: .access, weight: 7, wrong: "Hidden parts the keyboard still reaches", right: "Hidden parts can\u{2019}t be reached",
              why: "The Tab key lands on something a screen reader has been told isn\u{2019}t there.",
              fix: "Add inert beside aria-hidden=\"true\", or tabindex=\"-1\" to what is inside."),
        .init(id: "frames", area: .access, weight: 3, wrong: "Embedded pages without a title", right: "Embedded pages have a title",
              why: "Nothing says what is inside before going into it.",
              fix: "Add a title to each iframe, such as title=\"Map of the shop\"."),
        .init(id: "headings", area: .access, weight: 3, wrong: "Heading levels are skipped", right: "Headings go in order",
              why: "Headings are how many people move around a page, and a gap reads as something missing.",
              fix: "Go down one level at a time, h2 after h1, and set the size with CSS instead."),
        .init(id: "tabindex", area: .access, weight: 3, wrong: "The Tab key jumps around", right: "The Tab key follows the page",
              why: "A tabindex above 0 goes before everything else on the page.",
              fix: "Use tabindex=\"0\" and put things in the right order in the page itself."),
        .init(id: "main", area: .access, weight: 3, wrong: "No main part marked", right: "The main part is marked",
              why: "There is no way to skip past the menus to what the page is about.",
              fix: "Wrap the page\u{2019}s own content in one main element."),

        // Good practice
        .init(id: "https", area: .practice, weight: 5, wrong: "The connection isn\u{2019}t private", right: "The connection is private",
              why: "Anyone on the way can read the page or change it.",
              fix: "Get a certificate, free from Let\u{2019}s Encrypt, and send every http address to https."),
        .init(id: "mixed", area: .practice, weight: 5, wrong: "Parts loaded without HTTPS", right: "Everything loads over HTTPS",
              why: "Browsers block some of these, and the rest can be read or changed on the way.",
              fix: "Change http:// to https:// in these addresses."),
        .init(id: "broken", area: .practice, weight: 3, wrong: "Pictures that didn\u{2019}t load", right: "Every picture loaded",
              why: "Visitors see an empty space or a broken mark.",
              fix: "Correct the address, or put the file back."),
        .init(id: "doctype", area: .practice, weight: 2, wrong: "No modern doctype", right: "Has a modern doctype",
              why: "Browsers fall back to laying the page out the way they did in the 1990s.",
              fix: "Make <!DOCTYPE html> the first line."),
        .init(id: "charset", area: .practice, weight: 2, wrong: "The page doesn\u{2019}t use UTF-8", right: "The page uses UTF-8",
              why: "Accents, symbols and other alphabets can turn into nonsense.",
              fix: "Save it as UTF-8 and put <meta charset=\"utf-8\"> first in the head."),
        .init(id: "stretched", area: .practice, weight: 1, wrong: "Pictures out of shape", right: "Pictures keep their shape",
              why: "They look squashed or stretched.",
              fix: "Set only the width or the height, or use object-fit: cover."),
        .init(id: "sameid", area: .practice, weight: 1, wrong: "An id used more than once", right: "Every id is used once",
              why: "Labels, links and scripts reach only the first one.",
              fix: "Give each its own id, or use a class."),
        .init(id: "oldtags", area: .practice, weight: 1, wrong: "Tags that are no longer supported", right: "No out-of-date tags",
              why: "Browsers may stop drawing them.",
              fix: "Do the same with CSS instead."),

        // Search
        .init(id: "title", area: .search, weight: 5, wrong: "The page has no title", right: "The page has a title",
              why: "It is the line people click in search results, and the name on the tab.",
              fix: "Add a title of about 50 to 60 letters that says what this page is."),
        .init(id: "noindex", area: .search, weight: 5, wrong: "Search engines are told to leave this page out", right: "Search engines may list this page",
              why: "It won\u{2019}t come up in any search.",
              fix: "If it should be found, take noindex out of the robots tag."),
        .init(id: "robots", area: .search, weight: 5, wrong: "robots.txt keeps search engines out", right: "robots.txt lets search engines in",
              why: "They may not read this address at all.",
              fix: "Remove the Disallow line that covers it from robots.txt."),
        .init(id: "status", area: .search, weight: 5, wrong: "The server answered with an error", right: "The server answered normally",
              why: "Search engines drop pages that answer with an error, even when they look right.",
              fix: "Have the server answer 200 for pages that exist."),
        .init(id: "description", area: .search, weight: 3, wrong: "No description", right: "The page has a description",
              why: "Search engines pick a piece of the page to show under its title instead.",
              fix: "Add <meta name=\"description\"> with one or two sentences, about 150 letters."),
        .init(id: "viewport", area: .search, weight: 3, wrong: "Not set up for phones", right: "Set up for phones",
              why: "Phones draw it as a tiny desktop page, and search engines read the phone version.",
              fix: "Add <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">."),
        .init(id: "h1", area: .search, weight: 2, wrong: "No main heading", right: "Has a main heading",
              why: "It is the clearest sign of what the page is about.",
              fix: "Put the page\u{2019}s subject in one h1."),
        .init(id: "canonical", area: .search, weight: 2, wrong: "More than one official address", right: "One official address at most",
              why: "Search engines ignore them all when they disagree.",
              fix: "Keep a single <link rel=\"canonical\"> with the full address."),
        .init(id: "vague", area: .search, weight: 1, wrong: "Links that don\u{2019}t say where they go", right: "Links say where they go",
              why: "\u{201C}Click here\u{201D} tells neither people nor search engines anything.",
              fix: "Name the page it goes to, such as \u{201C}See our prices\u{201D}."),
        .init(id: "nohref", area: .search, weight: 1, wrong: "Links search engines can\u{2019}t follow", right: "Links can be followed",
              why: "A link that only runs a script leads nowhere for them.",
              fix: "Put the real address in href and let the script take over the click."),
        .init(id: "data", area: .search, weight: 1, wrong: "Structured data with a mistake in it", right: "Structured data reads correctly",
              why: "The stars, prices or dates in it won\u{2019}t show in results.",
              fix: "Correct the JSON in the application/ld+json script."),
    ]

    /// Reads the page. A function body, in Moyur's world: the page can't see
    /// it, and nothing in the page is changed.
    static let script = #"""
    const nodes = [], looked = {}, notes = [], mark = String(Math.random());
    window.__moyurCheck = { nodes, mark };
    const LIMIT = 8;
    const clip = (s, n = 90) => { s = String(s || '').replace(/\s+/g, ' ').trim(); return s.length > n ? s.slice(0, n - 1) + '…' : s; };
    const file = u => { try { const x = new URL(u, location.href); if (x.protocol === 'data:') return 'a picture inside the page';
      return (x.host !== location.host ? x.host : '') + clip(x.pathname + x.search, 70); } catch { return clip(u, 70); } };
    const name = el => { let s = el.tagName.toLowerCase(); if (el.id) s += '#' + clip(el.id, 30);
      else if (typeof el.className === 'string' && el.className.trim()) s += '.' + clip(el.className.trim().split(/\s+/)[0], 30); return s; };
    const at = (el, text) => ({ node: nodes.push(el) - 1, text: text || name(el) });
    // `found`: elements or [element, words]; null when it doesn't apply here.
    const say = (id, found) => { if (!found) return;
      looked[id] = { count: found.length, spots: found.slice(0, LIMIT).map(f => Array.isArray(f) ? at(f[0], f[1]) : f instanceof Element ? at(f) : { text: String(f) }) }; };
    const flag = (id, wrong, words) => { looked[id] = { count: wrong ? 1 : 0, spots: wrong && words ? [{ text: words }] : [] }; };

    // Everything in the page, open shadow roots too, up to a sensible end.
    const all = []; let more = false;
    const walk = root => { for (const el of root.querySelectorAll('*')) { if (all.length >= 20000) { more = true; return; } all.push(el); if (el.shadowRoot) walk(el.shadowRoot); } };
    walk(document);
    if (more) notes.push('This is a very long page. Its first 20,000 elements were checked.');
    const of = sel => all.filter(el => el.matches(sel));
    const seen = el => { if (!el.getClientRects().length) return false; const s = getComputedStyle(el); return s.visibility !== 'hidden' && s.display !== 'none'; };
    const silent = el => !!el.closest('[aria-hidden="true"], [inert]');
    const near = el => el.getRootNode();
    const named = el => {
      const by = el.getAttribute('aria-labelledby');
      if (by && by.split(/\s+/).some(id => { const x = near(el).getElementById && near(el).getElementById(id); return x && x.textContent.trim(); })) return true;
      if ((el.getAttribute('aria-label') || '').trim() || (el.getAttribute('title') || '').trim()) return true;
      if ((el.innerText || el.textContent || '').trim()) return true;
      if ([...el.querySelectorAll('img[alt], area[alt]')].some(i => i.alt.trim())) return true;
      if ([...el.querySelectorAll('[title]')].some(i => i.title && String(i.title).trim())) return true;
      if ([...el.querySelectorAll('svg title')].some(i => i.textContent.trim())) return true;
      if ([...el.querySelectorAll('[aria-label], svg[aria-labelledby]')].some(i => (i.getAttribute('aria-label') || i.getAttribute('aria-labelledby')).trim())) return true;
      return !!(el.shadowRoot && el.shadowRoot.textContent.trim()) || !!el.querySelector('slot');
    };
    const vh = innerHeight, dpr = Math.max(devicePixelRatio || 1, 2);
    const top = el => el.getBoundingClientRect().top + scrollY;

    // --- speed
    const nav = performance.getEntriesByType('navigation')[0];
    const loads = performance.getEntriesByType('resource');
    const times = {};
    if (nav) { times.answer = nav.responseStart - nav.startTime; if (nav.loadEventEnd) times.done = nav.loadEventEnd; }
    const paint = performance.getEntriesByType('paint').find(p => p.name === 'first-contentful-paint');
    if (paint) times.paint = paint.startTime;
    const kinds = (self.PerformanceObserver && PerformanceObserver.supportedEntryTypes) || [];
    if (kinds.includes('largest-contentful-paint')) {
      times.main = await new Promise(done => { let last = 0;
        const o = new PerformanceObserver(l => { for (const e of l.getEntries()) last = Math.max(last, e.renderTime || e.loadTime || e.startTime); });
        try { o.observe({ type: 'largest-contentful-paint', buffered: true }); } catch {}
        setTimeout(() => { o.disconnect(); done(last || undefined); }, 200); });
    }
    say('blocking', [...document.querySelectorAll('head script[src]')].filter(s => !s.async && !s.defer && s.type !== 'module' && !s.noModule
        && (!s.type || /javascript|ecmascript/i.test(s.type))).map(s => [s, file(s.src)]).map(([s, t]) => t));
    const images = of('img').filter(i => i.currentSrc || i.src);
    const shown = images.filter(seen);
    const vector = i => /\.svg(\?|#|$)/i.test(i.currentSrc) || /^data:image\/svg/i.test(i.currentSrc);
    say('bigimages', shown.filter(i => { const r = i.getBoundingClientRect(); if (vector(i) || r.width < 2 || r.height < 2 || !i.naturalWidth) return false;
        const extra = i.naturalWidth * i.naturalHeight - r.width * r.height * dpr * dpr;
        return extra > 400000 && i.naturalWidth > r.width * dpr * 1.4; })
      .map(i => { const r = i.getBoundingClientRect(); return [i, `${file(i.currentSrc)}: ${i.naturalWidth} × ${i.naturalHeight}, shown at ${Math.round(r.width)} × ${Math.round(r.height)}`]; }));
    say('lazyfirst', shown.filter(i => i.loading === 'lazy' && top(i) < vh * 0.8 && i.getBoundingClientRect().width * i.getBoundingClientRect().height > 40000).map(i => [i, file(i.currentSrc)]));
    say('offscreen', shown.filter(i => i.loading !== 'lazy' && top(i) > vh * 2.5 && i.naturalWidth * i.naturalHeight > 40000 && !/^data:/.test(i.currentSrc)).map(i => [i, file(i.currentSrc)]));
    say('nosize', shown.filter(i => { if (i.hasAttribute('width') && i.hasAttribute('height')) return false;
        const r = i.getBoundingClientRect(); if (r.width * r.height < 2500) return false;
        const s = getComputedStyle(i); if (s.aspectRatio && s.aspectRatio !== 'auto') return false;
        if (s.position === 'absolute' || s.position === 'fixed') return false;
        return !(i.style.height && i.style.height !== 'auto'); }).map(i => [i, file(i.currentSrc)]));
    const kb = n => n > 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.round(n / 1024) + ' KB';
    const video = l => l.initiatorType === 'video' || l.initiatorType === 'audio' || /\.(mp4|webm|m4s|ts|m3u8|mp3|m4a)(\?|$)/i.test(l.name);
    say('heavy', loads.filter(l => (l.encodedBodySize || 0) > 512000 && !video(l)).sort((a, b) => b.encodedBodySize - a.encodedBodySize).map(l => `${file(l.name)}: ${kb(l.encodedBodySize)}`));
    const wordy = l => /\.(js|mjs|css|json|svg|html?)(\?|$)/i.test(l.name) || l === nav;
    say('plain', [nav, ...loads].filter(l => l && wordy(l) && l.decodedBodySize > 20480 && l.encodedBodySize === l.decodedBodySize).map(l => `${file(l.name)}: ${kb(l.decodedBodySize)}`));
    flag('crowded', all.length > 1500, `${all.length.toLocaleString('en')} elements`);

    // --- accessibility
    say('alt', of('img, input[type=image], area[href]').filter(i => !i.hasAttribute('alt') && !(i.getAttribute('aria-label') || '').trim() && !i.getAttribute('aria-labelledby')
        && !(i.getAttribute('title') || '').trim() && !/^(presentation|none)$/.test(i.getAttribute('role') || '') && !silent(i) && (i.tagName === 'AREA' || seen(i))).map(i => [i, i.currentSrc || i.src ? file(i.currentSrc || i.src) : name(i)]));
    say('fields', of('input, select, textarea').filter(f => !/^(hidden|submit|button|reset|image)$/.test(f.type) && seen(f) && !silent(f)).filter(f => {
        if (f.labels && [...f.labels].some(l => l.textContent.trim())) return false;
        if ((f.getAttribute('placeholder') || '').trim() || (f.getAttribute('title') || '').trim() || (f.getAttribute('aria-label') || '').trim()) return false;
        const by = f.getAttribute('aria-labelledby'); return !(by && by.split(/\s+/).some(id => near(f).getElementById && near(f).getElementById(id))); })
      .map(f => [f, name(f) + (f.name ? ` (${clip(f.name, 30)})` : '')]));
    say('buttons', of('button, [role=button], input[type=submit], input[type=button]').filter(b => seen(b) && !silent(b) && !(b.tagName === 'INPUT' ? (b.value || b.type === 'submit' || named(b)) : named(b))));
    const links = of('a[href]').filter(seen);
    say('links', links.filter(a => !silent(a) && a.tabIndex >= 0 && !named(a)).map(a => [a, `${name(a)} to ${file(a.href)}`]));
    flag('lang', !(document.documentElement.getAttribute('lang') || document.documentElement.getAttribute('xml:lang') || '').trim());
    const port = document.querySelector('meta[name=viewport i]'), asks = port ? port.content.toLowerCase() : '';
    const most = /maximum-scale\s*=\s*([\d.]+)/.exec(asks);
    flag('zoom', /user-scalable\s*=\s*(no|0)/.test(asks) || (most && parseFloat(most[1]) < 2), clip(port && port.content));
    say('hidden', of('[aria-hidden="true"]').filter(h => !h.closest('[inert]')).map(h => [h, ...h.querySelectorAll('a[href], button, input:not([type=hidden]), select, textarea, [tabindex]')]
        .find(x => x.tabIndex >= 0 && !x.disabled && seen(x) && x.matches('a[href], button, input, select, textarea, [tabindex]'))).filter(Boolean));
    say('frames', of('iframe').filter(f => seen(f) && !silent(f) && f.getBoundingClientRect().width > 1 && !(f.title || '').trim() && !(f.getAttribute('aria-label') || '').trim()).map(f => [f, f.src ? file(f.src) : name(f)]));
    const heads = of('h1, h2, h3, h4, h5, h6').filter(h => seen(h) && !silent(h));
    say('headings', heads.filter((h, i) => i > 0 && +h.tagName[1] > +heads[i - 1].tagName[1] + 1).map(h => [h, `${h.tagName.toLowerCase()} \u201C${clip(h.textContent, 50)}\u201D`]));
    say('tabindex', of('[tabindex]').filter(e => e.tabIndex > 0 && seen(e)));
    flag('main', !of('main, [role=main]').length);

    // Text against what is behind it. Only where that is one plain colour:
    // over a picture or a gradient nothing is claimed.
    if (dusked) notes.push('Text contrast wasn\u2019t checked, because Moyur is darkening this page.');
    else {
      const rgb = c => { let m = /^rgba?\(([^)]+)\)/.exec(c), k = 1; if (!m) { m = /^color\(srgb ([^)]+)\)/.exec(c); k = 255; } if (!m) return null;
        const p = m[1].split(/[\s,/]+/).filter(Boolean).map(parseFloat); return p.length < 3 || p.some(isNaN) ? null : [p[0] * k, p[1] * k, p[2] * k, p.length > 3 ? p[3] : 1]; };
      const over = (a, b) => [0, 1, 2].map(i => a[i] * a[3] + b[i] * (1 - a[3])).concat(1);
      const light = c => { const [r, g, b] = c.map(v => { v /= 255; return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
      const dark = matchMedia('(prefers-color-scheme: dark)').matches && /dark/.test(getComputedStyle(document.documentElement).colorScheme || '');
      const behind = el => { const layers = []; let floats = false;
        for (let e = el; e; e = e.parentElement || (e.getRootNode().host || null)) { const s = getComputedStyle(e);
          if (s.backgroundImage !== 'none' || parseFloat(s.opacity) < 1 || (s.filter && s.filter !== 'none') || (s.mixBlendMode && s.mixBlendMode !== 'normal')) return null;
          const c = rgb(s.backgroundColor); if (!c) return null;
          if (c[3] > 0) layers.push(c); if (c[3] >= 1) return { color: layers.reduceRight((under, c) => under ? over(c, under) : c, null), from: e, floats };
          if (/absolute|fixed|sticky/.test(s.position)) floats = true; }
        if (dark) return null;
        return { color: layers.reduceRight((under, c) => over(c, under), [255, 255, 255, 1]), from: null, floats }; };
      const faint = []; let looks = 0;
      for (const el of all) { if (looks >= 4000) break;
        if (/^(SCRIPT|STYLE|NOSCRIPT|OPTION|TITLE)$/.test(el.tagName) || el instanceof SVGElement) continue;
        if (![...el.childNodes].some(n => n.nodeType === 3 && n.nodeValue.trim().length > 1)) continue;
        if (!seen(el) || silent(el) || el.disabled || el.closest('[disabled], [aria-disabled=true]')) continue;
        const r = el.getBoundingClientRect(); if (r.width < 4 || r.height < 4) continue;
        looks++;
        const s = getComputedStyle(el); if (s.webkitTextFillColor && s.webkitTextFillColor !== s.color) continue;
        if (s.backgroundClip === 'text' || s.webkitBackgroundClip === 'text' || (s.textShadow && s.textShadow !== 'none')) continue;
        const ink = rgb(s.color); if (!ink || ink[3] === 0) continue;
        const under = behind(el); if (!under) continue;
        const a = light(over(ink, under.color)), b = light(under.color), ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
        const size = parseFloat(s.fontSize), large = size >= 24 || (size >= 18.66 && parseInt(s.fontWeight) >= 700), need = large ? 3 : 4.5;
        if (ratio >= need - 0.05) continue;
        // Something else drawn between the two: a picture beside it in the
        // page and under it on the screen.
        const x = r.left + r.width / 2, y = r.top + r.height / 2;
        if (y > 0 && y < vh && x > 0 && x < innerWidth) {
          const stack = document.elementsFromPoint(x, y), mine = stack.indexOf(el);
          if (mine < 0) continue;
          let covered = false;
          for (const e of stack.slice(mine + 1)) { if (e === under.from) break; if (e.contains(el)) continue; const t = getComputedStyle(e);
            if (/^(IMG|VIDEO|CANVAS|PICTURE|IFRAME|SVG)$/i.test(e.tagName) || t.backgroundImage !== 'none' || (rgb(t.backgroundColor) || [0, 0, 0, 1])[3] > 0) { covered = true; break; } }
          if (covered) continue;
        } else if (under.floats) continue;
        faint.push([el, `\u201C${clip(el.textContent, 40)}\u201D: ${ratio.toFixed(1)} to 1, needs ${need}`]); }
      say('contrast', faint);
    }

    // --- good practice
    const local = /^(localhost|127\.|\[::1\]|.*\.(test|localhost)$)/.test(location.hostname);
    if (!local) flag('https', location.protocol !== 'https:');
    if (location.protocol === 'https:') say('mixed', [...new Set([...loads.map(l => l.name), ...of('img[src], script[src], iframe[src], link[rel=stylesheet][href], source[src], video[src], audio[src]').map(e => e.src || e.href)]
        .filter(u => /^http:/i.test(u || '')))].map(u => clip(u, 100)));
    say('broken', images.filter(i => i.complete && !i.naturalWidth && !vector(i) && seen(i)).map(i => [i, file(i.currentSrc || i.src)]));
    flag('doctype', document.compatMode !== 'CSS1Compat');
    flag('charset', !/utf-?8/i.test(document.characterSet), document.characterSet);
    say('stretched', shown.filter(i => { const r = i.getBoundingClientRect(), s = getComputedStyle(i);
        if (!i.naturalWidth || vector(i) || r.width < 24 || r.height < 24 || !/^(fill|)$/.test(s.objectFit)) return false;
        const w = i.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight), h = i.clientHeight - parseFloat(s.paddingTop) - parseFloat(s.paddingBottom);
        return w > 0 && h > 0 && Math.abs(w / h / (i.naturalWidth / i.naturalHeight) - 1) > 0.05 && Math.abs(w - h * i.naturalWidth / i.naturalHeight) > 3; }).map(i => [i, file(i.currentSrc)]));
    const ids = new Map(); for (const el of document.querySelectorAll('[id]')) if (el.id && !(el instanceof SVGElement)) ids.set(el.id, (ids.get(el.id) || []).concat(el));
    say('sameid', [...ids].filter(([, e]) => e.length > 1).map(([id, e]) => [e[1], `${clip(id, 50)}, ${e.length} times`]));
    say('oldtags', of('font, center, marquee, blink, big, strike, tt, frameset, applet, acronym'));

    // --- search
    flag('title', !document.title.trim());
    const robots = [...document.querySelectorAll('meta[name=robots i], meta[name=googlebot i]')].map(m => m.content).join(',');
    flag('noindex', /\b(noindex|none)\b/i.test(robots), clip(robots));
    if (nav && nav.responseStatus) flag('status', nav.responseStatus >= 400, String(nav.responseStatus));
    flag('description', !((document.querySelector('meta[name=description i]') || {}).content || '').trim());
    flag('viewport', !/width\s*=/.test(asks));
    flag('h1', !heads.some(h => h.tagName === 'H1') && !of('[role=heading][aria-level="1"]').length);
    const homes = [...new Set([...document.querySelectorAll('link[rel=canonical i]')].map(l => l.href))];
    looked.canonical = { count: homes.length > 1 ? homes.length : 0, spots: homes.length > 1 ? homes.slice(0, LIMIT).map(h => ({ text: clip(h, 100) })) : [] };
    say('vague', links.filter(a => /^(click here|here|read more|more|learn more|this|link|go|start|details|more info)$/i.test((a.getAttribute('aria-label') || a.innerText || '').trim().replace(/[.…»>→\s]+$/, ''))).map(a => [a, `\u201C${clip(a.innerText, 30)}\u201D to ${file(a.href)}`]));
    say('nohref', of('a').filter(a => seen(a) && (/^\s*javascript:/i.test(a.getAttribute('href') || '') || (!a.hasAttribute('href') && a.hasAttribute('onclick')))));
    const data = [...document.querySelectorAll('script[type="application/ld+json" i]')];
    if (data.length) say('data', data.map(s => { try { JSON.parse(s.textContent); return null; } catch (e) { return clip(e.message, 100); } }).filter(Boolean));
    try {
      const stop = new AbortController(), timer = setTimeout(() => stop.abort(), 4000);
      const reply = await fetch('/robots.txt', { credentials: 'omit', signal: stop.signal, cache: 'no-store' });
      const text = reply.ok && /text\/plain/i.test(reply.headers.get('content-type') || '') ? await reply.text() : '';
      clearTimeout(timer);
      // The group for every robot, or the one for Google when it has its own.
      const groups = []; let open = null, naming = false;
      for (const raw of text.slice(0, 500000).split(/\r?\n/)) { const m = /^\s*([\w-]+)\s*:\s*([^#]*)/.exec(raw); if (!m) continue;
        const key = m[1].toLowerCase(), value = m[2].trim();
        if (key === 'user-agent') { if (!naming) groups.push(open = { who: [], lines: [] }); open.who.push(value.toLowerCase()); naming = true; }
        else { naming = false; if (open && value && (key === 'allow' || key === 'disallow')) open.lines.push([key, value]); } }
      const own = groups.filter(g => g.who.includes('googlebot')), any = groups.filter(g => g.who.includes('*'));
      const here = location.pathname + location.search; let best = ['allow', ''];
      for (const g of own.length ? own : any) for (const [key, value] of g.lines) {
        const rule = new RegExp('^' + value.replace(/[.+?^{}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*').replace(/\$(?!$)/g, '\\$'));
        if (rule.test(here) && (value.length > best[1].length || (value.length === best[1].length && key === 'allow'))) best = [key, value]; }
      flag('robots', best[0] === 'disallow', `Disallow: ${clip(best[1])}`);
    } catch { notes.push('robots.txt couldn\u2019t be read, so it wasn\u2019t checked.'); }
    return { looked, times, notes, mark };
    """#
}

extension Browser {
    var checkShown: Bool { sidePanelShown && sidePanel == .check }

    /// Page Check beside the page, reading the page in front at once; again,
    /// and it goes.
    func togglePageCheck() {
        if checkShown { return closeSidePanel() }
        guard !isPopup else { return announce("Open this in a Moyur window to check it") }
        if case .page(_, _, let tab?) = sidePanel { SidePanelPages.shared.unbind(tab, in: self) }
        SidePanelPages.shared.drop(in: self)
        sidePanel = .check
        sidePanelShown = true
        pageCheck.run(on: active)
    }
}

// MARK: - the panel

struct PageCheckPanel: View {
    @ObservedObject var browser: Browser

    private var check: PageCheck { browser.pageCheck }
    /// The report is about another page than the one in front.
    private var elsewhere: Bool {
        guard let report = check.report else { return false }
        return report.tab != browser.active?.id || report.url != browser.active?.pageAddress
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Page Check").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Spacer(minLength: 0)
                Door(icon: "doc.on.doc", help: "Copy Report") {
                    guard let words = check.report?.words else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(words, forType: .string)
                    browser.announce("Report copied")
                }
                .disabled(check.report == nil)
                .opacity(check.report == nil ? 0.35 : 1)
                Door(icon: "arrow.clockwise", help: "Load the Page Again and Check") { check.run(on: browser.active, fresh: true) }
                Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
            }
            .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 8)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            if let report = check.report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        top(report)
                        ForEach(PageCheck.Area.allCases) { area in section(area, report) }
                        foot(report)
                    }
                    .padding(14)
                    .opacity(check.running ? 0.45 : 1)
                }
                .overlay(alignment: .top) { if check.running { ProgressView().controlSize(.small).padding(.top, 12) } }
            } else {
                VStack(spacing: 10) {
                    if check.running {
                        ProgressView().controlSize(.small)
                        Text("Checking this page\u{2026}").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    } else {
                        Text(check.trouble ?? "Speed, accessibility, good practice and search, checked on this Mac.")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                        Pill("Check This Page", filled: true) { check.run(on: browser.active) }
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.ground)
    }

    private func top(_ report: PageCheck.Report) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(report.host + (report.url.path().count > 1 ? report.url.path() : ""))
                .font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.middle)
                .help(report.url.absoluteString)
            if elsewhere {
                HStack(spacing: 8) {
                    Text("You\u{2019}re on another page now.").font(.system(size: 12)).foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    Pill("Check This One") { check.run(on: browser.active) }
                }
                .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
                .background(Palette.wash, in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(PageCheck.Area.allCases) { area in
                    Dial(score: report.score(area), title: area.title).frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder private func section(_ area: PageCheck.Area, _ report: PageCheck.Report) -> some View {
        let found = report.findings(in: area), fine = report.passed(in: area)
        VStack(alignment: .leading, spacing: 8) {
            Text(area.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                if area == .speed, !report.measures.isEmpty {
                    ForEach(report.measures) { measure in
                        HStack(spacing: 10) {
                            Mark(level: Mark.level(measure.score))
                            Text(measure.title).font(.system(size: 13)).foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            Text(measure.said).font(.system(size: 13).monospacedDigit()).foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 12).frame(height: 32)
                        .accessibilityElement(children: .combine)
                    }
                    if !found.isEmpty || !fine.isEmpty { line }
                }
                ForEach(Array(found.enumerated()), id: \.element.id) { index, finding in
                    if index > 0 { line }
                    row(finding)
                }
                if !fine.isEmpty {
                    if !found.isEmpty { line }
                    passed(area, fine)
                }
            }
            .background(Palette.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
        }
    }

    private var line: some View { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 34) }

    private func flip(_ id: String) {
        withAnimation(Motion.quick) { if check.open.contains(id) { check.open.remove(id) } else { check.open.insert(id) } }
    }

    private func row(_ finding: PageCheck.Finding) -> some View {
        let on = check.open.contains(finding.id)
        return VStack(alignment: .leading, spacing: 0) {
            Fold(on: on, act: { flip(finding.id) }) {
                Mark(level: finding.rule.weight >= 5 || (finding.rule.area == .speed && finding.rule.weight >= 3) ? .poor : .fair)
                Text(finding.rule.wrong).font(.system(size: 13)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if finding.count > 1 {
                    Text("\(finding.count)").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.muted)
                }
            }
            if on {
                VStack(alignment: .leading, spacing: 10) {
                    Text(finding.rule.why).font(.system(size: 12)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How to fix it").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(finding.rule.fix).font(.system(size: 12)).foregroundStyle(Palette.ink)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    if !finding.spots.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(finding.spots.enumerated()), id: \.offset) { _, spot in
                                HStack(spacing: 8) {
                                    Text(spot.text).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.muted)
                                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                                    Spacer(minLength: 0)
                                    if spot.node != nil, !elsewhere {
                                        Pill("Show") { check.show(spot, in: browser.active) }
                                            .accessibilityLabel("Show \(spot.text) on the page")
                                    }
                                }
                                .frame(minHeight: 24)
                            }
                            if finding.count > finding.spots.count {
                                Text("and \(finding.count - finding.spots.count) more").font(.system(size: 11)).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                .padding(.leading, 34).padding(.trailing, 12).padding(.bottom, 12)
                .transition(.opacity)
            }
        }
    }

    private func passed(_ area: PageCheck.Area, _ rules: [PageCheck.Rule]) -> some View {
        let id = "passed." + area.rawValue, on = check.open.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Fold(on: on, act: { flip(id) }) {
                Mark(level: .good)
                Text(rules.count == 1 ? "1 thing is right" : "\(rules.count) things are right").font(.system(size: 13)).foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
            }
            if on {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rules, id: \.id) { rule in
                        Text(rule.right).font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                }
                .padding(.leading, 34).padding(.trailing, 12).padding(.bottom, 12)
                .transition(.opacity)
            }
        }
    }

    private func foot(_ report: PageCheck.Report) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(report.notes, id: \.self) { Text($0) }
            Text("Checked on this Mac, on your connection, with ads blocked if they are. Compare a page with itself after a change rather than with another tool\u{2019}s score.")
        }
        .font(.system(size: 11)).foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A row that opens, all of it to press.
    private struct Fold<Words: View>: View {
        let on: Bool
        let act: () -> Void
        @ViewBuilder let words: Words
        @State private var hovering = false

        var body: some View {
            Button(action: act) {
                HStack(spacing: 10) {
                    words
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(on ? 90 : 0))
                }
                .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 34)
                .background(hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: Round.box, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityValue(on ? "open" : "closed")
        }
    }

    /// How it did, told by shape as well as colour.
    struct Mark: View {
        enum Level { case good, fair, poor }
        let level: Level
        static func level(_ score: Double) -> Level { score >= 0.9 ? .good : score >= 0.5 ? .fair : .poor }

        var body: some View {
            Image(systemName: level == .good ? "checkmark.circle.fill" : level == .fair ? "exclamationmark.circle.fill" : "xmark.octagon.fill")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Self.color(level)).frame(width: 14)
                .accessibilityLabel(level == .good ? "Good" : level == .fair ? "Could be better" : "Needs fixing")
        }
        static func color(_ level: Level) -> Color {
            switch level {
            case .good: return Palette.safe
            case .fair: return Palette.unsafe
            case .poor: return Color(nsColor: .systemRed)
            }
        }
    }

    private struct Dial: View {
        let score: Int?
        let title: String

        var body: some View {
            let level = score.map { Mark.level(Double($0) / 100) }
            VStack(spacing: 7) {
                ZStack {
                    Circle().stroke(Palette.hairline, lineWidth: 4)
                    if let score, let level {
                        Circle().trim(from: 0, to: Double(score) / 100)
                            .stroke(Mark.color(level), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Text(score.map(String.init) ?? "\u{2013}").font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(Palette.ink)
                }
                .frame(width: 52, height: 52)
                Text(title).font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(score.map { "\(title), \($0) out of 100" } ?? "\(title), not measured")
        }
    }
}
