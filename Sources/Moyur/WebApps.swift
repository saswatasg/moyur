import AppKit

// Add to Dock… (Moyur 1.4), as Safari's web apps and Chrome's installed
// sites: a site as an app of its own, in ~/Applications/Moyur Apps, with the
// site's icon, to keep in the Dock and find in Spotlight and Launchpad.
//
// The app is a launcher and nothing more: a few lines of shell that hand
// Moyur a moyur-app: address. Moyur opens the site in a window of its own,
// with no tabs around it, signed in as it is in Moyur — one set of
// sign-ins, not a second store per app. Opened again, the app's window comes
// forward rather than a second one. Nothing is fetched and nothing is
// installed anywhere but that folder; removing the app is putting it in the
// Bin.

@MainActor
enum WebApps {
    /// The scheme the launchers speak (build.sh declares it).
    nonisolated static let scheme = "moyur-app"
    /// The key in a launcher's Info.plist that says it is one of Moyur's,
    /// and the site it opens.
    nonisolated static let siteKey = "MoyurWebAppURL"

    nonisolated static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("Moyur Apps", isDirectory: true)
    }

    /// Windows open for a web app, by its site, so opening the app again
    /// brings its window forward.
    private static var windows: [String: WeakBrowser] = [:]
    private final class WeakBrowser { weak var browser: Browser?; init(_ b: Browser) { browser = b } }

    // MARK: - making one

    /// File › Add to Dock…: asks for a name, makes the app, shows it in the
    /// Finder. Nothing for a private tab or one of Moyur's own pages.
    static func add(_ tab: Tab, in browser: Browser) {
        guard !tab.shy, let url = tab.pending ?? tab.address, ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { browser.announce("Only a website can go in the Dock"); return }
        let suggested = name(for: tab, url: url)
        let alert = NSAlert()
        alert.messageText = "Add to Dock"
        alert.informativeText = "\(url.host ?? url.absoluteString) as an app of its own, in Applications › Moyur Apps. It opens in its own window, signed in as it is in Moyur."
        let field = NSTextField(string: suggested)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let chosen = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let app = try make(name: chosen.isEmpty ? suggested : chosen, url: url, icon: tab.icon)
            NSWorkspace.shared.activateFileViewerSelecting([app])
            browser.announce("Added \(app.deletingPathExtension().lastPathComponent) — drag it from the Finder to the Dock to keep it there")
        } catch {
            browser.announce("Couldn't make the app: \(error.localizedDescription)")
        }
    }

    /// The tab's name, or its title cut at the first " - " or " | ", or the site.
    static func name(for tab: Tab, url: URL) -> String {
        if let named = tab.name, !named.isEmpty { return named }
        let title = tab.title.components(separatedBy: CharacterSet(charactersIn: "|–—"))
            .first?.components(separatedBy: " - ").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        if !title.isEmpty, title.count <= 30 { return title }
        let host = (url.host ?? "Web App").replacingOccurrences(of: "www.", with: "")
        return Browser.groupName(forSite: host)
    }

    /// A name the Finder takes: no slashes or colons, not hidden, not empty.
    nonisolated static func fileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return cleaned.isEmpty ? "Web App" : String(cleaned.prefix(60))
    }

    /// The launcher's address for a site.
    nonisolated static func address(for url: URL) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "open"
        parts.queryItems = [URLQueryItem(name: "u", value: url.absoluteString)]
        return parts.url
    }

    /// The site a launcher's address names, if it is one.
    nonisolated static func site(from address: URL) -> URL? {
        guard address.scheme?.lowercased() == scheme,
              let value = URLComponents(url: address, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "u" })?.value,
              let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { return nil }
        return url
    }

    /// The app itself, at `in`/Name.app: an earlier one of Moyur's with
    /// the same name goes to the Bin first; anything else of that name is
    /// left alone and the new one numbered.
    @discardableResult
    static func make(name: String, url: URL, icon: NSImage?, in folder: URL = WebApps.folder) throws -> URL {
        UsageReports.note("webApp")
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = fileName(name)
        var app = folder.appendingPathComponent(base + ".app", isDirectory: true)
        var number = 2
        while files.fileExists(atPath: app.path) {
            if isOurs(app) {
                try files.trashItem(at: app, resultingItemURL: nil)
                break
            }
            app = folder.appendingPathComponent("\(base) \(number).app", isDirectory: true)
            number += 1
        }
        guard let address = address(for: url) else { throw CocoaError(.fileWriteUnknown) }
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try files.createDirectory(at: macOS, withIntermediateDirectories: true)
        let moyur = Bundle.main.bundleIdentifier ?? "com.pavo.browser"
        let script = "#!/bin/sh\n# Made by Moyur's Add to Dock: opens \(shellComment(url.absoluteString)) in Moyur.\n"
            + "exec /usr/bin/open -b '\(moyur)' '\(address.absoluteString.replacingOccurrences(of: "'", with: "%27"))'\n"
        let launcher = macOS.appendingPathComponent("launch")
        try Data(script.utf8).write(to: launcher)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        let info: [String: Any] = [
            "CFBundleDevelopmentRegion": "en",
            "CFBundleExecutable": "launch",
            "CFBundleIdentifier": "\(moyur).webapp.\(stableID(url.absoluteString))",
            "CFBundleName": base,
            "CFBundleDisplayName": name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "14.0",
            "NSHighResolutionCapable": true,
            siteKey: url.absoluteString,
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        NSWorkspace.shared.setIcon(tile(icon, name: name), forFile: app.path, options: [])
        // Ad hoc, so the Mac sees a whole bundle; made here, it carries no
        // quarantine, and runs without one.
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", app.path]
        sign.standardOutput = FileHandle.nullDevice
        sign.standardError = FileHandle.nullDevice
        try? sign.run()
        sign.waitUntilExit()
        LSRegisterURL(app as CFURL, true)
        return app
    }

    nonisolated static func isOurs(_ app: URL) -> Bool {
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return plist[siteKey] != nil
    }

    private nonisolated static func shellComment(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }

    /// FNV-1a of the address, in hex: the same site, the same identifier.
    nonisolated static func stableID(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    /// The Dock's tile: the site's icon on a white rounded square, or its
    /// first letter when it has none.
    static func tile(_ icon: NSImage?, name: String) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        return NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 50, dy: 50)
            let square = NSBezierPath(cgPath: AppleCorner.rounded(inset, radius: 92))
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
            shadow.shadowOffset = NSSize(width: 0, height: -8)
            shadow.shadowBlurRadius = 18
            shadow.set()
            NSColor.white.setFill()
            square.fill()
            NSGraphicsContext.restoreGraphicsState()
            if let icon {
                icon.draw(in: inset.insetBy(dx: 84, dy: 84), from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                let letter = String(name.prefix(1)).uppercased() as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 220, weight: .semibold),
                    .foregroundColor: NSColor(calibratedWhite: 0.25, alpha: 1),
                ]
                let drawn = letter.size(withAttributes: attributes)
                letter.draw(at: NSPoint(x: inset.midX - drawn.width / 2, y: inset.midY - drawn.height / 2),
                            withAttributes: attributes)
            }
            return true
        }
    }

    // MARK: - opening one

    /// A launcher's address arrived: the site in its own window, or the one
    /// already open for it brought forward.
    static func open(_ address: URL) {
        guard let url = site(from: address) else { return }
        let key = url.absoluteString
        if let open = windows[key]?.browser, let window = open.window, window.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let space = Browsers.front?.spaceID
        let app = Browser(record: WindowRecord(space: space ?? UUID()), websitePopup: true)
        let tab = Tab()
        app.holdOnly(tab)
        tab.go(to: url)
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let frame = screen.map { visible -> NSRect in
            let size = NSSize(width: min(1200, visible.width - 80), height: min(820, visible.height - 60))
            return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        Browsers.open(app, frame: frame)
        windows[key] = WeakBrowser(app)
        NSApp.activate(ignoringOtherApps: true)
    }
}
