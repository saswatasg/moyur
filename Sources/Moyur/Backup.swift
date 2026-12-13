import AppKit
import CommonCrypto
import CryptoKit
import UniformTypeIdentifiers

// Back Up and Restore (Moyur 1.3.0): everything Moyur keeps, in one file
// the person keeps, for a new Mac or a fresh start. Settings › Sync and
// other devices, and the welcome's Bring Things Over page.
//
// In a backup: Moyur's own folder as it is (spaces, pins and their
// folders, bookmarks, history in full, Notes, open tabs, themes, profiles,
// extensions) and its settings. Never in one: passwords (Apple Passwords
// keeps them, through iCloud Keychain), cookies and sign-ins, downloads,
// the iCloud ledger, what can be fetched again (icons, AI models).
//
// The file: "MOYURBAK", a format byte, then 0 and the contents, or 1 and
// the contents locked with a password: a salt, the PBKDF2 rounds and an
// AES-GCM box (key: PBKDF2-SHA256 of the password). The contents: a binary
// property list, compressed with LZFSE.
//
// Restoring writes the backup beside Moyur's folder and relaunches; the
// next launch, before anything reads a file or a setting, sets what was
// there aside, in a folder of its own, and puts the backup in its place
// (`finishRestore`).

enum Backup {
    static let fileExtension = "moyurbackup"
    static let magic = Data("MOYURBAK".utf8)
    static let format: UInt8 = 1
    static let rounds: UInt32 = 600_000
    /// A file bigger than this stays out: a backup is for what Moyur
    /// knows, not for a stray giant.
    static let largest = 64 << 20

    struct Contents: Codable, Equatable {
        var made: Date
        var version: String
        var mac: String
        /// By path inside Moyur's folder.
        var files: [String: Data]
        /// The settings, as a property list.
        var settings: Data
    }

    enum Trouble: Error, Equatable {
        case notABackup
        case newer
        case needsPassword
        case wrongPassword
        case unreadable
    }

    // MARK: what goes in

    /// Top-level names in Moyur's folder that stay out: fetched again,
    /// this Mac's alone, or not Moyur's to carry.
    static let left: Set<String> = [
        "icons", "Downloads", "AI", "Agent", "DevTools", "Import", "NativeMessagingHosts",
        "bench.sock", "crash.log", "icloud.json", ".restore", ".DS_Store",
        // Downloads stay on each Mac: their list and what each one has
        // so far point at files that aren't in a backup.
        "downloads.json", "lanes.json",
    ]

    static func leftOut(_ name: String) -> Bool {
        left.contains(name) || name.hasPrefix("sync-") || name.contains(".unreadable-")
    }

    /// Settings that stay this Mac's: macOS's and WebKit's own, the
    /// window frames, and whether this Mac syncs or updates.
    static func keepsOwn(_ key: String) -> Bool {
        ["NS", "Apple", "WebKit", "com.apple.", "icloud.", "sync.", "update.", "test."].contains { key.hasPrefix($0) }
    }

