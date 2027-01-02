import AVFoundation
import Foundation

// The welcome's music: an original piece Moyur makes itself, so there is
// nothing to license and nothing to download. "Bansuri dawn": a bamboo
// flute's few long notes in Raag Bhupali (Sa Re Ga Pa Dha, five calm notes),
// sliding into one another as a bansuri's do (meend), its breath audible
// under the tone. The flute alone: the shruti box's low drone under it
// (1.0 to 1.4) sounded like a gust of air, and went in 1.5. Drawn once into
// a buffer of about a minute, off the main thread, its tail folded back
// into its start so it loops without a seam, then played quietly through a
// hall's reverb, fading in and out.

enum MoyurMusic {
    static let sampleRate: Double = 44_100
    /// One loop, the flute's four phrases and the rest after them.
    static let length: Double = 63

    /// Sa, the tonic: middle C, a medium bansuri's.
    static let sa: Double = 261.63

    /// Bhupali's notes, as ratios of Sa; a dot before is the octave below.
    static let swara: [String: Double] = [".D": 5.0 / 6, "S": 1, "R": 9.0 / 8, "G": 5.0 / 4, "P": 3.0 / 2, "D": 5.0 / 3]

    /// The flute's four phrases: where each starts, then its notes and how
    /// long each is held, in seconds. Rests between them, and before the
    /// loop comes round.
    static let phrases: [(start: Double, notes: [(String, Double)])] = [
        (2.0, [("S", 3.6), ("R", 1.8), ("G", 4.0)]),
        (14.0, [("G", 1.6), ("P", 3.2), ("D", 1.4), ("P", 3.6)]),
        (26.8, [("P", 1.4), ("G", 1.6), ("R", 2.0), ("G", 1.4), ("R", 1.4), ("S", 4.4)]),
        (42.0, [(".D", 2.4), ("S", 2.0), ("R", 1.6), ("G", 3.8), ("R", 1.6), ("S", 5.0)]),
    ]

    /// The piece, stereo, `length` seconds, already looped.
    static func render() -> (left: [Swift.Float], right: [Swift.Float]) {
        let rate = sampleRate
        let total = Int(length * rate)
        let tail = Int(8 * rate)
        var left = [Swift.Float](repeating: 0, count: total + tail)
        var right = [Swift.Float](repeating: 0, count: total + tail)

        // The flute, a little right of centre.
        for phrase in phrases {
            flute(&left, &right, at: phrase.start, notes: phrase.notes.map { (sa * (swara[$0.0] ?? 1), $0.1) }, pan: 0.12)
        }

        // The tail back into the start, so the loop has no seam.
        for i in 0..<tail {
            left[i] += left[total + i]
            right[i] += right[total + i]
        }
        left.removeLast(tail)
        right.removeLast(tail)

        // Gently under full scale.
        let peak = max(left.map(abs).max() ?? 1, right.map(abs).max() ?? 1, 0.0001)
        let gain = Swift.Float(0.7) / peak
        for i in 0..<total {
            left[i] *= gain
            right[i] *= gain
        }
        return (left, right)
    }

    /// One breath of the flute: its notes in a row, each sliding into the
    /// next over a quarter of a second, the breath easing a little between
    /// them, with a slow vibrato once a note has settled. The tone is a sine
    /// with a little of its second and third harmonics; the breath is noise
    /// shaped around 1.5 kHz, louder as the tone is.
    private static func flute(_ left: inout [Swift.Float], _ right: inout [Swift.Float], at start: Double,
                              notes: [(freq: Double, seconds: Double)], pan: Double) {
        let rate = sampleRate
        let breath = notes.reduce(0) { $0 + $1.seconds }
        let first = Int(start * rate)
        let count = min(Int(breath * rate), left.count - first)
        guard count > 0 else { return }
        let gl = (1 - pan) / 2, gr = (1 + pan) / 2
        // Where each note begins, in seconds from the breath's start.
        var begins: [Double] = []
        var t0 = 0.0
        for note in notes { begins.append(t0); t0 += note.seconds }
        // The breath noise's band: a two-pole resonator (RBJ band-pass).
        let w0 = 2 * Double.pi * 1500 / rate, q = 0.6
        let alpha = sin(w0) / (2 * q)
        let (b0, a1, a2) = (alpha / (1 + alpha), -2 * cos(w0) / (1 + alpha), (1 - alpha) / (1 + alpha))
        var (x1, x2, y1, y2) = (0.0, 0.0, 0.0, 0.0)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var phase = 0.0
        var index = 0
        let glide = 0.25
        for i in 0..<count {
            let t = Double(i) / rate
            while index + 1 < notes.count && t >= begins[index + 1] { index += 1 }
            // Pitch: the note's own, sliding in from the last one's.
            var f = notes[index].freq
            let into = t - begins[index]
            if index > 0 && into < glide {
                let k = into / glide
                let prev = notes[index - 1].freq
                f = prev + (f - prev) * k * k * (3 - 2 * k)
            }
            // Loudness: in over 0.6 s, out over 1.4 s, easing smoothly down
            // to 0.6 and back within a quarter second either side of where
            // one note turns into the next.
            var a = min(1, t / 0.6) * min(1, (breath - t) / 1.4)
            var near = Double.infinity
            if index > 0 { near = into }
            if index + 1 < notes.count { near = min(near, begins[index + 1] - t) }
            if near < 0.25 {
                let k = near / 0.25
                a *= 1 - 0.4 * (1 - k * k * (3 - 2 * k))
            }
            let settled = min(1, max(0, (into - 0.8) / 0.6))
            f *= 1 + 0.006 * sin(2 * Double.pi * 4.8 * t) * settled
            phase += 2 * Double.pi * f / rate
            let tone = sin(phase) + 0.18 * sin(2 * phase) + 0.06 * sin(3 * phase)
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let white = Double(Int64(bitPattern: seed >> 11) - (1 << 52)) / Double(1 << 52)
            let band = b0 * white - b0 * x2 - a1 * y1 - a2 * y2
            (x2, x1, y2, y1) = (x1, white, y1, band)
            let v = (tone + 0.1 * band * (0.4 + a)) * a * 0.55
            left[first + i] += Swift.Float(v * gl)
            right[first + i] += Swift.Float(v * gr)
        }
    }
}

