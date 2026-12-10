import AppKit
import Network
import SwiftUI
import WebKit

// Moyur's own downloads (0.3.1): a big file comes in over several
// connections at once, pauses and picks up where it was, across a dropped
// connection and across quitting Moyur, with its speed and the time left,
// a few at a time and the rest waiting their turn. Written here, in Swift,
// with nothing from outside.
//
// What it takes, and when. WebKit starts every download, as before. Once
// the site has answered and Moyur knows where the file goes, a download is
// offered here if the site says it serves the file in pieces (Accept-Ranges:
// bytes), says how big it is (1 MB or more), and was asked for with a
// plain GET from a tab that isn't private. Moyur then asks for the first
// piece itself; only when the site answers that properly (206, the right
// range of the right file) is WebKit's download let go and this one goes
// on. Anything else, and WebKit carries on as it always has: a link that
// works once, a form's download, a site that ignores ranges.
//
// The tab's sign-in goes with it: the cookies its space has for that
// address, read from WebKit's store each time the file is asked for and
// never written anywhere by Moyur, and the browser's user agent and the
// page it came from. It goes through the VPN or proxy everything else does
// (ProxyNetwork.stamp). Private tabs are never offered here: their files
// stay with WebKit and are listed nowhere, as before.
//
// On disk: "name.moyurpart" beside where the file goes, as long as the
// file, written piece by piece; renamed to the file once every byte is in,
// and marked as downloaded for macOS to check, as WebKit's are. What each
// piece has so far is kept in Moyur's settings folder (lanes.json): the
// address, the size, the site's tag for that version of the file, the
// space it came from. No cookie, ever. Asked for again after a quit, the
// site is told which version is wanted (If-Range); a file that changed
// since starts again from nothing rather than ending up half of each.
//
// Connections: Settings › General › Downloads › Connections for each
// download, 1, 2, 4 (the default) or 8; Off leaves every download WebKit's. Each has its own session so it is
// its own connection, not one HTTP/2 stream among many. A connection that
// finishes its piece takes half of the biggest one left, so all of them
// stay busy to the end.

/// One file coming in.
@MainActor
final class LaneJob: ObservableObject, Identifiable {
    enum State: String, Codable { case queued, running, paused, waiting, failed }

    struct Piece: Codable, Equatable {
        var id: Int
        var start: Int64
        /// The last byte, included.
        var end: Int64
        var done: Int64
        var next: Int64 { start + done }
        var left: Int64 { max(0, end - start + 1 - done) }
    }

    /// What lanes.json keeps of it.
    struct Saved: Codable {
        var id: UUID
        var url: URL
        var headers: [String: String]
        var name: String
        var destination: URL
        var total: Int64
        var etag: String?
        var modified: String?
        var pieces: [Piece]
        var state: State
        var space: UUID?
        var profile: UUID
        var source: URL?
        var added: Date
        var problem: String?
    }

    let id: UUID
    let url: URL
    /// What it is asked with besides cookies: the page it came from, the
    /// languages. Never a cookie or an authorization.
    let headers: [String: String]
    private(set) var total: Int64
    private(set) var etag: String?
    private(set) var modified: String?
    let space: UUID?
    let profile: UUID
    /// The page's address, for Downloads' "from".
    let source: URL?
    let added: Date
    @Published private(set) var name: String
    private(set) var destination: URL
    @Published var state: State
    @Published var received: Int64
    /// Bytes a second, smoothed.
    @Published var speed: Double = 0
    @Published var connections = 0
    @Published var problem: String?
    var pieces: [Piece]
    /// Whether the site has said it is the same file since it was asked for
    /// again: a 200 for a range means it changed, once is a restart.
    var restarted = false
    var wire: LaneWire?
    /// Counted for the speed.
    var lastReceived: Int64 = 0

    var part: URL { destination.deletingLastPathComponent().appendingPathComponent(destination.lastPathComponent + ".moyurpart") }
    var fraction: Double { total > 0 ? min(1, Double(received) / Double(total)) : 0 }
    var secondsLeft: Double? { speed > 1 && state == .running ? Double(total - received) / speed : nil }

