import AppKit
import SwiftUI
import XCTest
@testable import Moyur

/// The downloads card stands by its button at the foot of the sidebar,
/// however wide the sidebar is.
@MainActor
final class DownloadsAnchorTests: XCTestCase {
    private var window: NSWindow?
    private var browser: Browser?
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        browser?.downloadsHanging = false
        window?.contentView = nil
        window?.close()
        browser?.closeAll()
        restore?()
        window = nil
        browser = nil
        try await settle()
        try await super.tearDown()
    }

    func testCardStandsByTheFoot() async throws {
        let panel = try await hang(columnWidth: 250)
        let column = try XCTUnwrap(window)
        XCTAssertLessThan(panel.frame.midY, column.frame.midY,
                          "the doors are at the foot: the card hangs beside them, not from the top")
    }

    func testCardStandsByTheFootOfAWideSidebar() async throws {
        let panel = try await hang(columnWidth: 420)
        let column = try XCTUnwrap(window)
        XCTAssertLessThan(panel.frame.midY, column.frame.midY, "at the foot here too")
    }

    private func hang(columnWidth: CGFloat) async throws -> NSWindow {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.alwaysShowsDownloads, prefs.downloadsOpening, prefs.sideWidth)
        restore = {
            (prefs.sidebar, prefs.alwaysShowsDownloads, prefs.downloadsOpening, prefs.sideWidth) = before
        }
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.prefs.sidebar = true
        browser.prefs.alwaysShowsDownloads = true
        browser.prefs.downloadsOpening = .popover
        browser.prefs.sideWidth = columnWidth
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: columnWidth, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        window.orderFrontRegardless()
        self.window = window
        try await settle()
        browser.showDownloads()
        try await settle()
        return try XCTUnwrap(window.childWindows?.first, "the card must be showing")
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }
}
