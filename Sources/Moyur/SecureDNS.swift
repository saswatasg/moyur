import AppKit
import SwiftUI

// Secure DNS: the names of the sites you visit looked up over HTTPS, so the
// network you're on can't read or change them.
//
// WebKit looks names up through macOS and takes no resolver of its own. The
// other way round it, all of Moyur's traffic through a relay on this Mac,
// would slow every page and end HTTP/3, 4K video first. macOS does it
// natively for everything at once, from a small profile, which only you can
// let in: so Moyur writes the profile for the resolver you pick, and opens
// it in System Settings. It is taken out there too.

enum SecureDNS: String, CaseIterable, Identifiable {
    case cloudflare, quad9, google, adguard

    var id: String { rawValue }
    var title: String {
        switch self {
        case .cloudflare: "Cloudflare"
        case .quad9: "Quad9"
        case .google: "Google"
        case .adguard: "AdGuard"
        }
    }
    var line: String {
        switch self {
        case .cloudflare: "Fast, and deletes its records within a day"
        case .quad9: "Swiss, and refuses known dangerous sites"
        case .google: "Google Public DNS"
        case .adguard: "Also refuses ads and trackers in every app"
        }
    }
    var url: String {
        switch self {
        case .cloudflare: "https://cloudflare-dns.com/dns-query"
        case .quad9: "https://dns.quad9.net/dns-query"
        case .google: "https://dns.google/dns-query"
        case .adguard: "https://dns.adguard-dns.com/dns-query"
        }
    }
    /// So the resolver itself needn't be looked up first.
    var addresses: [String] {
        switch self {
        case .cloudflare: ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"]
        case .quad9: ["9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"]
        case .google: ["8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"]
        case .adguard: ["94.140.14.14", "94.140.15.15", "2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"]
        }
    }

    /// The profile. The same name whichever resolver, so picking another
    /// takes the place of the one before.
    func profile() throws -> Data {
        let id = "com.saswatasg.moyur.securedns"
        let settings: [String: Any] = [
            "PayloadType": "com.apple.dnsSettings.managed", "PayloadVersion": 1,
            "PayloadIdentifier": id + ".dns", "PayloadUUID": "5B0F6E0B-6B0C-4B52-9C2A-3E7D1C3A9A11",
            "PayloadDisplayName": "Secure DNS (\(title))",
            "DNSSettings": ["DNSProtocol": "HTTPS", "ServerURL": url, "ServerAddresses": addresses] as [String: Any],
        ]
        let whole: [String: Any] = [
            "PayloadType": "Configuration", "PayloadVersion": 1, "PayloadScope": "System",
            "PayloadIdentifier": id, "PayloadUUID": "0C1E4B8E-0B0E-4C55-8B1E-6B6B1B7F2D42",
            "PayloadDisplayName": "Secure DNS (\(title))", "PayloadOrganization": "Moyur",
            "PayloadDescription": "Looks up site names over HTTPS with \(title), for every app on this Mac. Remove it to go back.",
            "PayloadRemovalDisallowed": false, "PayloadContent": [settings],
        ]
        return try PropertyListSerialization.data(fromPropertyList: whole, format: .xml, options: 0)
    }

    @discardableResult
    func write(to folder: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let file = folder.appendingPathComponent("Secure DNS (\(title)).mobileconfig")
        try profile().write(to: file, options: .atomic)
        return file
    }

    @MainActor func install() -> Bool {
        guard let file = try? write(), NSWorkspace.shared.open(file) else { return false }
        // The profile waits there for a yes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { Self.showProfiles() } }
        return true
    }

    @MainActor static func showProfiles() {
        URL(string: "x-apple.systempreferences:com.apple.preferences.configurationprofiles").map { _ = NSWorkspace.shared.open($0) }
    }
}

struct SecureDNSPage: View {
    let browser: Browser
    var body: some View {
        Card {
            ForEach(Array(SecureDNS.allCases.enumerated()), id: \.element) { index, one in
                if index > 0 { Rule() }
                Line(one.title, one.line) {
                    Pill("Set Up\u{2026}") {
                        if one.install() { browser.announce("Double-click Secure DNS in System Settings, then Install") }
                        else { browser.announce("Couldn\u{2019}t open System Settings") }
                    }
                    .accessibilityLabel("Set up \(one.title)")
                }
            }
        }
        Card {
            Line("Turn it off", "Pick Secure DNS in the list there, then the minus button") {
                Pill("Open System Settings") { SecureDNS.showProfiles() }
            }
        }
        Text("It works for every app on this Mac, not just Moyur, and pages load as fast as before. macOS asks you to approve it and calls it unsigned: that is how it describes a profile made on your own Mac. A VPN uses its own instead.")
            .font(.system(size: 12)).foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true).padding(.leading, 2)
    }
}
