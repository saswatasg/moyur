import CryptoKit
import Foundation
import SwiftUI

// Whether a password is one of those known from leaks, asked of Have I Been
// Pwned's list of them (some hundreds of millions).
//
// The password never leaves the Mac, nor does the site or the name. It is
// scrambled here (SHA-1), and the first five of the forty characters that
// makes are sent. Hundreds of passwords share any five, and the list answers
// with all of theirs; which of them is yours, if any, is found here.
//
// Asked when Moyur has the password in hand anyway: as one is saved or
// filled in, and with Check for Leaks in Passwords. Nothing reads the
// keychain by itself in the background.
//
// Settings › Passwords and autofill › Warn about leaked passwords.

@MainActor
final class PasswordLeaks: ObservableObject {
    static let shared = PasswordLeaks()
    nonisolated static let key = "passwords.leaks"
    private static let foundKey = "passwords.leaks.found"
    private let store = Store.settings

    var on: Bool {
        get { store.object(forKey: Self.key) as? Bool ?? true }
        set {
            objectWillChange.send()
            if newValue { store.removeObject(forKey: Self.key) } else { store.set(false, forKey: Self.key) }
        }
    }

    /// The accounts whose password was in a leak, scrambled: the file says
    /// that some are, never whose.
    @Published private(set) var found: Set<String>
    /// While Check for Leaks runs: how many are looked up, of how many.
    @Published private(set) var progress: (done: Int, of: Int)?

    private init() { found = Set(store.stringArray(forKey: Self.foundKey) ?? []) }

    private static func tag(_ host: String, _ user: String) -> String {
        SHA256.hash(data: Data("moyur\u{0}\(host)\u{0}\(user)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    func leaked(_ login: Kept) -> Bool { found.contains(Self.tag(login.host, login.user)) }

    private func mark(_ host: String, _ user: String, _ leaked: Bool) {
        let tag = Self.tag(host, user)
        guard found.contains(tag) != leaked else { return }
        if leaked { found.insert(tag) } else { found.remove(tag) }
        store.set(found.sorted(), forKey: Self.foundKey)
    }

    /// The account is gone, or has another password now.
    func forget(host: String, user: String) { mark(host, user, false) }

    // MARK: - asking

    /// As one is saved or filled in. `then` hears only of one that leaked,
    /// and the first time only: a sign-in every day isn't nagged every day.
    func look(host: String, user: String, password: String, then: @escaping @MainActor () -> Void) {
        guard on, !password.isEmpty else { return }
        let known = found.contains(Self.tag(host, user))
        Task {
            guard let leaked = await Self.leaked(password) else { return }
            mark(host, user, leaked)
            if leaked, !known { then() }
        }
    }

    /// Check for Leaks: every password kept, once you have proved you are
    /// you. Answers how many leaked, and how many couldn't be asked about.
    func checkAll(_ all: [Kept], then: @escaping @MainActor (Int, Int) -> Void) {
        guard progress == nil, !all.isEmpty else { return }
        progress = (0, all.count)
        Task {
            var bad = 0, unasked = 0
            // The same password on two sites is asked about once.
            var answers: [String: Bool] = [:]
            for login in all {
                if let secret = Vault.secret(of: login) {
                    let name = Self.scrambled(secret)
                    var answer = answers[name]
                    if answer == nil { answer = await Self.leaked(secret) }
                    if let answer {
                        answers[name] = answer
                        mark(login.host, login.user, answer)
                        if answer { bad += 1 }
                    } else { unasked += 1 }
                } else { unasked += 1 }
                progress = ((progress?.done ?? 0) + 1, all.count)
            }
            progress = nil
            then(bad, unasked)
        }
    }

    nonisolated static func scrambled(_ password: String) -> String {
        Insecure.SHA1.hash(data: Data(password.utf8)).map { String(format: "%02X", $0) }.joined()
    }

    /// Where the list is; a test's own, on a --test run.
    nonisolated(unsafe) static var service = "https://api.pwnedpasswords.com/range/"

    /// nil when it couldn't be asked.
    nonisolated static func leaked(_ password: String) async -> Bool? {
        let name = scrambled(password)
        guard let url = URL(string: service + name.prefix(5)) else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 12
        ProxyNetwork.stamp(configuration)
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        // The answer padded to a like length, so its size says nothing.
        request.setValue("true", forHTTPHeaderField: "Add-Padding")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return holds(name, in: String(decoding: data, as: UTF8.self))
    }

    /// Whether the list's answer has this one: "rest of the name:how often",
    /// a line each; padding is lines that say 0.
    nonisolated static func holds(_ name: String, in answer: String) -> Bool {
        let rest = name.dropFirst(5)
        return answer.split(whereSeparator: \.isNewline).contains { line in
            let parts = line.split(separator: ":")
            return parts.count == 2 && parts[0].caseInsensitiveCompare(rest) == .orderedSame
                && (Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0) > 0
        }
    }
}

extension Browser {
    /// Check for Leaks, in Passwords.
    func checkForLeaks() {
        Vault.prove("check your passwords for leaks") { [weak self] ok in
            MainActor.assumeIsolated {
                guard ok, let self else { return }
                PasswordLeaks.shared.checkAll(self.saved) { [weak self] bad, unasked in
                    if bad > 0 { self?.announce(bad == 1 ? "1 password was in a leak" : "\(bad) passwords were in leaks") }
                    else if unasked > 0 { self?.announce("Couldn\u{2019}t check \(unasked == 1 ? "1 password" : "\(unasked) passwords")") }
                    else { self?.announce("None of your passwords are in a known leak") }
                }
            }
        }
    }

    /// As one is saved or filled in.
    func watchForLeak(host: String, user: String, password: String) {
        PasswordLeaks.shared.look(host: host, user: user, password: password) { [weak self] in
            self?.announce("Your password for \(host) was in a leak. Change it there")
        }
    }
}

/// Beside an account whose password was in one.
struct LeakMark: View {
    var body: some View {
        Label("Leaked", systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.orange)
            .fixedSize()
            .help("This password is in a known leak. Change it on the site, and anywhere else you use it")
    }
}
