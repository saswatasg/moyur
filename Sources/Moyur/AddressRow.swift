import AppKit
import SwiftUI

// The row under the tabs, with the tabs across the top: back, forward and
// reload, the page's address, then Ask Moyur, extensions, downloads and the ⋮
// menu. The tabs above it keep their titles. With the tabs down the side the
// address stands over the tabs and the same four buttons, in the same order,
// at the foot (Side.swift).
//
// Settings › Search › Address bar › Always show the address, off, puts the
// row away: the buttons go to the end of the tabs, and a click on the tab
// you're on shows its address, as it did at first.

extension Browser {
    /// The row is there: tabs across the top and out, and the address to
    /// stay in sight.
    var showsAddressRow: Bool { !prefs.sidebar && prefs.addressLine && !folded }

    /// The page's address stands somewhere in the window, to be typed in.
    var addressInSight: Bool { prefs.addressLine && !folded && !prefs.iconColumn }

    /// ⌘L: the address where it stands, to type over; or, with none in
    /// sight, the field over the page. Again, it is put away. An empty tab
    /// has the big field in its middle, which takes the keys as before.
    func editAddress() {
        guard addressInSight, active?.isBlank == false, !peekInFront else { return edit() }
        if editingInline { return dismiss() }
        edit()
        if editing { inlineEdit = true }
    }
}

struct AddressRow: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The head of the page's own sheet, under the tab in front, or on the
    /// window's ground over two pages side by side (as BookmarksBar).
    var onFrame = false
    var joined = false
    /// The line under it: not with the bookmarks bar there to draw its own.
    var lined = true

    static let height: CGFloat = 38

    init(browser: Browser, onFrame: Bool = false, joined: Bool = false, lined: Bool = true) {
        self.browser = browser
        self.prefs = browser.prefs
        self.onFrame = onFrame
        self.joined = joined
        self.lined = lined
    }

    var body: some View {
        HStack(spacing: Metrics.doorGap) {
            if prefs.helmDoors > 0 { Helm(browser: browser).padding(.trailing, 4) }
            AddressLine(browser: browser, height: 28)
                .padding(.trailing, 4)
                .zIndex(1)
            if AskDoor.shows(prefs), !browser.isPrivate { AskDoor(browser: browser) }
            if !browser.isPrivate { ExtensionSlot(browser: browser) }
            FetchDoor(browser: browser, fetches: browser.fetches)
            MoyurDoors(browser: browser, arrowEdge: .bottom, hide: false)
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background {
            ZStack {
                if joined { Color.clear } else if !browser.glassy { onFrame ? browser.frameGround : browser.pageGround }
                if !browser.glassy && !joined { SpaceWash(look: browser.wash) }
            }
        }
        .overlay(alignment: .bottom) {
            if lined, !onFrame, !(joined && browser.asCards) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
    }
}
