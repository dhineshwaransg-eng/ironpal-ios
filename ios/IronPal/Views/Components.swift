import SwiftUI
import Charts

// Small, plain building blocks used on every screen: rings, bars, stat tiles, section titles, chart cards.

struct Ring: View {
    var value: Double
    var target: Double
    var color: Color
    var lineWidth: CGFloat = 9
    var body: some View {
        let frac = target > 0 ? value / target : 0
        ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(1, frac))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if frac > 1 {
                Circle().trim(from: 0, to: min(1, frac - 1))
                    .stroke(color.blend(.white, 0.35), style: StrokeStyle(lineWidth: lineWidth * 0.55, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .animation(.spring(duration: 0.6), value: frac)
    }
}

/// Ring with the number in the middle and a caption under it.
struct RingStat: View {
    var title: String
    var value: Double
    var target: Double
    var unit: String
    var color: Color
    var limit = false              // for limits (sodium): "left" turns into "over"
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Ring(value: value, target: target, color: limitColor ?? color, lineWidth: 8)
                VStack(spacing: 0) {
                    Text(short(value)).font(.subheadline.weight(.bold).monospacedDigit())
                    Text(unit).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 66, height: 66)
            Text(title).font(.caption.weight(.semibold))
            Text(caption).font(.caption.weight(value > target ? .semibold : .regular))
                .foregroundStyle(limitColor ?? .secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(Int(value)) of \(Int(target)) \(unit)")
    }
    private var caption: String {
        if limit { return value > target ? "\(short(value - target)) over limit" : "limit \(short(target))" }
        if value > target { return "\(short(value - target)) over" }
        return "of \(short(target))"
    }
    /// limits (sodium): amber once over, red past 150 % (the HPB limit is easy to pass with home cooking)
    private var limitColor: Color? {
        guard limit, target > 0, value > target else { return nil }
        return value > target * 1.5 ? Theme.bad : Theme.warn
    }
    private func short(_ v: Double) -> String { v >= 10_000 ? "\(fmt(v / 1000, 1))k" : "\(Int(v.rounded()))" }
}

/// One nutrient as a thin bar against its target (or limit).
struct NutrientBar: View {
    var name: String
    var value: Double?
    var target: Double?
    var unit: String
    var limit = false
    var note: String? = nil
    var color: Color = Theme.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.caption.weight(.semibold))
                Spacer()
                if let v = value {
                    Text(target.map { "\(num(v)) / \(num($0)) \(unit)" } ?? "\(num(v)) \(unit)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text("no data").font(.caption).foregroundStyle(.tertiary)
                }
            }
            GeometryReader { g in
                let frac = (target ?? 0) > 0 ? min(1.15, (value ?? 0) / target!) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(barColor(frac)).frame(width: max(value == nil ? 0 : 3, g.size.width * min(1, frac)))
                }
            }
            .frame(height: 6)
            if let note { Text(note).font(.caption2).foregroundStyle(.tertiary) }
        }
        .accessibilityElement(children: .combine)
    }
    private func barColor(_ f: Double) -> Color {
        if limit { return f > 1 ? Theme.bad : f > 0.85 ? Theme.warn : color }
        return f >= 1 ? Theme.good : color
    }
    private func num(_ v: Double) -> String { v >= 100 ? "\(Int(v.rounded()))" : fmt(v, 1) }
}

struct SectionTitle<Trailing: View>: View {
    var title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold())
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }
}
extension SectionTitle where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) { self.title = title; self.subtitle = subtitle; self.trailing = EmptyView() }
}

struct StatTile: View {
    var value: String
    var label: String
    var icon: String? = nil
    var tint: Color = Theme.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let icon { Image(systemName: icon).font(.subheadline).foregroundStyle(tint) }
            Text(value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// Small coloured badge for day context (Veg day, Training, …).
struct Badge: View {
    var text: String
    var icon: String
    var color: Color
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Time range picker used on every chart.
enum ChartRange: String, CaseIterable, Identifiable {
    case week = "7D", month = "4W", quarter = "3M", half = "6M", year = "1Y"
    var id: String { rawValue }
    var days: Int { [.week: 7, .month: 28, .quarter: 91, .half: 182, .year: 365][self]! }
    var from: String { Dates.addDays(Dates.today, -(days - 1)) }
    /// bucket by day for short ranges, by week otherwise
    var byWeek: Bool { days > 28 }
}

struct RangePicker: View {
    @Binding var range: ChartRange
    var body: some View {
        Picker("Range", selection: $range) { ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) } }
            .pickerStyle(.segmented)
    }
}

/// A screen-wide floating "+" button.
struct FloatingAdd: View {
    var label = "Log food"
    var action: () -> Void
    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            Image(systemName: "plus").font(.title2.weight(.bold)).foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        }
        .accessibilityLabel(label)
        .padding(.trailing, 18).padding(.bottom, 14)
    }
}

extension Color {
    /// Linear blend (iOS 17 has no Color.mix).
    func blend(_ other: Color, _ amount: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = CGFloat(amount)
        return Color(red: Double(r1 + (r2 - r1) * t), green: Double(g1 + (g2 - g1) * t), blue: Double(b1 + (b2 - b1) * t))
    }
}