    init(saved: Saved) {
        id = saved.id
        url = saved.url
        headers = saved.headers
        name = saved.name
        destination = saved.destination
        total = saved.total
        etag = saved.etag
        modified = saved.modified
        pieces = saved.pieces
        state = saved.state
        space = saved.space
        profile = saved.profile
        source = saved.source
        added = saved.added
        problem = saved.problem
        received = saved.pieces.reduce(0) { $0 + $1.done }
        lastReceived = received
    }

    var saved: Saved {
        Saved(id: id, url: url, headers: headers, name: name, destination: destination, total: total, etag: etag,
              modified: modified, pieces: pieces, state: state, space: space, profile: profile, source: source,
              added: added, problem: problem)
    }

    /// The file split into `count` pieces, the same size give or take a byte.
    static func plan(_ total: Int64, count: Int) -> [Piece] {
        let count = Int64(max(1, min(count, Int(max(1, total / Lanes.leastPiece)))))
        let size = total / count
        return (0..<count).map { n in
            Piece(id: Int(n), start: n * size, end: n == count - 1 ? total - 1 : (n + 1) * size - 1, done: 0)
        }
    }

    /// The site's new version of the file.
    func changed(etag: String?, modified: String?, total: Int64) {
        self.etag = etag
        self.modified = modified
        self.total = total
    }

    func landed(at file: URL) {
        destination = file
        name = file.lastPathComponent
    }
}

// MARK: - the wire