    /// Every file in `folder` a backup carries, by its path there.
    static func files(in folder: URL, manager: FileManager = .default) -> [String: Data] {
        var out: [String: Data] = [:]
        guard let top = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return out }
        for item in top where !leftOut(item.lastPathComponent) {
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
            var found: [URL] = []
            if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let walk = manager.enumerator(at: item, includingPropertiesForKeys: Array(keys))
                while let next = walk?.nextObject() as? URL { found.append(next) }
            } else {
                found.append(item)
            }
            for file in found {
                guard let values = try? file.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      (values.fileSize ?? 0) <= largest,
                      file.lastPathComponent != ".DS_Store",
                      let data = try? Data(contentsOf: file)
                else { continue }
                let path = String(file.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count + 1))
                out[path] = data
            }
        }
        return out
    }

    /// Moyur's settings a backup carries.
    static func settings(_ store: UserDefaults = Store.settings, domain: String = Store.settingsDomain) -> [String: Any] {
        (store.persistentDomain(forName: domain) ?? [:]).filter { !keepsOwn($0.key) }
    }

    // MARK: the file

    static func pack(_ contents: Contents, password: String?) throws -> Data {
        let list = try PropertyListEncoder.binary.encode(contents)
        let squeezed = try (list as NSData).compressed(using: .lzfse) as Data
        var out = magic
        out.append(format)
        guard let password, !password.isEmpty else {
            out.append(0)
            out.append(squeezed)
            return out
        }
        var salt = Data(count: 16)
        let made = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard made == errSecSuccess else { throw Trouble.unreadable }
        let key = try derive(password, salt: salt, rounds: rounds)
        guard let box = try AES.GCM.seal(squeezed, using: key).combined else { throw Trouble.unreadable }
        out.append(1)
        out.append(salt)
        withUnsafeBytes(of: rounds.bigEndian) { out.append(contentsOf: $0) }
        out.append(box)
        return out
    }

    /// Whether the file is a backup, and whether it is locked.
    static func locked(_ data: Data) throws -> Bool {
        guard data.count > magic.count + 2, data.prefix(magic.count) == magic else { throw Trouble.notABackup }
        let bytes = [UInt8](data.dropFirst(magic.count).prefix(2))
        guard bytes[0] <= format else { throw Trouble.newer }
        switch bytes[1] {
        case 0: return false
        case 1: return true
        default: throw Trouble.notABackup
        }
    }

    static func unpack(_ data: Data, password: String?) throws -> Contents {
        let isLocked = try locked(data)
        var body = Data(data.dropFirst(magic.count + 2))
        if isLocked {
            guard let password, !password.isEmpty else { throw Trouble.needsPassword }
            guard body.count > 16 + 4 + 28 else { throw Trouble.unreadable }
            let salt = body.prefix(16)
            let rounds = body.dropFirst(16).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            guard (1_000...10_000_000).contains(rounds) else { throw Trouble.unreadable }
            let key = try derive(password, salt: Data(salt), rounds: rounds)
            guard let box = try? AES.GCM.SealedBox(combined: body.dropFirst(20)),
                  let opened = try? AES.GCM.open(box, using: key)
            else { throw Trouble.wrongPassword }
            body = opened
        }
        guard let list = try? (body as NSData).decompressed(using: .lzfse) as Data,
              let contents = try? PropertyListDecoder().decode(Contents.self, from: list)
        else { throw Trouble.unreadable }
        return contents
    }

    static func derive(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        let secret = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            secret.withUnsafeBufferPointer { pass in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     pass.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) }, pass.count,
                                     saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                     &key, key.count)
            }
        }
        guard status == kCCSuccess else { throw Trouble.unreadable }
        return SymmetricKey(data: key)
    }

    // MARK: restoring

    /// Where a restore waits for the next launch.
    static func waiting(in folder: URL) -> URL { folder.appendingPathComponent(".restore", isDirectory: true) }

    /// The backup written beside Moyur's folder, to be put in place at the
    /// next launch.
    static func stage(_ contents: Contents, in folder: URL, manager: FileManager = .default) throws {
        let staging = waiting(in: folder)
        try? manager.removeItem(at: staging)
        let files = staging.appendingPathComponent("files", isDirectory: true)
        try manager.createDirectory(at: files, withIntermediateDirectories: true)
        for (path, data) in contents.files {
            // Only inside the folder: a path climbing out of it is no
            // path of Moyur's.
            let target = files.appendingPathComponent(path).standardizedFileURL
            guard target.path.hasPrefix(files.standardizedFileURL.path + "/"), !path.contains("..") else { continue }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        try contents.settings.write(to: staging.appendingPathComponent("settings.plist"))
        try Data().write(to: staging.appendingPathComponent("ready"))
    }

    /// At launch, before anything reads: a restore waiting is put in
    /// place, what was there set aside in `aside`. Returns that folder.
    @discardableResult
    static func finishRestore(folder: URL = Store.folder, store: UserDefaults = Store.settings,
                              domain: String = Store.settingsDomain, manager: FileManager = .default,
                              now: Date = Date()) -> URL? {
        let staging = waiting(in: folder)
        guard manager.fileExists(atPath: staging.appendingPathComponent("ready").path) else {
            // Half written (Moyur stopped while it was): never used.
            if manager.fileExists(atPath: staging.path) { try? manager.removeItem(at: staging) }
            return nil
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = format.string(from: now)
        let aside = folder.deletingLastPathComponent()
            .appendingPathComponent("\(folder.lastPathComponent) before restore \(stamp)", isDirectory: true)
        try? manager.createDirectory(at: aside, withIntermediateDirectories: true)
        for item in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where !leftOut(item.lastPathComponent) {
            try? manager.moveItem(at: item, to: aside.appendingPathComponent(item.lastPathComponent))
        }
        let files = staging.appendingPathComponent("files", isDirectory: true)
        for item in (try? manager.contentsOfDirectory(at: files, includingPropertiesForKeys: nil)) ?? [] {
            try? manager.moveItem(at: item, to: folder.appendingPathComponent(item.lastPathComponent))
        }
        // The settings: the old ones kept aside, the backup's in their place.
        let before = store.persistentDomain(forName: domain) ?? [:]
        if let old = try? PropertyListSerialization.data(fromPropertyList: before, format: .binary, options: 0) {
            try? old.write(to: aside.appendingPathComponent("settings.plist"))
        }
        if let data = try? Data(contentsOf: staging.appendingPathComponent("settings.plist")),
           let theirs = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            var next = before.filter { keepsOwn($0.key) }
            for (key, value) in theirs where !keepsOwn(key) { next[key] = value }
            store.setPersistentDomain(next, forName: domain)
        }
        try? manager.removeItem(at: staging)
        return aside
    }
}

