import SwiftUI

/// The anatomical figure (front + back) from the web app: wger / Wikimedia Muscular_system.svg (CC-BY-SA),
/// recoloured, plus IronPal's muscle regions. Drawn natively from Resources/body.json (200 × 370 canvas).
final class BodyFigure {
    static let shared = BodyFigure()
    struct Layer { var path: Path; var fill: Color }
    struct Side { var outline: [Layer]; var regions: [String: Path] }
    private(set) var front = Side(outline: [], regions: [:])
    private(set) var back = Side(outline: [], regions: [:])
    static let size = CGSize(width: 200, height: 370)

    private init() {
        struct P: Codable { var d: String; var fill: String; var opacity: Double }
        struct S: Codable { var outline: [P]; var regions: [String: String] }
        guard let u = Bundle.main.url(forResource: "body", withExtension: "json"), let data = try? Data(contentsOf: u),
              let f = try? JSONDecoder().decode([String: S].self, from: data) else { return }
        func side(_ s: S?) -> Side {
            guard let s else { return Side(outline: [], regions: [:]) }
            return Side(outline: s.outline.map { Layer(path: SVGPath.parse($0.d), fill: Color(hex: $0.fill).opacity($0.opacity)) },
                        regions: s.regions.mapValues { SVGPath.parse($0) })
        }
        front = side(f["front"])
        back = side(f["back"])
    }
    func side(_ isFront: Bool) -> Side { isFront ? front : back }
    /// which side shows a muscle best
    static func prefersBack(_ m: String) -> Bool { ["Hamstrings", "Glutes", "Lats", "Triceps", "Lower back", "Traps"].contains(m) }
}

/// Tiny SVG path parser: M/L/H/V/C/S/Q/Z, absolute and relative.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var p = Path()
        let chars = Array(d)
        var i = 0
        var cmd: Character = "M"
        var cur = CGPoint.zero, start = CGPoint.zero, lastCtrl: CGPoint?
        func skip() { while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" || chars[i] == "\t" { i += 1 } }
        func number() -> CGFloat? {
            skip()
            var j = i
            if j < chars.count, chars[j] == "-" || chars[j] == "+" { j += 1 }
            var dot = false, exp = false
            while j < chars.count {
                let c = chars[j]
                if c.isNumber { j += 1 }
                else if c == ".", !dot, !exp { dot = true; j += 1 }
                else if (c == "e" || c == "E"), !exp { exp = true; j += 1; if j < chars.count, chars[j] == "-" || chars[j] == "+" { j += 1 } }
                else { break }
            }
            guard j > i, let v = Double(String(chars[i..<j])) else { return nil }
            i = j
            return CGFloat(v)
        }
        func pt(_ rel: Bool) -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y)
        }
        while i < chars.count {
            skip()
            guard i < chars.count else { break }
            if chars[i].isLetter { cmd = chars[i]; i += 1 }
            let rel = cmd.isLowercase
            switch cmd.uppercased() {
            case "M":
                guard let q = pt(rel) else { i += 1; continue }
                p.move(to: q); cur = q; start = q; lastCtrl = nil
                cmd = rel ? "l" : "L"
            case "L":
                guard let q = pt(rel) else { i += 1; continue }
                p.addLine(to: q); cur = q; lastCtrl = nil
            case "H":
                guard let x = number() else { i += 1; continue }
                cur = CGPoint(x: rel ? cur.x + x : x, y: cur.y); p.addLine(to: cur); lastCtrl = nil
            case "V":
                guard let y = number() else { i += 1; continue }
                cur = CGPoint(x: cur.x, y: rel ? cur.y + y : y); p.addLine(to: cur); lastCtrl = nil
            case "C":
                guard let c1 = pt(rel), let c2 = pt(rel), let q = pt(rel) else { i += 1; continue }
                p.addCurve(to: q, control1: c1, control2: c2); cur = q; lastCtrl = c2
            case "S":
                guard let c2 = pt(rel), let q = pt(rel) else { i += 1; continue }
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                p.addCurve(to: q, control1: c1, control2: c2); cur = q; lastCtrl = c2
            case "Q":
                guard let c = pt(rel), let q = pt(rel) else { i += 1; continue }
                p.addQuadCurve(to: q, control: c); cur = q; lastCtrl = c
            case "Z":
                p.closeSubpath(); cur = start; lastCtrl = nil
                skip()
                if i < chars.count, !chars[i].isLetter { cmd = "L" }
            default:
                i += 1
            }
        }
        return p
    }
}

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(h, radix: 16) ?? 0
        self = Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

