import WebKit

// What an agent's own tab fetched and logged (spec: optional tools
// `network` and `console`), kept only while those tools are turned on in
// Settings › AI and agents, and only for tabs agents open. A few lines at the
// start of each document wrap the page's fetch, XMLHttpRequest and
// console, and say what went by: for each call its method, address,
// status, type, size and the start of a text answer; for each message its
// level and words. The last 200 of each are kept with the tab, in memory,
// and go with it.
//
// It runs in the page's own world, so a page could say things to it that
// didn't happen: what it keeps is the page's word, shown to the agent as
// page content. Secrets in answers (keys named like tokens and passwords,
// long card-like numbers) are masked before an agent sees them.

@MainActor
final class AgentTrace: NSObject, WKScriptMessageHandler {
    static let name = "moyurAgentTrace"
    static let most = 200

    struct Call {
        let method: String
        let url: String
        let status: Int
        let type: String
        let size: Int
        let preview: String
        let at: Date
    }

    struct Said {
        let level: String
        let text: String
        let at: Date
    }

    private(set) var calls: [Call] = []
    private(set) var said: [Said] = []

    static var tools: [String] { Store.settings.stringArray(forKey: "agentTools") ?? [] }

    /// Added to an agent's new tab before its first request, when either
    /// tool is on; nil when neither is.
    static func prepare(_ config: WKWebViewConfiguration) -> AgentTrace? {
        let network = tools.contains("network"), console = tools.contains("console")
        guard network || console else { return nil }
        let trace = AgentTrace()
        let controller = config.userContentController
        controller.add(trace, contentWorld: .page, name: name)
        let script = WKUserScript(source: script(network: network, console: console),
                                  injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)
        controller.addUserScript(script)
        armed.setObject(script, forKey: controller)
        return trace
    }

    /// Each traced tab's script, by its controller: a tab puts its own
    /// scripts back before every document (Tab.arm), and this one with them.
    private static let armed = NSMapTable<WKUserContentController, WKUserScript>.weakToStrongObjects()

