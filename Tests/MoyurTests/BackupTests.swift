import Foundation
import XCTest
@testable import Moyur

/// Back Up and Restore (Backup.swift): the file, plain or locked, what goes
/// in it and what stays, and a restore put in place at launch.
final class BackupTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("backup-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func contents(_ files: [String: Data] = ["history.json": Data("[]".utf8)]) throws -> Backup.Contents {
        let settings = try PropertyListSerialization.data(fromPropertyList: ["look": "dark"], format: .binary, options: 0)
        return Backup.Contents(made: Date(timeIntervalSince1970: 1_900_000_000), version: "1.3.0", mac: "Test Mac",
                               files: files, settings: settings)
    }

    func testAPlainBackupRoundTrips() throws {
        let made = try contents()
        let file = try Backup.pack(made, password: "")
        XCTAssertFalse(try Backup.locked(file))
        XCTAssertEqual(try Backup.unpack(file, password: nil), made)
    }

    func testALockedBackupNeedsItsPassword() throws {
        let made = try contents(["notes.json": Data("a note nobody else reads".utf8)])
        let file = try Backup.pack(made, password: "pässword")
        XCTAssertTrue(try Backup.locked(file))
        XCTAssertNil(file.range(of: Data("nobody else".utf8)), "nothing readable in a locked file")
        XCTAssertThrowsError(try Backup.unpack(file, password: nil)) { XCTAssertEqual($0 as? Backup.Trouble, .needsPassword) }
        XCTAssertThrowsError(try Backup.unpack(file, password: "wrong")) { XCTAssertEqual($0 as? Backup.Trouble, .wrongPassword) }
        // The same password typed in either Unicode form opens it.
        XCTAssertEqual(try Backup.unpack(file, password: "pa\u{0308}ssword"), made)
    }

    func testOtherFilesAreNotBackups() {
        XCTAssertThrowsError(try Backup.locked(Data("hello, this is not a backup".utf8))) {
            XCTAssertEqual($0 as? Backup.Trouble, .notABackup)
        }
        var newer = Backup.magic
        newer.append(contentsOf: [Backup.format + 1, 0, 1, 2, 3])
        XCTAssertThrowsError(try Backup.locked(newer)) { XCTAssertEqual($0 as? Backup.Trouble, .newer) }
    }

    func testWhatGoesInAndWhatStaysOut() throws {
        let folder = root.appendingPathComponent("Moyur", isDirectory: true)
        let files = FileManager.default
        for (path, text) in ["history.json": "[]", "Theme/art.png": "png", "Extensions/x/manifest.json": "{}",
                             "icons/a.png": "icon", "Downloads/film.mp4": "film", "icloud.json": "{}",
                             "sync-app.json": "{}", "bench.sock": "", "history.unreadable-1.json": "?"] {
            let file = folder.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        XCTAssertEqual(Set(Backup.files(in: folder).keys), ["history.json", "Theme/art.png", "Extensions/x/manifest.json"])
        XCTAssertTrue(Backup.keepsOwn("icloud.sync"))
        XCTAssertTrue(Backup.keepsOwn("NSWindow Frame search"))
        XCTAssertFalse(Backup.keepsOwn("moyur.theme"))
    }

    func testTheSettingsGoAsAPropertyListWithoutThisMacsOwn() throws {
        let domain = "backup-tests-\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { store.removePersistentDomain(forName: domain) }
        store.setPersistentDomain(["moyur.theme": "plain", "look": "dark", "icloud.sync": true, "update.install": true,
                                   "NSWindow Frame search": "0 0 10 10", "moyur.themes.custom": Data([1, 2]),
                                   "history.cleared.history.json": Date()], forName: domain)
        let settings = Backup.settings(store, domain: domain)
        XCTAssertEqual(Set(settings.keys), ["moyur.theme", "look", "moyur.themes.custom", "history.cleared.history.json"])
        XCTAssertNoThrow(try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0))
    }

    func testARestoreIsPutInPlaceAtLaunchAndWhatWasThereKept() throws {
        let folder = root.appendingPathComponent("Moyur", isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: folder.appendingPathComponent("icons"), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: folder.appendingPathComponent("history.json"))
        try Data("old note".utf8).write(to: folder.appendingPathComponent("notes.json"))
        try Data("icon".utf8).write(to: folder.appendingPathComponent("icons/a.png"))
        let domain = "backup-tests-\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { store.removePersistentDomain(forName: domain) }
        store.setPersistentDomain(["look": "light", "icloud.sync": true, "old.only": 1], forName: domain)

        let made = try contents(["history.json": Data("new".utf8), "Theme/art.png": Data("png".utf8)])
        try Backup.stage(made, in: folder)
        // Not yet: only the next launch puts it in place.
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("history.json"), encoding: .utf8), "old")

        let aside = try XCTUnwrap(Backup.finishRestore(folder: folder, store: store, domain: domain))
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("history.json"), encoding: .utf8), "new")
        XCTAssertTrue(files.fileExists(atPath: folder.appendingPathComponent("Theme/art.png").path))
        XCTAssertFalse(files.fileExists(atPath: folder.appendingPathComponent("notes.json").path), "the backup had none")
        XCTAssertTrue(files.fileExists(atPath: folder.appendingPathComponent("icons/a.png").path), "fetched-again things stay")
        XCTAssertEqual(try String(contentsOf: aside.appendingPathComponent("notes.json"), encoding: .utf8), "old note")
        XCTAssertTrue(files.fileExists(atPath: aside.appendingPathComponent("settings.plist").path))
        XCTAssertFalse(files.fileExists(atPath: Backup.waiting(in: folder).path))
        let settings = store.persistentDomain(forName: domain) ?? [:]
        XCTAssertEqual(settings["look"] as? String, "dark")
        XCTAssertEqual(settings["icloud.sync"] as? Bool, true, "whether this Mac syncs stays its own")
        XCTAssertNil(settings["old.only"])
        XCTAssertNil(Backup.finishRestore(folder: folder, store: store, domain: domain), "once")
    }

    func testAHalfWrittenRestoreIsNeverUsed() throws {
        let folder = root.appendingPathComponent("Moyur", isDirectory: true)
        let staging = Backup.waiting(in: folder).appendingPathComponent("files")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("half".utf8).write(to: staging.appendingPathComponent("history.json"))
        XCTAssertNil(Backup.finishRestore(folder: folder, store: .standard, domain: "unused-\(UUID().uuidString)"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Backup.waiting(in: folder).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("history.json").path))
    }

    func testAPathClimbingOutOfTheFolderIsDropped() throws {
        let folder = root.appendingPathComponent("Moyur", isDirectory: true)
        try Backup.stage(try contents(["../outside.txt": Data("x".utf8), "ok.json": Data("{}".utf8)]), in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("outside.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Backup.waiting(in: folder).appendingPathComponent("outside.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: Backup.waiting(in: folder).appendingPathComponent("files/ok.json").path))
    }
}