/// One side of the figure with coloured muscles. `colour(muscle)` returns nil to leave a muscle uncoloured.
struct BodyFigureView: View {
    var front: Bool
    var colour: (String) -> (Color, Double)?
    var onTap: ((String) -> Void)? = nil

    var body: some View {
        GeometryReader { g in
            let side = BodyFigure.shared.side(front)
            let W = BodyFigure.size.width, H = BodyFigure.size.height
            let s = min(g.size.width / W, g.size.height / H)
            let dx = (g.size.width - W * s) / 2, dy = (g.size.height - H * s) / 2
            Canvas { ctx, _ in
                ctx.translateBy(x: dx, y: dy)
                ctx.scaleBy(x: s, y: s)
                for l in side.outline { ctx.fill(l.path, with: .color(l.fill)) }
                for (m, p) in side.regions {
                    guard let (c, a) = colour(m) else { continue }
                    ctx.fill(p, with: .color(c.opacity(a)))
                    ctx.stroke(p, with: .color(c.opacity(min(1, a + 0.15))), lineWidth: 0.6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: .local) { loc in
                guard let onTap else { return }
                let q = CGPoint(x: (loc.x - dx) / s, y: (loc.y - dy) / s)
                if let m = side.regions.first(where: { $0.value.contains(q) })?.key { Haptics.tap(); onTap(m) }
            }
        }
        .aspectRatio(BodyFigure.size.width / BodyFigure.size.height, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(front ? "Body, front" : "Body, back")
    }
}

/// Front/back figure with rotate button, coloured by recovery %.
struct RecoveryBodyCard: View {
    @Environment(AppStore.self) private var store
    @State private var front = true
    var onMuscle: (String) -> Void

    var body: some View {
        let rmap = Recovery.map(store.data.workouts)
        let ready = Recovery.ready(rmap).count
        let tired = Recovery.groups.min { (rmap[$0]?.recovery ?? 100) < (rmap[$1]?.recovery ?? 100) }
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ready) of 12 muscle groups ready").font(.headline)
                    if let t = tired, let r = rmap[t]?.recovery, r < 100 { Text("Most tired: \(t) \(r)%").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { withAnimation(.spring) { front.toggle() }; Haptics.tap() } label: {
                    Label(front ? "Show back" : "Show front", systemImage: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(SoftButton())
                .accessibilityLabel("Turn the body around")
            }
            BodyFigureView(front: front, colour: { m in
                guard let r = rmap[m]?.recovery else { return nil }
                return (Theme.recoveryColor(r), 0.78)
            }, onTap: onMuscle)
            .frame(height: 340)
            .frame(maxWidth: .infinity)
            .transition(.opacity)
            .id(front)
            HStack(spacing: 14) {
                legend("Ready 80%+", Theme.good); legend("Recovering", Theme.warn); legend("Tired < 40%", Theme.bad)
            }
            .frame(maxWidth: .infinity)
            HStack {
                Text("Tap a muscle for details").font(.caption).foregroundStyle(.secondary)
                Spacer()
                ShareImageButton(label: "Share") { RecoveryShareCard() }.font(.caption)
            }
        }
    }
    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 9, height: 9); Text(t).font(.caption).foregroundStyle(.secondary) }
    }
}

/// Small figure highlighting primary (strong) and secondary (soft) muscles of an exercise.
struct MusclesFigure: View {
    var primary: [String]
    var secondary: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach([true, false], id: \.self) { f in
                BodyFigureView(front: f, colour: { m in
                    if primary.contains(m) { return (Theme.accent, 0.9) }
                    if secondary.contains(m) { return (Theme.accentSoft, 0.45) }
                    return nil
                })
            }
        }
    }
}