    static func script(for controller: WKUserContentController) -> WKUserScript? { armed.object(forKey: controller) }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["k"] as? String else { return }
        let now = Date()
        func text(_ key: String, _ most: Int) -> String { String((body[key] as? String ?? "").prefix(most)) }
        if kind == "n" {
            calls.append(Call(method: text("m", 10).uppercased(), url: text("u", 2000), status: body["s"] as? Int ?? 0,
                              type: text("t", 100), size: body["z"] as? Int ?? 0, preview: text("p", 600), at: now))
            if calls.count > Self.most { calls.removeFirst(calls.count - Self.most) }
        } else if kind == "c" {
            said.append(Said(level: text("l", 10), text: text("x", 500), at: now))
            if said.count > Self.most { said.removeFirst(said.count - Self.most) }
        }
    }

    // MARK: - for an agent

    /// Calls as `network` answers them, the latest last: those whose
    /// address, method or type has `filter` in it.
    func network(filter: String, limit: Int) -> [[String: Any]] {
        let wanted = filter.lowercased()
        let kept = calls.filter { wanted.isEmpty || "\($0.method) \($0.url) \($0.type)".lowercased().contains(wanted) }
        return kept.suffix(limit).map { call in
            ["method": call.method, "url": AgentActivity.maskedAddress(call.url), "status": call.status,
             "type": call.type, "size": call.size, "preview": Self.masked(call.preview), "ago": Int(-call.at.timeIntervalSinceNow)]
        }
    }

    /// Messages as `console` answers them, the latest last: those at
    /// `level` (or worse, for "warn" and "error") with `pattern` in them.
    func console(pattern: String, level: String, limit: Int) -> [[String: Any]] {
        let wanted = pattern.lowercased()
        let levels: Set<String> = switch level {
        case "error": ["error"]
        case "warn": ["warn", "error"]
        default: []
        }
        let kept = said.filter { (levels.isEmpty || levels.contains($0.level)) && (wanted.isEmpty || $0.text.lowercased().contains(wanted)) }
        return kept.suffix(limit).map { ["level": $0.level, "text": Self.masked($0.text), "ago": Int(-$0.at.timeIntervalSinceNow)] }
    }

    /// Values under keys named like secrets hidden, and card-like numbers.
    static func masked(_ text: String) -> String {
        var out = text
        if let keyed = try? NSRegularExpression(
            pattern: #"("[^"]*(?:token|password|passwd|secret|otp|session|auth|api_?key|cvv|cvc|pin)[^"]*"\s*:\s*)"[^"]*""#,
            options: .caseInsensitive) {
            out = keyed.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1\"•••\"")
        }
        return AgentActivity.masked(out)
    }

    // MARK: - in the page

    static func script(network: Bool, console: Bool) -> String {
        """
        (function () {
          'use strict';
          if (window.__moyurTrace) return;
          Object.defineProperty(window, '__moyurTrace', { value: true });
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(name);
          if (!handler) return;
          var post = handler.postMessage.bind(handler), sent = { n: 0, c: 0 }, second = 0;
          function say(m) {
            var now = Math.floor(Date.now() / 1000);
            if (now !== second) { second = now; sent = { n: 0, c: 0 }; }
            if (++sent[m.k] > 50) return;
            try { post(m); } catch (e) {}
          }
          function words(v) {
            try { return typeof v === 'string' ? v : v instanceof Error ? v.name + ': ' + v.message : JSON.stringify(v); }
            catch (e) { return String(v); }
          }
          var textual = /json|text|xml|javascript|graphql/i;
          if (\(network ? "true" : "false")) {
            var fetchFirst = window.fetch;
            if (fetchFirst) window.fetch = function (input, init) {
              var method = (init && init.method) || (input && input.method) || 'GET';
              var url = typeof input === 'string' ? input : (input && input.url) || String(input);
              return fetchFirst.apply(this, arguments).then(function (res) {
                try {
                  var type = res.headers.get('content-type') || '', size = +(res.headers.get('content-length') || 0);
                  var call = { k: 'n', m: method, u: res.url || url, s: res.status, t: type, z: size, p: '' };
                  if (textual.test(type)) {
                    res.clone().text().then(function (t) { call.z = size || t.length; call.p = t.slice(0, 600); say(call); },
                                            function () { say(call); });
                  } else say(call);
                } catch (e) {}
                return res;
              }, function (error) {
                say({ k: 'n', m: method, u: url, s: 0, t: '', z: 0, p: words(error) });
                throw error;
              });
            };
            var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.open = function (method, url) {
              this.__moyurCall = [method, url];
              return open.apply(this, arguments);
            };
            XMLHttpRequest.prototype.send = function () {
              var x = this;
              x.addEventListener('loadend', function () {
                try {
                  var type = x.getResponseHeader('content-type') || '', asked = x.__moyurCall || ['GET', ''];
                  var text = (x.responseType === '' || x.responseType === 'text') ? String(x.responseText || '') : '';
                  say({ k: 'n', m: asked[0], u: x.responseURL || String(asked[1]), s: x.status, t: type,
                        z: text.length, p: textual.test(type) ? text.slice(0, 600) : '' });
                } catch (e) {}
              });
              return send.apply(this, arguments);
            };
          }
          if (\(console ? "true" : "false")) {
            ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
              var first = console[level];
              console[level] = function () {
                try { say({ k: 'c', l: level, x: Array.prototype.map.call(arguments, words).join(' ').slice(0, 500) }); } catch (e) {}
                return first.apply(this, arguments);
              };
            });
            window.addEventListener('error', function (e) {
              say({ k: 'c', l: 'error', x: (e.message || 'error') + (e.filename ? ' (' + String(e.filename).split('/').pop() + ':' + e.lineno + ')' : '') });
            });
            window.addEventListener('unhandledrejection', function (e) { say({ k: 'c', l: 'error', x: 'Unhandled rejection: ' + words(e.reason) }); });
          }
        })();
        """
    }
}
