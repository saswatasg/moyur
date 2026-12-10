import SwiftUI

// What a blank tab shows under the field: Today (Today.swift), with the
// sites of the bookmark folder called Home first, then the sites you visit
// most, what you were reading, to-dos and notes, and your iPhone's tabs. On
// unless Settings › Tabs and spaces turns it off. Or, when Settings › Site tiles is on,
// the editable chips of HomeTiles.swift in its place.
struct HomeGrid: View {
    let browser: Browser
    @ObservedObject private var typing: FieldState
    @ObservedObject private var prefs: Preferences

    init(browser: Browser) {
        self.browser = browser
        typing = browser.typing
        prefs = browser.prefs
    }

    /// How tall it stands under the field, nought when it isn't drawn: the
    /// open tabs an empty side of a Split View offers go under it, where
    /// they lay over its tiles (#1381), and the iPhone line too.
    static func height(_ browser: Browser) -> CGFloat {
        if browser.prefs.homeTiles { return HomeTiles.height(browser) }
        return Today.height(browser)
    }

    var body: some View {
        // The switches first: off, nothing is walked at each key.
        if prefs.homeTiles {
            HomeTiles(browser: browser)
        } else if prefs.homeGrid, let tab = browser.active, tab.isBlank, typing.typed.isEmpty {
            TodayBoard(browser: browser, history: browser.history(of: tab))
        }
    }
}
