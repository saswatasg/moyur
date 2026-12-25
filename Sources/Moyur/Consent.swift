import WebKit

// Cookie banners, answered (Moyur 0.3.0): where a site's banner is one of
// the consent tools DuckDuckGo's autoconsent knows (OneTrust, Didomi,
// Quantcast, Sourcepoint, TrustArc and some two thousand more), Moyur
// presses its way to "only necessary cookies" for you; where there is no
// such way, the banner is hidden. A banner it doesn't know is left as the
// site drew it. Moyur never says yes for you.
//
// Settings › Privacy and security has the one switch. Each site where it answered is
// written in Hidden on This Site…, with the way to leave that site's
// banners to you.
//
// autoconsent (github.com/duckduckgo/autoconsent) is MPL-2.0: its library
// and rules ship as they are published, unchanged, in
// Contents/Resources/Autoconsent with its licence, and Moyur's own few
// lines here start it. It runs in the page, as the consent tools do, so it
// can ask them what they need; it sends nothing anywhere and reports to
// Moyur only which tool it answered.

enum CookieBanners {
    static let skipKey = "consent.skip"
    /// Settings › Privacy and security's switch (Preferences.answersCookieBanners).
    nonisolated(unsafe) static var on = true

    /// Where its files are: inside the app, or a test's folder.
    nonisolated(unsafe) static var folder: URL? = Bundle.main.resourceURL?.appendingPathComponent("Autoconsent", isDirectory: true)

    /// The whole script, made once.
    static let source: String? = {
        guard let folder,
              let library = try? String(contentsOf: folder.appendingPathComponent("autoconsent.cjs.js"), encoding: .utf8),
              let rules = try? String(contentsOf: folder.appendingPathComponent("compact-rules.json"), encoding: .utf8),
              // The rules as a string for JSON.parse rather than as an
              // object written out in the script: some 700 KB, read in
              // every frame, about half the time that way (JavaScriptCore,
              // 5 Dec 2026: 5 ms against 10).
              let quoted = (try? JSONSerialization.data(withJSONObject: rules, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
                .flatMap({ String(data: $0, encoding: .utf8) })
        else { return nil }
        return """
        (function () {
          'use strict';
          if (!/^https?:$/.test(location.protocol)) return;
          var module = { exports: {} }, exports = module.exports;
        \(library)
          var lib = module.exports, AutoConsent = lib.default;
          var rules = { autoconsent: [], compact: lib.filterCompactRules(JSON.parse(\(quoted)), { url: location.href, mainFrame: window.top === window }) };
          var tell = function (m) {
            try { window.webkit.messageHandlers.\(ConsentRelay.name).postMessage(m); } catch (e) {}
          };
          // Made without its settings, then given them the way an
          // extension answers its "init": handed to the constructor, they
          // start the prehide before it is ready to (autoconsent 18.19.0).
          var consent = new AutoConsent(function (message) {
            if (message.type === 'optOutResult' || message.type === 'autoconsentDone') {
              tell({ type: message.type, cmp: String(message.cmp || ''), result: !!message.result, top: window.top === window });
            }
            return Promise.resolve();
          }, null, rules);
          consent.receiveMessageCallback({ type: 'initResp', config: {
            enabled: true, autoAction: 'optOut', isMainWorld: true, enablePrehide: true, enableCosmeticRules: true,
            enableHeuristicDetection: false, detectRetries: 20, logs: { lifecycle: false, rulesteps: false, detectionsteps: false, evals: false, errors: false, messages: false, waits: false }
          } });
        })();
        """
    }()

    static var skipped: Set<String> { Set(Store.settings.stringArray(forKey: skipKey) ?? []) }

    /// For the next document of a tab on `host`: none with the setting off,
    /// on a site where they're left to you, or in an app built without it.
    /// An agent's tab always has them: its banners are answered "only
    /// necessary" whatever the switch, and on every site, since the sites
    /// left to you are yours to answer, not an agent's (spec: agent tabs).
    @MainActor static func scripts(for host: String?, on: Bool, agent: Bool = false) -> [WKUserScript] {
        guard on || agent, let source, let host, agent || !skipped.contains(Shield.site(of: host)) else { return [] }
        return [WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)]
    }

    /// Hidden on This Site…'s choice: answered for you here, or left to you.
    static func leave(_ site: String, toYou: Bool) {
        var all = skipped
        if toYou { all.insert(site) } else { all.remove(site) }
        Store.settings.set(all.sorted(), forKey: skipKey)
    }
}

/// What the script says it answered, to the tab it is in.
@MainActor
final class ConsentRelay: NSObject, WKScriptMessageHandler {
    static let name = "moyurConsent"
    weak var tab: Tab?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let tab,
              let cmp = body["cmp"] as? String, !cmp.isEmpty, cmp.count < 80
        else { return }
        let type = body["type"] as? String
        let result = body["result"] as? Bool ?? false
        if type == "optOutResult" || (type == "autoconsentDone" && tab.consent == nil) {
            tab.consent = Tab.ConsentAnswer(tool: cmp, refused: result || type == "autoconsentDone")
        }
    }
}
