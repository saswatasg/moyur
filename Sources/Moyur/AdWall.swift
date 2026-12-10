import SwiftUI
import WebKit

// A site that won't show its page until ads are allowed (Moyur 0.3.0): when
// one says so over its page ("we noticed you're using an ad blocker"), a
// quiet line at the foot of the page says what it is and offers the site
// card, where ads can be allowed for this visit or always. The card stays
// the one place that decides; this only points to it. Not Now hides the line
// for this page.
//
// Found by Moyur's own script in its own world (pages can't see it), on the
// main frame, a few times in the first seconds of a page with blocking on:
// a visible box over a good part of the window, or fixed over it, whose
// words say the site wants its ads. Words in the languages Moyur speaks and
// the ones most such walls are written in. Nothing is sent anywhere.

enum AdWall {
    static let name = "moyurAdWall"

    static let phrases = [
        "ad blocker", "ad-blocker", "adblocker", "adblock", "ad block", "blocking ads", "disable your ad",
        "turn off your ad", "whitelist", "allowlist", "allow ads", "werbeblocker", "adblocker deaktivieren",
        "bloqueur de pub", "bloqueador de anuncios", "bloqueador de publicidade", "blocco degli annunci",
        "blocco pubblicità", "блокировщик рекламы", "блокувальник реклами", "広告ブロック", "광고 차단",
        "广告拦截", "廣告攔截", "reklam engelleyici", "pemblokir iklan", "trình chặn quảng cáo",
        "ตัวบล็อกโฆษณา", "adblocker uitschakelen", "blokowanie reklam", "مانع الإعلانات", "حاجب الإعلانات",
        "مسدود کننده تبلیغات", "kizuia matangazo", "विज्ञापन अवरोधक", "এড ব্লকার", "विज्ञापन ब्लॉकर",
    ]

    static var script: String {
        let list = (try? JSONSerialization.data(withJSONObject: phrases)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        return """
        (function () {
          var phrases = \(list), told = false;
          function says(text) {
            text = (text || '').toLowerCase();
            for (var i = 0; i < phrases.length; i++) if (text.indexOf(phrases[i]) >= 0) return true;
            return false;
          }
          function over(el) {
            var r = el.getBoundingClientRect(), vw = innerWidth, vh = innerHeight;
            if (r.width < 200 || r.height < 80) return false;
            var s = getComputedStyle(el);
            if (s.display === 'none' || s.visibility === 'hidden' || +s.opacity < 0.2) return false;
            var big = r.width * r.height > vw * vh * 0.2;
            for (var e = el; e && e !== document.body; e = e.parentElement) {
              var p = getComputedStyle(e).position;
              if (p === 'fixed' || p === 'sticky') return true;
            }
            return big && r.top < vh && r.bottom > 0;
          }
          function look() {
            if (told || !document.body) return;
            var boxes = document.querySelectorAll('div, section, aside, dialog, [role=dialog], [role=alertdialog]');
            for (var i = 0; i < boxes.length && i < 4000; i++) {
              var b = boxes[i];
              if (b.childElementCount > 60) continue;
              var t = b.innerText;
              if (!t || t.length > 1200 || !says(t)) continue;
              if (over(b)) {
                told = true;
                try { webkit.messageHandlers.\(name).postMessage(location.href); } catch (e) {}
                return;
              }
            }
          }
          [1500, 4000, 8000].forEach(function (ms) { setTimeout(look, ms); });
        })();
        """
    }

    @MainActor static func scripts(blocking: Bool) -> [WKUserScript] {
        guard blocking else { return [] }
        return [WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world)]
    }
}

/// Tells the tab a wall is up.
@MainActor
final class AdWallRelay: NSObject, WKScriptMessageHandler {
    weak var tab: Tab?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let tab, message.frameInfo.isMainFrame else { return }
        tab.adWall = true
    }
}

/// The quiet line at the foot of the page.
struct AdWallNotice: View {
    @ObservedObject var tab: Tab
    let browser: Browser

    var body: some View {
        if tab.adWall, browser.active === tab, browser.canShowAdsOnThisSite {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                Text(L.t("wall.line"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Pill(L.t("wall.card"), filled: true) { browser.showAdsOnThisSite() }
                Pill(L.t("wall.notNow")) { tab.adWall = false }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Palette.ground).shadow(color: .black.opacity(0.12), radius: 10, y: 2))
            .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.08)))
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }
}
