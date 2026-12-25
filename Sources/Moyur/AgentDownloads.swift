import WebKit

// What agents' tabs download (spec: the files tool, and section 10). Each
// file goes into a folder of its own inside your downloads folder, "Moyur
// Agent", and nowhere else. It is marked as downloaded from the web, so
// macOS checks it before it first opens, and it is never opened. It doesn't
// join your Downloads list. Each session sees its own files as d1, d2… with
// `files downloads`, and each is a line in its activity log. `files save`
// copies one into a folder you allowed in Settings › AI and agents, never over a
// file that's there. 100 MB a file and 20 files a session at most: more is
// refused, and a file that grows past the limit is stopped and its part
// removed.

@MainActor
final class AgentDownloads: NSObject, WKDownloadDelegate {
    static let shared = AgentDownloads()
    static let mostBytes: Int64 = 100 * 1024 * 1024
    static let mostASession = 20
    static let folderName = "Moyur Agent"

    enum State: String { case downloading, done, failed, refused }

    final class Item {
        let id: String
        let session: UUID
        let from: String
        let folder: URL
        let started = Date()
        var name = ""
        var file: URL?
        var state = State.downloading
        var why: String?
        var bytes: Int64 = 0
        var expected: Int64 = -1
        var watch: NSKeyValueObservation?

        init(id: String, session: UUID, from: String, folder: URL) {
            self.id = id
            self.session = session
            self.from = from
            self.folder = folder
        }
    }

    private var items: [Item] = []
    /// The downloads under way, held until they end: WebKit keeps none.
    private var going: [ObjectIdentifier: (download: WKDownload, item: Item)] = [:]

    /// The folder agents' files go into.
    static var folder: URL { Shared.prefs.downloads.appendingPathComponent(folderName, isDirectory: true) }

    /// A download in an agent's tab, as it starts: kept for its session,
    /// or refused when the tab has none or the session has had its 20.
    func take(_ download: WKDownload, in tab: Tab) {
        guard let session = AgentControl.shared.session(owning: tab.id) else {
            AgentControl.log.notice("a download in an agent's tab with no session was refused")
            return download.cancel { _ in }
        }
        let mine = items.filter { $0.session == session.id }
        let source = download.originalRequest?.url
        let from = source.map { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? AgentRules.url($0.absoluteString) : "made by the page" } ?? ""
        let item = Item(id: "d\(mine.count + 1)", session: session.id, from: from, folder: Self.folder)
        items.append(item)
        guard mine.count < Self.mostASession else {
            end(item, .refused, why: "\(Self.mostASession) downloads a session at most")
            return download.cancel { _ in }
        }
        download.delegate = self
        going[ObjectIdentifier(download)] = (download, item)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        guard let item = going[ObjectIdentifier(download)]?.item else { return completionHandler(nil) }
        if response.expectedContentLength > Self.mostBytes {
            end(item, .refused, why: "larger than 100 MB")
            forget(download)
            return completionHandler(nil)
        }
        item.expected = response.expectedContentLength
        do {
            try FileManager.default.createDirectory(at: item.folder, withIntermediateDirectories: true)
        } catch {
            end(item, .failed, why: "the folder couldn't be made")
            forget(download)
            return completionHandler(nil)
        }
        let file = Browser.free(Self.name(suggestedFilename), in: item.folder)
        item.name = file.lastPathComponent
        item.file = file
        item.watch = download.progress.observe(\.completedUnitCount) { [weak self] progress, _ in
            let bytes = progress.completedUnitCount
            Task { @MainActor in self?.grew(download, to: bytes) }
        }
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = going[ObjectIdentifier(download)]?.item else { return }
        forget(download)
        guard item.state == .downloading, let file = item.file else { return }
        Browser.markDownloaded(file)
        item.bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? item.bytes
        end(item, .done)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let item = going[ObjectIdentifier(download)]?.item else { return }
        forget(download)
        if item.state == .downloading { end(item, .failed, why: String(error.localizedDescription.prefix(120))) }
        removePart(item)
    }

    /// A file the page said was small that turns out not to be.
    private func grew(_ download: WKDownload, to bytes: Int64) {
        guard let item = going[ObjectIdentifier(download)]?.item, item.state == .downloading else { return }
        item.bytes = bytes
        guard bytes > Self.mostBytes else { return }
        end(item, .refused, why: "grew past 100 MB")
        forget(download)
        download.cancel { _ in }
        removePart(item)
    }

