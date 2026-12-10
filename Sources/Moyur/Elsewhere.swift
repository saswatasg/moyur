import AppKit

// Open in Chrome (Moyur 0.3.0): the way out for a site that won't work in
// Moyur — one built only for Chrome, or one that needs what WebKit doesn't
// have. The page in front, in Chrome, or in the first of Edge, Brave,
// Firefox and Safari that this Mac has; named after the one it is. In the
// File menu and the site card. Only the address goes; nothing of Moyur's.

enum Elsewhere {
    static let browsers = [
        ("com.google.Chrome", "Chrome"), ("com.microsoft.edgemac", "Edge"), ("com.brave.Browser", "Brave"),
        ("org.mozilla.firefox", "Firefox"), ("com.apple.Safari", "Safari"),
    ]

    /// The browser a page would open in, found once per launch.
    static let target: (app: URL, name: String)? = {
        for (id, name) in browsers {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return (app, name) }
        }
        return nil
    }()
}

extension Browser {
    /// A web page in front, and another browser to open it in.
    var canOpenElsewhere: Bool {
        guard !isPopup, Elsewhere.target != nil, let url = active?.pageAddress else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && active?.shy == false
    }

    var elsewhereTitle: String { L.t("elsewhere.open", Elsewhere.target?.name ?? "Chrome") }

    func openElsewhere() {
        guard canOpenElsewhere, let url = active?.pageAddress, let target = Elsewhere.target else { return }
        NSWorkspace.shared.open([url], withApplicationAt: target.app, configuration: NSWorkspace.OpenConfiguration())
    }
}
