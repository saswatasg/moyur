import WebKit

// What an agent's tab loads (spec: speed, agent-tab loading policy): only
// what reading and pressing need. Images, web fonts, video and sound, and
// frames from other sites — but those that pay, sign in, check for a
// person or show a map — are never fetched; ads and trackers are blocked
// as Shield blocks them, whatever Shield is set to for your own tabs. The
// tab's timers run as in a tab in front, and nothing plays by itself.
// Your own tabs are untouched.
//
// Images come back for a screenshot, or when the agent opens a page with
// images: true. Settings › AI and agents › Load only what agents need turns it
// all off.

enum AgentLoading {
    static let key = "agentLight"
    /// On unless turned off in Settings › AI and agents.
    static var on: Bool { Store.settings.object(forKey: key) as? Bool ?? true }

    /// Frames from other sites that still load: payments, sign-ins, checks
    /// for a person, maps.
    static let frameSites = [
        // payments
        "stripe.com", "stripe.network", "paypal.com", "paypalobjects.com", "braintreegateway.com", "adyen.com",
        "checkout.com", "squareup.com", "razorpay.com", "paytm.com", "phonepe.com", "cashfree.com", "payu.in",
        "ccavenue.com", "billdesk.com", "juspay.in", "klarna.com", "affirm.com", "pay.google.com", "apple.com",
        // sign-ins
        "accounts.google.com", "appleid.apple.com", "login.microsoftonline.com", "login.live.com", "facebook.com",
        "github.com", "okta.com", "auth0.com",
        // checks for a person
        "recaptcha.net", "gstatic.com", "hcaptcha.com", "challenges.cloudflare.com", "arkoselabs.com", "funcaptcha.com",
        // maps
        "maps.google.com", "maps.googleapis.com", "openstreetmap.org", "mapbox.com", "bing.com",
    ]

    /// Images, apart: given back for a screenshot.
    static var imageRules: [[String: Any]] {
        [["trigger": ["url-filter": ".*", "resource-type": ["image"]], "action": ["type": "block"]]]
    }

    /// Fonts, media, and other sites' frames but those above.
    static var lightRules: [[String: Any]] {
        [
            ["trigger": ["url-filter": ".*", "resource-type": ["font", "media"]], "action": ["type": "block"]],
            ["trigger": ["url-filter": ".*", "resource-type": ["document"], "load-type": ["third-party"]], "action": ["type": "block"]],
        ] + frameSites.map { site in
            ["trigger": ["url-filter": "^[a-z]+://([^/]*\\.)?" + NSRegularExpression.escapedPattern(for: site) + "[:/]",
                         "resource-type": ["document"]],
             "action": ["type": "ignore-previous-rules"]]
        }
    }

    @MainActor private static var lists: (light: WKContentRuleList, images: WKContentRuleList)?
    @MainActor private static var waiting: [() -> Void] = []
    /// The controllers whose images are held back.
    @MainActor private static let holding = NSHashTable<WKUserContentController>.weakObjects()

    /// Compiled once, kept in WebKit's own store between launches.
    @MainActor static func ready(_ then: @escaping () -> Void) {
        if lists != nil { return then() }
        waiting.append(then)
        guard waiting.count == 1, let store = WKContentRuleListStore.default() else {
            if WKContentRuleListStore.default() == nil { flush() }
            return
        }
        func encoded(_ rules: [[String: Any]]) -> String {
            (try? JSONSerialization.data(withJSONObject: rules)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        }
        // Named for their rules, the same from launch to launch, so only a
        // change compiles afresh.
        let light = encoded(lightRules), images = encoded(imageRules)
        let lightID = "moyur.agent.light.\(stable(light))"
        let imagesID = "moyur.agent.images.\(stable(images))"
        store.compileContentRuleList(forIdentifier: lightID, encodedContentRuleList: light) { lightList, _ in
            store.compileContentRuleList(forIdentifier: imagesID, encodedContentRuleList: images) { imageList, _ in
                MainActor.assumeIsolated {
                    if let lightList, let imageList { lists = (lightList, imageList) }
                    flush()
                }
            }
        }
    }

    /// FNV-1a: a name for the rules that a launch doesn't change, as
    /// Swift's own hashes do.
    static func stable(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 36)
    }

    @MainActor private static func flush() {
        let now = waiting
        waiting = []
        now.forEach { $0() }
    }

    /// An agent's new tab's configuration, before its first request: the
    /// lists on (when Settings says so), timers as in front, nothing playing
    /// by itself. Then `then`.
    @MainActor static func prepare(_ config: WKWebViewConfiguration, images: Bool, _ then: @escaping () -> Void) {
        config.preferences.inactiveSchedulingPolicy = .none
        config.mediaTypesRequiringUserActionForPlayback = .all
        guard on else { return then() }
        ready {
            if let lists {
                config.userContentController.add(lists.light)
                if !images {
                    config.userContentController.add(lists.images)
                    holding.add(config.userContentController)
                }
            }
            then()
        }
    }

    @MainActor static func holdsImages(_ web: WKWebView) -> Bool {
        holding.contains(web.configuration.userContentController)
    }

    /// Images back, for good, in this tab: the list off, and every image the
    /// page has asked for again; then `then`, once they're in or a second
    /// and a half has gone.
    @MainActor static func showImages(_ web: WKWebView, _ then: @escaping () -> Void) {
        guard let lists, holdsImages(web) else { return then() }
        web.configuration.userContentController.remove(lists.images)
        holding.remove(web.configuration.userContentController)
        let again = """
            const all = Array.from(document.images);
            for (const img of all) {
              const src = img.currentSrc || img.src;
              if (src) { img.removeAttribute('loading'); img.src = ''; img.src = src; }
            }
            await Promise.race([
              Promise.all(all.map(img => img.complete ? null : new Promise(done => {
                img.addEventListener('load', done, { once: true });
                img.addEventListener('error', done, { once: true });
              }))),
              new Promise(done => setTimeout(done, 1500)),
            ]);
            return all.length;
            """
        web.callAsyncJavaScript(again, arguments: [:], in: nil, in: Web.world) { _ in then() }
    }
}
