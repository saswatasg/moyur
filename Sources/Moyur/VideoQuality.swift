import AppKit
import SwiftUI
import WebKit

// What the page's video is really playing at, on the site card: the size of
// the picture that arrives, not the size it is stretched to, whether frames
// are being dropped, and, for a film from a service that protects it, the
// one thing on this side that commonly holds it back: a screen under 4K.
//
// Nothing here changes what a service sends. That is its own to decide, from
// your plan, the film, your connection and the screens it can see.

struct VideoQuality: Equatable {
    var width: Int
    var height: Int
    var shown: Int
    var dropped: Int
    /// Played through the service's copy protection.
    var guarded: Bool

    /// The biggest video in the page, when one has a picture.
    static let script = """
    (() => { let best = null;
      for (const v of document.querySelectorAll('video')) {
        if (!v.videoWidth || v.readyState < 2) continue;
        const r = v.getBoundingClientRect(), size = r.width * r.height;
        if (!best || size > best.size) best = { v, size };
      }
      if (!best) return null;
      const v = best.v, q = v.getVideoPlaybackQuality ? v.getVideoPlaybackQuality() : {};
      return [v.videoWidth, v.videoHeight, q.totalVideoFrames || 0, q.droppedVideoFrames || 0,
              v.mediaKeys || v.webkitKeys ? 1 : 0]; })()
    """

    init?(_ answer: Any?) {
        guard let all = (answer as? [Any])?.compactMap({ ($0 as? NSNumber)?.intValue }), all.count == 5, all[0] > 0, all[1] > 0 else { return nil }
        (width, height, shown, dropped, guarded) = (all[0], all[1], all[2], all[3], all[4] == 1)
    }

    /// "4K", "1080p": a wide film has fewer lines than its name says, so the
    /// width counts too.
    var name: String {
        switch max(height, width * 9 / 16) {
        case 4300...: return "8K"
        case 2100...: return "4K"
        case 1400...: return "1440p"
        case 1060...: return "1080p"
        case 700...: return "720p"
        default: return "\(height)p"
        }
    }
    var line: String { "\(name) (\(width) × \(height))" }

    /// Enough lost to be seen: one in twenty, once there are enough to say.
    var stutters: Bool { shown > 240 && dropped * 20 > shown }

    /// The screens connected that aren't this Mac's own and are under 4K.
    @MainActor static var small: Int {
        if let told = smallForTest { return told }
        return NSScreen.screens.filter { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayIsBuiltin(id) == 0, let mode = CGDisplayCopyDisplayMode(id) else { return false }
            return max(mode.pixelWidth, mode.pixelHeight) < 3840
        }.count
    }
    @MainActor static var smallForTest: Int?

    /// Why it may be less than it could be; nil with nothing to say.
    func why(small: Int) -> String? {
        if guarded, height < 1600, width < 3200, small > 0 {
            let which = small == 1 ? "a connected screen is" : "\(small) connected screens are"
            return "Some film services send 4K only when every screen is 4K. Here \(which) not. Try with \(small == 1 ? "it" : "them") unplugged."
        }
        if stutters { return "This Mac is dropping some frames. Closing other videos can help." }
        return nil
    }
}

/// The card's line, there only while the page has a video.
struct VideoLine: View {
    let tab: Tab
    @State private var found: VideoQuality?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let found {
                HStack(spacing: 0) {
                    Text("Video").font(MenuMetrics.font).foregroundStyle(Color(nsColor: .labelColor))
                    Spacer(minLength: 24)
                    Text(found.line).font(MenuMetrics.font).monospacedDigit()
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor)).fixedSize()
                }
                .padding(.leading, MenuMetrics.text)
                .padding(.trailing, MenuMetrics.trailing)
                .frame(height: MenuMetrics.row)
                .accessibilityElement(children: .combine)
                .help("The size the picture arrives at now. Services raise it a little while after a video starts.")
                if let why = found.why(small: VideoQuality.small) {
                    Text(why)
                        .font(.system(size: 11)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(width: 230, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, MenuMetrics.text).padding(.bottom, 6)
                }
            }
        }
        // While the card is up, every two seconds: a stream climbs.
        .task {
            while !Task.isCancelled {
                if let web = tab.built {
                    let answer = await withCheckedContinuation { done in
                        web.evaluateJavaScript(VideoQuality.script, in: nil, in: Web.world) { done.resume(returning: (try? $0.get()).flatMap(VideoQuality.init)) }
                    }
                    if answer != found { found = answer }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
