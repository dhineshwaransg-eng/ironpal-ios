import SwiftUI
import AppIntents
import WidgetKit

// Widget + Live Activity faces. Plain rings and numbers in the theme colour (from the snapshot).
// Shared so the app can render previews of them (Profile → Widgets) and CI can screenshot them.

extension Color {
    init(widgetHex: String) {
        let v = UInt64(widgetHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x7f4ff0
        self = Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

enum WidgetPalette {
    static let bg = Color(red: 0.06, green: 0.055, blue: 0.08)
    static let good = Color(red: 0.2, green: 0.8, blue: 0.45)
    static let water = Color(red: 0.25, green: 0.7, blue: 1.0)
}

struct WRing: View {
    var value: Double
    var target: Double
    var color: Color
    var width: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: width)
            Circle().trim(from: 0, to: min(1, target > 0 ? value / target : 0))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

private func left(_ v: Double, _ t: Double) -> Int { Int(max(0, t - v).rounded()) }

/// What the widget says about calories / protein: left while under, over once past the target.
enum WText {
    static func kcalBig(_ s: WidgetSnapshot) -> String {
        guard s.kcalTarget > 0 else { return "\(Int(s.kcal))" }
        let d = s.kcalTarget - s.kcal
        return d >= 0 ? Int(d).formatted() : "+" + Int(-d).formatted()
    }
    static func kcalCaption(_ s: WidgetSnapshot) -> String {
        guard s.kcalTarget > 0 else { return "kcal eaten" }
        return s.kcal > s.kcalTarget ? "kcal over" : "kcal left"
    }
    static func kcalOver(_ s: WidgetSnapshot) -> Bool { s.kcalTarget > 0 && s.kcal > s.kcalTarget }
    static func proteinBig(_ s: WidgetSnapshot) -> String {
        let d = s.proteinTarget - s.protein
        return d > 0 ? "\(Int(d.rounded())) g" : "✓ \(Int(s.protein.rounded())) g"
    }
    static func proteinCaption(_ s: WidgetSnapshot) -> String { s.proteinTarget - s.protein > 0 ? "protein to go" : "protein hit" }
    static func line(_ s: WidgetSnapshot) -> String {
        let k = kcalOver(s) ? "\(Int(s.kcal - s.kcalTarget)) kcal over" : "\(left(s.kcal, s.kcalTarget).formatted()) kcal left"
        let p = s.proteinTarget - s.protein > 0 ? "\(Int((s.proteinTarget - s.protein).rounded())) g protein to go" : "protein hit ✓"
        return "\(k) · \(p)"
    }
    static func updated(_ s: WidgetSnapshot) -> String { s.updated.formatted(date: .omitted, time: .shortened) }
}

/// Small: calories (outer) + protein (inner) rings, what's left, water.
struct TodaySmallView: View {
    var s: WidgetSnapshot
    var body: some View {
        let accent = Color(widgetHex: s.accentHex)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ZStack {
                    WRing(value: s.kcal, target: s.kcalTarget, color: accent, width: 8)
                    WRing(value: s.protein, target: s.proteinTarget, color: WidgetPalette.good, width: 8).padding(11)
                }
                .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text(WText.kcalBig(s)).font(.system(.title3, design: .rounded).bold()).monospacedDigit().minimumScaleFactor(0.7)
                        .foregroundStyle(WText.kcalOver(s) ? Color.orange : Color.primary)
                    Text(WText.kcalCaption(s)).font(.caption2).foregroundStyle(.secondary)
                    Text(WText.proteinBig(s)).font(.system(.subheadline, design: .rounded).bold()).foregroundStyle(WidgetPalette.good).minimumScaleFactor(0.7)
                    Text(WText.proteinCaption(s)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: "drop.fill").foregroundStyle(WidgetPalette.water)
                Text("\(Int(s.waterMl)) / \(Int(s.waterTarget)) ml").font(.caption2.monospacedDigit())
                Spacer(minLength: 0)
                Text(WText.updated(s)).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Medium: rings + today's workout + one-tap water and start buttons.
struct TodayMediumView: View {
    var s: WidgetSnapshot
    var body: some View {
        let accent = Color(widgetHex: s.accentHex)
        HStack(spacing: 14) {
            TodaySmallView(s: s)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(s.trainedToday ? "Trained today ✓" : "Today").font(.caption).foregroundStyle(.secondary)
                Text(s.nextTitle ?? "Rest day").font(.headline).lineLimit(1)
                if let d = s.nextDetail { Text(d).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Button(intent: WaterButtonIntent()) {
                        HStack(spacing: 3) { Image(systemName: "drop.fill"); Text("+250") }.font(.caption2.bold()).fixedSize()
                    }
                    .tint(WidgetPalette.water)
                    .accessibilityLabel("Add 250 ml water")
                    if s.nextTitle != nil && !s.trainedToday {
                        Button(intent: StartWorkoutButtonIntent()) {
                            HStack(spacing: 3) { Image(systemName: "play.fill"); Text("Start") }.font(.caption2.bold()).fixedSize()
                        }
                        .tint(accent)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Small water widget with a big button.
struct WaterSmallView: View {
    var s: WidgetSnapshot
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                WRing(value: s.waterMl, target: s.waterTarget, color: WidgetPalette.water, width: 9)
                VStack(spacing: 0) {
                    Text("\(Int(s.waterMl))").font(.system(.headline, design: .rounded).bold()).monospacedDigit()
                    Text("of \(Int(s.waterTarget)) ml").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 78, height: 78)
            Button(intent: WaterButtonIntent()) { Label("+250 ml", systemImage: "drop.fill").font(.caption.bold()) }
                .buttonStyle(.borderedProminent).tint(WidgetPalette.water)
        }
    }
}

/// Lock Screen: calories gauge.
struct LockCircularView: View {
    var s: WidgetSnapshot
    var body: some View {
        Gauge(value: min(s.kcal, s.kcalTarget), in: 0...max(1, s.kcalTarget)) {
            Image(systemName: "fork.knife")
        } currentValueLabel: {
            Text(WText.kcalBig(s)).font(.system(.body, design: .rounded)).minimumScaleFactor(0.6)
        }
        .gaugeStyle(.accessoryCircular)
    }
}

struct LockRectView: View {
    var s: WidgetSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("IronPal").font(.caption2.bold()).widgetAccentable()
            Text(WText.line(s)).font(.caption).lineLimit(2)
            Text(s.trainedToday ? "Trained today ✓" : (s.nextTitle.map { "Next: \($0)" } ?? "Rest day")).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// ---------------------------------------------------------------- Live Activity faces
struct WorkoutActivityView: View {
    var title: String
    var accentHex: String
    var state: WorkoutActivityAttributes.ContentState
    var body: some View {
        let accent = Color(widgetHex: accentHex)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: "dumbbell.fill").font(.caption.bold()).foregroundStyle(accent)
                Spacer()
                Text("\(state.doneSets)/\(state.totalSets) sets").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.restEnd != nil ? "Rest" : state.exercise).font(.headline).lineLimit(1)
                    Text(state.restEnd != nil ? (state.nextUp.map { "Next: \($0)" } ?? state.detail) : state.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let s = state.restStart, let e = state.restEnd, e > s {
                    Text(timerInterval: s...e, countsDown: true).font(.system(.title, design: .rounded).bold()).monospacedDigit()
                        .multilineTextAlignment(.trailing).frame(width: 96).foregroundStyle(accent)
                }
            }
            ProgressView(value: Double(state.doneSets), total: Double(max(1, state.totalSets))).tint(accent)
        }
        .padding(14)
    }
}

struct FastActivityView: View {
    var start: Date
    var end: Date
    var accentHex: String
    var body: some View {
        let accent = Color(widgetHex: accentHex)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Fasting", systemImage: "moon.zzz.fill").font(.caption.bold()).foregroundStyle(accent)
                Spacer()
                Text("ends \(end.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text(timerInterval: start...end, countsDown: false).font(.system(.title, design: .rounded).bold()).monospacedDigit()
                Spacer()
            }
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(accent)
        }
        .padding(14)
    }
}
