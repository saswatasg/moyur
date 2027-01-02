import AppKit
import Foundation
import WebKit

// Where everything this browser keeps is kept.
//
// One place, and one rule: a run started for testing never touches the folder
// or the settings of the browser somebody is actually using. Sharing them once
// cost a person their pinned tabs, which is not a mistake worth being able to
// make twice.

enum Store {
    /// A run is a test run if it says so, or if it is being run straight out
    /// of the build folder rather than from an installed app. The second half
    /// is not belt and braces: a development build launched from a terminal
    /// once wrote over somebody's real session, and asking a person to
    /// remember a flag is not a safeguard.
    ///
    /// Asked a hundred thousand times in a launch's first seconds with
    /// hundreds of tabs: read with getenv, not ProcessInfo's environment,
    /// which is a fresh dictionary of every variable at each call (13 MB
    /// allocated and freed again in ten seconds at 400 tabs), and still
    /// read each time, as a unit test sets MOYUR_PROBE before its world.
    static var testing: Bool { getenv("MOYUR_PROBE") != nil || fromBuildFolder }
    /// A test run a script drives, over the bench: it must never put the
    /// Mac's own questions on the screen. A test copy opened by hand asks
    /// them as Moyur does, or its private window locked and never opened.
    @MainActor static var driven: Bool { testing && Shared.prefs.bench }
    private static let fromBuildFolder = Bundle.main.executablePath?.contains("/.build/") == true

    /// Which test world a test run lives in. MOYUR_PROBE=1, or a run from
    /// the build folder, is the test world, "Moyur (test)". MOYUR_PROBE=
    /// <name> is a world of its own, "Moyur (<name>)", with settings and
    /// WebKit stores of its own: two sessions testing at once, or a
    /// measurement that needs a browser nobody has installed anything in,
    /// never borrow each other's. Nil for the browser somebody is using.
    static let world: String? = {
        guard testing else { return nil }
        let asked = (ProcessInfo.processInfo.environment["MOYUR_PROBE"] ?? "").lowercased()
            .filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
        return asked.isEmpty || asked == "1" || asked == "test" ? "test" : asked
    }()

    /// A test run there to be weighed and timed rather than driven
    /// (MOYUR_MEASURE beside MOYUR_PROBE). It keeps what the shipped
    /// browser does where test runs otherwise differ — hidden pages slowed
    /// the way WebKit slows them, App Nap left to macOS — so what gets
    /// measured is what people get.
    static var measuring: Bool {
        testing && getenv("MOYUR_MEASURE") != nil
    }

    /// Cookies, sign-ins, caches. WebKit keeps its default store per bundle,
    /// not per folder, so a test run got every site already signed in — and
    /// "sign out of everything" in a test run signed the real browser out.
    /// A test run gets a store of its own, under a fixed name so it persists
    /// between probes the way the real one does. Wiping the test store is
    /// then as safe as wiping its folder.
    static var websites: WKWebsiteDataStore {
        guard testing, !ownContainer else { return .default() }
        return WKWebsiteDataStore(forIdentifier: probeStore(1))
    }

    /// Settings › Privacy and security › Prevent cross-site tracking, turned off. WebKit's
    /// tracking prevention, as in Safari, clears what a site it has seen
    /// redirect you — a sign-in through Google or Apple, say — left in local
    /// storage once you haven't opened it for a week or a month of use, and a
    /// site it counts as a tracker loses its cookies too: you are signed out.
    /// Turned off, that stops, and so does the rest of it: a site framed in
    /// another gets its cookies again, so trackers can follow you across
    /// sites, as in Chrome. On unless turned off; until then its flag is not
    /// touched.
    @MainActor static var keepsSignIns = false {
        didSet {
            guard keepsSignIns != oldValue else { return }
            Spaces.everyStore.forEach(followSignIns)
        }
    }

