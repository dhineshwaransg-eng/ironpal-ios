import SwiftUI
import Charts

struct WorkoutTab: View {
    @Environment(AppStore.self) private var store
    @Binding var showProfile: Bool
    @State private var showIntervals = false
    @State private var showCardioLog: Int?
    @State private var pickDay = false
    @State private var startConfirm: (() -> Void)?
    @State private var askReplace = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let s = store.session { resumeCard(s) }
                readinessCard
                todayCard
                CardioPlanCard(onLog: { showCardioLog = $0 })
                quickRow
                weekCard
            }
            .padding(16)
        }
        .themedScreen()
        .navigationTitle(greeting)
        .toolbar { ProfileButton(show: $showProfile) }
        .sheet(isPresented: $showIntervals) { IntervalSetup() }
        .sheet(item: Binding(get: { showCardioLog.map { CardioLogPreset(minutes: $0) } }, set: { showCardioLog = $0?.minutes })) { p in CardioLogSheet(presetMinutes: p.minutes) }
        .sheet(isPresented: $pickDay) { DayPicker { day in begin(title: day.name, routineId: store.activeRoutine?.id, dayId: day.id, exs: day.exercises) } }
        .onChange(of: store.startTodayRequested) { _, v in if v { startRequested() } }
        .onAppear { if store.startTodayRequested { startRequested() } }
        .confirmationDialog("You have a workout in progress", isPresented: $askReplace, titleVisibility: .visible) {
            Button("Discard it and start the new one", role: .destructive) { startConfirm?() }
            Button("Keep the current one", role: .cancel) {}
        }
    }

    /// Apple Health says recovery is lagging (resting HR up / HRV down): suggest an easier day.
    @ViewBuilder private var readinessCard: some View {
        if let i = HealthInsights.make(store.data).first(where: { $0.tone < 0 && ($0.icon == "heart" || $0.icon == "waveform.path.ecg") }) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: i.icon).font(.title3).foregroundStyle(Theme.warn)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recovery signal from Apple Health").font(.caption.weight(.bold)).foregroundStyle(Theme.warn)
                    Text(i.text).font(.subheadline)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Theme.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let n = store.data.profile.name.isEmpty ? "" : ", \(store.data.profile.name)"
        return (h < 12 ? "Morning" : h < 18 ? "Afternoon" : "Evening") + n
    }

    private func resumeCard(_ s: LiveSession) -> some View {
        Button { store.showPlayer = true } label: {
            HStack {
                Image(systemName: "play.circle.fill").font(.largeTitle)
                VStack(alignment: .leading) {
                    Text("Resume: \(s.title)").font(.headline)
                    Text("\(s.doneSets)/\(s.totalSets) sets · started \(s.startedAt.formatted(date: .omitted, time: .shortened))").font(.caption)
                }
                Spacer()
            }
            .padding().background(Theme.accent, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var todayCard: some View {
        if let plan = Planner.today(store) {
            let rmap = Recovery.map(store.data.workouts)
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Today").font(.caption).foregroundStyle(.secondary)
                        Text(plan.day.name).font(.title2.bold())
                        Text("\(plan.routine.name) · ~\(Planner.estimateMinutes(plan.exercises)) min").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if plan.trainedToday { Pill(text: "Trained today ✓", color: Theme.good.opacity(0.3)) }
                }
                Text(plan.reason).font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Text("Muscle recovery: now → after this workout").font(.caption).foregroundStyle(.secondary)
                }
                if !plan.day.description.isEmpty { Text(plan.day.description).font(.footnote) }
                ForEach(plan.exercises) { e in
                    HStack(spacing: 12) {
                        Thumb(exerciseId: e.exerciseId, size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                                .accessibilityLabel(e.name)
                            Text(plannedText(e)).font(.caption).foregroundStyle(.secondary)
                            if let o = plan.swapped[e.id] { Text("Swapped from \(o) (kit)").font(.caption2).foregroundStyle(Theme.warn) }
                            if plan.cannotDo.contains(e.id) { Text("Your kit can't do this one").font(.caption2).foregroundStyle(Theme.bad) }
                        }
                        Spacer()
                        if let ex = Library.shared[e.exerciseId], let m = ex.rprimary.first, let st = rmap[m] {
                            let drop = Recovery.projectedDrop(ex.rprimary, ex.rsecondary, sets: e.sets, current: rmap)[m] ?? 0
                            VStack(alignment: .trailing) {
                                Text("\(st.recovery)%").font(.caption.bold()).foregroundStyle(Theme.recoveryColor(st.recovery))
                                Text("↘ \(drop)%").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if plan.trainedToday, let done = store.data.workouts.filter({ $0.day == Dates.today && !$0.sets.isEmpty }).last {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Theme.good)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Done today: \(done.title)").font(.subheadline.weight(.semibold))
                            Text("\(done.minutes.map { "\(Int($0.rounded())) min · " } ?? "")\(done.sets.count) sets · \(Int(Analytics.volume(done)).formatted()) kg").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12).background(Theme.good.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    Button { begin(title: plan.day.name, routineId: plan.routine.id, dayId: plan.day.id, exs: plan.exercises, swapped: plan.swapped) } label: {
                        Label("Train again anyway", systemImage: "play").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SoftButton())
                } else {
                    Button { begin(title: plan.day.name, routineId: plan.routine.id, dayId: plan.day.id, exs: plan.exercises, swapped: plan.swapped) } label: {
                        Label("Start workout", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(BigButton())
                }
                Button("Do a different day") { pickDay = true }.font(.subheadline).frame(maxWidth: .infinity)
            }
        } else {
            Card {
                Text("No active plan").font(.headline)
                Text("Pick or build a routine in the Routines tab, or start a one-off workout below.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var quickRow: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            quick("Ready muscles", "bolt.heart", "Fresh muscles only") {
                if let r = Planner.readyWorkout(store) { begin(title: r.title, routineId: nil, dayId: nil, exs: r.exercises) }
                else { store.toast = "Nothing is fully recovered yet. Rest, walk or stretch today." }
            }
            quick("Intervals", "timer", "Tabata · HIIT · rope") { showIntervals = true }
            quick("Log cardio", "figure.run", "Walk, run, bike") { showCardioLog = 30 }
            quick("Empty workout", "plus", "Add as you go") { begin(title: "Workout", routineId: nil, dayId: nil, exs: []) }
        }
    }

    private func quick(_ t: String, _ icon: String, _ sub: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(Theme.accent)
                Text(t).font(.subheadline.bold())
                Text(sub).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var weekCard: some View {
        let ws = Dates.weekStart(Dates.today)
        let week = store.data.workouts.filter { $0.day >= ws }
        let days = Set(week.filter { !$0.sets.isEmpty }.map(\.day)).count
        let mins = (0..<7).map { i -> (String, Double) in
            let d = Dates.addDays(ws, i)
            return (d, week.filter { $0.day == d }.reduce(0.0) { $0 + ($1.minutes ?? 0) })
        }
        return Card {
            HStack {
                Text("This week").font(.headline)
                Spacer()
                Text("\(days)/\(store.data.profile.daysPerWeek ?? 4) days").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart(mins, id: \.0) { d, m in
                BarMark(x: .value("Day", Dates.pretty(d, style: "EEEEE") + d.suffix(2)), y: .value("Minutes", m))
                    .foregroundStyle(d == Dates.today ? Theme.accent : Theme.accentSoft.opacity(0.7)).cornerRadius(4)
            }
            .chartXAxis { AxisMarks { v in AxisValueLabel { if let s = v.as(String.self) { Text(String(s.prefix(1))) } } } }
            .chartYAxis(.hidden)
            .frame(height: 70)
            HStack {
                stat("\(Int(mins.reduce(0) { $0 + $1.1 }))", "minutes")
                stat("\(week.reduce(0) { $0 + $1.sets.count })", "sets")
                stat("\(Analytics.streakWeeks(store.data.workouts))", "week streak")
            }
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack { Text(v).font(.title3.bold()); Text(l).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }

    /// Siri / widget / Control Center "start workout": resume a running one, else start today's plan.
    private func startRequested() {
        store.startTodayRequested = false
        if store.session != nil { store.showPlayer = true; return }
        if let plan = Planner.today(store), !plan.exercises.isEmpty {
            begin(title: plan.day.name, routineId: plan.routine.id, dayId: plan.day.id, exs: plan.exercises, swapped: plan.swapped)
        } else {
            store.toast = "No workout planned today. Pick one below."
        }
    }

    private func begin(title: String, routineId: Int?, dayId: Int?, exs: [PlannedExercise], swapped: [Int: String] = [:]) {
        let go = {
            if store.session != nil { store.endSession() }      // replacing: clear the old one's timers + Live Activity
            store.session = LiveSession.start(title: title, routineId: routineId, dayId: dayId, planned: exs, swapped: swapped, store: store)
            store.showPlayer = true
        }
        if store.session != nil { startConfirm = go; askReplace = true } else { go() }
    }
}

func plannedText(_ e: PlannedExercise) -> String {
    let m = LiveSession.mode(for: Library.shared[e.exerciseId])
    let reps = m == "minutes" ? "\(e.repMax) min" : m == "seconds" ? "\(e.repMax) s" : (e.repMin == e.repMax ? "\(e.repMax)" : "\(e.repMin)-\(e.repMax)")
    var t = "\(e.sets) × \(reps)"
    if let kg = e.weightKg, kg > 0 { t += " @ \(fmt(kg)) kg" }
    if e.restSeconds > 0 { t += " · rest \(e.restSeconds)s" }
    return t
}

struct DayPicker: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onPick: (RoutineDay) -> Void
    var body: some View {
        NavigationStack {
            List(store.activeRoutine?.days.filter { !$0.isRest && !$0.exercises.isEmpty } ?? []) { d in
                Button { onPick(d); dismiss() } label: {
                    VStack(alignment: .leading) {
                        Text(d.name).font(.headline)
                        Text(d.exercises.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .buttonStyle(.plain)
            }
            .themedList()
            .navigationTitle("Pick a day")
            .toolbar { Button("Close") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CardioLogPreset: Identifiable { var minutes: Int; var id: Int { minutes } }

/// Log cardio done outside the app (walk, run, bike…).
struct CardioLogSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var presetMinutes: Int
    @State private var kind = "Walk"
    @State private var minutes = 30.0
    @State private var km = 0.0
    @State private var day = Date()
    private let mets: [String: Double] = ["Walk": 4.3, "Brisk walk": 5, "Run": 9.8, "Jog": 7, "Bike": 7, "Rope": 11, "Swim": 7, "Other": 6]

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) { ForEach(mets.keys.sorted(), id: \.self) { Text($0) } }
                Stepper("Minutes: \(Int(minutes))", value: $minutes, in: 5...300, step: 5)
                Stepper("Distance: \(fmt(km, 1)) km", value: $km, in: 0...100, step: 0.5)
                DatePicker("When", selection: $day)
                let kcal = (mets[kind] ?? 6) * (store.latestWeight ?? 70) * minutes / 60
                Text("≈ \(Int(kcal)) kcal (MET estimate)").foregroundStyle(.secondary)
                Button("Save") {
                    let start = day.addingTimeInterval(-minutes * 60)
                    let w = Workout(id: newId(), routineId: nil, dayId: nil, title: "Cardio: \(kind)", start: Dates.iso(start), end: Dates.iso(day),
                                    notes: "\(kind) \(Int(minutes)) min\(km > 0 ? ", \(fmt(km, 1)) km" : ""), ~\(Int(kcal)) kcal (MET estimate)",
                                    impression: nil, kcal: kcal.rounded(), sets: [])
                    store.change("Cardio logged: \(kind) \(Int(minutes)) min") { $0.workouts.append(w) }
                    dismiss()
                }
            }
            .themedList()
            .navigationTitle("Log cardio")
            .toolbar { Button("Close") { dismiss() } }
            .onAppear { minutes = Double(presetMinutes) }
        }
        .presentationDetents([.medium, .large])
    }
}
