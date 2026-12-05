import SwiftUI

struct BigButton: ButtonStyle {
    var color: Color = Theme.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 15).padding(.horizontal, 18)
            .background(color.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.white)
    }
}

struct SoftButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(Theme.card2.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct Pill: View {
    var text: String
    var color: Color = Theme.card2
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

struct ToastView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let t = store.toast {
            HStack(spacing: 12) {
                Text(t).font(.subheadline).lineLimit(2)
                if !store.history.isEmpty && !t.hasPrefix("Undone") && !t.hasPrefix("Imported") {
                    Button("Undo") { store.undo() }.font(.subheadline.bold())
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: t) {
                try? await Task.sleep(for: .seconds(3.5))
                if store.toast == t { withAnimation { store.toast = nil } }
            }
        }
    }
}

/// The exercise picture(s). With two or more images it flips between start and end position like a demo.
struct ExerciseImage: View {
    var exerciseId: Int
    var animate = true
    var height: CGFloat? = nil
    var corner: CGFloat = 14

    var body: some View {
        let files = Library.shared[exerciseId]?.images ?? []
        Group {
            if files.isEmpty {
                ZStack {
                    Theme.card2
                    Image(systemName: "figure.strengthtraining.functional").font(.system(size: 30)).foregroundStyle(.secondary)
                }
            } else if animate && files.count > 1 {
                TimelineView(.periodic(from: .now, by: 1.0)) { ctx in
                    let i = Int(ctx.date.timeIntervalSinceReferenceDate) % min(files.count, 2)
                    frame(files[i])
                }
            } else {
                frame(files[0])
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }

    @ViewBuilder private func frame(_ f: String) -> some View {
        if let img = Library.shared.image(f) {
            ZStack { Color.white; Image(uiImage: img).resizable().scaledToFit() }
        } else {
            Theme.card2
        }
    }
}

struct Thumb: View {
    var exerciseId: Int
    var size: CGFloat = 52
    var body: some View { ExerciseImage(exerciseId: exerciseId, animate: false, corner: 10).frame(width: size, height: size) }
}

struct ProfileButton: View {
    @Binding var show: Bool
    var body: some View {
        Button { show = true } label: { Image(systemName: "person.crop.circle").font(.title3) }
            .accessibilityLabel("Profile and settings")
    }
}

/// − value + control for reps / kg / seconds.
struct Stepper2: View {
    var label: String
    @Binding var value: Double
    var step: Double = 1
    var range: ClosedRange<Double> = 0...999
    var format: (Double) -> String = { fmt($0) }
    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                Button { value = max(range.lowerBound, value - step); Haptics.tap() } label: { Image(systemName: "minus").frame(width: 36, height: 40) }.accessibilityLabel("Less")
                Text(format(value)).font(.title3.monospacedDigit().bold()).frame(minWidth: 52)
                Button { value = min(range.upperBound, value + step); Haptics.tap() } label: { Image(systemName: "plus").frame(width: 36, height: 40) }.accessibilityLabel("Add")
            }
            .background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

func mmss(_ s: Double) -> String {
    let t = max(0, Int(s.rounded(.up)))
    return String(format: "%d:%02d", t / 60, t % 60)
}

func muscleList(_ m: [String]) -> String { m.prefix(3).joined(separator: ", ") }

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct ExerciseRow: View {
    var ex: LibExercise
    var detail: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            Thumb(exerciseId: ex.id)
            VStack(alignment: .leading, spacing: 3) {
                Text(ex.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(detail ?? ([muscleList(ex.primary), ex.equipment.map(EquipmentKit.label).first].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}
