// Shield's feed, signed (ShieldLists.swift reads it).
//
//     swift scripts/shield_feed.swift key
//         Makes the signing key, once, outside the repository
//         (../keys/shield-feed.key, readable by you alone), and prints its
//         public half: the one in ShieldFeed.publicKey.
//     swift scripts/shield_feed.swift sign scripts/shield-feed.json
//         Stamps it with today's time, signs it, and writes
//         build/shield-feed/feed.json and feed.json.sig, to go up as
//         https://moyur.saswatasg.com/shield/feed.json and feed.json.sig.
//
// The feed's fields: breaks (sites where blocking breaks the page),
// youtubeKeys, youtubeHosts. Anything else is ignored by Moyur.

import CryptoKit
import Foundation

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let keyFile = here.deletingLastPathComponent().appendingPathComponent("keys/shield-feed.key")

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func key() -> Curve25519.Signing.PrivateKey {
    if let text = try? String(contentsOf: keyFile, encoding: .utf8),
       let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
       let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
        return key
    }
    let key = Curve25519.Signing.PrivateKey()
    try? FileManager.default.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: keyFile.path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                   attributes: [.posixPermissions: 0o600])
    return key
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "key":
    print(key().publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard args.count > 1, let data = FileManager.default.contents(atPath: Array(args)[1]),
          var feed = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { fail("usage: shield_feed.swift sign <feed.json>") }
    guard FileManager.default.fileExists(atPath: keyFile.path) else { fail("no key yet: run `key` first") }
    feed["issued"] = ISO8601DateFormatter().string(from: Date())
    let body = try JSONSerialization.data(withJSONObject: feed, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    let signature = try key().signature(for: body).base64EncodedString()
    let out = here.appendingPathComponent("build/shield-feed")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try body.write(to: out.appendingPathComponent("feed.json"))
    try Data((signature + "\n").utf8).write(to: out.appendingPathComponent("feed.json.sig"))
    print("signed: \(out.path)/feed.json and feed.json.sig")
default:
    fail("usage: shield_feed.swift key | sign <feed.json>")
}