/// A running job's connections and its file, all on one queue of its own:
/// the main thread only hears how far it has got, a few times a second.
final class LaneWire: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Event {
        /// The first piece answered properly: the download is Moyur's now.
        case confirmed
        case progress([LaneJob.Piece], connections: Int)
        case finished([LaneJob.Piece])
        /// The site sent the whole file for a range: it changed since. Its
        /// new tag, date and size, for asking for that version from now on.
        case changed(etag: String?, modified: String?, total: Int64)
        case failed(String, [LaneJob.Piece])
    }

    private let queue = DispatchQueue(label: "moyur.lanes", qos: .utility)
    private let delegateQueue = OperationQueue()
    private let url: URL
    private let headers: [String: String]
    private let total: Int64
    private let validator: String?
    private let part: URL
    private let most: Int
    private let report: @Sendable (Event) -> Void

    // Everything below: only on `queue`.
    private var pieces: [LaneJob.Piece]
    private var file: FileHandle?
    private struct Run {
        var piece: Int
        var at: Int64
        var answered = false
        let session: URLSession
    }
    private var runs: [ObjectIdentifier: Run] = [:]
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    /// Pieces waiting out a pause before they are asked for again.
    private var resting: Set<Int> = []
    private var failures: [Int: Int] = [:]
    private var probing: Bool
    private var stopped = false
    private var nextID: Int
    private var told = Date.distantPast

    @MainActor init(job: LaneJob, cookie: String?, probing: Bool, connections: Int,
                    report: @escaping @Sendable (Event) -> Void) {
        url = job.url
        var headers = job.headers
        headers["User-Agent"] = Lanes.userAgent
        headers["Accept-Encoding"] = "identity"
        if let cookie, !cookie.isEmpty { headers["Cookie"] = cookie }
        self.headers = headers
        total = job.total
        // If-Range takes only a strong tag, or the date.
        validator = job.etag.flatMap { $0.hasPrefix("W/") ? nil : $0 } ?? job.modified
        part = job.part
        pieces = job.pieces
        most = max(1, connections)
        self.probing = probing
        self.report = report
        nextID = (job.pieces.map(\.id).max() ?? 0) + 1
        super.init()
        delegateQueue.underlyingQueue = queue
        delegateQueue.maxConcurrentOperationCount = 1
    }

    func start() {
        queue.async { [self] in
            do {
                let files = FileManager.default
                if !files.fileExists(atPath: part.path) {
                    guard files.createFile(atPath: part.path, contents: nil) else { throw CocoaError(.fileWriteNoPermission) }
                }
                let handle = try FileHandle(forWritingTo: part)
                // As long as the file, holes and all: each piece writes in its place.
                if (try? handle.seekToEnd()) != UInt64(total) { try handle.truncate(atOffset: UInt64(total)) }
                file = handle
            } catch {
                return fail("Moyur couldn\u{2019}t write the file: \(error.localizedDescription)")
            }
            fill()
        }
    }

    /// Stops every connection and writes out the file. `then` hears the
    /// pieces as they stand, on the main thread.
    func stop(then: (@MainActor ([LaneJob.Piece]) -> Void)? = nil) {
        queue.async { [self] in
            let now = halt()
            if let then { DispatchQueue.main.async { MainActor.assumeIsolated { then(now) } } }
        }
    }

    /// The same, waiting for it: for quitting.
    func stopNow() -> [LaneJob.Piece] {
        queue.sync { halt() }
    }

    private func halt() -> [LaneJob.Piece] {
        stopped = true
        for task in tasks.values { task.cancel() }
        for run in runs.values { run.session.invalidateAndCancel() }
        tasks.removeAll()
        runs.removeAll()
        try? file?.synchronize()
        try? file?.close()
        file = nil
        return pieces
    }

    // MARK: asking

    private var open: Int { runs.count }

    /// As many connections as allowed, each on a piece of its own; one that
    /// is free takes half of the biggest piece another is on.
    private func fill() {
        guard !stopped else { return }
        if pieces.allSatisfy({ $0.left == 0 }) { return finish() }
        // Probing: one connection only, until the site has answered.
        let limit = probing ? 1 : most
        let busy = Set(runs.values.map(\.piece))
        for index in pieces.indices where open < limit {
            let piece = pieces[index]
            guard piece.left > 0, !busy.contains(piece.id), !resting.contains(piece.id) else { continue }
            ask(piece.id)
        }
        guard !probing else { return }
        while open < limit, pieces.count < Lanes.mostPieces {
            let running = Set(runs.values.map(\.piece))
            guard let index = pieces.indices.filter({ running.contains(pieces[$0].id) })
                    .max(by: { pieces[$0].left < pieces[$1].left }),
                  pieces[index].left >= 2 * Lanes.leastPiece else { break }
            let piece = pieces[index]
            let middle = piece.next + piece.left / 2
            pieces[index].end = middle - 1
            let made = LaneJob.Piece(id: nextID, start: middle, end: piece.end, done: 0)
            nextID += 1
            pieces.insert(made, at: index + 1)
            ask(made.id)
        }
    }

    private func ask(_ id: Int) {
        guard let piece = pieces.first(where: { $0.id == id }) else { return }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.httpMaximumConnectionsPerHost = 1
        ProxyNetwork.stamp(configuration)
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
        var request = URLRequest(url: url)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("bytes=\(piece.next)-\(piece.end)", forHTTPHeaderField: "Range")
        if let validator { request.setValue(validator, forHTTPHeaderField: "If-Range") }
        let task = session.dataTask(with: request)
        runs[ObjectIdentifier(task)] = Run(piece: id, at: piece.next, session: session)
        tasks[ObjectIdentifier(task)] = task
        task.resume()
    }

    // MARK: hearing

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let key = ObjectIdentifier(dataTask)
        guard !stopped, var run = runs[key], let http = response as? HTTPURLResponse else {
            return completionHandler(.cancel)
        }
        switch http.statusCode {
        case 206:
            // "bytes 1000-1999/5000": from where it was asked, of this size.
            let range = (http.value(forHTTPHeaderField: "Content-Range") ?? "").lowercased()
            let numbers = range.replacingOccurrences(of: "bytes", with: "").split(whereSeparator: { "-/ ".contains($0) })
            guard numbers.count == 3, Int64(numbers[0]) == run.at, numbers[2] == "*" || Int64(numbers[2]) == total else {
                completionHandler(.cancel)
                return fail("The site sent a different part of the file than was asked for.")
            }
        case 200:
            // The whole file, for a range: the site ignored it, or the file
            // changed since (If-Range). Fine only for a single piece from 0.
            if pieces.count == 1, run.at == 0, http.expectedContentLength == total || http.expectedContentLength < 0 {
                break
            }
            completionHandler(.cancel)
            return changed(etag: http.value(forHTTPHeaderField: "ETag"), modified: http.value(forHTTPHeaderField: "Last-Modified"),
                           total: http.expectedContentLength)
        case 416:
            completionHandler(.cancel)
            return fail("The site says the file is no longer that size.")
        case 401, 403, 404, 410:
            completionHandler(.cancel)
            return fail("The site stopped giving this file (\(http.statusCode)). Download it again from its page.")
        default:
            completionHandler(.cancel)
            return retry(run.piece, after: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        run.answered = true
        runs[key] = run
        failures[run.piece] = nil
        if probing {
            probing = false
            report(.confirmed)
            fill()
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let key = ObjectIdentifier(dataTask)
        guard !stopped, var run = runs[key], let index = pieces.firstIndex(where: { $0.id == run.piece }) else { return }
        let piece = pieces[index]
        // A piece cut short by a connection that took half of it: only up to
        // its new end.
        let room = piece.end + 1 - run.at
        let take = room < Int64(data.count) ? data.prefix(Int(max(0, room))) : data
        do {
            if !take.isEmpty {
                try file?.seek(toOffset: UInt64(run.at))
                try file?.write(contentsOf: take)
            }
        } catch {
            dataTask.cancel()
            return fail("Moyur couldn\u{2019}t write the file: \(error.localizedDescription)")
        }
        run.at += Int64(take.count)
        runs[key] = run
        pieces[index].done = run.at - piece.start
        if pieces[index].left == 0 {
            dataTask.cancel()
            ended(key)
        }
        tell()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let key = ObjectIdentifier(task)
        guard !stopped, let run = runs[key] else { return }
        let piece = pieces.first { $0.id == run.piece }
        if let piece, piece.left > 0 {
            runs[key] = nil
            tasks[key] = nil
            session.finishTasksAndInvalidate()
            retry(run.piece, after: (error as NSError?)?.localizedDescription ?? "The connection ended early.")
            fill()
        } else {
            ended(key)
        }
    }

    private func ended(_ key: ObjectIdentifier) {
        guard let run = runs.removeValue(forKey: key) else { return }
        tasks[key] = nil
        run.session.finishTasksAndInvalidate()
        fill()
    }

    /// Asked again after a rest that doubles each time, up to half a
    /// minute; eight times in a row with nothing coming, and it fails.
    private func retry(_ piece: Int, after reason: String) {
        if probing { return fail(reason) }
        let count = (failures[piece] ?? 0) + 1
        failures[piece] = count
        guard count <= 8 else { return fail(reason) }
        resting.insert(piece)
        let wait = min(30, pow(2, Double(count - 1)))
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !stopped else { return }
            resting.remove(piece)
            fill()
        }
    }

    private func tell() {
        let now = Date()
        guard now.timeIntervalSince(told) > 0.25 else { return }
        told = now
        report(.progress(pieces, connections: runs.values.filter(\.answered).count))
    }

    private func finish() {
        let now = halt()
        report(.finished(now))
    }

    private func fail(_ reason: String) {
        guard !stopped else { return }
        let now = halt()
        report(.failed(reason, now))
    }

    private func changed(etag: String?, modified: String?, total: Int64) {
        guard !stopped else { return }
        _ = halt()
        report(.changed(etag: etag, modified: modified, total: total))
    }
}