    private func forget(_ download: WKDownload) {
        if let item = going[ObjectIdentifier(download)]?.item {
            item.watch?.invalidate()
            item.watch = nil
        }
        going[ObjectIdentifier(download)] = nil
    }

    private func removePart(_ item: Item) {
        guard item.state != .done, let file = item.file else { return }
        try? FileManager.default.removeItem(at: file)
    }

    private func end(_ item: Item, _ state: State, why: String? = nil) {
        item.state = state
        item.why = why
        AgentControl.shared.downloaded(item)
    }

    /// A name a page gave, as a file here may have it: its last part only,
    /// not hidden, and something.
    nonisolated static func name(_ suggested: String) -> String {
        var name = (suggested as NSString).lastPathComponent
            .components(separatedBy: CharacterSet(charactersIn: ":/\\").union(.controlCharacters)).joined(separator: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "download" : String(name.prefix(200))
    }

    // MARK: - for an agent

    /// A session's files, as `files downloads` lists them, the latest last.
    func list(for session: UUID) -> [[String: Any]] {
        items.filter { $0.session == session }.map { item in
            var out: [String: Any] = ["id": item.id, "name": item.name, "state": item.state.rawValue, "from": item.from,
                                      "bytes": item.bytes, "ago": Int(-item.started.timeIntervalSinceNow)]
            if item.state == .done, let file = item.file { out["path"] = file.path }
            if item.state == .downloading, item.expected > 0 { out["expected"] = item.expected }
            if let why = item.why { out["why"] = why }
            return out
        }
    }

    /// `files save`: a finished file copied to `path`, inside a folder the
    /// person allowed (Folders agents can use), never over a file
    /// that's there and never under a hidden name. The copy keeps its mark.
    func save(_ id: String, to path: String, for session: UUID) throws -> String {
        guard let item = items.first(where: { $0.session == session && $0.id == id }) else {
            let ids = items.filter { $0.session == session }.map(\.id)
            throw AgentRefusal(code: "no_download", message: "No download \(id)", hint: ids.isEmpty ? "files downloads lists them" : "yours: " + ids.joined(separator: ", "))
        }
        guard item.state == .done, let file = item.file, FileManager.default.fileExists(atPath: file.path) else {
            throw AgentRefusal(code: "not_done", message: "\(id) is \(item.state.rawValue)" + (item.why.map { ": " + $0 } ?? ""))
        }
        let folders = AgentRules.uploadFolders.map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL.path
        }
        guard !folders.isEmpty else {
            throw AgentRefusal(code: "no_folders", message: "no folder to save into", hint: "the person can allow a folder in Settings › AI and agents")
        }
        let given = (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        guard given.hasPrefix("/") else { throw AgentRefusal(code: "bad_path", message: "not a full path", hint: "such as ~/Projects/site/data.csv") }
        var target = URL(fileURLWithPath: given).standardizedFileURL
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder), isFolder.boolValue {
            target.appendPathComponent(item.name)
        }
        // The folder it goes into, links followed, must be an allowed one or
        // inside it; the name is the agent's, but never a hidden one.
        let parent = target.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        guard let folder = folders.first(where: { parent == $0 || parent.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }),
              !(parent.dropFirst(folder.count).split(separator: "/") + [Substring(target.lastPathComponent)]).contains(where: { $0.hasPrefix(".") }) else {
            throw AgentRefusal(code: "not_allowed_folder", message: "not in a folder the person allowed",
                               hint: "allowed: " + folders.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: ", "))
        }
        let destination = URL(fileURLWithPath: parent).appendingPathComponent(target.lastPathComponent)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw AgentRefusal(code: "exists", message: "a file is there already", hint: "save it under another name")
        }
        var isParent: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent, isDirectory: &isParent), isParent.boolValue else {
            throw AgentRefusal(code: "no_folder", message: "no such folder")
        }
        do {
            try FileManager.default.copyItem(at: file, to: destination)
        } catch {
            throw AgentRefusal(code: "not_saved", message: String(error.localizedDescription.prefix(160)))
        }
        Browser.markDownloaded(destination)
        return destination.path
    }
}
