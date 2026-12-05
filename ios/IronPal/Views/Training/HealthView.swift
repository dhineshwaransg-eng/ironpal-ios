import SwiftUI
import Charts

/// Progress → Health: Apple Health numbers next to your training and food.
struct HealthView: View {
    @Environment(AppStore.self) private var store
    @State private var range: ChartRange = .month
    @State private var syncing = false
    @State private var message: String?
    @State private var guide = false

    var body: some View {
        let days = store.data.health.filter { $0.day >= range.from }
        let last = store.data.health.last
        ScrollView {
            VStack(spacing: 14) {
                connectCard
                if let last {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        StatTile(value: last.steps.map { Int($0).formatted() } ?? "–", label: "steps", icon: "figure.walk", tint: Theme.accentSoft)
                        StatTile(value: last.activeKcal.map { "\(Int($0))" } ?? "–", label: "active kcal", icon: "flame", tint: Theme.warn)
                        StatTile(value: last.sleepH.map { "\(fmt($0, 1)) h" } ?? "–", label: "sleep", icon: "moon.zzz", tint: Theme.water)
                        StatTile(value: last.restingHR.map { "\(Int($0))" } ?? "–", label: "resting bpm", icon: "heart", tint: Theme.bad)
                        StatTile(value: last.hrv.map { "\(Int($0)) ms" } ?? "–", label: "HRV", icon: "waveform.path.ecg", tint: Theme.good)
                        StatTile(value: last.vo2max.map { fmt($0, 1) } ?? "–", label: "VO2 max (fitness)", icon: "lungs", tint: Theme.accent)
                    }
                    Text("Latest day: \(Dates.pretty(last.day))").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                let insights = HealthInsights.make(store.data)
                if !insights.isEmpty {
                    Card {
                        Label("What it says", systemImage: "sparkle.magnifyingglass").font(.headline)
                        ForEach(insights) { i in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: i.icon).foregroundStyle(i.tone > 0 ? Theme.good : i.tone < 0 ? Theme.warn : Theme.accentSoft).frame(width: 22)
                                Text(i.text).font(.subheadline)
                            }
                        }
                    }
                }
                if !days.isEmpty {
                    RangePicker(range: $range)
                    HealthBarChart(title: "Steps", days: days, value: \.steps, color: Theme.accentSoft,
                                   target: Double(CardioPlan.stepsTarget(CardioPlan.summary(store).week ?? 1)), unit: "")
                    HealthBarChart(title: "Sleep", days: days, value: \.sleepH, color: Theme.water, target: 7, unit: "h")
                    HealthLineChart(title: "Resting heart rate", days: days, value: \.restingHR, color: Theme.bad, unit: "bpm")
                    HealthLineChart(title: "Heart rate variability", days: days, value: \.hrv, color: Theme.good, unit: "ms")
                    workoutsCard(days)
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $guide) { NavigationStack { ShortcutGuide() } }
        .task { if store.data.health.isEmpty == false || HealthSync.shared.deviceHasHealth { await autoSync() } }
        .onAppear { if Shots.wants("progress.health.guide") { guide = true } }
    }

