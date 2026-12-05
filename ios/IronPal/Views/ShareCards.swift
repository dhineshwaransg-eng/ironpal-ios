import SwiftUI

/// Renders a card to an image and opens the share sheet (Messages, WhatsApp, Instagram, Photos…).
struct ShareImageButton<Card: View>: View {
    var label: String = "Share"
    var systemImage: String = "square.and.arrow.up"
    @ViewBuilder var card: () -> Card
    @Environment(AppStore.self) private var store
    @State private var items: [Any]?

    var body: some View {
        Button {
            let r = ImageRenderer(content: ShareFrame { card() }.environment(store))
            r.scale = 3
            if let img = r.uiImage { items = [img] }
        } label: { Label(label, systemImage: systemImage) }
        .sheet(isPresented: Binding(get: { items != nil }, set: { if !$0 { items = nil } })) { ShareSheet(items: items ?? []) }
    }
}

/// Common frame: theme background, small brand line. 360 pt wide (renders at 1080 px).
struct ShareFrame<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
            HStack {
                Image(systemName: "dumbbell.fill").foregroundStyle(Theme.accentSoft)
                Text("IronPal").font(.caption.bold())
                Spacer()
                Text(Dates.pretty(Dates.today, style: "d MMM yyyy")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(width: 360)
        .background(
            ZStack {
                Theme.bg
                RadialGradient(colors: [Theme.accent.opacity(0.35), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
            }
        )
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

struct WorkoutShareCard: View {
    var w: Workout
    var body: some View {
        let groups = Dictionary(grouping: w.sets, by: \.exerciseId)
        let order = w.sets.map(\.exerciseId).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
        VStack(alignment: .leading, spacing: 12) {
            Text(Dates.pretty(w.day, style: "EEEE d MMMM")).font(.caption).foregroundStyle(.secondary)
            Text(w.title).font(.title.bold())
            HStack(spacing: 18) {
                stat(w.minutes.map { "\(Int($0.rounded()))" } ?? "–", "min")
                stat("\(w.sets.count)", "sets")
                stat("\(Int(Analytics.volume(w)).formatted())", "kg lifted")
            }
            ForEach(order.prefix(7), id: \.self) { id in
                let sets = groups[id] ?? []
                HStack {
                    Text(sets.first?.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text(sets.map(setText).joined(separator: "  ")).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(v).font(.title2.bold().monospacedDigit()); Text(l).font(.caption).foregroundStyle(.secondary) }
    }
}

struct WeekShareCard: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let ws = Dates.weekStart(Dates.today)
        let days = (0..<7).map { Dates.addDays(ws, $0) }
        let trained = Set(store.data.workouts.filter { !$0.sets.isEmpty }.map(\.day))
        let week = store.data.workouts.filter { $0.day >= ws }
        VStack(alignment: .leading, spacing: 12) {
            Text("My training week").font(.title2.bold())
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { d in
                    VStack(spacing: 4) {
                        Text(Dates.pretty(d, style: "EEEEE")).font(.caption2).foregroundStyle(.secondary)
                        ZStack {
                            Circle().fill(trained.contains(d) ? Theme.accent : Color.white.opacity(0.08))
                            Text(Dates.pretty(d, style: "d")).font(.caption.bold())
                        }
                        .frame(width: 36, height: 36)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 18) {
                VStack(alignment: .leading) { Text("\(Set(week.map(\.day)).count)").font(.title2.bold()); Text("days").font(.caption).foregroundStyle(.secondary) }
                VStack(alignment: .leading) { Text("\(week.reduce(0) { $0 + $1.sets.count })").font(.title2.bold()); Text("sets").font(.caption).foregroundStyle(.secondary) }
                VStack(alignment: .leading) { Text("\(Analytics.streakWeeks(store.data.workouts))").font(.title2.bold()); Text("week streak").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

struct RecoveryShareCard: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let rmap = Recovery.map(store.data.workouts)
        VStack(alignment: .leading, spacing: 10) {
            Text("Muscle recovery").font(.title2.bold())
            Text("\(Recovery.ready(rmap).count) of 12 groups ready").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach([true, false], id: \.self) { f in
                    BodyFigureView(front: f, colour: { m in rmap[m].map { (Theme.recoveryColor($0.recovery), 0.8) } }).frame(height: 260)
                }
            }
        }
    }
}

struct FoodShareCard: View {
    @Environment(AppStore.self) private var store
    var day: String
    var body: some View {
        let fd = FoodDay.make(store.data, day)
        let t = Targets.make(store, day: day)
        VStack(alignment: .leading, spacing: 12) {
            Text("Today's food").font(.title2.bold())
            HStack(spacing: 6) {
                RingStat(title: "Calories", value: fd.totals["energy_kcal"] ?? 0, target: t.kcal, unit: "kcal", color: Theme.accent)
                RingStat(title: "Protein", value: fd.totals["protein_g"] ?? 0, target: t.protein, unit: "g", color: Theme.good)
                RingStat(title: "Water", value: fd.waterMl, target: t.waterMl, unit: "ml", color: Theme.water)
            }
            ForEach(Meals.core, id: \.self) { m in
                let logs = fd.perMeal(m)
                if !logs.isEmpty {
                    HStack(alignment: .top) {
                        Text(Meals.label(m)).font(.caption.bold()).frame(width: 76, alignment: .leading)
                        Text(logs.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
    }
}

enum ShareRender {
    @MainActor static func image<V: View>(_ v: V, store: AppStore) -> UIImage? {
        let r = ImageRenderer(content: ShareFrame { v }.environment(store))
        r.scale = 3
        return r.uiImage
    }
}
