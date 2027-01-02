import Foundation
import XCTest
import NoWindows
@testable import Moyur

/// The unit tests' world: one for the whole run, in a temporary folder, and
/// gone when the run ends.
///
/// Store.world and Store.folder are read once, so every test of a run lives
/// in whichever world was asked for first — the run is one world however
/// many test classes name their own. It used to be a folder under
/// ~/Library/Application Support, "Moyur (<first class>-<pid>)", left
/// behind by every run. And since no test brings back last launch's windows,
/// the run never left "launching": each Browsers.save() wrote the windows
/// open and then everything already in windows.json again (see
/// Browsers.save), so the file doubled up from save to save — 42,970 records
/// of 19 windows, 8 MB rewritten on every change, a test that takes 2 s
/// alone taking 30 min, and every other write behind it on the Disk queue
/// late enough to fail tests that read a file back.
///
/// Every test class that needs the world calls `TestWorld.enter()` in its
/// class setUp, in place of setting MOYUR_PROBE itself.
enum TestWorld {
    /// Where the run's home is: Store.folder is under it. In /tmp rather
    /// than the per-user temporary folder, whose long path would put the
    /// agent socket (Agent/agent.sock in Store.folder) past the 104 bytes a
    /// Unix socket's path can have.
    static let home = URL(fileURLWithPath: "/tmp/moyur-unit-\(getpid())", isDirectory: true)
    nonisolated(unsafe) private static var entered = false

    static func enter() {
        // Never a window on the person's screen (Tests/NoWindows). Already
        // in place since the bundle loaded; named here so it stays linked.
        NoWindowsInstall()
        guard !entered else { return }
        entered = true
        // Before anything reads Store: its folder is under this home, never
        // the person's own Library.
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("CFFIXED_USER_HOME", home.path, 1)
        setenv("MOYUR_PROBE", "unit-\(getpid())", 1)
        // The tests were written with ⌘T's tab made at the end of the row,
        // as Bottom has it. Moyur's own default puts it at the top under the
        // column's New tab (Browser.placeForFront): NewTabTopTests and
        // Tests/new_tab_end.py check that.
        UserDefaults(suiteName: "com.pavo.browser.test.unit-\(getpid())")?.set("end", forKey: "tabs.newPlace")
        // And compact, the address on the tab you're on: the column's rows and
        // squares here were measured with nothing over them. The probes in
        // Tests/ run with the address in its line, as a new Moyur has it.
        UserDefaults(suiteName: "com.pavo.browser.test.unit-\(getpid())")?.set(false, forKey: "address.shown")
        precondition(Store.testing && Store.folder.resolvingSymlinksInPath().path
                        .hasPrefix(home.resolvingSymlinksInPath().path + "/"),
                     "the unit tests' world must be in \(home.path), not \(Store.folder.path)")
        MainActor.assumeIsolated {
            // Bottom, as above, on the settings already read too.
            Shared.prefs.newTabPlace = .end
            Shared.prefs.addressLine = false
            // A clean windows.json, and last launch's windows brought back —
            // none — so saving writes the windows open and nothing more.
            try? FileManager.default.removeItem(at: Store.file("windows.json"))
            Browsers.restoreOnce()
        }
        XCTestObservationCenter.shared.addTestObserver(Cleanup.shared)
    }

    /// The world removed once the run is over: its folder, and its settings,
    /// which macOS keeps in ~/Library/Preferences whatever the home.
    private final class Cleanup: NSObject, XCTestObservation {
        static let shared = Cleanup()

        func testBundleDidFinish(_ testBundle: Bundle) {
            Disk.drain()
            try? FileManager.default.removeItem(at: home)
            if let world = Store.world {
                let suite = "com.pavo.browser.test.\(world)"
                UserDefaults.standard.removePersistentDomain(forName: suite)
                CFPreferencesAppSynchronize(suite as CFString)
                // The emptied file too, from the real home: this run's own.
                if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
                    let plist = URL(fileURLWithPath: String(cString: dir))
                        .appendingPathComponent("Library/Preferences/\(suite).plist")
                    try? FileManager.default.removeItem(at: plist)
                }
            }
        }
    }
}

/// Where the rows of the column with titles start, down from its window's
/// top: under the page's address and the Tabs heading (SideBar).
@MainActor enum ColumnRows {
    static var top: CGFloat {
        Metrics.strip + (Shared.prefs.addressLine ? Shared.prefs.sideRow + 12 : 0) + TabsHeading.height + TabsHeading.under
    }
    /// What one row of squares takes above them.
    static let squares: CGFloat = 44
}
