import Foundation

// Moyur's words for the groups that came after the first table and Todo and
// Notes: the blocker's lines in the site card and Settings (Moyur 0.3.0).
// Every language in each list, which follows its keys exactly; `L.gaps`
// names any that falls short.
//
// Written by Claude, not yet by native speakers: every language should be
// read by one before a release. Plain verbs and objects throughout ("Allow
// ads on this site"), never an idiom like "shields down" or "allowlist",
// which don't translate.

extension L {
    static var laterGroups: [(name: String, keys: [String], words: [String: [String]])] {
        [("Blocker", shieldKeys, shieldWords), ("VPN", vpnKeys, vpnWords), ("Extras", extraKeys, extraWords),
         ("Features", featureKeys, featureWords), ("Moves", moveKeys, moveWords), ("Welcome", welcomeKeys, welcomeWords)]
    }

    static let shieldKeys = [
        "shield.line", "shield.state.on", "shield.state.visit", "shield.state.always", "shield.state.breaks",
        "shield.allowFor", "shield.visit", "shield.always", "shield.working", "shield.yes", "shield.tell",
        "shield.a11y.on", "shield.a11y.off", "shield.settings.allowed", "shield.settings.remove",
        "shield.settings.another", "shield.settings.anotherDetail",
    ]

    static let shieldWords: [String: [String]] = [
        "en": [
            "Block Ads and Trackers", "Ads and trackers are blocked on this site.",
            "Ads are allowed here until you leave this site.",
            "Ads are always allowed on this site. Settings › Privacy and security lists it.",
            "Moyur doesn't block here, because blocking breaks this site.",
            "Allow ads on this site:", "For This Visit", "Always", "Is the site working now?", "Yes", "Tell Moyur",
            "Block ads and trackers: on for %@", "Block ads and trackers: off for %@", "Ads allowed, always", "Remove",
            "%@ blocks ads too", "With two blockers, more sites break. If a site doesn't work, turn one of them off for it.",
        ],
    ]

    static let vpnKeys = [
        "tool.vpn", "vpn.off", "vpn.connecting", "vpn.onThrough", "vpn.notConnected", "vpn.turnOnVPN", "vpn.turnOffVPN",
        "vpn.reconnect", "vpn.failed", "vpn.site", "vpn.choose", "vpn.remove", "vpn.settings.has", "vpn.settings.another",
        "vpn.settings.remove", "vpn.settings.removeDetail", "vpn.settings.none", "vpn.settings.only", "vpn.calls",
        "vpn.error.notConf", "vpn.error.key", "vpn.error.noPeer", "vpn.error.helper", "vpn.stopped", "vpn.noAnswer",
        "vpn.error.lost", "vpn.card.use", "vpn.card.direct", "vpn.settings.directSite",
    ]

    static let vpnWords: [String: [String]] = [
        "en": [
            "VPN", "Off", "Connecting…", "On, through %@", "Not connected", "Turn VPN On", "Turn VPN Off",
            "Reconnect", "The VPN isn't connected, so this page wasn't sent.\nWhile the VPN is on, nothing goes out without it.",
            "This page goes through the VPN (%@).", "Choose File…", "Remove", "VPN: %@", "Use another configuration",
            "Remove the configuration", "Turns the VPN off and deletes the configuration from this Mac.",
            "Bring your own WireGuard configuration: a .conf file from Proton VPN, Mullvad, IVPN or your own server. Moyur doesn't run a VPN service.",
            "Only Moyur goes through it: its pages and its own requests. Other apps on this Mac don't.",
            "Video calls are off while the VPN is on: a call would show sites your own address.",
            "This isn't a WireGuard configuration.", "The configuration's keys aren't WireGuard keys.",
            "The configuration has no server to connect to.", "Part of Moyur's VPN is missing. Install Moyur again.",
            "The VPN stopped.", "%@ isn't answering.",
            "The configuration isn't in the keychain any more. Choose the file again.",
            "Use the VPN on This Site", "This site goes straight to the internet, not through the VPN.",
            "Goes direct, not through the VPN",
        ],
    ]

    /// Cookie banners, the ad wall's line, Open in Chrome and the lock.
    static let extraKeys = [
        "consent.answered", "consent.hidden", "consent.left", "consent.leave", "consent.answerAgain",
        "wall.line", "wall.card", "wall.notNow", "elsewhere.open",
        "lock.title", "lock.unlock", "lock.reason", "lock.impossible",
    ]

    static let extraWords: [String: [String]] = [
        "en": [
            "Cookie banner: Moyur answered “only necessary” (%@).", "Cookie banner: hidden, since it has no way to say no (%@).",
            "Cookie banners on this site are left to you.", "Leave to Me", "Answer for Me",
            "This site asks you to allow its ads before it shows the page.", "Ads on This Site…", "Not Now", "Open in %@",
            "Moyur is locked", "Unlock", "unlock Moyur", "This Mac has no Touch ID or password to ask for.",
        ],
    ]
}
