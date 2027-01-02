import AppKit
import SwiftUI

// The reading list: pages to come back to, newest first, in a bookmark folder
// called Reading List. A folder, so it syncs, backs up and is brought over
// from Safari with the rest, and is where bookmarks are in both layouts. The
// one difference is that a page is done with: opening it from the list keeps
// it, and Remove from Reading List is on the page itself.

extension Bookmarks {
    static let readingName = "Reading List"

    /// The top-level folder of that name, nil until something is in it.
    var readingFolder: Bookmark? {
        roots.first { $0.isFolder && $0.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(Self.readingName) == .orderedSame }
    }

    func isToRead(_ url: URL) -> Bool { readingItem(url) != nil }

    fileprivate func readingItem(_ url: URL) -> Bookmark? {
        readingFolder?.children?.first { $0.url == url.absoluteString }
    }

    /// At the top of the list, which is made if there is none. A page kept
    /// as a bookmark elsewhere stays there as well.
    func readLater(_ url: URL, title: String) {
        guard !isToRead(url) else { return }
        putInReading(Bookmark.site(title, url))
    }

    func doneReading(_ url: URL) {
        if let item = readingItem(url) { remove(item.id) }
    }
}

extension Browser {
    static func canRead(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The page's title for the menus: on the list or off it.
    func readingTitle(_ tab: Tab?) -> String {
        tab?.address.map(bookmarks.isToRead) == true ? "Remove from Reading List" : "Add to Reading List"
    }

    func toggleReading(_ tab: Tab) {
        guard let url = tab.address, Self.canRead(url) else { return }
        if bookmarks.isToRead(url) {
            bookmarks.doneReading(url)
            announce("Removed from Reading List")
        } else {
            bookmarks.readLater(url, title: tab.title)
            announce("Added to Reading List, in Bookmarks")
        }
    }

    /// A link's own menu.
    func readLater(link url: URL, title: String) {
        guard Self.canRead(url) else { return }
        let had = bookmarks.isToRead(url)
        bookmarks.readLater(url, title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        announce(had ? "Already in Reading List" : "Added to Reading List, in Bookmarks")
    }
}
