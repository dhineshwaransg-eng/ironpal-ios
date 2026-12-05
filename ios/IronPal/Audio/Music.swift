import Foundation

/// Built-in workout music: an original drum + bass loop synthesised live (no files, no licences, offline).
/// Full beat while you work, a soft pulse while you rest, a build-up in the last seconds of a rest, and a new
/// groove + key each block. Port of web/src/lib/music.ts.
final class Music {
    static let shared = Music()
    enum Phase { case work, rest, ready, off }
    typealias PhaseAt = (Date) -> (phase: Phase, block: Int, left: Double)

    private struct Style { let bpm: Double; let kick: Set<Int>; let snare: Set<Int>; let hat: Set<Int>; let bass: Set<Int> }
    private let styles = [
        Style(bpm: 128, kick: [0, 4, 8, 12], snare: [4, 12], hat: [2, 6, 10, 14], bass: [0, 3, 6, 8, 11, 14]),
        Style(bpm: 136, kick: [0, 7, 10], snare: [4, 12], hat: [0, 2, 4, 6, 8, 10, 12, 14], bass: [0, 7, 10, 13]),
        Style(bpm: 140, kick: [0, 4, 8, 12], snare: [4, 12, 15], hat: [1, 3, 5, 7, 9, 11, 13, 15], bass: [0, 2, 4, 6, 8, 10, 12, 14]),
        Style(bpm: 132, kick: [0, 3, 8, 11], snare: [4, 12], hat: [2, 6, 10, 14, 15], bass: [0, 3, 8, 11]),
    ]
    private let roots = [55.0, 49.0, 58.27, 43.65]
    private let prog = [0.0, 0.0, 5.0, 3.0]
    private var timer: Timer?
    private var nextStep: Int64 = 0
    private var step = 0
    private var at: PhaseAt?
    var playing: Bool { timer != nil }

    func start(_ phaseAt: @escaping PhaseAt) {
        at = phaseAt
        let e = SoundEngine.shared
        e.hold("music")
        if timer == nil {
            nextStep = e.nowSample + Int64(0.05 * e.rate)
            timer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer!, forMode: .common)
        }
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        step = 0
        SoundEngine.shared.clearMusic()
        SoundEngine.shared.release("music")
    }

    private func tick() {
        guard let at else { return }
        let e = SoundEngine.shared
        let now = e.nowSample
        let ahead = Int64(0.3 * e.rate)
        if nextStep < now - Int64(0.2 * e.rate) { nextStep = now + Int64(0.05 * e.rate) }
        while nextStep < now + ahead {
            let p = at(e.dateFor(nextStep))
            let st = styles[abs(p.block) % styles.count]
            let sixteenth = 60 / st.bpm / 4
            let s = step % 16, bar = (step / 16) % 4
            let root = roots[abs(p.block) % roots.count] * pow(2, prog[bar] / 12)
            switch p.phase {
            case .work:
                if st.kick.contains(s) { e.drum(.kick, at: nextStep, gain: 0.95) }
                if st.snare.contains(s) { e.drum(.snare, at: nextStep, gain: 0.9) }
                if st.hat.contains(s) { e.drum(.hat, at: nextStep, gain: 0.9) }
                if st.bass.contains(s) { e.drum(.bass, at: nextStep, freq: root * (s == 8 ? 2 : 1), length: sixteenth * 1.8, gain: 0.9) }
            case .rest, .ready:
                if s == 0 && bar % 2 == 0 { e.drum(.pad, at: nextStep, freq: root, length: sixteenth * 32, gain: 1) }
                if s == 0 || s == 8 { e.drum(.kick, at: nextStep, gain: 0.35) }
                if p.left <= 3.2 { if s % 2 == 0 { e.drum(.snare, at: nextStep, gain: 0.25 + (3.2 - p.left) * 0.18) } }
                else if s % 4 == 2 { e.drum(.hat, at: nextStep, gain: 0.5) }
            case .off:
                break
            }
            nextStep += Int64(sixteenth * e.rate)
            step += 1
        }
    }
}
