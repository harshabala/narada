import AVFoundation
import Foundation

// MARK: - audio.raphaelsalaja.com (@web-kits/audio) inspired declarative UI sound synthesis
// Zero bundled audio assets. Pure procedural PCM micro-sounds generated lazily on demand.
// Whisper-quiet, strictly causal (never plays on hover/scroll), toggleable in Settings,
// and safely silent in headless / test / --render-states runs.

enum NaradaSoundPatch: String, CaseIterable, Identifiable {
    case select
    case toggle
    case copy
    case dispatch
    case approve
    case deny
    case complete
    case error

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: return "Select"
        case .toggle: return "Toggle"
        case .copy: return "Copy"
        case .dispatch: return "Dispatch"
        case .approve: return "Approve"
        case .deny: return "Deny"
        case .complete: return "Complete"
        case .error: return "Error"
        }
    }

    struct ToneSpec {
        let startFreq: Double
        let endFreq: Double
        let duration: Double
        let attack: Double
        let gain: Double
        let delay: Double
        let harmonic: Double // 0 = pure sine, >0 adds gentle 2nd harmonic warmth
    }

    var tones: [ToneSpec] {
        switch self {
        case .select:
            // Crisp tactile 22ms click
            return [ToneSpec(startFreq: 680, endFreq: 420, duration: 0.022, attack: 0.002, gain: 0.16, delay: 0, harmonic: 0.12)]
        case .toggle:
            // Subtle muted wooden switch tick
            return [ToneSpec(startFreq: 520, endFreq: 640, duration: 0.032, attack: 0.002, gain: 0.15, delay: 0, harmonic: 0.08)]
        case .copy:
            // Light airy high snap
            return [
                ToneSpec(startFreq: 880, endFreq: 1120, duration: 0.028, attack: 0.002, gain: 0.11, delay: 0, harmonic: 0.1),
                ToneSpec(startFreq: 1320, endFreq: 1320, duration: 0.045, attack: 0.003, gain: 0.08, delay: 0.032, harmonic: 0.05),
            ]
        case .dispatch:
            // Soft ascending launch cue
            return [
                ToneSpec(startFreq: 392, endFreq: 440, duration: 0.075, attack: 0.006, gain: 0.14, delay: 0, harmonic: 0.14),
                ToneSpec(startFreq: 587, endFreq: 659, duration: 0.11, attack: 0.008, gain: 0.12, delay: 0.055, harmonic: 0.1),
            ]
        case .approve:
            // Warm resolved major fifth
            return [
                ToneSpec(startFreq: 523.25, endFreq: 523.25, duration: 0.12, attack: 0.005, gain: 0.13, delay: 0, harmonic: 0.12),
                ToneSpec(startFreq: 783.99, endFreq: 783.99, duration: 0.18, attack: 0.006, gain: 0.11, delay: 0.055, harmonic: 0.08),
            ]
        case .deny:
            // Soft muted descending knock
            return [
                ToneSpec(startFreq: 320, endFreq: 210, duration: 0.09, attack: 0.004, gain: 0.15, delay: 0, harmonic: 0.1),
            ]
        case .complete:
            // Delicate crystalline check chime
            return [
                ToneSpec(startFreq: 659.25, endFreq: 659.25, duration: 0.09, attack: 0.004, gain: 0.12, delay: 0, harmonic: 0.14),
                ToneSpec(startFreq: 987.77, endFreq: 987.77, duration: 0.16, attack: 0.005, gain: 0.10, delay: 0.048, harmonic: 0.08),
            ]
        case .error:
            // Restrained low double-tap
            return [
                ToneSpec(startFreq: 220, endFreq: 196, duration: 0.065, attack: 0.004, gain: 0.14, delay: 0, harmonic: 0.15),
                ToneSpec(startFreq: 185, endFreq: 165, duration: 0.095, attack: 0.004, gain: 0.14, delay: 0.085, harmonic: 0.15),
            ]
        }
    }
}

@MainActor
final class NaradaSound: ObservableObject {
    static let shared = NaradaSound()

    static let enabledKey = "narada.soundEnabled"
    static let volumeKey = "narada.soundVolume"

    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    @Published var volume: Double {
        didSet { UserDefaults.standard.set(min(1, max(0, volume)), forKey: Self.volumeKey) }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private var cache: [NaradaSoundPatch: AVAudioPCMBuffer] = [:]
    private var engineReady = false
    private let isHeadless: Bool

    private init() {
        let args = ProcessInfo.processInfo.arguments
        let env = ProcessInfo.processInfo.environment
        self.isHeadless = args.contains("--render-states")
            || env["XCTestConfigurationFilePath"] != nil
            || env["NARADA_DISABLE_SOUND"] == "1"

        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        if UserDefaults.standard.object(forKey: Self.volumeKey) == nil {
            self.volume = 0.40
        } else {
            self.volume = min(1, max(0, UserDefaults.standard.double(forKey: Self.volumeKey)))
        }
    }

    func play(_ patch: NaradaSoundPatch, force: Bool = false) {
        guard !isHeadless else { return }
        guard force || isEnabled else { return }
        guard volume > 0.01 else { return }
        guard ensureEngine() else { return }
        guard let buffer = buffer(for: patch) else { return }

        player.volume = Float(volume * 0.65) // Hard-capped gentle ceiling
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying {
            player.play()
        }
    }

    private func ensureEngine() -> Bool {
        if engineReady && engine.isRunning { return true }
        if !engineReady {
            let fmt = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
            guard let fmt else { return false }
            self.format = fmt
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: fmt)
            engineReady = true
        }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func buffer(for patch: NaradaSoundPatch) -> AVAudioPCMBuffer? {
        if let cached = cache[patch] { return cached }
        guard let format else { return nil }
        let sampleRate = format.sampleRate
        let maxEnd = patch.tones.map { $0.delay + $0.duration }.max() ?? 0.05
        let frameCount = AVAudioFrameCount(ceil((maxEnd + 0.02) * sampleRate))
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
        buf.frameLength = frameCount
        guard let channel = buf.floatChannelData?[0] else { return nil }
        for i in 0..<Int(frameCount) { channel[i] = 0 }

        for tone in patch.tones {
            let startIdx = Int(tone.delay * sampleRate)
            let len = Int(tone.duration * sampleRate)
            var phase = 0.0
            for i in 0..<len {
                let idx = startIdx + i
                guard idx < Int(frameCount) else { break }
                let t = Double(i) / sampleRate
                let progress = t / tone.duration
                let freq = tone.startFreq + (tone.endFreq - tone.startFreq) * progress
                phase += (2.0 * Double.pi * freq) / sampleRate

                let attackEnv = tone.attack > 0 ? min(1.0, t / tone.attack) : 1.0
                let decayEnv = exp(-4.8 * progress) * (1.0 - pow(progress, 3.0))
                let env = attackEnv * max(0.0, decayEnv)
                let wave = sin(phase) + tone.harmonic * sin(2.0 * phase)
                channel[idx] += Float(wave * tone.gain * env)
            }
        }
        cache[patch] = buf
        return buf
    }
}
