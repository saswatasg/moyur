import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import WebKit

// Record Page (Moyur 1.4): the page in front, as a video with its sound, in
// Downloads. Made by macOS's own ScreenCaptureKit on this Mac: nothing is
// uploaded, and the first time macOS asks for Screen Recording permission.
// Only the page's area of Moyur's window is recorded — not the tabs, not
// other apps, not the Stop pill floating over it.
//
// Capture Whole Page (Moyur 1.4): the whole of a long page as one picture,
// in one click — what Capture… offers behind its own bar.

@MainActor
final class PageRecorder: ObservableObject {
    static let shared = PageRecorder()

    @Published private(set) var recording = false
    @Published private(set) var started: Date?
    private var stream: SCStream?
    private var sink: AnyObject?
    private var file: URL?
    private weak var browser: Browser?
    private var pill: NSPanel?

    /// View › Record Page / Stop Recording.
    func toggle(in browser: Browser) {
        UsageReports.note("record")
        if recording { stop() } else { start(in: browser) }
    }

    func start(in browser: Browser) {
        guard #available(macOS 15, *) else {
            browser.announce("Recording a page needs macOS 15 or later")
            return
        }
        guard !recording, !Store.testing, let window = browser.window, let tab = browser.active, tab.isWeb else { return }
        recording = true
        self.browser = browser
        let windowID = CGWindowID(window.windowNumber)
        // The page's area in the window, top-left first, as ScreenCaptureKit counts.
        let inWindow = tab.web.convert(tab.web.bounds, to: nil)
        let area = CGRect(x: inWindow.minX, y: window.frame.height - inWindow.maxY,
                          width: inWindow.width, height: inWindow.height)
        let file = Browser.free(PageRecorder.fileName(Date()), in: browser.downloadsFolder)
        self.file = file
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let shown = content.windows.first(where: { $0.windowID == windowID }) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let filter = SCContentFilter(desktopIndependentWindow: shown)
                let scale = CGFloat(filter.pointPixelScale)
                let config = SCStreamConfiguration()
                config.sourceRect = area
                config.width = PageRecorder.even(area.width * scale)
                config.height = PageRecorder.even(area.height * scale)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.showsCursor = true
                config.capturesAudio = true
                config.sampleRate = 48_000
                config.channelCount = 2
                let sink = RecordingSink()
                let stream = SCStream(filter: filter, configuration: config, delegate: sink)
                let output = SCRecordingOutputConfiguration()
                output.outputURL = file
                output.outputFileType = .mov
                output.videoCodecType = .h264
                try stream.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: sink))
                try await stream.startCapture()
                self.stream = stream
                self.sink = sink
                started = Date()
                showPill(over: window)
                browser.announce("Recording this page — Stop in the pill or View › Stop Recording")
            } catch {
                recording = false
                started = nil
                self.file = nil
                let denied = !CGPreflightScreenCaptureAccess()
                browser.announce(denied
                    ? "Moyur needs Screen Recording: System Settings › Privacy & Security › Screen & System Audio Recording"
                    : "Couldn't start recording: \(error.localizedDescription)")
                if denied { CGRequestScreenCaptureAccess() }
            }
        }
    }

    func stop() {
        guard recording else { return }
        let stream = self.stream
        Task { @MainActor in
            try? await stream?.stopCapture()
            finished()
        }
    }

    /// Stopped here, by macOS (its menu bar control), or by an error.
    fileprivate func finished() {
        guard recording else { return }
        recording = false
        started = nil
        stream = nil
        sink = nil
        pill?.orderOut(nil)
        pill = nil
        guard let file, let browser else { return }
        self.file = nil
        // The file is written out a moment after the stream stops.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if FileManager.default.fileExists(atPath: file.path) {
                browser.announce("Recording saved to Downloads", file: file, stays: 6)
            } else {
                browser.announce("The recording couldn't be saved")
            }
        }
    }

    /// "Recording 2026-12-14 at 14.03.22.mov", as Capture names its pictures.
    nonisolated static func fileName(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Recording \(format.string(from: date)).mov"
    }

    /// Video sizes the encoder takes: even, and at least 2.
    nonisolated static func even(_ value: CGFloat) -> Int {
        max(2, Int(value.rounded()) & ~1)
    }

    /// The Stop pill, at the top of the window: a window of its own, so
    /// never in the recording.
    private func showPill(over window: NSWindow) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 190, height: 36),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RecordingPill(recorder: self))
        let frame = window.frame
        panel.setFrameOrigin(NSPoint(x: frame.midX - 95, y: frame.maxY - 36 - 44))
        panel.orderFront(nil)
        pill = panel
    }
}

/// ScreenCaptureKit's callbacks, off the main thread, handed back to it.
@available(macOS 15, *)
private final class RecordingSink: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { MainActor.assumeIsolated { PageRecorder.shared.finished() } }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async { MainActor.assumeIsolated { PageRecorder.shared.finished() } }
    }
}

/// A red dot, the time so far, and Stop.
private struct RecordingPill: View {
    @ObservedObject var recorder: PageRecorder

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.red).frame(width: 9, height: 9)
            if let started = recorder.started {
                Text(started, style: .timer)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
            Button("Stop") { recorder.stop() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.2)))
                .accessibilityLabel("Stop recording")
        }
        .padding(.horizontal, 12)
        .frame(width: 190, height: 36)
        .background(Capsule().fill(Color.black.opacity(0.82)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recording this page")
    }
}

extension Browser {
    /// View › Capture Whole Page: all of the page in front, top to bottom,
    /// as Capture's Whole Page button takes it — to Downloads and the clipboard.
    func captureWholePage() {
        UsageReports.note("capturePage")
        guard let tab = active, tab.isWeb else { return }
        tab.web.callInSearch("""
        return { x: window.scrollX, y: window.scrollY,
                 w: Math.max(document.documentElement.scrollWidth, document.body ? document.body.scrollWidth : 0),
                 h: Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0) };
        """, arguments: [:]) { [weak self, weak tab] value in
            guard let self, let tab else { return }
            let found = value as? [String: Any] ?? [:]
            func number(_ key: String) -> CGFloat { CGFloat((found[key] as? NSNumber)?.doubleValue ?? 0) }
            let size = CGSize(width: max(number("w"), tab.web.bounds.width), height: max(number("h"), tab.web.bounds.height))
            let choice = SnapGeometry.Choice(kind: .page, scroll: CGPoint(x: number("x"), y: number("y")), document: size)
            snap(choice, in: tab)
        }
    }
}

/// View › Record Page, which reads Stop Recording while one is going.
struct RecordPageItem: View {
    @ObservedObject var recorder = PageRecorder.shared
    let browser: Browser

    var body: some View {
        Button(recorder.recording ? "Stop Recording" : "Record Page") { recorder.toggle(in: browser) }
            .shortcut("view.record")
            .disabled(!recorder.recording && !(browser.active?.isWeb ?? false))
    }
}
