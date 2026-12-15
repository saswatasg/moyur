import AppKit
import Foundation
import SwiftUI

// Send Tab to Your Other Mac (Moyur 1.4, as Safari's and Chrome's): a page
// sent through iCloud, opening on the other Mac as a tab behind the one you
// are on there, with a line saying where it came from.
//
// Each Mac writes only its own outbox, the record sent.<its device id>, so
// two Macs sending at once never write over each other. The other Mac reads
// every outbox, opens what is addressed to it once (the ids it has opened
// are kept), and a sent page leaves the outbox after a week.

struct SentTab: Codable, Equatable, Identifiable {
    var id: String
    /// The device it is for: its device id in the iCloud ledger.
    var to: String
    var url: String
    var title: String
    var at: Date

    static let lasts: TimeInterval = 7 * 24 * 3600

    /// The outbox, kept to what is under a week old.
    static func pruned(_ list: [SentTab], now: Date = Date()) -> [SentTab] {
        list.filter { now.timeIntervalSince($0.at) < lasts }.suffix(50).map { $0 }
    }

    /// Of an outbox from another device, what is for `me` and not opened yet.
    static func forMe(_ list: [SentTab], me: String, opened: Set<String>, now: Date = Date()) -> [SentTab] {
        list.filter { $0.to == me && !opened.contains($0.id) && now.timeIntervalSince($0.at) < lasts }
    }
}

extension ICloudSync {
    nonisolated static let sentPrefix = "sent."
    nonisolated static let openedKey = "icloud.sentOpened"

    /// The devices a page can go to: the other Macs, newest first.
    var sendTargets: [(id: String, name: String)] {
        guard on else { return [] }
        return others.sorted { $0.value.at > $1.value.at }
            .map { ($0.key, ICloudSync.title($0.value)) }
    }
}

@MainActor
extension Browser {
    /// The tab's page, to the device with this id.
    func send(_ tab: Tab, to device: String, named name: String) {
        UsageReports.note("sendTab")
        guard !tab.shy, let url = tab.pending ?? tab.address, ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { announce("Only a website can be sent"); return }
        ICloudSync.shared.send(SentTab(id: UUID().uuidString, to: device, url: url.absoluteString,
                                       title: tab.title, at: Date()))
        announce("Sent to \(name)")
    }
}

/// The Send to submenu for a tab, in its right-click menu and the File menu.
struct SendTabMenu: View {
    @ObservedObject var sync = ICloudSync.shared
    let browser: Browser
    let tab: Tab

    var body: some View {
        let targets = sync.sendTargets
        if !targets.isEmpty, tab.isWeb, !tab.shy {
            Menu("Send Tab To") {
                ForEach(targets, id: \.id) { target in
                    Button(target.name) { browser.send(tab, to: target.id, named: target.name) }
                }
            }
        }
    }
}