// MARK: - the queue

@MainActor
final class Lanes: ObservableObject {
    static let shared = Lanes()

    @Published private(set) var jobs: [LaneJob] = []

    nonisolated static let connectionsKey = "downloads.lanes"
    /// Files this size or smaller stay with WebKit: a moment's work either way.
    nonisolated static let smallest: Int64 = 1 << 20
    nonisolated static let leastPiece: Int64 = 1 << 20
    nonisolated static let mostPieces = 64
    /// Files coming in at once; the rest wait their turn.
    static let atOnce = 3

    /// Connections for each download: Settings › General › Downloads.
    /// 0 is Off: every download stays WebKit's, as before 0.3.1.
    static var connections: Int {
        get {
            let n = Store.settings.object(forKey: connectionsKey) as? Int ?? 4
            return [0, 1, 2, 4, 8].contains(n) ? n : 4
        }
        set { Store.settings.set(newValue, forKey: connectionsKey) }
    }

    /// What WebKit says it is, so the file is asked for as the page was.
    static var userAgent: String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) " + Web.userAgentName
    }

    private let file: URL
    private var path = NWPathMonitor()
    private var online = true
    private var ticking: Timer?
    private var saving: DispatchWorkItem?

    init(file: URL = Store.folder.appendingPathComponent("lanes.json")) {
        self.file = file
        Self.made = true
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([LaneJob.Saved].self, from: $0) } ?? []
        // A job running when Moyur quit goes on by itself; one paused stays so.
        jobs = saved.map { job in
            let made = LaneJob(saved: job)
            if made.state == .running || made.state == .waiting { made.state = .queued }
            return made
        }
        path.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.network(up) } }
        }
        path.start(queue: DispatchQueue(label: "moyur.lanes.path"))
        if jobs.contains(where: { $0.state == .queued }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.next() }
        }
    }

    var active: Bool { jobs.contains { $0.state == .running || $0.state == .queued || $0.state == .waiting } }
    var totals: (received: Int64, total: Int64) {
        jobs.filter { $0.state != .paused && $0.state != .failed }.reduce((0, 0)) { ($0.0 + $1.received, $0.1 + $1.total) }
    }

    // MARK: taking a download over

    /// Whether WebKit's answer is one to take: see the top of this file.
    static func takes(_ response: URLResponse, request: URLRequest?) -> Bool {
        guard connections > 0, let http = response as? HTTPURLResponse, http.statusCode == 200,
              let url = http.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              (http.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased().contains("bytes"),
              http.expectedContentLength > smallest,
              (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity",
              let request, FetchEntry.replayable(request), (request.httpMethod ?? "GET").uppercased() == "GET"
        else { return false }
        return true
    }

    /// The site asked for the first piece; `answer(true)` once it gave it
    /// properly and this download is Moyur's, `answer(false)` to leave it
    /// with WebKit. Never waits more than eight seconds.
    func offer(_ response: URLResponse, request: URLRequest, file: URL, store: WKWebsiteDataStore,
               space: UUID?, profile: UUID, source: URL?, answer: @escaping (Bool) -> Void) {
        guard let http = response as? HTTPURLResponse, let url = http.url else { return answer(false) }
        var headers: [String: String] = [:]
        for name in ["Referer", "Accept-Language", "Accept"] {
            if let value = request.value(forHTTPHeaderField: name) { headers[name] = value }
        }
        let total = http.expectedContentLength
        let job = LaneJob(saved: .init(
            id: UUID(), url: url, headers: headers, name: file.lastPathComponent, destination: file, total: total,
            etag: http.value(forHTTPHeaderField: "ETag"), modified: http.value(forHTTPHeaderField: "Last-Modified"),
            pieces: LaneJob.plan(total, count: max(1, Self.connections)), state: .running, space: space, profile: profile,
            source: source, added: Date(), problem: nil))
        var answered = false
        func say(_ taken: Bool) {
            guard !answered else { return }
            answered = true
            answer(taken)
        }
        cookies(for: url, in: store) { [weak self] cookie in
            guard let self else { return say(false) }
            let wire = LaneWire(job: job, cookie: cookie, probing: true, connections: max(1, Self.connections)) { event in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if case .confirmed = event {
                            // Too late: the wait ran out and WebKit has it.
                            guard !answered else { return }
                            say(true)
                            self.jobs.insert(job, at: 0)
                            self.tick()
                            self.save()
                            return
                        }
                        if !answered {
                            // Not taken: it stays WebKit's, and nothing of this one is left.
                            job.wire?.stop()
                            job.wire = nil
                            try? FileManager.default.removeItem(at: job.part)
                            return say(false)
                        }
                        self.heard(event, for: job)
                    }
                }
            }
            job.wire = wire
            wire.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                guard !answered else { return }
                wire.stop { _ in try? FileManager.default.removeItem(at: job.part) }
                job.wire = nil
                say(false)
            }
        }
    }

    // MARK: running

    private func heard(_ event: LaneWire.Event, for job: LaneJob) {
        guard jobs.contains(where: { $0 === job }) else { return }
        switch event {
        case .confirmed:
            break
        case let .progress(pieces, connections):
            job.pieces = pieces
            job.received = pieces.reduce(0) { $0 + $1.done }
            if job.connections != connections { job.connections = connections }
            saveSoon()
        case let .finished(pieces):
            job.pieces = pieces
            job.received = job.total
            job.wire = nil
            land(job)
        case let .changed(etag, modified, total):
            job.wire = nil
            if job.restarted || total <= 0 {
                job.state = .failed
                job.problem = "The file kept changing on the site while it came in."
            } else {
                // The site has a new version: start it again from nothing,
                // asking for that one from now on.
                job.restarted = true
                job.changed(etag: etag, modified: modified, total: total)
                job.pieces = LaneJob.plan(job.total, count: max(1, Self.connections))
                job.received = 0
                try? FileManager.default.removeItem(at: job.part)
                job.state = .queued
            }
            save()
            next()
        case let .failed(reason, pieces):
            job.pieces = pieces
            job.wire = nil
            job.connections = 0
            job.speed = 0
            // No network: it waits for it rather than failing.
            if !online { job.state = .waiting } else {
                job.state = .failed
                job.problem = reason
            }
            save()
            next()
        }
    }

    /// Every byte in: the file takes its name, beside nothing it would
    /// overwrite, and goes on the Completed list.
    private func land(_ job: LaneJob) {
        let files = FileManager.default
        var target = job.destination
        if files.fileExists(atPath: target.path) {
            target = Browser.free(target.lastPathComponent, in: target.deletingLastPathComponent())
        }
        do {
            try files.moveItem(at: job.part, to: target)
        } catch {
            job.state = .failed
            job.problem = "Moyur couldn\u{2019}t name the file: \(error.localizedDescription)"
            save()
            return next()
        }
        Browser.markDownloaded(target)
        job.landed(at: target)
        jobs.removeAll { $0 === job }
        DistributedNotificationCenter.default().post(name: Notification.Name("com.apple.DownloadFileFinished"), object: target.path)
        let browser = Browsers.all.first { $0.profileID == job.profile } ?? Browsers.all.first
        Shared.loot.add(Keep(name: target.lastPathComponent, from: job.source?.host() ?? job.url.host() ?? "", path: target.path,
                             date: Date(), address: Keep.address(of: job.url)))
        browser?.announce("Saved \(target.lastPathComponent)")
        Shared.fetches.lanes(finished: true)
        save()
        next()
    }

    /// The next ones waiting, up to `atOnce` at a time.
    private func next() {
        guard online else { return }
        for job in jobs.reversed() where job.state == .queued && running < Self.atOnce {
            run(job)
        }
        tick()
    }

    private var running: Int { jobs.filter { $0.state == .running }.count }

    private func run(_ job: LaneJob) {
        guard job.wire == nil else { return }
        guard let store = store(for: job) else {
            job.state = .failed
            job.problem = "The space it was downloaded in is gone."
            return save()
        }
        // The file it was going into, gone meanwhile: from the start again.
        if job.received > 0, !FileManager.default.fileExists(atPath: job.part.path) {
            job.pieces = LaneJob.plan(job.total, count: max(1, Self.connections))
            job.received = 0
        }
        job.state = .running
        job.problem = nil
        cookies(for: job.url, in: store) { [weak self, weak job] cookie in
            guard let self, let job, job.state == .running, job.wire == nil else { return }
            let wire = LaneWire(job: job, cookie: cookie, probing: false, connections: max(1, Self.connections)) { event in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.heard(event, for: job) } }
            }
            job.wire = wire
            wire.start()
        }
    }

    // MARK: what a row does

    func pause(_ job: LaneJob) {
        switch job.state {
        case .running:
            job.state = .paused
            job.speed = 0
            job.connections = 0
            job.wire?.stop { [weak self] pieces in
                job.pieces = pieces
                job.received = pieces.reduce(0) { $0 + $1.done }
                self?.save()
            }
            job.wire = nil
        case .queued, .waiting:
            job.state = .paused
        case .paused, .failed:
            return
        }
        save()
        next()
    }

    func resume(_ job: LaneJob) {
        guard job.state == .paused || job.state == .failed else { return }
        job.state = .queued
        job.problem = nil
        job.restarted = false
        save()
        next()
    }

    /// Stopped and taken off, its half-written file with it.
    func cancel(_ job: LaneJob) {
        job.wire?.stop { _ in try? FileManager.default.removeItem(at: job.part) }
        if job.wire == nil { try? FileManager.default.removeItem(at: job.part) }
        job.wire = nil
        jobs.removeAll { $0 === job }
        Shared.fetches.lanes(finished: false)
        save()
        next()
    }

    /// Ahead of the others waiting.
    func startNow(_ job: LaneJob) {
        guard job.state == .queued || job.state == .paused else { return }
        jobs.removeAll { $0 === job }
        jobs.append(job)
        job.state = .queued
        if running >= Self.atOnce, let last = jobs.first(where: { $0.state == .running && $0 !== job }) {
            last.wire?.stop { pieces in last.pieces = pieces }
            last.wire = nil
            last.state = .queued
        }
        save()
        next()
    }

    /// A space deleted: its downloads go with it.
    func forget(space: UUID) {
        for job in jobs where job.space == space { cancel(job) }
    }

    /// Quitting: every connection stopped and what each piece has written
    /// down, before Moyur goes.
    func quit() {
        for job in jobs {
            if let wire = job.wire {
                job.pieces = wire.stopNow()
                job.received = job.pieces.reduce(0) { $0 + $1.done }
                job.wire = nil
            }
        }
        saving?.cancel()
        write()
    }

    /// At quit, only if it ever ran: nothing is made for it otherwise.
    static func quitting() {
        if made { shared.quit() }
    }

    /// At launch: downloads left coming in when Moyur quit go on.
    static func wake() {
        if FileManager.default.fileExists(atPath: Store.folder.appendingPathComponent("lanes.json").path) { _ = shared }
    }

    private(set) static var made = false

    // MARK: the network

    private func network(_ up: Bool) {
        guard up != online else { return }
        online = up
        if up {
            for job in jobs where job.state == .waiting { job.state = .queued }
            next()
        } else {
            for job in jobs where job.state == .running {
                job.wire?.stop { pieces in
                    job.pieces = pieces
                    job.received = pieces.reduce(0) { $0 + $1.done }
                }
                job.wire = nil
                job.state = .waiting
                job.speed = 0
                job.connections = 0
            }
            save()
        }
    }

    // MARK: speed and the ring

    private func tick() {
        let anyRunning = jobs.contains { $0.state == .running }
        Shared.fetches.lanes(active: active, totals: totals, rows: jobs.count)
        guard anyRunning, ticking == nil else {
            if !anyRunning { ticking?.invalidate(); ticking = nil }
            return
        }
        ticking = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for job in self.jobs {
                    let got = Double(max(0, job.received - job.lastReceived))
                    job.lastReceived = job.received
                    job.speed = job.state == .running ? (job.speed == 0 ? got : job.speed * 0.7 + got * 0.3) : 0
                }
                self.tick()
            }
        }
    }

    // MARK: kept

    private func saveSoon() {
        guard saving == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.saving = nil
            self?.write()
        }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func save() {
        saving?.cancel()
        saving = nil
        write()
    }

    private func write() {
        let data = try? JSONEncoder().encode(jobs.map(\.saved))
        if jobs.isEmpty { try? FileManager.default.removeItem(at: file) } else { try? data?.write(to: file, options: .atomic) }
    }

    // MARK: where it was asked from

    private func store(for job: LaneJob) -> WKWebsiteDataStore? {
        if let space = job.space {
            guard Spaces.known[space] != nil else { return nil }
            return Spaces.store(for: space)
        }
        guard job.profile == Profile.personalID || Profiles.read().contains(where: { $0.id == job.profile }) else { return nil }
        return Profiles.store(job.profile)
    }

    /// The Cookie header the space's store has for `url`, never kept.
    private func cookies(for url: URL, in store: WKWebsiteDataStore, then: @escaping (String?) -> Void) {
        store.httpCookieStore.getAllCookies { all in
            let now = Date()
            let host = (url.host ?? "").lowercased()
            let path = url.path.isEmpty ? "/" : url.path
            let secure = url.scheme?.lowercased() == "https"
            let fits = all.filter { cookie in
                if let expires = cookie.expiresDate, expires < now { return false }
                if cookie.isSecure && !secure { return false }
                let domain = cookie.domain.lowercased()
                let matches = domain.hasPrefix(".")
                    ? host == String(domain.dropFirst()) || host.hasSuffix(domain)
                    : host == domain
                guard matches else { return false }
                let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
                return path.hasPrefix(cookiePath)
            }
            then(HTTPCookie.requestHeaderFields(with: fits)["Cookie"])
        }
    }
}

