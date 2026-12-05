import AVFoundation
import UIKit
import UserNotifications

/// One audio engine for beeps and the workout music. Everything is scheduled ahead on the sample clock, so
/// cues land on time even with the screen locked (UIBackgroundModes = audio keeps the app running while a
/// workout or timer is on). Plays over your own music (mix) or lowers it (duck), never stops it.
final class SoundEngine {
    static let shared = SoundEngine()

    struct Cue { var at: Date; var freq: Double; var ms: Double; var times: Int = 1 }

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private var sampleRate: Double = 44_100
    private let lock = NSLock()
    private var voices: [Voice] = []
    private var sample: Int64 = 0
    private var anchor: (date: Date, sample: Int64) = (Date(), 0)
    var musicVolume: Float = 0.55
    var cueVolume: Float = 0.9
    private(set) var running = false
    private var holders = Set<String>()     // who needs the engine (rest timer, intervals…)

    private init() {
        let fmt = engine.outputNode.inputFormat(forBus: 0)
        sampleRate = fmt.sampleRate > 0 ? fmt.sampleRate : 44_100
        let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        source = AVAudioSourceNode(format: mono) { [unowned self] _, _, frameCount, abl -> OSStatus in
            self.render(Int(frameCount), abl)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: mono)
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let t = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, t == AVAudioSession.InterruptionType.ended.rawValue else { return }
            if !self.holders.isEmpty { self.start() }
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, !self.holders.isEmpty else { return }
            self.running = false
            self.start()
        }
    }

    // ------------------------------------------------------------ session
    func configureSession(mode: String) {
        let s = AVAudioSession.sharedInstance()
        let opts: AVAudioSession.CategoryOptions = mode == "duck" ? [.mixWithOthers, .duckOthers] : [.mixWithOthers]
        try? s.setCategory(.playback, mode: .default, options: opts)
        cueVolume = mode == "soft" ? 0.55 : 1.0
    }

    /// Keep the engine alive while `who` needs it (silence costs almost nothing and keeps background timing).
    func hold(_ who: String) { holders.insert(who); start() }
    func release(_ who: String) {
        holders.remove(who)
        if holders.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if self.holders.isEmpty { self.stop() } } }
    }

    func start() {
        guard !running else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
            running = true
        } catch {
            running = false
        }
    }
    func stop() {
        engine.stop()
        running = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // ------------------------------------------------------------ scheduling
    private func sampleAt(_ d: Date) -> Int64 {
        lock.lock(); let a = anchor; lock.unlock()
        return a.sample + Int64(d.timeIntervalSince(a.date) * sampleRate)
    }
    private func add(_ v: Voice) { lock.lock(); voices.append(v); lock.unlock() }

    /// Schedule beeps; returns a token to cancel the ones that haven't played yet.
    @discardableResult
    func schedule(_ cues: [Cue], group: String) -> String {
        if !running { start() }
        for c in cues {
            for k in 0..<max(1, c.times) {
                let at = c.at.addingTimeInterval(Double(k) * (c.ms + 90) / 1000)
                if at < Date().addingTimeInterval(-0.05) { continue }
                add(Voice(kind: .tone, start: sampleAt(at), length: c.ms / 1000, freq: c.freq, gain: 0.5, group: group, sr: sampleRate))
            }
        }
        return group
    }
    func cancel(_ group: String) {
        lock.lock()
        let now = sample
        voices.removeAll { $0.group == group && $0.start > now }
        lock.unlock()
    }
    func beep(_ freq: Double = 880, ms: Double = 160, times: Int = 1) {
        schedule([Cue(at: Date().addingTimeInterval(0.03), freq: freq, ms: ms, times: times)], group: "now")
    }

    /// 3-2-1 short beeps before `end`, then one long beep (`endTimes` times) at the end.
    static func countdown(end: Date, endFreq: Double = 990, endTimes: Int = 1, from: Int = 3) -> [Cue] {
        var out: [Cue] = []
        if from > 0 { for s in stride(from: from, through: 1, by: -1) { out.append(Cue(at: end.addingTimeInterval(-Double(s)), freq: 660, ms: 120)) } }
        out.append(Cue(at: end, freq: endFreq, ms: endTimes > 1 ? 220 : 420, times: endTimes))
        return out
    }

    // music voices (used by Music)
    func drum(_ kind: Voice.Kind, at: Int64, freq: Double = 0, length: Double = 0.3, gain: Double) {
        add(Voice(kind: kind, start: at, length: length, freq: freq, gain: gain, group: "music", sr: sampleRate))
    }
    var nowSample: Int64 { lock.lock(); defer { lock.unlock() }; return sample }
    var rate: Double { sampleRate }
    func sampleFor(_ d: Date) -> Int64 { sampleAt(d) }
    func dateFor(_ s: Int64) -> Date { lock.lock(); let a = anchor; lock.unlock(); return a.date.addingTimeInterval(Double(s - a.sample) / sampleRate) }
    func clearMusic() { lock.lock(); voices.removeAll { $0.group == "music" }; lock.unlock() }

    // ------------------------------------------------------------ render (audio thread)
    private func render(_ n: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard let out = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        for i in 0..<n { out[i] = 0 }
        lock.lock()
        let start = sample
        anchor = (Date(), start)
        let active = voices.filter { $0.start < start + Int64(n) }
        let mv = musicVolume, cv = cueVolume
        lock.unlock()
        for v in active {
            let g: Float = v.group == "music" ? mv : cv
            v.render(into: out, frames: n, bufferStart: start, gain: g)
        }
        lock.lock()
        sample = start + Int64(n)
        voices.removeAll { $0.finished }
        lock.unlock()
        for b in buffers.dropFirst() { if let d = b.mData { memcpy(d, out, Int(b.mDataByteSize)) } }
    }

    // ------------------------------------------------------------ backup: a notification if iOS stops us
    static func notify(at: Date, title: String, body: String, id: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        let secs = at.timeIntervalSinceNow
        guard secs > 1 else { return }
        let req = UNNotificationRequest(identifier: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: secs, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }
    static func cancelNotification(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}

/// One sound: a beep, a drum hit, a bass note or a soft pad chord. Mutable state lives here (render thread only).
final class Voice {
    enum Kind { case tone, kick, snare, hat, bass, pad }
    let kind: Kind
    let start: Int64
    let length: Double
    let freq: Double
    let gain: Double
    let group: String
    let sr: Double
    private var phase = [0.0, 0.0, 0.0]
    private var hp = (x: 0.0, y: 0.0)
    private var lp = 0.0
    private(set) var finished = false
    private var rng: UInt32 = 22222
    static let padMuls = [2.0, 3.0, 4.76]

    init(kind: Kind, start: Int64, length: Double, freq: Double, gain: Double, group: String, sr: Double) {
        self.kind = kind; self.start = start; self.length = length; self.freq = freq; self.gain = gain; self.group = group; self.sr = sr
        rng = UInt32(truncatingIfNeeded: start &* 2654435761) | 1
    }

    private func noise() -> Double {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Double(rng) / Double(UInt32.max) * 2 - 1
    }

    func render(into out: UnsafeMutablePointer<Float>, frames n: Int, bufferStart: Int64, gain bus: Float) {
        let total: Double
        switch kind {
        case .tone: total = length
        case .kick: total = 0.32
        case .snare: total = 0.18
        case .hat: total = 0.05
        case .bass: total = length + 0.02
        case .pad: total = length + 0.05
        }
        let totalSamples = Int64(total * sr)
        for i in 0..<n {
            let s = bufferStart + Int64(i) - start
            if s < 0 { continue }
            if s >= totalSamples { finished = true; return }
            let t = Double(s) / sr
            var v = 0.0
            switch kind {
            case .tone:
                let env = min(1, t / 0.005) * min(1, (length - t) / 0.02)
                phase[0] += 2 * .pi * freq / sr
                v = sin(phase[0]) * max(0, env) * gain
            case .kick:
                let f = 150 * pow(42.0 / 150.0, min(1, t / 0.12))
                phase[0] += 2 * .pi * f / sr
                v = sin(phase[0]) * gain * pow(0.001, t / 0.3)
            case .snare, .hat:
                let cutoff = kind == .snare ? 1200.0 : 7000.0
                let rc = 1 / (2 * .pi * cutoff), dt = 1 / sr, a = rc / (rc + dt)
                let x = noise()
                let y = a * (hp.y + x - hp.x)
                hp = (x, y)
                let dec = kind == .snare ? 0.16 : 0.045
                v = y * gain * (kind == .snare ? 0.55 : 0.22) * pow(0.001, t / dec)
            case .bass:
                phase[0] += freq / sr
                if phase[0] >= 1 { phase[0] -= 1 }
                let saw = phase[0] * 2 - 1
                let cutoff = 900 * pow(220.0 / 900.0, min(1, t / max(0.01, length)))
                let k = 1 - exp(-2 * .pi * cutoff / sr)
                lp += k * (saw - lp)
                let env = t < 0.01 ? t / 0.01 : pow(0.001, (t - 0.01) / max(0.01, length))
                v = lp * gain * 0.35 * env
            case .pad:
                let env = t < 0.3 ? t / 0.3 : max(0, 1 - (t - 0.3) / max(0.01, length - 0.3))
                for k in 0..<3 {
                    phase[k] += freq * Voice.padMuls[k] / sr
                    if phase[k] >= 1 { phase[k] -= 1 }
                    let tri = 4 * abs(phase[k] - 0.5) - 1
                    v += tri * gain * 0.06 * env
                }
            }
            out[i] += Float(v) * bus
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warn() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// Spoken cues ("Rest", "Go: Burpees").
final class Voice2 {
    static let shared = Voice2()
    private let synth = AVSpeechSynthesizer()
    func say(_ text: String, rate: Double = 1) {
        let u = AVSpeechUtterance(string: text)
        u.rate = Float(min(0.62, max(0.35, 0.5 * rate)))
        u.voice = AVSpeechSynthesisVoice(language: "en-GB")
        synth.speak(u)
    }
    func stop() { synth.stopSpeaking(at: .immediate) }
}
