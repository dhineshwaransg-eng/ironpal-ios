import SwiftUI
import Charts

struct ProgressTab: View {
    @Environment(AppStore.self) private var store
    @Binding var showProfile: Bool
    @State private var section = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) {
                Text("Recovery").tag(0); Text("History").tag(1); Text("Reports").tag(2); Text("Body").tag(3); Text("Health").tag(4)
            }
            .pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 6)
            switch section {
            case 0: RecoveryView()
            case 1: HistoryView()
            case 2: ReportsView()
            case 3: BodyView()
            default: HealthView()
            }
        }
        .themedScreen()
        .navigationTitle("Progress")
        .toolbar { ProfileButton(show: $showProfile) }
        .onAppear {
            switch Shots.route {
            case "progress.history": section = 1
            case "progress.reports": section = 2
            case "progress.body": section = 3
            case "progress.health", "progress.health.guide": section = 4
            default: break
            }
        }
    }
}

// ================================================================ recovery
struct RecoveryView: View {
    @Environment(AppStore.self) private var store
    @State private var muscle: MuscleKey?

    var body: some View {
        let rmap = Recovery.map(store.data.workouts)
        let week = Analytics.muscleSets(store.data.workouts, from: Dates.addDays(Dates.today, -6), to: Dates.today)
        ScrollView {
            VStack(spacing: 14) {
                RecoveryBodyCard { muscle = MuscleKey(name: $0) }
                Card(padding: 12) {
                    ForEach(Recovery.groups.sorted { (rmap[$0]?.recovery ?? 100) < (rmap[$1]?.recovery ?? 100) }, id: \.self) { m in
                        let st = rmap[m]!
                        Button { muscle = MuscleKey(name: m) } label: {
                            HStack(spacing: 12) {
                                MusclesFigure(primary: [m], secondary: []).frame(width: 34, height: 44)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(m).font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text("\(st.recovery)%").font(.subheadline.bold().monospacedDigit()).foregroundStyle(Theme.recoveryColor(st.recovery))
                                    }
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.08))
                                            Capsule().fill(Theme.recoveryColor(st.recovery)).frame(width: g.size.width * Double(st.recovery) / 100)
                                        }
                                    }.frame(height: 5)
                                    Text(readyText(m, st) + " · \(fmt(week[m] ?? 0, 1)) sets in 7 days")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if m != Recovery.groups.sorted(by: { (rmap[$0]?.recovery ?? 100) < (rmap[$1]?.recovery ?? 100) }).last { Divider().overlay(Theme.line) }
                    }
                }
                Text("Estimates from your sets, effort and time since. Fresh muscles (80%+) are ready to train hard.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }
            .padding(16)
        }
        .sheet(item: $muscle) { k in NavigationStack { MuscleDetail(muscle: k.name) } }
        .onAppear { if Shots.wants("progress.muscle") { muscle = MuscleKey(name: "Chest") } }
    }
}

struct MuscleKey: Identifiable { var name: String; var id: String { name } }

/// "Ready in ~18 h" from the recovery model: fatigue decays exp(-t/τ); ready at 80 % = fatigue ≤ 20 % of capacity.
func readyText(_ m: String, _ st: Recovery.State) -> String {
    if st.recovery >= 80 { return st.lastTrained.map { "Ready · trained \($0.formatted(.relative(presentation: .named)))" } ?? "Ready" }
    guard let tau = Recovery.tau[m], let cap = Recovery.capacity[m], st.fatigue > 0.2 * cap else { return "Ready soon" }
    let h = tau * log(st.fatigue / (0.2 * cap))
    return h < 1 ? "Ready within the hour" : "Ready in ~\(Int(h.rounded())) h"
}