/// Plays the welcome's music: quietly, through a hall's reverb, faded in
/// and out, while the welcome is up and the sound is on. Nothing plays on
/// a test run.
@MainActor
final class WelcomeMusic: ObservableObject {
    static let shared = WelcomeMusic()
    static let key = "moyur.welcome.sound"

    /// Whether the welcome plays it: from the start, softly, fading in over
    /// three seconds, with its name and a speaker to turn it off in sight on
    /// every step. Turned off once, it stays off.
    @Published var on: Bool = UserDefaults.standard.object(forKey: WelcomeMusic.key) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(on, forKey: Self.key)
            if on { play() } else { stop() }
        }
    }
    @Published private(set) var playing = false

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var buffer: AVAudioPCMBuffer?
    private var wanted = false
    private var fade: Timer?

    /// Start, if the sound is on: drawn the first time, off the main thread.
    func play() {
        wanted = true
        // Silent in the checks, which nobody listens to; a test copy opened
        // by hand plays as Moyur does.
        guard on, !Store.driven, NSClassFromString("XCTestCase") == nil else { return }
        if let buffer {
            start(buffer)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let (left, right) = MoyurMusic.render()
            let format = AVAudioFormat(standardFormatWithSampleRate: MoyurMusic.sampleRate, channels: 2)!
            let frames = AVAudioFrameCount(left.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            buffer.frameLength = frames
            left.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: left.count) }
            right.withUnsafeBufferPointer { buffer.floatChannelData![1].update(from: $0.baseAddress!, count: right.count) }
            let made = UncheckedBuffer(buffer)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.buffer = made.buffer
                    if self.wanted, self.on { self.start(made.buffer) }
                }
            }
        }
    }

    /// Fade out and stop.
    func stop() {
        wanted = false
        guard let engine, playing else { return }
        ramp(to: 0, over: 1.5) { [weak self] in
            self?.player?.stop()
            engine.stop()
            self?.playing = false
        }
    }

    private func start(_ buffer: AVAudioPCMBuffer) {
        guard !playing else { return }
        let engine = self.engine ?? AVAudioEngine()
        let player = self.player ?? AVAudioPlayerNode()
        if self.engine == nil {
            let reverb = AVAudioUnitReverb()
            reverb.loadFactoryPreset(.largeHall)
            reverb.wetDryMix = 34
            engine.attach(player)
            engine.attach(reverb)
            engine.connect(player, to: reverb, format: buffer.format)
            engine.connect(reverb, to: engine.mainMixerNode, format: buffer.format)
            self.engine = engine
            self.player = player
        }
        engine.mainMixerNode.outputVolume = 0
        do { try engine.start() } catch { return }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
        playing = true
        ramp(to: 0.55, over: 3)
    }

    private func ramp(to target: Swift.Float, over seconds: Double, then done: (() -> Void)? = nil) {
        fade?.invalidate()
        guard let mixer = engine?.mainMixerNode else { done?(); return }
        let from = mixer.outputVolume
        let began = Date()
        fade = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                let k = min(1, Swift.Float(Date().timeIntervalSince(began) / seconds))
                mixer.outputVolume = from + (target - from) * k * k * (3 - 2 * k)
                if k >= 1 {
                    timer.invalidate()
                    self?.fade = nil
                    done?()
                }
            }
        }
    }

    /// A buffer handed from the drawing thread to the main one, once.
    private struct UncheckedBuffer: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }
}
