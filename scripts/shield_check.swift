// Shield's community lists, checked by WebKit itself before they ship.
//
//     swiftc -O scripts/shield_check.swift -o build/shield-check
//     build/shield-check build/ShieldLists
//
// For every chunk scripts/shield_lists.py wrote: compiles it with a
// throwaway WKContentRuleListStore; if WebKit won't take it (one rule it
// can't read rejects the whole list), halves it until the rules it won't
// take are found, and leaves them out. Then tests every hiding selector in
// a page: a selector the page can't parse would take the rest of its rule
// with it, so it is left out too. Writes the chunks back and the manifest's
// counts and hashes, and exits non-zero only when a chunk can't be made to
// compile at all.

import AppKit
import CryptoKit
import WebKit

@MainActor
final class Checker: NSObject, WKNavigationDelegate {
    let folder: URL
    let store: WKContentRuleListStore
    let scratch: URL
    var web: WKWebView!
    var loaded = false

    init(folder: URL) {
        self.folder = folder
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent("moyur-shield-check-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        store = WKContentRuleListStore(url: scratch)
    }

    func wait(_ done: () -> Bool) {
        while !done() { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }

    func compiles(_ rules: [Any]) -> String? {
        let data = try! JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys, .withoutEscapingSlashes])
        var finished = false
        var problem: String?
        store.compileContentRuleList(forIdentifier: "check", encodedContentRuleList: String(decoding: data, as: UTF8.self)) { list, error in
            problem = list == nil ? (error?.localizedDescription ?? "failed") : nil
            finished = true
        }
        wait { finished }
        return problem
    }

    /// The rules WebKit takes, by halving whatever it won't.
    func keep(_ rules: [Any], dropped: inout [(Any, String)]) -> [Any] {
        guard let problem = compiles(rules) else { return rules }
        if rules.count == 1 {
            dropped.append((rules[0], problem))
            return []
        }
        let half = rules.count / 2
        return keep(Array(rules[..<half]), dropped: &dropped) + keep(Array(rules[half...]), dropped: &dropped)
    }

    func load() {
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        web.navigationDelegate = self
        web.loadHTMLString("<!doctype html><html><body><div class=x></div></body></html>", baseURL: URL(string: "https://example.com/"))
        wait { loaded }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { loaded = true }
    }

    /// Which of `selectors` the page can't parse.
    func unparsable(_ selectors: [String]) -> Set<Int> {
        guard !selectors.isEmpty else { return [] }
        let list = String(decoding: try! JSONSerialization.data(withJSONObject: selectors), as: UTF8.self)
        let script = """
        const bad = []; const list = \(list);
        for (let i = 0; i < list.length; i++) { try { document.querySelector(list[i]) } catch (e) { bad.push(i) } }
        return bad;
        """
        var answer: [Int] = []
        var finished = false
        web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            if case .success(let value) = result { answer = (value as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? [] }
            finished = true
        }
        wait { finished }
        return Set(answer)
    }

    /// A selector list split at its top-level commas.
    static func parts(_ selector: String) -> [String] {
        var out: [String] = []
        var depth = 0
        var quote: Character?
        var current = ""
        for ch in selector {
            if let q = quote {
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "(" || ch == "[" {
                depth += 1
            } else if ch == ")" || ch == "]" {
                depth -= 1
            } else if ch == ",", depth == 0 {
                out.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                continue
            }
            current.append(ch)
        }
        out.append(current.trimmingCharacters(in: .whitespaces))
        return out.filter { !$0.isEmpty }
    }

    func clean(hiding rules: [Any], dropped: inout Int) -> [Any] {
        let selectors = rules.map { (($0 as? [String: Any])?["action"] as? [String: Any])?["selector"] as? String ?? "" }
        let bad = unparsable(selectors.map { $0.isEmpty ? "*" : $0 })
        guard !bad.isEmpty else { return rules }
        var out: [Any] = []
        for (i, rule) in rules.enumerated() {
            guard bad.contains(i), var r = rule as? [String: Any], var action = r["action"] as? [String: Any] else {
                out.append(rule)
                continue
            }
            let parts = Checker.parts(selectors[i])
            let wrong = unparsable(parts)
            dropped += wrong.count
            let good = parts.enumerated().filter { !wrong.contains($0.offset) }.map(\.element)
            guard !good.isEmpty else { continue }
            action["selector"] = good.joined(separator: ", ")
            r["action"] = action
            out.append(r)
        }
        return out
    }

    func run() -> Int32 {
        let manifestURL = folder.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              var manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let chunks = manifest["chunks"] as? [[String: Any]]
        else {
            print("shield check: no manifest in \(folder.path)")
            return 1
        }
        load()
        var checked: [[String: Any]] = []
        var status: Int32 = 0
        for var chunk in chunks {
            let name = chunk["file"] as! String
            let url = folder.appendingPathComponent(name)
            let rules = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [Any]
            let started = Date()
            var hidingDropped = 0
            var kept = rules
            if rules.contains(where: { (($0 as? [String: Any])?["action"] as? [String: Any])?["type"] as? String == "css-display-none" }) {
                kept = clean(hiding: kept, dropped: &hidingDropped)
            }
            var dropped: [(Any, String)] = []
            kept = keep(kept, dropped: &dropped)
            let seconds = Date().timeIntervalSince(started)
            for (rule, problem) in dropped.prefix(5) {
                let text = String(decoding: try! JSONSerialization.data(withJSONObject: rule, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
                print("  left out of \(name): \(text.prefix(160)) — \(problem)")
            }
            if kept.isEmpty {
                print("shield check: \(name) doesn't compile at all")
                status = 1
                continue
            }
            let out = try! JSONSerialization.data(withJSONObject: kept, options: [.sortedKeys, .withoutEscapingSlashes])
            try! out.write(to: url)
            chunk["rules"] = kept.count
            chunk["sha256"] = SHA256.hash(data: out).map { String(format: "%02x", $0) }.joined()
            checked.append(chunk)
            print(String(format: "shield check: %@ %d rules, %d left out, %d selectors left out (%.1f s)",
                         name, kept.count, dropped.count, hidingDropped, seconds))
        }
        manifest["chunks"] = checked
        let written = try! JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        try! written.write(to: manifestURL)
        try? FileManager.default.removeItem(at: scratch)
        return status
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/ShieldLists")
let status = MainActor.assumeIsolated { Checker(folder: folder).run() }
exit(status)