struct MuscleDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var muscle: String

    var body: some View {
        let ws = store.data.workouts
        let st = Recovery.map(ws)[muscle]
        let weeks = (0..<8).reversed().map { Dates.addDays(Dates.weekStart(Dates.today), -7 * $0) }
        let perWeek = weeks.map { w in (w, Analytics.muscleSets(ws, from: w, to: Dates.addDays(w, 6))[muscle] ?? 0) }
        let exercises = exercisesHitting(ws)
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    MusclesFigure(primary: [muscle], secondary: []).frame(height: 170)
                    VStack(alignment: .leading, spacing: 10) {
                        ZStack {
                            Ring(value: Double(st?.recovery ?? 100), target: 100, color: Theme.recoveryColor(st?.recovery ?? 100), lineWidth: 10)
                            Text("\(st?.recovery ?? 100)%").font(.title3.bold().monospacedDigit())
                        }
                        .frame(width: 90, height: 90)
                        Text(st?.lastTrained.map { "Last trained \($0.formatted(.relative(presentation: .named)))" } ?? "Not trained this week")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                Card {
                    Text("Hard sets per week").font(.headline)
                    Text("10–20 a week is a good range for growth.").font(.caption).foregroundStyle(.secondary)
                    Chart {
                        RectangleMark(yStart: .value("Low", 10), yEnd: .value("High", 20)).foregroundStyle(Theme.good.opacity(0.12))
                            .annotation(position: .overlay, alignment: .topLeading) { Text("target 10–20").font(.caption2).foregroundStyle(Theme.good) }
                        ForEach(perWeek, id: \.0) { w, n in
                            BarMark(x: .value("Week", Dates.day(w) ?? Date(), unit: .weekOfYear), y: .value("Sets", n))
                                .foregroundStyle(n >= 10 ? Theme.accent : Theme.accent.opacity(0.55)).cornerRadius(4)
                        }
                    }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .frame(height: 170)
                }
                Card {
                    Text("Exercises that hit it (last 60 days)").font(.headline)
                    if exercises.isEmpty { Text("None logged yet.").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(exercises.prefix(8), id: \.0) { id, n in
                        if let ex = Library.shared[id] {
                            NavigationLink { ExerciseDetail(id: id) } label: { ExerciseRow(ex: ex, detail: "\(Int(n)) sets") }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .themedScreen()
        .navigationTitle(muscle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
    }
    private func exercisesHitting(_ ws: [Workout]) -> [(Int, Double)] {
        let from = Dates.addDays(Dates.today, -60)
        var c: [Int: Double] = [:]
        for w in ws where w.day >= from {
            for s in w.sets {
                guard let ex = Library.shared[s.exerciseId] else { continue }
                if ex.rprimary.contains(muscle) { c[s.exerciseId, default: 0] += 1 } else if ex.rsecondary.contains(muscle) { c[s.exerciseId, default: 0] += 0.5 }
            }
        }
        return c.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
}

// ================================================================ history + calendar
struct HistoryView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let ws = store.data.workouts.sorted { $0.startDate > $1.startDate }
        let byMonth = Dictionary(grouping: ws) { String($0.day.prefix(7)) }
        ScrollView {
            VStack(spacing: 14) {
                TrainingCalendar()
                HStack { Spacer(); ShareImageButton(label: "Share my week") { WeekShareCard() }.font(.subheadline) }
                ForEach(byMonth.keys.sorted(by: >), id: \.self) { m in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Dates.pretty(m + "-01", style: "MMMM yyyy")).font(.headline).padding(.horizontal, 4)
                        ForEach(byMonth[m] ?? []) { w in
                            NavigationLink { WorkoutDetail(id: w.id) } label: { WorkoutCard(w: w) }.buttonStyle(.plain)
                        }
                    }
                }
                if ws.isEmpty { ContentUnavailableView("No workouts yet", systemImage: "calendar", description: Text("Finished workouts show up here.")) }
            }
            .padding(16)
        }
    }
}

struct WorkoutCard: View {
    var w: Workout
    var body: some View {
        let muscles = Array(Set(w.sets.compactMap { Library.shared[$0.exerciseId]?.rprimary.first })).sorted().prefix(4)
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(Dates.pretty(w.day, style: "EEE")).font(.caption2).foregroundStyle(.secondary)
                Text(Dates.pretty(w.day, style: "d")).font(.title3.bold())
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).font(.subheadline.weight(.semibold))
                Text(summary).font(.caption).foregroundStyle(.secondary)
                if !muscles.isEmpty { Text(muscles.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.accentSoft) }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
    private var summary: String {
        var p: [String] = []
        if let m = w.minutes { p.append("\(Int(m.rounded())) min") }
        if !w.sets.isEmpty { p.append("\(w.sets.count) sets") }
        let v = Analytics.volume(w)
        if v > 0 { p.append("\(fmt(v, 0)) kg") }
        if let k = w.kcal { p.append("\(Int(k)) kcal") }
        return p.joined(separator: " · ")
    }
}

/// Week strip ↔ month grid, weeks streak, target this week.
struct TrainingCalendar: View {
    @Environment(AppStore.self) private var store
    @State private var month = false
    @State private var anchor = Dates.today
    @State private var streakInfo = false

    var body: some View {
        let trained = Set(store.data.workouts.filter { !$0.sets.isEmpty || $0.kcal != nil }.map(\.day))
        let streak = Analytics.streakWeeks(store.data.workouts)
        let ws = Dates.weekStart(Dates.today)
        let thisWeek = (0..<7).filter { trained.contains(Dates.addDays(ws, $0)) }.count
        let target = store.data.profile.daysPerWeek ?? 4
        Card {
            HStack {
                Button { streakInfo = true } label: {
                    Label("\(streak) week\(streak == 1 ? "" : "s") streak", systemImage: "flame.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warn)
                }
                .buttonStyle(.plain)
                Spacer()
                Text("This week \(thisWeek)/\(target)").font(.subheadline.monospacedDigit()).foregroundStyle(thisWeek >= target ? Theme.good : .secondary)
                Button { withAnimation(.snappy) { month.toggle() } } label: { Image(systemName: month ? "rectangle.compress.vertical" : "rectangle.expand.vertical") }
                    .accessibilityLabel(month ? "Week view" : "Month view")
            }
            if month {
                HStack {
                    Button { anchor = Dates.addDays(monthStart(anchor), -1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous")
                    Spacer()
                    Text(Dates.pretty(anchor, style: "MMMM yyyy")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Button { anchor = Dates.addDays(monthStart(anchor), 32) } label: { Image(systemName: "chevron.right") }.disabled(monthStart(anchor) >= monthStart(Dates.today)).accessibilityLabel("Next")
                }
                weekdayHeader
                let start = Dates.weekStart(monthStart(anchor))
                ForEach(0..<6, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { c in
                            let d = Dates.addDays(start, r * 7 + c)
                            cell(d, trained: trained.contains(d), dim: d.prefix(7) != monthStart(anchor).prefix(7))
                        }
                    }
                }
            } else {
                weekdayHeader
                HStack(spacing: 0) { ForEach(0..<7, id: \.self) { i in let d = Dates.addDays(ws, i); cell(d, trained: trained.contains(d), dim: false) } }
            }
        }
        .alert("Weeks streak", isPresented: $streakInfo) { Button("OK") {} } message: {
            Text("Weeks in a row with at least one workout. This week counts as soon as you train.")
        }
    }
    private var weekdayHeader: some View {
        HStack(spacing: 0) { ForEach(["S", "M", "T", "W", "T", "F", "S"].indices, id: \.self) { i in Text(["S", "M", "T", "W", "T", "F", "S"][i]).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity) } }
    }
    private func cell(_ d: String, trained: Bool, dim: Bool) -> some View {
        ZStack {
            if trained { Circle().fill(Theme.accent) }
            if d == Dates.today { Circle().strokeBorder(Theme.accentSoft, lineWidth: 2) }
            Text(Dates.pretty(d, style: "d")).font(.caption.weight(trained ? .bold : .regular))
                .foregroundStyle(trained ? .white : d > Dates.today ? Color.secondary.opacity(0.4) : .primary)
        }
        .frame(width: 34, height: 34)
        .frame(maxWidth: .infinity)
        .opacity(dim ? 0.3 : 1)
        .accessibilityLabel("\(Dates.pretty(d, style: "EEEE d MMMM"))\(trained ? ", trained" : "")")
    }
    private func monthStart(_ d: String) -> String { String(d.prefix(7)) + "-01" }
}

struct WorkoutDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var id: String
    @State private var confirm = false
    @State private var shareItems: [Any]?

    /// Start a new session with the same exercises, sets and last weights.
    private func again(_ w: Workout) {
        guard store.session == nil else { store.toast = "Finish or discard the workout in progress first."; return }
        let order = w.sets.map(\.exerciseId).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
        var pid = 900_000
        let planned: [PlannedExercise] = order.compactMap { exId in
            let sets = w.sets.filter { $0.exerciseId == exId }
            guard let first = sets.first else { return nil }
            let reps = sets.compactMap(\.reps).map { Int($0) }
            let secs = sets.compactMap(\.seconds).map { Int($0) }
            pid += 1
            return PlannedExercise(id: pid, exerciseId: exId, name: first.name, comment: "", sets: sets.count,
                                   repMin: reps.min() ?? secs.min() ?? 10, repMax: reps.max() ?? secs.max() ?? 10,
                                   weightKg: sets.last?.weightKg, restSeconds: store.data.settings.defaultRestSeconds, rir: 2, supersetGroup: nil)
        }
        guard !planned.isEmpty else { return }
        store.session = LiveSession.start(title: w.title, routineId: w.routineId, dayId: w.dayId, planned: planned, store: store)
        store.showPlayer = true
    }

    var body: some View {
        if let w = store.data.workouts.first(where: { $0.id == id }) {
            let groups = Dictionary(grouping: w.sets, by: \.exerciseId)
            let order = w.sets.map(\.exerciseId).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
            List {
                Section {
                    Text("\(w.startDate.formatted(date: .complete, time: .shortened))").font(.subheadline)
                    HStack {
                        if let m = w.minutes { StatTile(value: "\(Int(m.rounded()))", label: "minutes") }
                        StatTile(value: "\(w.sets.count)", label: "sets")
                        StatTile(value: fmt(Analytics.volume(w), 0), label: "kg volume")
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    if !w.notes.isEmpty { Text(w.notes).font(.subheadline).foregroundStyle(.secondary) }
                }
                .listRowBackground(Theme.card)
                ForEach(order, id: \.self) { exId in
                    Section {
                        HStack { Thumb(exerciseId: exId, size: 40); Text(groups[exId]?.first?.name ?? "").font(.headline) }
                        ForEach(Array((groups[exId] ?? []).enumerated()), id: \.element.id) { i, s in
                            HStack { Text("Set \(i + 1)").foregroundStyle(.secondary); Spacer(); Text(setText(s)).monospacedDigit() }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                Button("Delete this workout", role: .destructive) { confirm = true }.listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(w.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { again(w) } label: { Label("Do this workout again", systemImage: "arrow.clockwise") }
                        Button { if let img = ShareRender.image(WorkoutShareCard(w: w), store: store) { shareItems = [img] } } label: { Label("Share as image", systemImage: "square.and.arrow.up") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Workout options")
                }
            }
            .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) { ShareSheet(items: shareItems ?? []) }
            .confirmationDialog("Delete this workout?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    store.change("Deleted \(w.title)") { $0.workouts.removeAll { $0.id == id } }
                }
            }
        }
    }
}

// ================================================================ reports
struct ReportsView: View {
    @Environment(AppStore.self) private var store
    @State private var range: ChartRange = .month

    var body: some View {
        let all = store.data.workouts
        let ws = all.filter { $0.day >= range.from }
        ScrollView {
            VStack(spacing: 14) {
                RangePicker(range: $range)
                ReportTiles(ws: ws)
                ReportBars(ws: ws, range: range)
                MuscleSetsCard(all: all, range: range)
                TopExercisesCard(ws: ws)
                StrengthCards(all: all, range: range)
            }
            .padding(16)
        }
        .onAppear { if Shots.isDemo { range = .quarter } }
    }
}

struct ReportTiles: View {
    var ws: [Workout]
    var body: some View {
        let sessions = ws.filter { !$0.sets.isEmpty }.count
        let timed = ws.compactMap(\.minutes)
        let minutes = timed.reduce(0, +)
        let volume = ws.reduce(0.0) { $0 + Analytics.volume($1) }
        let h = Int(minutes / 60), m = Int(minutes.truncatingRemainder(dividingBy: 60))
        let avg = timed.isEmpty ? "–" : "\(Int(minutes / Double(timed.count))) min"
        let vol = "\(Int(volume).formatted()) kg"
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            StatTile(value: "\(sessions)", label: "workouts", icon: "figure.strengthtraining.traditional")
            StatTile(value: "\(h)h \(m)m", label: "training time", icon: "clock")
            StatTile(value: vol, label: "volume lifted", icon: "scalemass")
            StatTile(value: avg, label: "average workout", icon: "timer")
        }
    }
}

struct ReportBars: View {
    var ws: [Workout]
    var range: ChartRange
    struct Row: Identifiable { var id: String; var date: Date; var volume: Double; var count: Int }
    var body: some View {
        let rows = buckets().map { b -> Row in
            let inB = ws.filter { inBucket($0.day, b) }
            return Row(id: b, date: Dates.day(b) ?? Date(), volume: inB.reduce(0.0) { $0 + Analytics.volume($1) }, count: inB.filter { !$0.sets.isEmpty }.count)
        }
        VStack(spacing: 14) {
            Card {
                Text("Volume").font(.headline)
                Chart(rows) { r in BarMark(x: .value("When", r.date, unit: unit), y: .value("kg", r.volume)).foregroundStyle(Theme.accent).cornerRadius(3) }
                    .chartXAxis { xAxis }
                    .frame(height: 160)
            }
            Card {
                Text("Workouts").font(.headline)
                Chart(rows) { r in BarMark(x: .value("When", r.date, unit: unit), y: .value("Workouts", r.count)).foregroundStyle(Theme.accentSoft).cornerRadius(3) }
                    .chartXAxis { xAxis }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                    .frame(height: 130)
            }
        }
    }
    private func buckets() -> [String] {
        if range.byWeek {
            var out: [String] = []
            var w = Dates.weekStart(range.from)
            while w <= Dates.today { out.append(w); w = Dates.addDays(w, 7) }
            return out
        }
        return (0..<range.days).map { Dates.addDays(range.from, $0) }
    }
    private func inBucket(_ day: String, _ b: String) -> Bool { range.byWeek ? Dates.weekStart(day) == b : day == b }
    private var unit: Calendar.Component { range.byWeek ? .weekOfYear : .day }
    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: range == .week ? 7 : 5)) { _ in
            AxisGridLine()
            AxisValueLabel(format: range == .week ? .dateTime.weekday(.abbreviated) : .dateTime.day().month(.abbreviated))
        }
    }
}

struct MuscleSetsCard: View {
    var all: [Workout]
    var range: ChartRange
    var body: some View {
        let weeks = max(1, Double(range.days) / 7)
        let muscle = Analytics.muscleSets(all, from: range.from, to: Dates.today).mapValues { $0 / weeks }
        Card {
            Text("Sets per muscle per week").font(.headline)
            Text("Green band = 10–20 hard sets, a good range for growth.").font(.caption).foregroundStyle(.secondary)
            Chart {
                RectangleMark(xStart: .value("Low", 10), xEnd: .value("High", 20)).foregroundStyle(Theme.good.opacity(0.12))
                ForEach(Recovery.groups, id: \.self) { m in
                    BarMark(x: .value("Sets", muscle[m] ?? 0), y: .value("Muscle", m))
                        .foregroundStyle((muscle[m] ?? 0) >= 10 ? Theme.accent : Theme.accent.opacity(0.55)).cornerRadius(3)
                }
            }
            .frame(height: 320)
        }
    }
}

struct TopExercisesCard: View {
    var ws: [Workout]
    var body: some View {
        var c: [Int: Int] = [:]
        for w in ws { for s in w.sets { c[s.exerciseId, default: 0] += 1 } }
        let top = c.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        let maxSets = Double(top.first?.1 ?? 1)
        return Card {
            Text("Top exercises").font(.headline)
            ForEach(top, id: \.0) { id, n in
                HStack(spacing: 10) {
                    Thumb(exerciseId: id, size: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Library.shared[id]?.name ?? "").font(.subheadline).lineLimit(1)
                        GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * Double(n) / maxSets) }.frame(height: 5)
                    }
                    Text("\(n) sets").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if top.isEmpty { Text("No sets in this range.").font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

struct StrengthCards: View {
    var all: [Workout]
    var range: ChartRange
    @State private var trendId: Int?
    var body: some View {
        let prs = Analytics.prs(all).filter { $0.e1rm != nil }.sorted { ($0.e1rm ?? 0) > ($1.e1rm ?? 0) }
        if !prs.isEmpty {
            let options = prs.prefix(12).map(\.exerciseId)
            let id = trendId ?? options[0]
            let pts = Analytics.trend(id, all).filter { Dates.dayString($0.0) >= range.from }
            VStack(spacing: 14) {
                Card {
                    Text("Strength trend").font(.headline)
                    Picker("Exercise", selection: Binding(get: { id }, set: { trendId = $0 })) {
                        ForEach(options, id: \.self) { Text(Library.shared[$0]?.name ?? "").tag($0) }
                    }
                    .pickerStyle(.menu)
                    if pts.count >= 2 {
                        TrendChart(points: pts).frame(height: 160)
                        Text("Estimated 1-rep max (Epley) from your best set each workout.").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("Log this exercise twice in the range to see a trend.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Card {
                    Text("Personal bests").font(.headline)
                    ForEach(prs.prefix(8)) { p in
                        NavigationLink { ExerciseDetail(id: p.exerciseId) } label: { PRRow(p: p) }.buttonStyle(.plain)
                    }
                    Text("Right: estimated 1-rep max.").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct PRRow: View {
    var p: Analytics.PR
    var body: some View {
        let set = p.bestKg.map { "\(fmt($0)) kg × \(fmt(p.bestReps))" } ?? ""
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(set + " · " + Dates.pretty(p.day)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(fmt(p.e1rm ?? 0, 1)) kg").font(.subheadline.bold().monospacedDigit())
        }
    }
}

struct TrendChart: View {
    var points: [(Date, Double)]
    var body: some View {
        Chart(points.indices, id: \.self) { i in
            LineMark(x: .value("Day", points[i].0), y: .value("Best", points[i].1)).foregroundStyle(Theme.accent).interpolationMethod(.monotone)
            PointMark(x: .value("Day", points[i].0), y: .value("Best", points[i].1)).foregroundStyle(Theme.accent)
        }
        .chartYScale(domain: .automatic(includesZero: false))
    }
}

// ================================================================ body
struct BodyView: View {
    @Environment(AppStore.self) private var store
    @State private var addWeight = false
    @State private var addMeasure: BodyMeasurement?
    @State private var newCat = false
    @State private var catName = ""
    @State private var kg = 70.0
    @State private var range: ChartRange = .quarter

    var body: some View {
        let all = store.data.weights.sorted { $0.date < $1.date }
        let w = all.filter { $0.date >= range.from }
        ScrollView {
            VStack(spacing: 14) {
                RangePicker(range: $range)
                WaistGuardCard()
                Card {
                    HStack {
                        Text("Body weight").font(.headline)
                        Spacer()
                        Button { kg = all.last?.kg ?? store.data.profile.weightKg ?? 70; addWeight = true } label: { Label("Add", systemImage: "plus") }.buttonStyle(SoftButton())
                    }
                    if let last = all.last {
                        HStack(spacing: 10) {
                            StatTile(value: "\(fmt(last.kg, 1)) kg", label: "latest · \(Dates.pretty(last.date))")
                            if let first = w.first, w.count >= 2 {
                                let d = last.kg - first.kg
                                StatTile(value: "\(d >= 0 ? "+" : "")\(fmt(d, 1)) kg", label: "change in \(range.rawValue)", tint: Theme.neutral)
                            }
                        }
                    }
                    if w.count >= 2 {
                        let avg = rolling(w)
                        Chart {
                            ForEach(w.indices, id: \.self) { i in
                                PointMark(x: .value("Day", Dates.day(w[i].date) ?? Date()), y: .value("kg", w[i].kg)).foregroundStyle(Theme.neutral.opacity(0.7)).symbolSize(20)
                            }
                            ForEach(avg.indices, id: \.self) { i in
                                LineMark(x: .value("Day", avg[i].0), y: .value("7-day average", avg[i].1)).foregroundStyle(Theme.accent).interpolationMethod(.monotone)
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 180)
                        Text("Dots: weigh-ins. Line: 7-day average (what to watch, not single days).").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("Weigh in a few times a week (same time, after waking) to see a trend.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ForEach(store.data.measurements) { m in
                    let es = m.entries.filter { $0.date >= range.from }
                    Card {
                        HStack {
                            Text(m.name).font(.headline)
                            Spacer()
                            if let l = m.entries.last { Text("\(fmt(l.value, 1)) \(m.unit)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                            Button { addMeasure = m } label: { Image(systemName: "plus") }.buttonStyle(SoftButton()).accessibilityLabel("Add \(m.name)")
                        }
                        if es.count >= 2 {
                            Chart(es.indices, id: \.self) { i in
                                LineMark(x: .value("Day", Dates.day(es[i].date) ?? Date()), y: .value(m.unit, es[i].value)).foregroundStyle(Theme.accentSoft).interpolationMethod(.monotone)
                                PointMark(x: .value("Day", Dates.day(es[i].date) ?? Date()), y: .value(m.unit, es[i].value)).foregroundStyle(Theme.accentSoft)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 120)
                        } else if m.entries.isEmpty {
                            Text(m.name.lowercased().contains("waist") ? "Measure at the belly button, same morning each week." : "No entries yet.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button { newCat = true } label: { Label("Track a new measurement", systemImage: "ruler") }.buttonStyle(SoftButton())
                ProgressPhotosCard()
                BodyNumbersCard()
            }
            .padding(16)
        }
        .sheet(isPresented: $addWeight) {
            NumberEntrySheet(title: "Body weight", unit: "kg", value: kg, step: 0.1) { v, day in
                store.change("Weight \(fmt(v, 1)) kg saved") { d in
                    d.weights.removeAll { $0.date == day }
                    d.weights.append(WeightEntry(date: day, kg: v))
                    d.profile.weightKg = d.weights.sorted { $0.date < $1.date }.last?.kg
                }
            }
        }
        .sheet(item: $addMeasure) { m in
            NumberEntrySheet(title: m.name, unit: m.unit, value: m.entries.last?.value ?? 80, step: 0.5) { v, day in
                store.change("\(m.name) \(fmt(v, 1)) \(m.unit) saved") { d in
                    if let i = d.measurements.firstIndex(where: { $0.id == m.id }) {
                        d.measurements[i].entries.removeAll { $0.date == day }
                        d.measurements[i].entries.append(MeasureEntry(date: day, value: v, notes: ""))
                        d.measurements[i].entries.sort { $0.date < $1.date }
                    }
                }
            }
        }
        .alert("New measurement", isPresented: $newCat) {
            TextField("Name (e.g. Chest)", text: $catName)
            Button("Add") {
                let n = catName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.change("Tracking \(n)") { $0.measurements.append(BodyMeasurement(id: newId(), name: n, unit: "cm", entries: [])) } }
                catName = ""
            }
            Button("Cancel", role: .cancel) {}
        }
    }
    private func rolling(_ w: [WeightEntry]) -> [(Date, Double)] {
        w.compactMap { e -> (Date, Double)? in
            guard let d = Dates.day(e.date) else { return nil }
            let win = w.filter { Dates.daysBetween($0.date, e.date) >= 0 && Dates.daysBetween($0.date, e.date) < 7 }
            return (d, win.reduce(0) { $0 + $1.kg } / Double(win.count))
        }
    }
}

/// Lean bulk check: is the gain slow enough, and is the waist holding? (NUTRITION.md §3.5 waist guard)
struct WaistGuardCard: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let w = store.data.weights.sorted { $0.date < $1.date }
        let now = avg(w, end: Dates.today), then = avg(w, end: Dates.addDays(Dates.today, -28))
        let rate = (now != nil && then != nil) ? (now! - then!) / 4 : nil
        let goal = (store.latestWeight ?? 70) * 0.0025
        let waist = store.data.measurements.first { $0.name.lowercased().contains("waist") }?.entries.sorted { $0.date < $1.date } ?? []
        let wNow = waist.last
        let wThen = waist.last { Dates.daysBetween($0.date, Dates.today) >= 28 } ?? waist.first
        let dWaist = (wNow != nil && wThen != nil && wNow!.date != wThen!.date) ? wNow!.value - wThen!.value : nil
        let mode = store.data.food.prefs.mode
        Card {
            HStack {
                Label(mode == "lean_bulk" ? "Lean bulk check" : "Body check", systemImage: "shield.lefthalf.filled").font(.headline)
                Spacer()
                if let d = dWaist { status(d) }
            }
            HStack(spacing: 10) {
                StatTile(value: rate.map { "\($0 >= 0 ? "+" : "")\(fmt($0, 2)) kg" } ?? "–",
                         label: mode == "lean_bulk" ? "per week (target +\(fmt(goal, 2)) kg)" : "per week (4-week trend)", tint: Theme.accent)
                StatTile(value: dWaist.map { "\($0 >= 0 ? "+" : "")\(fmt($0, 1)) cm" } ?? "–", label: "waist in 4 weeks (limit +1 cm)", tint: Theme.accent)
            }
            Text(advice(rate: rate, goal: goal, dWaist: dWaist)).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func status(_ d: Double) -> some View {
        let (t, c) = d > 1 ? ("Waist rising", Theme.warn) : d > 0.5 ? ("Watch waist", Theme.warn) : ("Waist holding", Theme.good)
        return Badge(text: t, icon: d > 0.5 ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: c)
    }
    private func advice(rate: Double?, goal: Double, dWaist: Double?) -> String {
        if let d = dWaist, d > 1 { return "Waist is up more than 1 cm in 4 weeks: trim the surplus by 100–150 kcal (Food → ⋯ → Targets)." }
        guard let r = rate else { return "Weigh in a few times a week and measure your waist weekly (same morning, at the belly button) to see this." }
        if r > goal * 2 { return "Gaining faster than twice the target pace: trim 100–150 kcal so it stays lean." }
        if r < goal * 0.25 && store.data.food.prefs.mode == "lean_bulk" { return "Weight is flat. If strength is flat too for 3 weeks, add 100–150 kcal." }
        return "On pace. Food can't choose where fat goes; keeping the surplus small keeps the gain lean."
    }
    /// 7-day average weight ending on `end` (needs at least one weigh-in in that week)
    private func avg(_ w: [WeightEntry], end: String) -> Double? {
        let win = w.filter { $0.date <= end && Dates.daysBetween($0.date, end) < 7 }
        return win.isEmpty ? nil : win.reduce(0) { $0 + $1.kg } / Double(win.count)
    }
}

/// BMI, healthy range, ideal weight (4 formulas), BMR, TDEE. Estimates, labelled as such.
struct BodyNumbersCard: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let p = store.data.profile
        let kg = store.latestWeight
        let age = BodyStats.age(p)
        Card {
            Text("Body numbers").font(.headline)
            if let cm = p.heightCm {
                if let kg {
                    let b = BodyStats.bmi(kg, cm)
                    row("BMI", "\(fmt(b, 1)) · \(BodyStats.bmiCategory(b))")
                }
                let r = BodyStats.healthyRange(cm)
                row("Healthy weight (BMI 18.5–24.9)", "\(fmt(r.0, 1))–\(fmt(r.1, 1)) kg")
                Text("Ideal weight estimates").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                HStack {
                    ForEach(BodyStats.ideal(cm, p.sex), id: \.0) { n, v in
                        VStack(spacing: 2) { Text(fmt(v, 1)).font(.subheadline.bold().monospacedDigit()); Text(n).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
                    }
                }
                if let kg, let age {
                    let bmr = BodyStats.bmr(kg, cm, age, p.sex)
                    let key = BodyStats.activityKey(p)
                    row("BMR (Mifflin-St Jeor)", "\(Int(bmr)) kcal")
                    row("Maintenance (TDEE, \(key))", "\(Int((bmr * (BodyStats.activity[key]?.0 ?? 1.55)).rounded())) kcal")
                }
                if age == nil || kg == nil { Text("Add your birth date and weight in Profile for BMR and maintenance.").font(.caption).foregroundStyle(.secondary) }
            } else {
                Text("Add your height in Profile.").font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Estimates for healthy adults, not medical advice. Muscular people often read 'overweight' on BMI.").font(.caption2).foregroundStyle(.tertiary)
        }
    }
    private func row(_ l: String, _ v: String) -> some View {
        HStack { Text(l).font(.subheadline); Spacer(); Text(v).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
    }
}

struct NumberEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var unit: String
    @State var value: Double
    var step: Double
    var onSave: (Double, String) -> Void
    @State private var day = Date()

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("Value", value: $value, format: .number).keyboardType(.decimalPad).font(.title.bold())
                    Text(unit).foregroundStyle(.secondary)
                }
                .listRowBackground(Theme.card)
                Stepper("±\(fmt(step))", value: $value, step: step).listRowBackground(Theme.card)
                DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date).listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(value, Dates.dayString(day)); dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}
