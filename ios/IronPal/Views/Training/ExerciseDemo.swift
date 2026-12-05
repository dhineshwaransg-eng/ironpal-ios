import SwiftUI

/// Looping form demo from the two still images (start / end), cross-faded in the exercise's tempo:
/// hold start → lift (fade, liftSec) → squeeze → lower (fade, lowerSec). Labels "Up 1s / Down 2s" + rep counter.
/// Single-image exercises get a gentle zoom loop. Tap to pause / play.
struct ExerciseDemo: View {
    var exerciseId: Int
    var height: CGFloat? = nil
    var corner: CGFloat = 16
    var showLabels = true
    @State private var paused = false
    @State private var started = Date()
    @State private var pausedAt: Date?

    var body: some View {
        let ex = Library.shared[exerciseId]
        let files = ex?.images ?? []
        let lift = ex?.cues?.liftSec ?? 1, lower = ex?.cues?.lowerSec ?? 2
        let hold = 0.7, squeeze = max(0.3, ex?.cues?.pauseSec ?? 0.4)
        let cycle = hold + lift + squeeze + lower
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused)) { ctx in
            let now = pausedAt ?? ctx.date
            let t = now.timeIntervalSince(started)
            let phaseT = t.truncatingRemainder(dividingBy: cycle)
            let rep = Int(t / cycle) % 99 + 1
            let (opacity, phase) = Self.phase(phaseT, hold: hold, lift: lift, squeeze: squeeze, lower: lower)
            ZStack(alignment: .bottom) {
                Color.white
                if files.count >= 2 {
                    image(files[0])
                    image(files[1]).opacity(opacity)
                } else if let f = files.first {
                    image(f).scaleEffect(1 + 0.035 * sin(t * 2 * .pi / 3))
                } else {
                    ZStack { Theme.card2; Image(systemName: "figure.strengthtraining.functional").font(.system(size: 40)).foregroundStyle(.secondary) }
                }
                if showLabels && files.count >= 2 {
                    HStack(spacing: 8) {
                        Text(phase).font(.caption.weight(.bold)).contentTransition(.numericText())
                        Text("·").foregroundStyle(.white.opacity(0.6))
                        Text("Up \(fmt(lift))s / Down \(fmt(lower))s").font(.caption)
                        Spacer()
                        Text("Rep \(rep)").font(.caption.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(10)
                }
                if paused {
                    Image(systemName: "play.circle.fill").font(.system(size: 54)).foregroundStyle(.white, .black.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .contentShape(Rectangle())
        .onTapGesture {
            if paused, let p = pausedAt { started = started.addingTimeInterval(Date().timeIntervalSince(p)); pausedAt = nil }
            else { pausedAt = Date() }
            paused.toggle()
            Haptics.tap()
        }
        .onAppear { preloadNext() }
        .accessibilityLabel(paused ? "Form demo, paused. Tap to play." : "Form demo playing. Tap to pause.")
    }

    static func phase(_ t: Double, hold: Double, lift: Double, squeeze: Double, lower: Double) -> (Double, String) {
        if t < hold { return (0, "Start") }
        if t < hold + lift { return (ease((t - hold) / lift), "Up") }
        if t < hold + lift + squeeze { return (1, "Squeeze") }
        return (1 - ease((t - hold - lift - squeeze) / lower), "Down")
    }
    private static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    @ViewBuilder private func image(_ f: String) -> some View {
        if let img = Library.shared.image(f) { Image(uiImage: img).resizable().scaledToFit() } else { Theme.card2 }
    }
    private func preloadNext() { for f in Library.shared[exerciseId]?.images ?? [] { _ = Library.shared.image(f) } }
}

/// Do / Don't / #1 mistake / breathing / tempo. Falls back to the how-to steps, with a one-tap "Ask Claude for tips".
struct FormTipsCard: View {
    @Environment(AppStore.self) private var store
    var ex: LibExercise
    @State private var share: [Any]?
    @State private var pasteError: String?

    var body: some View {
        let c = store.data.cues[String(ex.id)] ?? ex.cues
        Card {
            HStack {
                Label("Form tips", systemImage: "lightbulb").font(.headline)
                Spacer()
                if let c, let l = c.liftSec, let lo = c.lowerSec { Text("Tempo: up \(fmt(l))s · down \(fmt(lo))s").font(.caption).foregroundStyle(.secondary) }
            }
            if let c, let d = c.do, !d.isEmpty {
                tips("Do", d, "checkmark.circle.fill", Theme.good)
                if let n = c.dont, !n.isEmpty { tips("Don't", n, "xmark.circle.fill", Theme.bad) }
                if let m = c.mistake { row("exclamationmark.triangle.fill", Theme.warn, "Most common mistake", m) }
                if let b = c.breathing { row("wind", Theme.water, "Breathing", b) }
            } else {
                if let b = c?.breathing { row("wind", Theme.water, "Breathing", b) }
                Text("No coaching cues for this exercise yet. Claude can write them from the steps: tap below, pick Claude, copy its reply, then paste here.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button { share = [CuesPrompt.text(ex)] } label: { Label("Ask Claude", systemImage: "sparkles") }.buttonStyle(SoftButton())
                    Button { paste() } label: { Label("Paste reply", systemImage: "doc.on.clipboard") }.buttonStyle(SoftButton())
                }
                if let pasteError { Text(pasteError).font(.caption).foregroundStyle(Theme.warn) }
            }
        }
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) { ShareSheet(items: share ?? []) }
    }
    private func tips(_ title: String, _ list: [String], _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(color)
            ForEach(list, id: \.self) { t in
                Label { Text(t).font(.subheadline) } icon: { Image(systemName: icon).foregroundStyle(color) }
            }
        }
    }
    private func row(_ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.caption.weight(.bold)); Text(text).font(.subheadline) }
        }
    }
    private func paste() {
        guard let t = UIPasteboard.general.string, let c = CuesPrompt.parse(t) else {
            pasteError = "No tips found on the clipboard. Copy Claude's whole reply first."
            return
        }
        store.change("Form tips saved for \(ex.name)") { $0.cues[String(ex.id)] = c }
        pasteError = nil
    }
}