// MARK: - drawn

/// A row in Downloads for one of Moyur's own: how much, how fast, how long
/// to go, and how many connections; Pause, Resume, Start Now and Cancel as
/// buttons.
struct LaneRow: View {
    @ObservedObject var job: LaneJob
    let lanes: Lanes

    private var amounts: String {
        let got = ByteCountFormatter.string(fromByteCount: job.received, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: job.total, countStyle: .file)
        return "\(got) of \(total)"
    }

    private var said: String {
        switch job.state {
        case .running:
            var parts = [amounts]
            if job.speed > 1 { parts.append(ByteCountFormatter.string(fromByteCount: Int64(job.speed), countStyle: .file) + "/s") }
            if let left = job.secondsLeft { parts.append(Self.left(left)) }
            if job.connections > 1 { parts.append("\(job.connections) connections") }
            return parts.joined(separator: " · ")
        case .queued: return "Waiting its turn · " + amounts
        case .paused: return "Paused · " + amounts
        case .waiting: return "Waiting for the network · " + amounts
        case .failed: return "Stopped · " + amounts
        }
    }

    static func left(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : seconds >= 60 ? [.minute, .second] : [.second]
        formatter.maximumUnitCount = 2
        return (formatter.string(from: seconds) ?? "") + " left"
    }

