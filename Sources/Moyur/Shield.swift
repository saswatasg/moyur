import CryptoKit
import WebKit

// The ad blocker. No shield icon going green — it is prepared at launch and
// then it is simply true that the page is lighter. The one number it gives
// is on a new tab: how many loads it stopped this week (Today.swift).
//
// A content rule list is enforced inside WebKit's networking, before a request
// is made and before a stylesheet is applied, so this costs nothing at run time
// in the way a JavaScript blocker does.

@MainActor
final class Shield: ObservableObject {
    static let shared = Shield()

    private let store: WKContentRuleListStore?

    convenience init() {
        self.init(store: WKContentRuleListStore.default())
    }

    init(store: WKContentRuleListStore?) {
        self.store = store
    }

    private(set) var list: WKContentRuleList?
    /// The community lists (ShieldLists), on beside `list` once compiled.
    private(set) var extra: [WKContentRuleList] = []
    private var waiting: [WKUserContentController] = []
    private var preparing = false

    // The list is prepared in the background at launch, and a page that
    // starts loading before it is ready makes its first requests without
    // it: `waiting` gives it the list a moment later, after the ad and
    // tracker requests have gone. The tab restored in front started loading
    // 50–150 ms before the list was ready. So the first loads wait for it,
    // at most a second, once per launch: after that nothing waits, even on
    // Try again in Settings.
    private var held: [() -> Void] = []
    private var settled = false

