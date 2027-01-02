import SwiftUI
import WebKit

// A site known to steal passwords or to put harmful software on a Mac: the
// page isn't loaded, and Moyur's own warning is there instead, in both
// layouts, split or not.
//
// The knowing is WebKit's: the same list Safari warns from, asked by Apple's
// own code on this Mac. WebKit would lay a warning of its own over the page
// while the page went on loading under it. Here the load is stopped as the
// warning comes up. WebKit looks a site up while it asks for the page, so a
// site that answers first may be in already: then its process is ended, and
// nothing of it goes on running behind the warning.
//
// Settings › Privacy and security › Tracking protection › Warn about
// dangerous sites; on unless turned off.

@MainActor
enum DangerousSites {
    nonisolated static let key = "privacy.dangerous"
    /// Whether to warn. Read as a page's view is made and as one is let through.
    nonisolated static var on: Bool {
        get { Store.settings.object(forKey: key) as? Bool ?? true }
        set { newValue ? Store.settings.removeObject(forKey: key) : Store.settings.set(false, forKey: key) }
    }

    /// What a tab's `failure` says for one (see Trouble).
    nonisolated static let failure = "This site is dangerous\nIt has been reported for tricking people out of passwords and money, or for putting harmful software on their computers. Moyur stopped it."

    /// The page's red, which its tab takes too (JoinedTab.swift).
    nonisolated static let ground = NSColor(srgbRed: 0.61, green: 0.13, blue: 0.14, alpha: 1)

    /// The sites opened anyway, until Moyur quits.
    private static var allowed: Set<String> = []

    nonisolated static func apply(to preferences: WKPreferences) {
        preferences.isFraudulentWebsiteWarningEnabled = on
    }

    /// WebKit's warning is up over `webView`: the load stopped, and Moyur's
    /// page in its place.
    static func warned(_ webView: WKWebView, in tab: Tab) {
        let url = webView.url
        webView.stopLoading()
        if let host = url?.host()?.lowercased(), allowed.contains(host), let url { return pass(url, in: tab) }
        let arrived = url != nil && webView.backForwardList.currentItem?.url == url
        tab.stoppedAtDanger(url, arrived: arrived)
        if arrived { end(webView) }
    }

    private static func end(_ webView: WKWebView) {
        // The first settles at once; the other is told of it a moment later.
        for name in ["_killWebContentProcessAndResetState", "_killWebContentProcess"] {
            let end = Selector((name))
            if webView.responds(to: end) { webView.perform(end); return }
        }
    }

    /// A page is in. True for the very one just warned about, already too far
    /// along for the stop: it is ended, and the warning stays. Anything else
    /// that comes in is you having gone on.
    static func arrivedLate(_ webView: WKWebView, in tab: Tab) -> Bool {
        guard tab.failure == failure, let url = webView.url, url.host() == tab.failedAt?.host() else { return false }
        tab.stoppedAtDanger(url, arrived: true)
        end(webView)
        return true
    }

    /// Open Anyway: this site, until Moyur quits.
    static func openAnyway(_ tab: Tab) {
        guard let url = tab.failedAt ?? tab.address, let host = url.host()?.lowercased() else { return }
        allowed.insert(host)
        tab.failure = nil
        pass(url, in: tab)
    }

    private static func pass(_ url: URL, in tab: Tab) {
        // Off for this one load: `settled` puts it back once the page is in,
        // so whatever it leads to is looked up as ever.
        tab.built?.configuration.preferences.isFraudulentWebsiteWarningEnabled = false
        tab.go(to: url)
    }

    /// The page came, or didn't.
    static func settled(_ webView: WKWebView) {
        let preferences = webView.configuration.preferences
        if preferences.isFraudulentWebsiteWarningEnabled != on { preferences.isFraudulentWebsiteWarningEnabled = on }
    }

    /// Back to the page before, still there under WebKit's warning, or the
    /// tab closed where there was none.
    static func leave(_ tab: Tab, in browser: Browser?) {
        if let view = tab.built, view.responds(to: Selector(("_safeBrowsingWarning"))) {
            (view.value(forKey: "_safeBrowsingWarning") as? NSView)?.removeFromSuperview()
        }
        if tab.canLeaveDanger { tab.back() } else { browser?.close(tab) }
    }
}

/// The page itself.
struct DangerPage: View {
    let host: String?
    let hasBack: Bool
    let leave: () -> Void
    let anyway: () -> Void
    @State private var more = false

    var body: some View {
        let words = DangerousSites.failure.split(separator: "\n", maxSplits: 1).map(String.init)
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.system(size: 30))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(words[0]).font(.system(size: 22, weight: .semibold))
                if let host { Text(host).font(.system(size: 13, weight: .medium)).opacity(0.85).textSelection(.enabled) }
            }
            Text(words[1])
                .font(.system(size: 13)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                key(hasBack ? "Go Back" : "Close Tab", filled: true, act: leave)
                    .keyboardShortcut(.defaultAction)
                key(more ? "Less" : "More", filled: false) { more.toggle() }
            }
            .padding(.top, 2)
            if more {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The warning comes from the same list Safari uses. If you run this site, or are sure it was reported by mistake, you can open it until you quit Moyur. Don\u{2019}t type a password or a card number there.")
                        .font(.system(size: 12)).lineSpacing(2).opacity(0.9)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Anyway", action: anyway)
                        .buttonStyle(.plain).font(.system(size: 12)).underline()
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 440, alignment: .leading)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: DangerousSites.ground))
        .animation(Motion.quick, value: more)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words[0])
    }

    private func key(_ title: String, filled: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.system(size: 13, weight: .medium))
                .frame(minWidth: 76)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(filled ? Color(red: 0.55, green: 0.07, blue: 0.09) : .white)
                .background(Color.white.opacity(filled ? 1 : 0.16), in: RoundedRectangle(cornerRadius: Round.button, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