enum CuesPrompt {
    static func text(_ ex: LibExercise) -> String {
        """
        Write short form-coaching cues for the exercise "\(ex.name)" (\(ex.equipment.joined(separator: ", ")); muscles: \(ex.primary.joined(separator: ", "))).
        Steps: \(ex.steps.joined(separator: " "))
        Reply with one sentence, then this JSON code block (exact keys, plain English, each cue under 12 words):
        ```json
        {"ironpal_cues": {"do": ["…", "…", "…"], "dont": ["Don't …", "Don't …", "Don't …"], "mistake": "…", "breathing": "…", "liftSec": 1, "lowerSec": 2}}
        ```
        """
    }
    static func parse(_ text: String) -> Cues? {
        guard let r = text.range(of: "ironpal_cues"), let open = text[..<r.lowerBound].lastIndex(of: "{") else { return nil }
        var depth = 0, i = open
        var end: String.Index?
        while i < text.endIndex {
            if text[i] == "{" { depth += 1 } else if text[i] == "}" { depth -= 1; if depth == 0 { end = i; break } }
            i = text.index(after: i)
        }
        guard let e = end, let data = String(text[open...e]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let c = obj["ironpal_cues"] as? [String: Any] else { return nil }
        func num(_ k: String) -> Double? { (c[k] as? Double) ?? (c[k] as? Int).map(Double.init) }
        return Cues(breathing: c["breathing"] as? String, liftSec: num("liftSec"), lowerSec: num("lowerSec"), pauseSec: nil,
                    do: c["do"] as? [String], dont: c["dont"] as? [String], mistake: c["mistake"] as? String)
    }
}