    /// Runs `load` now, or, while the list is being prepared, once it is
    /// ready, compiling it failed, or a second has passed.
    func whenReady(_ load: @escaping () -> Void) {
        guard !settled, preparing, enabled else { return load() }
        if held.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                MainActor.assumeIsolated { self?.release() }
            }
        }
        held.append(load)
    }

    private func release() {
        settled = true
        let loads = held
        held = []
        loads.forEach { $0() }
    }

    /// Set the one time compiling the list didn't work. The toggle in
    /// Settings can say "on" all it wants; nothing is actually blocked until
    /// this is nil, so it is the one thing worth telling a person about
    /// rather than failing the quiet way a missing ad is quiet.
    @Published private(set) var trouble: String?

    /// On unless somebody said otherwise. Every tab's controller is told when
    /// this changes, so it takes effect on the next request rather than the
    /// next launch.
    var enabled = true

    /// Sites it is off for, always — the ones it broke, or that asked for
    /// their ads. A checkout that never finishes, a video that never starts,
    /// a page that won't show until ads are allowed: switching off here, for
    /// this site, beats switching off everywhere and forgetting to switch
    /// back. Kept by site, not host (Moyur 0.3.0): example.com covers
    /// www.example.com and m.example.com, so a site's mobile pages and its
    /// checkout on another of its names come along. Settings › Privacy and security lists
    /// them, each with Remove.
    @Published private(set) var paused: Set<String> = Set(
        (Store.settings.stringArray(forKey: Shield.pausedKey) ?? []).map(Shield.site(of:))
    )

    /// Sites known to break with blocking on, where Moyur leaves it off by
    /// itself (the card says so): payment pages first. Bundled, and grown by
    /// the list feed (ShieldLists). A person can still turn it on for one of
    /// them, which `forced` remembers.
    @Published private(set) var breaks: Set<String> = Shield.knownBreaks
    @Published private(set) var forced: Set<String> = Set(
        Store.settings.stringArray(forKey: Shield.forcedKey) ?? []
    )

    nonisolated static let pausedKey = "shield.paused"
    nonisolated static let forcedKey = "shield.forced"

    /// Payment pages and gateways a blocker has no business on: their own
    /// scripts are the checkout. Sites, as `site(of:)` makes them.
    static let knownBreaks: Set<String> = [
        "razorpay.com", "paytm.com", "payu.in", "ccavenue.com", "billdesk.com",
        "cashfree.com", "phonepe.com", "juspay.in", "npci.org.in", "paypal.com",
        "stripe.com", "checkout.com", "adyen.com", "3dsecure.io",
    ]

    /// The site a host belongs to: example.com for www.example.com and
    /// m.example.com; bbc.co.uk stays bbc.co.uk (Vault.registrable).
    static func site(of host: String) -> String {
        Vault.registrable(host.lowercased())
    }

    /// Where the blocker stands on a site, for the card's sentence.
    enum State: Equatable {
        /// Blocking, as everywhere.
        case on
        /// Off for this tab until it leaves the site, or closes.
        case visit
        /// Off for the site, until it is removed from the list.
        case always
        /// Off by Moyur's own list of sites it breaks.
        case breaks
    }

    /// `visit` is the site a tab let ads through on for this visit, if any.
    func state(on host: String?, visit: String? = nil) -> State {
        guard let host, !host.isEmpty else { return .on }
        let site = Shield.site(of: host)
        if let visit, visit == site { return .visit }
        if paused.contains(site) { return .always }
        if breaks.contains(site), !forced.contains(site) { return .breaks }
        return .on
    }

    func isPaused(on host: String?, visit: String? = nil) -> Bool {
        state(on: host, visit: visit) != .on
    }

    /// Off (`off` true) or on again for the site `host` belongs to, always.
    /// On again for a site on the breaks list keeps it on there.
    func pause(_ host: String, _ off: Bool) {
        let site = Shield.site(of: host)
        if off {
            paused.insert(site)
            forced.remove(site)
        } else {
            paused.remove(site)
            if breaks.contains(site) { forced.insert(site) }
        }
        save()
    }

    /// Settings › Privacy and security's Remove: blocking again on `site`.
    func allow(_ site: String) {
        paused.remove(site)
        save()
    }

    /// The feed's sites that break, on top of the bundled ones.
    func learn(breaks more: Set<String>) {
        let before = breaks
        defer { if breaks != before { prepareLists(again: true) } }
        let all = Shield.knownBreaks.union(more.map(Shield.site(of:)))
        if all != breaks { breaks = all }
    }

    private func save() {
        Store.settings.set(paused.sorted(), forKey: Shield.pausedKey)
        Store.settings.set(forced.sorted(), forKey: Shield.forcedKey)
    }

    /// An enabled extension that blocks ads too, by name, for Settings'
    /// note: two blockers each break sites the other doesn't.
    static var otherBlocker: String? {
        guard #available(macOS 15.4, *) else { return nil }
        let blockers = ["ublock", "adguard", "adblock", "ghostery", "privacy badger", "1blocker", "wipr", "ad blocker", "adblocker"]
        return Extensions.shared.installed.first { item in
            item.enabled && blockers.contains { item.name.lowercased().contains($0) }
        }?.name
    }

    /// Before each page: the list goes on or off for the site this tab is
    /// heading to. A rule list is enforced from the moment it is added, so
    /// doing this at the navigation is what makes "off for this site" true
    /// for the whole page rather than for the second half of it.
    func tune(_ controller: WKUserContentController, for host: String?, visit: String? = nil, agent: Bool = false, sealed: Bool = false) {
        guard list != nil else { return }
        // An agent's tab: blocked whatever you set for your own, so it
        // loads only what it needs (AgentLoading).
        // The private window's pages the same, whatever is set for the site.
        set(controller, on: (agent && AgentLoading.on) || sealed || (enabled && !isPaused(on: host, visit: visit)))
    }

    /// Whether each page's controller has the list, as it was last given or
    /// taken: one heading to another page with Shield on, as before, is left
    /// as it is, rather than the list taken out and put back — sent to the
    /// page's process both ways — on every link followed.
    private let holding = NSMapTable<WKUserContentController, NSNumber>.weakToStrongObjects()

    private func set(_ controller: WKUserContentController, on: Bool, again: Bool = false) {
        guard let list else { return }
        if !again, holding.object(forKey: controller)?.boolValue == on { return }
        controller.remove(list)
        extra.forEach(controller.remove)
        if on {
            controller.add(list)
            extra.forEach(controller.add)
        }
        holding.setObject(NSNumber(value: on), forKey: controller)
    }

    /// What goes last in each community chunk, where its exceptions reach
    /// the chunk's rules (an exception reaches only its own list): requests
    /// to the payment pages Shield leaves alone, from any page, so a
    /// checkout's frame and its scripts load; and YouTube's blocker test
    /// (YouTubeAds), which EasyList blocks.
    var tail: [[String: Any]] {
        breaks.sorted().map { site in
            ["trigger": ["url-filter": Shield.networkFilter(for: site)], "action": ["type": "ignore-previous-rules"]]
        } + YouTubeAds.rules.filter { ($0["action"] as? [String: String])?["type"] == "ignore-previous-rules" }
    }

    /// The community lists, compiled after Shield's own (which is what the
    /// first pages wait for), then put on every page that has Shield on.
    /// Again when what goes last changes.
    private var listsAsked = false
    private func prepareLists(again: Bool = false) {
        guard let store, list != nil, again || !listsAsked else { return }
        listsAsked = true
        ShieldLists.shared.prepare(store: store, tail: tail) { [weak self] lists in
            self?.use(extra: lists)
        }
    }

    private func use(extra lists: [WKContentRuleList]) {
        let old = extra
        extra = lists
        for case let controller as WKUserContentController in holding.keyEnumerator().allObjects
        where holding.object(forKey: controller)?.boolValue == true {
            old.forEach(controller.remove)
            lists.forEach(controller.add)
        }
    }

    /// Third parties whose only job is to watch or to sell. First-party
    /// requests are untouched: a site's own scripts are the site.
    private static let unwanted = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "googletagservices.com", "google-analytics.com", "googletagmanager.com",
        "adservice.google.com", "amazon-adsystem.com", "adnxs.com", "adsrvr.org",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com",
        "rubiconproject.com", "pubmatic.com", "openx.net", "casalemedia.com",
        "smartadserver.com", "sharethrough.com", "indexww.com", "bidswitch.net",
        "33across.com", "teads.tv", "moatads.com", "adroll.com",
        "scorecardresearch.com", "quantserve.com", "chartbeat.com",
        "hotjar.com", "mouseflow.com", "fullstory.com", "clarity.ms",
        "mixpanel.com", "amplitude.com", "segment.com", "segment.io",
        "branch.io", "appsflyer.com", "adjust.com", "analytics.tiktok.com",
        "connect.facebook.net", "ads-twitter.com", "analytics.twitter.com",
        // Playwire's ad stack and the scripts that come with it to bring ads
        // back past a blocker, or to see one (albumoftheyear.org): each a
        // whole-domain block in EasyList, as the beacon is in EasyPrivacy.
        "intergient.com", "btloader.com", "ad-delivery.net", "mentorsticks.com",
        "dns-finder.com", "confiant-integrations.net", "cloudflareinsights.com",
    ]

    /// The few slots that are reliably an advertisement and nothing else. Kept
    /// deliberately short — a generous cosmetic list is how a blocker starts
    /// eating the page it was meant to clean.
    ///
    /// The second half are the boxes a site keeps open for the ad while it
    /// loads: with the ad blocked they stay, empty, a banner's height of
    /// nothing (#159). Each is a whole class name from EasyList's generic
    /// hiding list, matched as a whole word: an element whose class is
    /// `ad-slot` goes, one whose class merely contains "ad" stays.
    private static let slots = [
        ".adsbygoogle", "ins.adsbygoogle", "[id^=\"google_ads_\"]",
        "[id^=\"div-gpt-ad\"]", "[id^=\"taboola-\"]", "#taboola-below-article",
        "iframe[src*=\"doubleclick.net\"]", "iframe[src*=\"googlesyndication\"]",
        "iframe[src*=\"amazon-adsystem\"]",
        ".ad-slot", ".ad-slot-container", ".top-banner-ad-container",
        ".ad-leaderboard", ".ad-billboard", ".ad-giga", ".ad-mpu", ".ad-mrec",
        ".ad-unit", ".adunit", ".adslot", ".dfp-ad", ".gpt-ad", ".w_ad",
    ]

    /// Slots with names too plain, or too much a site's own, to hide
    /// everywhere — AS and El País call theirs just `.ad` — hidden only on
    /// the sites EasyList's own site rules hide them on.
    private static let slotsBySite: [(sites: [String], selector: String)] = [
        (["*as.com", "*elpais.com"], ".ad"),
        (["*theguardian.com"], ".top-fronts-banner-ad-container"),
        (["*independent.co.uk", "*the-independent.com"], "#billboard-wrapper"),
        (["*cnn.com"], ".ad-slot-header__wrapper"),
        (["*albumoftheyear.org"], ".headerAd, .homePageAdSquare"),
    ]

    /// Reddit's own promoted posts: custom elements the page puts straight
    /// in its light DOM (the feed, a post's comments, the sidebar), so a
    /// plain hiding rule reaches them. Only reddit.com; a normal post is a
    /// `shreddit-post`, never one of these. Test runs can add a local
    /// stand-in for Reddit (`test.redditHosts`).
    private static let reddit = [
        "shreddit-ad-post", "shreddit-comments-page-ad", "shreddit-sidebar-ad",
        "shreddit-dynamic-ad-link", "comment-tree-ad", ".promotedlink",
    ]

    static var redditSites: [String] {
        let extra = Store.testing ? (Store.settings.stringArray(forKey: "test.redditHosts") ?? []) : []
        return ["*reddit.com"] + extra.map { "*" + $0 }
    }

    static func networkFilter(for domain: String) -> String {
        let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
        // WebKit's canonical HTTP URLs end the host with a port or a slash.
        return "^https?://([^/]+\\.)?\(escaped)[:/]"
    }

    func compile() {
        guard list == nil, !preparing else { return }
        trouble = nil
        var rules: [[String: Any]] = Shield.unwanted.map { domain in
            return [
                "trigger": [
                    "url-filter": Shield.networkFilter(for: domain),
                    "load-type": ["third-party"],
                ],
                "action": ["type": "block"],
            ]
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": ["type": "css-display-none", "selector": Shield.slots.joined(separator: ", ")],
        ])
        // YouTube's ad reports and ad paths (see YouTubeAds.swift).
        rules += YouTubeAds.rules
        rules += Shield.slotsBySite.map { entry in
            [
                "trigger": ["url-filter": ".*", "if-domain": entry.sites],
                "action": ["type": "css-display-none", "selector": entry.selector],
            ]
        }

        rules.append([
            "trigger": ["url-filter": ".*", "if-domain": Shield.redditSites],
            "action": ["type": "css-display-none", "selector": Shield.reddit.joined(separator: ", ")],
        ])

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else {
            trouble = "Couldn't build the block list"
            return
        }

        guard let store else {
            trouble = "WebKit has nowhere to compile it"
            return
        }
        // Dictionary order isn't stable between launches; the sorted JSON is
        // both the rules WebKit sees and the identity of their compiled form.
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let identifier = "moyur-shield-" + hash
        preparing = true
        store.lookUpContentRuleList(forIdentifier: identifier) { [weak self] found, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let found {
                    self.ready(found, store: store, identifier: identifier)
                } else {
                    store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { [weak self] compiled, error in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            guard let compiled else {
                                self.preparing = false
                                self.trouble = error?.localizedDescription ?? "Compiling the block list failed"
                                self.release()
                                return
                            }
                            self.ready(compiled, store: store, identifier: identifier)
                        }
                    }
                }
            }
        }
    }

    private var feedStarted = false

    private func ready(_ compiled: WKContentRuleList, store: WKContentRuleListStore, identifier: String) {
        preparing = false
        list = compiled
        // Tabs that opened while this was still preparing get it now.
        if enabled { waiting.forEach { set($0, on: true, again: true) } }
        waiting = []
        release()
        prepareLists()
        if !feedStarted {
            feedStarted = true
            ShieldFeedReader.shared.start()
        }
        // Leave other users of WebKit's store alone, including extensions.
        store.getAvailableContentRuleListIdentifiers { identifiers in
            for old in identifiers ?? [] where old != identifier && (old == "moyur-shield" || old.hasPrefix("moyur-shield-")) {
                store.removeContentRuleList(forIdentifier: old) { _ in }
            }
        }
    }

    /// Every tab asks for it; whoever asks before it is ready is remembered.
    func protect(_ controller: WKUserContentController) {
        if list != nil {
            if enabled { set(controller, on: true, again: true) }
        } else {
            waiting.append(controller)
        }
    }

    /// Switched on or off for every page that is already open.
    func apply(to controllers: [WKUserContentController]) {
        guard list != nil else { return }
        for controller in controllers { set(controller, on: enabled, again: true) }
    }
}
