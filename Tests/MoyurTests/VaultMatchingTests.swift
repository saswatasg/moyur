import XCTest
import Security
@testable import Moyur

/// Unlike VaultAndUpdaterTests, this one does touch the keychain, under the
/// label a test run keeps for itself, and forgets what it saved.
final class VaultMatchingTests: XCTestCase {
    func testTheHostsOwnAccountsComeBeforeTheSites() throws {
        let own = "admin.vault-test.example", qa = "admin-qa.vault-test.example", other = "accounts.vault-test.example"
        defer { [own, qa].forEach { _ = Vault.forget(host: $0, user: "ada") } }
        guard Vault.save(host: own, user: "ada", password: "x"), Vault.save(host: qa, user: "ada", password: "x") else {
            throw XCTSkip("no keychain here")
        }
        XCTAssertEqual(Vault.kept(matching: own).map(\.host), [own, qa], "its own first, the site's after")
        XCTAssertEqual(Vault.kept(matching: qa).map(\.host), [qa, own])
        XCTAssertEqual(Vault.kept(matching: own, wide: false).map(\.host), [own])
        XCTAssertEqual(Set(Vault.kept(matching: other).map(\.host)), [own, qa], "no account of its own: the site's")
        XCTAssertTrue(Vault.kept(matching: other, wide: false).isEmpty)
    }

    /// An item somebody else keeps — another label — for a site, account and
    /// scheme, left in place for one test and gone after it.
    private func plant(_ label: String, host: String, user: String, clear: Bool, password: String) -> Bool {
        var item: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: host,
            kSecAttrAccount as String: user,
            kSecAttrLabel as String: label,
            kSecAttrAuthenticationType as String: kSecAttrAuthenticationTypeHTMLForm,
            kSecAttrProtocol as String: clear ? kSecAttrProtocolHTTP : kSecAttrProtocolHTTPS,
        ]
        unplant(label, host: host)
        item[kSecValueData as String] = Data(password.utf8)
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private func unplant(_ label: String, host: String) {
        SecItemDelete([kSecClass as String: kSecClassInternetPassword, kSecAttrServer as String: host,
                       kSecAttrLabel as String: label] as CFDictionary)
    }

    /// Passwords kept before the rename, under Pavo's name, went missing from
    /// every list. They are read as ours, and one moves over when it is saved.
    func testPasswordsKeptUnderTheEarlierNameAreReadAndMoveOver() throws {
        let former = "Moyur (vault-former-test)", host = "former.vault-test.example"
        defer {
            Vault.formerLabels = []
            unplant(former, host: host)
            _ = Vault.forget(host: host, user: "ada")
        }
        guard plant(former, host: host, user: "ada", clear: false, password: "old") else { throw XCTSkip("no keychain here") }
        XCTAssertTrue(Vault.kept(for: host).isEmpty, "another name's, unread")

        Vault.formerLabels = [former]
        let kept = try XCTUnwrap(Vault.kept(for: host).first, "the earlier name's, read as ours")
        XCTAssertEqual(kept.user, "ada")
        XCTAssertEqual(Vault.login(kept)?.password, "old")
        XCTAssertTrue(Vault.save(host: host, user: "ada", password: "new"))
        XCTAssertEqual(Vault.kept(for: host).count, 1, "moved over, not doubled")
        XCTAssertEqual(Vault.login(kept)?.password, "new")

        Vault.formerLabels = []
        XCTAssertEqual(Vault.kept(for: host).map(\.user), ["ada"], "ours now")
        XCTAssertTrue(Vault.forget(host: host, user: "ada"))
        XCTAssertTrue(Vault.kept(for: host).isEmpty)
    }

    /// A test run's nameless code for a site the real browser also keeps one
    /// for, over the same scheme, was a duplicate in the keychain's eyes, and
    /// the save failed: password_only.py and fill_touch_id.py, on a Mac that
    /// had kept one for 127.0.0.1.
    func testATestSaveNeverCollidesWithSomebodyElsesItem() throws {
        let other = "Moyur (vault-other-test)", host = "collide.vault-test.example"
        defer {
            unplant(other, host: host)
            _ = Vault.forget(host: host, user: "")
        }
        guard plant(other, host: host, user: "", clear: true, password: "theirs") else { throw XCTSkip("no keychain here") }
        XCTAssertTrue(Vault.save(host: host, user: "", password: "ours", clear: true))
        let kept = try XCTUnwrap(Vault.kept(for: host).first)
        XCTAssertEqual(kept.user, "")
        XCTAssertEqual(Vault.login(kept)?.password, "ours")
        XCTAssertTrue(Vault.forget(host: host, user: ""))
        var out: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching([kSecClass as String: kSecClassInternetPassword, kSecAttrServer as String: host,
                                            kSecAttrLabel as String: other, kSecReturnData as String: true] as CFDictionary, &out),
                       errSecSuccess, "theirs untouched")
        XCTAssertEqual((out as? Data).flatMap { String(data: $0, encoding: .utf8) }, "theirs")
    }
}