extension PropertyListEncoder {
    static var binary: PropertyListEncoder {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }
}

// MARK: - the buttons

@MainActor
enum BackupPanel {
    static var type: UTType { UTType(filenameExtension: Backup.fileExtension, conformingTo: .data) ?? .data }

    /// Back Up…: where, then an optional password, then the file.
    static func backUp(_ browser: Browser) {
        let panel = NSSavePanel()
        panel.title = "Back Up Moyur"
        panel.message = "One file with your spaces, pins, bookmarks, history, Notes, themes and settings."
        panel.nameFieldStringValue = "Moyur Backup \(Date().formatted(.iso8601.year().month().day())).\(Backup.fileExtension)"
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let password = askNewPassword() else { return }
        // Everything Moyur is holding, on the disk first.
        Browsers.flush()
        NotesStore.shared.flush()
        Disk.drain()
        let folder = Store.folder
        let settings = Backup.settings()
        guard let plist = try? PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0) else {
            browser.announce("Moyur couldn't read its settings to back them up")
            return
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let mac = Sync.macName
        browser.announce("Backing up…")
        Task.detached(priority: .userInitiated) {
            let contents = Backup.Contents(made: Date(), version: version, mac: mac,
                                           files: Backup.files(in: folder), settings: plist)
            let result = Result { try Backup.pack(contents, password: password).write(to: url, options: .atomic) }
            await MainActor.run {
                switch result {
                case .success: browser.announce("Backed up to \(url.lastPathComponent)")
                case .failure: browser.announce("Moyur couldn't write the backup there")
                }
            }
        }
    }

    /// Restore…: the file, its password if it has one, a last word, and a
    /// relaunch. `before` runs just before the relaunch (the welcome's
    /// switches, taking effect).
    static func restore(_ browser: Browser, before: @escaping () -> Void = {}) {
        let panel = NSOpenPanel()
        panel.title = "Restore Moyur from a Backup"
        panel.allowedContentTypes = [type]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let isLocked: Bool
        do {
            isLocked = try Backup.locked(data)
        } catch Backup.Trouble.newer {
            return tell("This backup is from a newer Moyur", "Update Moyur, then restore it.")
        } catch {
            return tell("That isn't a Moyur backup", "Choose a file made with Back Up….")
        }
        var password: String?
        var contents: Backup.Contents?
        var note = "It was locked with a password when it was made."
        while contents == nil {
            if isLocked {
                guard let typed = askPassword(note) else { return }
                password = typed
            }
            do {
                contents = try Backup.unpack(data, password: password)
            } catch Backup.Trouble.wrongPassword {
                note = "That password doesn't open it. Try again."
            } catch {
                return tell("Moyur couldn't read this backup", "The file may be damaged or incomplete.")
            }
        }
        guard let contents else { return }
        let alert = NSAlert()
        alert.messageText = "Restore the backup from \(contents.made.formatted(date: .long, time: .shortened))?"
        alert.informativeText = "Moyur's spaces, pins, bookmarks, history, Notes, themes and settings on this Mac are replaced by the backup's (from \(contents.mac), Moyur \(contents.version)). What is here now is kept in a folder beside Moyur's. Passwords and sign-ins aren't in a backup. Moyur restarts."
        alert.addButton(withTitle: "Restore and Restart")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try Backup.stage(contents, in: Store.folder)
        } catch {
            try? FileManager.default.removeItem(at: Backup.waiting(in: Store.folder))
            return tell("Moyur couldn't restore the backup", "Nothing on this Mac was changed.")
        }
        before()
        Updater.shared.relaunch()
    }

    private static func tell(_ title: String, _ line: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = line
        alert.runModal()
    }

    /// The password for a new backup, typed twice; "" for none, nil for
    /// Cancel.
    private static func askNewPassword() -> String? {
        var note = "Leave it empty and anyone with the file can open it. With one, nobody can open it without it, and Moyur can't get it back if it's forgotten."
        while true {
            let alert = NSAlert()
            alert.messageText = "Lock the backup with a password?"
            alert.informativeText = note
            let first = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
            first.placeholderString = "Password (optional)"
            let again = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            again.placeholderString = "Again"
            let stack = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54))
            stack.addSubview(first)
            stack.addSubview(again)
            alert.accessoryView = stack
            alert.addButton(withTitle: "Back Up")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = first
            first.nextKeyView = again
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            if first.stringValue == again.stringValue { return first.stringValue }
            note = "The two didn't match. Type it again, or leave both empty."
        }
    }

    private static func askPassword(_ note: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "This backup needs its password"
        alert.informativeText = note
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Password"
        alert.accessoryView = field
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}