    private var icon: String {
        switch job.state {
        case .running, .queued: "arrow.down.circle"
        case .paused: "pause.circle"
        case .waiting: "wifi.exclamationmark"
        case .failed: "exclamationmark.circle"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 7) {
                    Capsule()
                        .fill(Palette.hairline)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Palette.ink.opacity(0.6)).frame(width: 68 * job.fraction)
                        }
                        .frame(width: 68, height: 3)
                    Text(said)
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                if job.state == .failed, let problem = job.problem {
                    Text(problem)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                HStack(spacing: 4) {
                    switch job.state {
                    case .running:
                        Quick("Pause") { lanes.pause(job) }
                    case .queued:
                        Quick("Start Now") { lanes.startNow(job) }
                        Quick("Pause") { lanes.pause(job) }
                    case .waiting:
                        Quick("Pause") { lanes.pause(job) }
                    case .paused, .failed:
                        Quick("Resume") { lanes.resume(job) }
                            .help("Go on from where it stopped")
                    }
                    Quick(job.state == .paused || job.state == .failed ? "Remove" : "Cancel") { lanes.cancel(job) }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu { if let address = Keep.address(of: job.url) { DownloadsPanel.CopyAddress(address: address) } }
    }
}

/// Settings › General › Downloads › Connections for each download.
struct LanesPicker: View {
    @AppStorage(Lanes.connectionsKey, store: Store.settings) private var count = 4

    var body: some View {
        Picker("Connections for each download", selection: $count) {
            ForEach([1, 2, 4, 8], id: \.self) { Text("\($0)").tag($0) }
            Divider()
            Text("Off").tag(0)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}