    /// The switch through a name outside the public framework — Safari's
    /// "Prevent cross-site tracking" is the same one.
    @MainActor static func followSignIns(_ store: WKWebsiteDataStore) {
        guard networking else { owedSignIns.add(store); return }
        followCookies(store)
        let set = NSSelectorFromString("_setResourceLoadStatisticsEnabled:")
        guard store.responds(to: set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(store.method(for: set), to: Setter.self)(store, set, !keepsSignIns)
    }

    /// Something done to a page through Moyur's own controls on its behalf
    /// — the floating video's play, pause and skip, the player at the foot
    /// of the sidebar, ⇧⌘M — counted as using the site, as a click on the
    /// page is. Tracking prevention (above) wipes a site it counts as a
    /// tracker once nobody has used it for 30 days, and youtube.com, framed
    /// on every other site, is one: someone who only ever watched, pausing
    /// from the floating video, was signed out every few weeks. A script
    /// run in the page never counts, even with the gesture WebKit lends it
    /// (measured), so it is told so through a name outside the public
    /// framework, the one Safari's own testing uses. Only for a site's own
    /// http(s) page, and only while tracking prevention is on.
    @MainActor static func interacted(with web: WKWebView) {
        guard !keepsSignIns, let url = web.url else { return }
        interacted(with: url, in: web.configuration.websiteDataStore)
    }

    @MainActor static func interacted(with url: URL, in store: WKWebsiteDataStore, done: @escaping () -> Void = {}) {
        let log = NSSelectorFromString("_logUserInteraction:completionHandler:")
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil,
              store.responds(to: log) else { return done() }
        typealias Log = @convention(c) (AnyObject, Selector, NSURL, @escaping @convention(block) () -> Void) -> Void
        unsafeBitCast(store.method(for: log), to: Log.self)(store, log, url as NSURL, done)
    }

    /// Off, the store's cookie policy is Always too: left as it was, it took
    /// cookies only from the page's own site, and a site framed in another —
    /// a Kaltura video in a Brightspace course — still got none. WebKit keeps
    /// the policy with the store, so it is set back when the switch is on, and
    /// at launch for every store, which an earlier run may have left at Always.
    @MainActor static func followCookies(_ store: WKWebsiteDataStore) {
        guard networking else { owedCookies.add(store); return }
        let jar = store.httpCookieStore
        let policy = NSSelectorFromString("_setCookieAcceptPolicy:completionHandler:")
        guard jar.responds(to: policy) else { return }
        typealias Policy = @convention(c) (AnyObject, Selector, UInt, @escaping @convention(block) () -> Void) -> Void
        let accept: HTTPCookie.AcceptPolicy = keepsSignIns ? .always : .onlyFromMainDocumentDomain
        unsafeBitCast(jar.method(for: policy), to: Policy.self)(jar, policy, accept.rawValue) {}
    }

    /// Whether anything has needed WebKit's network process yet. Telling a
    /// store its cookie policy starts that process, and it was told at
    /// launch: a browser at rest on a new tab ran com.apple.WebKit.Networking
    /// (5.7 MB) for nothing. Until a page is restored at launch, the first
    /// click or key (`networkOnFirstInput`), a link from another app, the
    /// first page view, an extension's loading or a download (`network()`),
    /// what the stores are to be told waits here, and is told then, before
    /// anything loads into them.
    @MainActor private(set) static var networking = false
    @MainActor private static let owedCookies = NSHashTable<WKWebsiteDataStore>.weakObjects()
    @MainActor private static let owedSignIns = NSHashTable<WKWebsiteDataStore>.weakObjects()

    /// Called before anything is loaded into a website store: from then on
    /// stores are told at once, and those that waited are told now.
    @MainActor static func network() {
        guard !networking else { return }
        networking = true
        if let monitor = firstInput { NSEvent.removeMonitor(monitor) }
        firstInput = nil
        let signIns = owedSignIns.allObjects
        let cookies = owedCookies.allObjects.filter { !owedSignIns.contains($0) }
        owedSignIns.removeAllObjects()
        owedCookies.removeAllObjects()
        signIns.forEach(followSignIns)
        cookies.forEach(followCookies)
    }

    /// Started cold with the first page, WebKit's network process held it
    /// back about 110 ms (the page's own process waits for it before it can
    /// start), so it is started at the first sign of one coming: a click or
    /// a key anywhere in Moyur, ahead of the button's release or the Return
    /// that loads it. A browser left alone on its new tab never starts it.
    /// Measured (Tests/mem_at_rest.py --page): typed into the new tab, the
    /// first page is as quick as before; asked for with no click or key
    /// first (a link from another app, an agent), it is ~110 ms later, once.
    @MainActor private static var firstInput: Any?

    @MainActor static func networkOnFirstInput() {
        guard !networking, firstInput == nil else { return }
        firstInput = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { event in
            MainActor.assumeIsolated { network() }
            return event
        }
    }

    /// A test copy of the app under a bundle id of its own has a WebKit
    /// container of its own too, so it can use WebKit's default store and
    /// extension configuration — the ones the real browser uses, which
    /// differ from stores made by identifier in how long extension workers
    /// are let live.
    static var ownContainer: Bool {
        (Bundle.main.bundleIdentifier ?? "") != "com.pavo.browser"
    }

    /// The fixed identifiers of a test world's WebKit stores: 1 for websites,
    /// 2 for extensions. The test world's are 5E4C0000-0000-4000-8000-00000000000k,
    /// the ones fresh.sh wipes; a named world puts a hash of its name (FNV-1a,
    /// 32 bits) in place of the second and third groups of zeros, so each
    /// keeps its own from one run to the next.
    static func probeStore(_ kind: UInt32) -> UUID {
        var hash: UInt32 = 0
        if let world, world != "test" {
            hash = 2_166_136_261
            for byte in world.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        }
        let text = String(format: "5E4C%04X-%04X-4000-8000-%012X", hash >> 16, hash & 0xFFFF, kind)
        return UUID(uuidString: text)!
    }

    /// Moyur's own folder. Nothing of another app's is read or moved into
    /// it: Moyur starts from its own settings and data alone. The one
    /// exception is Moyur itself under its earlier name, Pavo: that folder
    /// is moved here, whole, the first time.
    static let folder: URL = {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent(world.map { "Moyur (\($0))" } ?? "Moyur", isDirectory: true)
        if world == nil { carryOver(from: support.appendingPathComponent("Pavo", isDirectory: true), to: folder) }
        return folder
    }()

    /// Pavo's folder becomes Moyur's when Moyur has none yet. A move, not a
    /// copy: the same disk, so nothing is written twice and nothing is left
    /// behind to tell apart later.
    static func carryOver(from old: URL, to new: URL, files: FileManager = .default) {
        guard files.fileExists(atPath: old.path), !files.fileExists(atPath: new.path) else { return }
        try? files.moveItem(at: old, to: new)
    }

    /// Settings saved under Pavo's keys ("pavo.theme") move to Moyur's
    /// ("moyur.theme"), once, before anything reads them. A key Moyur has
    /// already set is left as it is.
    static func carryOverSettings(_ defaults: UserDefaults = .standard) {
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("pavo.") {
            let new = "moyur." + key.dropFirst("pavo.".count)
            if defaults.object(forKey: new) == nil { defaults.set(value, forKey: new) }
            defaults.removeObject(forKey: key)
        }
    }

    static func file(_ name: String) -> URL {
        folder.appendingPathComponent(name)
    }

    /// What a saved file holds; nil without one. One that is there and
    /// won't be read or decoded is set aside first, as `quarantine` says.
    static func saved<T: Decodable>(_ type: T.Type, in file: URL, by decoder: JSONDecoder = JSONDecoder()) -> T? {
        if let data = try? Data(contentsOf: file), let value = try? decoder.decode(type, from: data) { return value }
        if FileManager.default.fileExists(atPath: file.path) { quarantine(file) }
        return nil
    }

    /// A file that didn't decode is set aside rather than overwritten the
    /// next time something is saved over it — bookmarks, history and a
    /// session are the kind of thing nobody wants to lose to a bad read with
    /// no trace of what was there. Failing to move it is fine: the read
    /// already came back empty either way, and there's nothing further to
    /// do about a folder that won't take a rename.
    static func quarantine(_ file: URL) {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("\(file.deletingPathExtension().lastPathComponent).unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: file, to: aside)
    }

    /// Settings live apart too: a test that changes what the tabs wear or
    /// where the tabs go must not change yours.
    static let settings: UserDefaults = {
        guard testing else { return .standard }
        return UserDefaults(suiteName: settingsDomain) ?? .standard
    }()

    /// The settings' own name, for reading them whole (Backup.swift).
    static let settingsDomain: String = {
        guard testing else { return Bundle.main.bundleIdentifier ?? "com.pavo.browser" }
        return world == "test" ? "com.pavo.browser.test" : "com.pavo.browser.test.\(world ?? "")"
    }()
}

/// Files written in the background, one at a time and the newest last.
///
/// Each save used to go to a concurrent queue on its own: two saves of the
/// same file a moment apart could land in either order, and the session
/// written at quit could be overwritten by an older one still on its way —
/// yesterday's tabs coming back instead of today's. Here every write joins
/// one serial queue, and a write that a newer one of the same file has
/// overtaken is dropped, including when the newer one was written at once
/// on the way out.
enum Disk {
    private static let queue = DispatchQueue(label: "search.disk", qos: .utility)
    private static let lock = NSLock()
    /// The newest write asked for, by file.
    nonisolated(unsafe) private static var newest: [URL: Int] = [:]
    nonisolated(unsafe) private static var count = 0

    /// `encode` runs where the write does. `now` writes on the calling
    /// thread: quitting doesn't wait for a queue.
    static func write(_ file: URL, now: Bool = false, _ encode: @escaping @Sendable () -> Data?) {
        lock.lock()
        count += 1
        let turn = count
        newest[file] = turn
        lock.unlock()
        // Overtaken: something newer of this file was asked for since.
        let current: @Sendable () -> Bool = {
            lock.lock()
            defer { lock.unlock() }
            return newest[file] == turn
        }
        let put: @Sendable () -> Void = {
            guard current(), let data = encode() else { return }
            // Written beside it with no lock held, and only put in its place
            // under the lock: held for the whole write, a write at once on the
            // main thread waited for whatever was being written in the
            // background — the whole history, say.
            let folder = file.deletingLastPathComponent()
            let aside = folder.appendingPathComponent(".\(file.lastPathComponent).\(turn).writing")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? data.write(to: aside)) != nil else {
                // A full disk: no piece of it left behind, taking more room.
                try? FileManager.default.removeItem(at: aside)
                return
            }
            lock.lock()
            defer { lock.unlock() }
            if newest[file] == turn, rename(aside.path, file.path) == 0 { return }
            try? FileManager.default.removeItem(at: aside)
        }
        if now { put() } else { queue.async(execute: put) }
    }

    /// The file gone, after any write of it already asked for — and none
    /// asked for before this lands it again.
    static func remove(_ file: URL) {
        lock.lock()
        count += 1
        let turn = count
        newest[file] = turn
        lock.unlock()
        queue.async {
            lock.lock()
            defer { lock.unlock() }
            guard newest[file] == turn else { return }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Everything asked for so far, written — for the way out.
    static func drain() {
        queue.sync {}
    }
}