    private var connectCard: some View {
        Card {
            HStack {
                Label("Apple Health", systemImage: "heart.text.square.fill").font(.headline).foregroundStyle(Theme.bad)
                Spacer()
                if let lu = HealthImport.lastUpdate {
                    Text("\(lu.1 == "healthkit" ? "direct" : "Shortcut") · \(lu.0.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(Theme.warn) }
            HStack(spacing: 10) {
                Button { Task { await manualSync() } } label: {
                    if syncing { ProgressView().frame(maxWidth: .infinity) } else { Label("Sync now", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity) }
                }
                .buttonStyle(SoftButton())
                Button { guide = true } label: { Label("Shortcut setup", systemImage: "square.2.layers.3d").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
            }
            Toggle("Save my food + water totals to Apple Health", isOn: Binding(get: { store.data.healthWriteFood },
                                                                                set: { v in store.change("Updated", silent: true) { $0.healthWriteFood = v } }))
                .font(.subheadline)
        }
    }

    private func workoutsCard(_ days: [HealthDay]) -> some View {
        let ws = days.flatMap { d in (d.workouts ?? []).map { (d.day, $0) } }.sorted { $0.0 > $1.0 }
        return Group {
            if !ws.isEmpty {
                Card {
                    Text("Workouts from Apple Health").font(.headline)
                    Text("Cardio here (not strength) adds to your food target on that day.").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(ws.prefix(8).enumerated()), id: \.offset) { _, x in
                        HStack {
                            Text(Dates.pretty(x.0)).font(.subheadline).frame(width: 96, alignment: .leading)
                            Text(x.1.type).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int(x.1.minutes)) min\(x.1.kcal.map { " · \(Int($0)) kcal" } ?? "")").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func autoSync() async {
        guard !Shots.isDemo else { return }
        // quietly refresh at most every 3 hours when direct access works
        if let lu = HealthImport.lastUpdate, lu.1 == "healthkit", Date().timeIntervalSince(lu.0) < 3 * 3600 { return }
        if HealthImport.lastUpdate?.1 == "shortcut" { return }
        _ = await HealthSync.shared.sync(store)
    }
    private func manualSync() async {
        syncing = true
        let ok = await HealthSync.shared.sync(store)
        message = ok ? nil : HealthSync.shared.lastError
        syncing = false
        if ok { Haptics.success() }
    }
}

struct HealthBarChart: View {
    var title: String
    var days: [HealthDay]
    var value: KeyPath<HealthDay, Double?>
    var color: Color
    var target: Double?
    var unit: String
    var body: some View {
        let pts = days.compactMap { d in d[keyPath: value].map { (Dates.day(d.day) ?? Date(), $0) } }
        let avg = pts.isEmpty ? 0 : pts.reduce(0) { $0 + $1.1 } / Double(pts.count)
        Card {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("avg \(avg >= 1000 ? Int(avg).formatted() : fmt(avg, 1))\(unit.isEmpty ? "" : " \(unit)")").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(pts.indices, id: \.self) { i in
                    BarMark(x: .value("Day", pts[i].0, unit: .day), y: .value(title, pts[i].1)).foregroundStyle(color).cornerRadius(2)
                }
                if let target {
                    RuleMark(y: .value("Target", target)).foregroundStyle(Theme.neutral).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .frame(height: 140)
        }
    }
}

struct HealthLineChart: View {
    var title: String
    var days: [HealthDay]
    var value: KeyPath<HealthDay, Double?>
    var color: Color
    var unit: String
    var body: some View {
        let pts = days.compactMap { d in d[keyPath: value].map { (Dates.day(d.day) ?? Date(), $0) } }
        if pts.count >= 2 {
            Card {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    if let l = pts.last { Text("\(fmt(l.1, 0)) \(unit)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }
                Chart(pts.indices, id: \.self) { i in
                    LineMark(x: .value("Day", pts[i].0), y: .value(title, pts[i].1)).foregroundStyle(color).interpolationMethod(.monotone)
                    PointMark(x: .value("Day", pts[i].0), y: .value(title, pts[i].1)).foregroundStyle(color).symbolSize(14)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 120)
            }
        }
    }
}

/// Step-by-step: one Shortcut that sends Health numbers to IronPal every night, and one that saves food back.
struct ShortcutGuide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section {
                Text("Your free Apple ID install can't open Apple Health directly, so a Shortcut carries the numbers. Set it up once; an automation runs it every night by itself.")
                    .font(.subheadline)
            }
            .listRowBackground(Theme.card)
            Section("1 · Health → IronPal") {
                step(1, "Open Shortcuts → + (new shortcut). Name it “IronPal Health”.")
                step(2, "Add action Find Health Samples. Set Type = Steps, add filter Start Date is today.")
                step(3, "Add Calculate Statistics → Sum of Health Samples.")
                step(4, "Repeat 2–3 for Active Energy (Sum) and Exercise Minutes (Sum).")
                step(5, "Repeat for Resting Heart Rate and Heart Rate Variability, but pick Average.")
                step(6, "Optional: Weight (Body Mass), Average, Start Date in the last 1 day.")
                step(7, "Add action Send Health Day to IronPal (search “IronPal”). Tap each field and pick the matching Statistics result.")
                step(8, "Run it once with ▶︎. Shortcuts asks to allow Health: allow. IronPal shows “saved”.")
                step(9, "Check: Progress → Health shows “Shortcut · just now” at the top, with today's steps.")
            }
            .listRowBackground(Theme.card)
            Section("2 · Run it every night") {
                step(1, "Shortcuts → Automation → + → Time of Day → 9:30 pm, Daily.")
                step(2, "Choose Run Immediately (no confirmation), then pick “IronPal Health”.")
            }
            .listRowBackground(Theme.card)
            Section("3 · Food + water → Health (optional)") {
                step(1, "New shortcut “IronPal Food to Health”.")
                step(2, "Add Get Food Total from IronPal → Calories. Then Log Health Sample → Dietary Energy, value = Food Total.")
                step(3, "Repeat for Protein → Protein, and Water → Water.")
                step(4, "Automation → Time of Day → 11:45 pm, Daily → Run Immediately. Run it once a day only (it adds, it doesn't replace).")
            }
            .listRowBackground(Theme.card)
            Section("Workouts from your Watch (optional)") {
                step(1, "In “IronPal Health”, add Find Workouts (Start Date is today), then Repeat with Each.")
                step(2, "Inside: Send Workout to IronPal with Type = Workout Type, Minutes = Duration (minutes), Active calories = Active Energy.")
            }
            .listRowBackground(Theme.card)
            Section {
                Text("If IronPal ever gets direct access (the HealthKit build of iloader), Sync now reads everything itself, including sleep, and the Shortcuts aren't needed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Apple Health Shortcut")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.caption.bold()).frame(width: 22, height: 22).background(Theme.accent, in: Circle()).foregroundStyle(.white)
            Text(t).font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}
