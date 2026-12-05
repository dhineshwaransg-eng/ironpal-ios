import SwiftUI

struct PlayerRoot: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if let s = store.session {
            if s.kind == "intervals" { IntervalPlayerView() } else { StrengthPlayer() }
        }
    }
}

// ================================================================ strength player
struct StrengthPlayer: View {
    @Environment(AppStore.self) private var store
    @State private var sheet: SheetKind?
    @State private var showFinish = false
    @State private var confirmDiscard = false

    enum SheetKind: String, Identifiable { case swap, add, list, how, notes; var id: String { rawValue } }

    private var s: LiveSession { store.session ?? .placeholder }
    private func update(_ f: (inout LiveSession) -> Void) {
        guard var x = store.session else { return }
        f(&x)
        store.session = x
    }

    var body: some View {
        let ex = s.exercises.indices.contains(s.current) ? s.exercises[s.current] : nil
        VStack(spacing: 0) {
            topBar
            if let ex {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ExerciseDemo(exerciseId: ex.exerciseId, height: 280)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(ex.name).font(.title2.bold())
                                Spacer()
                                if let g = ex.supersetGroup { Pill(text: "Superset \(g)", color: Theme.accent.opacity(0.4)) }
                            }
                            Text(muscleList(Library.shared[ex.exerciseId]?.primary ?? [])).font(.subheadline).foregroundStyle(.secondary)
                            if let sw = ex.swappedFrom { Text("Swapped from \(sw) for your kit").font(.caption).foregroundStyle(Theme.warn) }
                            if !ex.comment.isEmpty { Text(ex.comment).font(.callout).padding(.top, 2) }
                            if let a = ex.advice { Label(a, systemImage: "chart.line.uptrend.xyaxis").font(.callout).foregroundStyle(Theme.accent).padding(.top, 2) }
                        }
                        SetList(ex: ex, update: update, onDone: done)
                        actionRow
                        nextUp
                    }
                    .padding(16)
                    .padding(.bottom, 40)
                }
            } else {
                Spacer()
                Text("No exercises yet").foregroundStyle(.secondary)
                Button("Add an exercise") { sheet = .add }.buttonStyle(BigButton()).padding()
                Spacer()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .overlay { if let r = s.rest, r.until > Date().addingTimeInterval(-1) { RestOverlay(rest: r, update: update) } }
        .sheet(item: $sheet) { k in
            switch k {
            case .swap: if let ex { SwapSheet(exerciseId: ex.exerciseId) { new in swapCurrent(to: new) } }
            case .add: ExercisePicker(title: "Add exercise") { new in addExercise(new) }
            case .list: ExerciseListSheet(update: update)
            case .how: if let ex { NavigationStack { ExerciseDetail(id: ex.exerciseId) } }
            case .notes: NotesSheet(text: Binding(get: { s.notes }, set: { v in update { $0.notes = v } }))
            }
        }
        .sheet(isPresented: $showFinish) { FinishSheet() }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = store.data.settings.keepAwake
            SoundEngine.shared.hold("workout")
            if s.allDone { showFinish = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var topBar: some View {
        HStack {
            Button { store.showPlayer = false } label: { Image(systemName: "chevron.down").font(.title3.bold()).frame(width: 44, height: 44) }
                .accessibilityLabel("Minimise")
            Spacer()
            VStack(spacing: 0) {
                Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("\(mmss(ctx.date.timeIntervalSince(s.startedAt))) · \(s.doneSets)/\(s.totalSets) sets")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Finish") { showFinish = true }.font(.headline).frame(height: 44)
        }
        .padding(.horizontal, 12)
    }

    private var actionRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { sheet = .swap } label: { Label("Swap", systemImage: "arrow.triangle.2.circlepath") }
                Button { update { x in let e = x.exercises[x.current]; var n = e.sets.last ?? LiveSet(); n.done = false; n.doneAt = nil; x.exercises[x.current].sets.append(n) } } label: { Label("Add set", systemImage: "plus") }
                Button { update { x in x.current = (x.current + 1) % max(1, x.exercises.count) } } label: { Label("Next", systemImage: "forward") }
                Button { sheet = .list } label: { Label("All", systemImage: "list.number") }
                Button { sheet = .add } label: { Label("Add", systemImage: "plus.square.on.square") }
                Button { sheet = .how } label: { Label("How to", systemImage: "info.circle") }
                Button { sheet = .notes } label: { Label("Notes", systemImage: "note.text") }
            }
            .buttonStyle(SoftButton())
        }
    }

    @ViewBuilder private var nextUp: some View {
        let open = s.exercises.indices.filter { $0 != s.current && s.exercises[$0].open }
        if let i = open.first(where: { $0 > s.current }) ?? open.first {
            let n = s.exercises[i]
            Button { update { $0.current = i } } label: {
                HStack(spacing: 12) {
                    Thumb(exerciseId: n.exerciseId, size: 44)
                    VStack(alignment: .leading) {
                        Text("Next").font(.caption).foregroundStyle(.secondary)
                        Text(n.name).font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Text("\(n.sets.filter { !$0.done }.count) sets").font(.caption).foregroundStyle(.secondary)
                }
                .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
    }

    /// a set was ticked: move on, start the rest timer (with beeps scheduled now, so they play even when locked)
    private func done(_ si: Int) {
        guard let before = store.session else { return }
        let was = before.exercises[before.current].sets[si].done
        var after = before
        after.toggle(si)
        if !was {
            Haptics.success()
            if after.allDone {
                after.rest = nil
                store.session = after
                showFinish = true
                return
            }
            after.rest = LiveSession.restAfter(before: before, after: after, settings: store.data.settings)
        }
        store.session = after
    }

    private func swapCurrent(to new: LibExercise) {
        update { x in
            let old = x.exercises[x.current]
            var p = PlannedExercise(id: 0, exerciseId: new.id, name: new.name, comment: "", sets: old.sets.count, repMin: old.repMin,
                                    repMax: old.repMax, weightKg: nil, restSeconds: old.restSeconds, rir: old.sets.first?.rir, supersetGroup: old.supersetGroup)
            p.sets = max(1, old.sets.filter { !$0.done }.count)
            var e = LiveSession.liveExercise(p, store: store, swappedFrom: old.name)
            e.supersetGroup = old.supersetGroup
            if old.sets.contains(where: \.done) {
                x.exercises[x.current].sets.removeAll { !$0.done }
                x.exercises.insert(e, at: x.current + 1)
                x.current += 1
            } else {
                x.exercises[x.current] = e
            }
        }
    }

    private func addExercise(_ new: LibExercise) {
        update { x in
            let p = PlannedExercise(id: 0, exerciseId: new.id, name: new.name, comment: "", sets: 3, repMin: 8, repMax: 12, weightKg: nil,
                                    restSeconds: store.data.settings.defaultRestSeconds, rir: 2, supersetGroup: nil)
            x.exercises.append(LiveSession.liveExercise(p, store: store))
            x.current = x.exercises.count - 1
        }
    }
}

// ---------------------------------------------------------------- sets
struct SetList: View {
    @Environment(AppStore.self) private var store
    var ex: LiveExercise
    var update: ((inout LiveSession) -> Void) -> Void
    var onDone: (Int) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(ex.sets.enumerated()), id: \.offset) { i, st in
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.headline.monospacedDigit()).frame(width: 22).foregroundStyle(st.done ? Theme.good : .secondary)
                    if ex.mode == "reps" {
                        Stepper2(label: "reps", value: Binding(get: { st.reps ?? Double(ex.repMax) }, set: { v in update { $0.setValue(i, reps: v) } }))
                        Stepper2(label: "kg", value: Binding(get: { st.weightKg ?? 0 }, set: { v in update { $0.setValue(i, kg: .some(v > 0 ? v : nil)) } }),
                                 step: weightStep, format: { $0 == 0 ? "BW" : fmt($0) })
                    } else {
                        Stepper2(label: ex.mode == "minutes" ? "min" : "sec",
                                 value: Binding(get: { (st.seconds ?? 0) / (ex.mode == "minutes" ? 60 : 1) },
                                                set: { v in update { $0.setValue(i, seconds: v * (ex.mode == "minutes" ? 60 : 1)) } }),
                                 step: ex.mode == "minutes" ? 1 : 5)
                        if !st.done { TimedSetButton(ex: ex, setIndex: i, update: update, onDone: onDone) }
                    }
                    Spacer(minLength: 0)
                    Button { onDone(i) } label: {
                        Image(systemName: st.done ? "checkmark.circle.fill" : "circle").font(.system(size: 34))
                            .foregroundStyle(st.done ? Theme.good : .secondary)
                    }
                    .accessibilityLabel(st.done ? "Untick set \(i + 1)" : "Tick set \(i + 1)")
                }
                .padding(10)
                .background(st.done ? Theme.good.opacity(0.08) : Theme.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var weightStep: Double {
        let req = Library.shared[ex.exerciseId].map { Library.shared.required($0) } ?? []
        let uses = EquipmentKit.uses(req)
        let w = EquipmentKit.weights(store.data.equipment.current, uses: uses)
        if w.count >= 2 { return max(0.5, zip(w.dropFirst(), w).map { $0 - $1 }.min() ?? 2.5) }
        return 2.5
    }
}

/// Start a countdown for a timed set (plank, rope…). Beeps at 3-2-1 and the end even with the screen locked.
struct TimedSetButton: View {
    @Environment(AppStore.self) private var store
    var ex: LiveExercise
    var setIndex: Int
    var update: ((inout LiveSession) -> Void) -> Void
    var onDone: (Int) -> Void

    var body: some View {
        if let end = ex.timerEnd {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let left = end.timeIntervalSince(ctx.date)
                Button { stop(finished: false) } label: {
                    Text(left > 0 ? mmss(left) : "Done").font(.title3.monospacedDigit().bold()).frame(minWidth: 70)
                }
                .buttonStyle(BigButton(color: Theme.accent))
                .onChange(of: left <= 0) { _, over in if over { stop(finished: true) } }
            }
            .onAppear { if end <= Date() { stop(finished: true) } }
        } else {
            Button { start() } label: { Image(systemName: "play.fill").frame(width: 44, height: 40) }
                .buttonStyle(BigButton())
                .accessibilityLabel("Start timer")
        }
    }

    private func start() {
        let secs = ex.sets[setIndex].seconds ?? 60
        let end = Date().addingTimeInterval(secs + 3)
        update { x in if let i = x.exercises.firstIndex(where: { $0.id == ex.id }) { x.exercises[i].timerEnd = end } }
        var cues = SoundEngine.countdown(end: end.addingTimeInterval(-secs), endFreq: 990, from: 3)   // get ready 3-2-1-go
        if secs >= 120 { stride(from: 60.0, to: secs, by: 60).forEach { m in cues.append(.init(at: end.addingTimeInterval(-secs + m), freq: 770, ms: 140)) } }
        cues += SoundEngine.countdown(end: end, endFreq: 990, endTimes: 3)
        SoundEngine.shared.schedule(cues, group: "timed-\(ex.id)")
        SoundEngine.notify(at: end, title: "\(ex.name) done", body: "Tap to log it.", id: "timed-\(ex.id)")
        if secs >= 60 { Voice2.shared.say("Get ready. \(ex.name)") }
    }

    private func stop(finished: Bool) {
        let end = ex.timerEnd
        SoundEngine.shared.cancel("timed-\(ex.id)")
        SoundEngine.cancelNotification("timed-\(ex.id)")
        update { x in
            guard let i = x.exercises.firstIndex(where: { $0.id == ex.id }) else { return }
            x.exercises[i].timerEnd = nil
            if !finished, let end {
                // stopped early: log the time actually done
                let planned = x.exercises[i].sets[setIndex].seconds ?? 0
                let done = max(0, planned - max(0, end.timeIntervalSinceNow))
                if done > 5 { x.exercises[i].sets[setIndex].seconds = (done / 5).rounded() * 5 }
            }
            if ex.mode == "minutes" {
                let kg = store.latestWeight ?? 70
                let mins = (x.exercises[i].sets[setIndex].seconds ?? 0) / 60
                x.exercises[i].sets[setIndex].kcal = (CardioPlan.met(for: Library.shared[ex.exerciseId]) * kg * mins / 60).rounded()
            }
        }
        if finished || (end.map { $0.timeIntervalSinceNow < (ex.sets[setIndex].seconds ?? 0) - 5 } ?? false) {
            if let s = store.session, s.exercises.indices.contains(s.current), s.exercises[s.current].id == ex.id { onDone(setIndex) }
        }
    }
}

// ---------------------------------------------------------------- rest
struct RestOverlay: View {
    @Environment(AppStore.self) private var store
    var rest: RestTimer
    var update: ((inout LiveSession) -> Void) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
            let left = rest.until.timeIntervalSince(ctx.date)
            VStack(spacing: 22) {
                Text(rest.kind == "switch" ? "Switch" : "Rest").font(.title2.bold()).foregroundStyle(.secondary)
                ZStack {
                    Circle().stroke(Theme.card2, lineWidth: 14)
                    Circle().trim(from: 0, to: max(0, min(1, left / Double(max(1, rest.total)))))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text(mmss(left)).font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                }
                .frame(width: 240, height: 240)
                Text("Next: \(rest.next)").font(.headline)
                HStack(spacing: 14) {
                    Button("−15 s") { shift(-15) }.buttonStyle(SoftButton())
                    Button("Skip") { end() }.buttonStyle(BigButton())
                    Button("+15 s") { shift(15) }.buttonStyle(SoftButton())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg.opacity(0.96).ignoresSafeArea())
            .onChange(of: left <= -0.6) { _, over in if over { update { $0.rest = nil } } }
        }
        .onAppear { arm() }
        .onChange(of: rest.until) { _, _ in arm() }
    }

    private func arm() {
        SoundEngine.shared.cancel("rest")
        SoundEngine.cancelNotification("rest")
        guard store.data.settings.restBeep else { return }
        SoundEngine.shared.schedule(SoundEngine.countdown(end: rest.until, endFreq: 990, endTimes: 2), group: "rest")
        SoundEngine.notify(at: rest.until, title: "Rest over", body: "Next: \(rest.next)", id: "rest")
        if store.data.settings.vibrate {
            let d = rest.until.timeIntervalSinceNow
            if d > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + d) { if store.session?.rest?.until == rest.until { Haptics.warn() } } }
        }
    }
    private func shift(_ s: Double) {
        update { x in
            guard var r = x.rest else { return }
            r.until = max(Date().addingTimeInterval(1), r.until.addingTimeInterval(s))
            r.total = max(r.total, Int(r.until.timeIntervalSinceNow.rounded()))
            x.rest = r
        }
    }
    private func end() {
        SoundEngine.shared.cancel("rest")
        SoundEngine.cancelNotification("rest")
        update { $0.rest = nil }
    }
}

// ---------------------------------------------------------------- sheets
struct ExerciseListSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var update: ((inout LiveSession) -> Void) -> Void

    var body: some View {
        NavigationStack {
            List {
                if let s = store.session {
                    ForEach(Array(s.exercises.enumerated()), id: \.element.id) { i, e in
                        Button { update { $0.current = i }; dismiss() } label: {
                            HStack {
                                Thumb(exerciseId: e.exerciseId, size: 40)
                                VStack(alignment: .leading) {
                                    Text(e.name).font(.subheadline.weight(.semibold))
                                    Text("\(e.sets.filter(\.done).count)/\(e.sets.count) sets").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !e.open { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                                if i == s.current { Image(systemName: "play.fill").foregroundStyle(Theme.accent) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onMove { from, to in update { x in
                        guard x.exercises.indices.contains(x.current) else { x.exercises.move(fromOffsets: from, toOffset: to); return }
                        let cur = x.exercises[x.current].id
                        x.exercises.move(fromOffsets: from, toOffset: to)
                        x.current = x.exercises.firstIndex { $0.id == cur } ?? 0
                    } }
                    .onDelete { idx in update { x in
                        let cur = x.exercises.indices.contains(x.current) ? x.exercises[x.current].id : nil
                        for i in idx where x.exercises.indices.contains(i) {
                            SoundEngine.shared.cancel("timed-\(x.exercises[i].id)")
                            SoundEngine.cancelNotification("timed-\(x.exercises[i].id)")
                        }
                        x.exercises.remove(atOffsets: idx)
                        x.current = cur.flatMap { id in x.exercises.firstIndex { $0.id == id } } ?? min(x.current, max(0, x.exercises.count - 1))
                        x.rest = nil
                    } }
                }
            }
            .themedList()
            .navigationTitle("Exercises")
            .toolbar { EditButton(); Button("Done") { dismiss() } }
        }
    }
}

struct NotesSheet: View {
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            TextEditor(text: $text).padding().navigationTitle("Notes")
                .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium])
    }
}

struct FinishSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var feel = 2
    @State private var discard = false

    var body: some View {
        NavigationStack {
            if let s = store.session {
                let w = s.toWorkout()
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            stat("\(Int((w.minutes ?? 0).rounded()))", "min")
                            stat("\(w.sets.count)", "sets")
                            stat(fmt(Analytics.volume(w), 0), "kg moved")
                            if let k = w.kcal { stat("\(Int(k))", "kcal") }
                        }
                        Picker("How did it feel?", selection: $feel) {
                            Text("Easy").tag(1); Text("Good").tag(2); Text("Hard").tag(3)
                        }.pickerStyle(.segmented)
                        if !s.allDone { Text("\(s.totalSets - s.doneSets) sets not ticked. They won't be saved.").font(.footnote).foregroundStyle(Theme.warn) }
                        Button { save() } label: { Label("Save workout", systemImage: "checkmark").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton()).disabled(w.sets.isEmpty)
                        Button { save(); startTabata() } label: { Label("Save + Abs Tabata finisher (music)", systemImage: "music.note").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton(color: Theme.card2)).disabled(w.sets.isEmpty)
                        Button("Keep training") { dismiss() }.padding(.top, 4)
                        Button("Discard workout", role: .destructive) { discard = true }.padding(.top, 10)
                    }
                    .padding()
                }
                .navigationTitle("Finish workout")
                .navigationBarTitleDisplayMode(.inline)
                .confirmationDialog("Throw this workout away?", isPresented: $discard, titleVisibility: .visible) {
                    Button("Discard", role: .destructive) { close() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack { Text(v).font(.title2.bold()); Text(l).font(.caption).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity).padding(.vertical, 10).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func save() {
        guard let s = store.session else { return }
        var w = s.toWorkout()
        w.impression = feel
        store.change("Workout saved: \(w.title)") { $0.workouts.append(w) }
        close()
        Haptics.success()
    }
    private func close() {
        dismiss()
        store.endSession()
    }
    private func startTabata() {
        let ex = CardioPlan.resolve(pool: "abs", profile: store.data.equipment.current)
        let plan = IntervalPlan(key: nil, title: "Abs Tabata", work: 20, rest: 10, rounds: 8, blocks: 2, blockRest: 60, exercises: ex, perBlock: true, met: 8, music: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            store.session = LiveSession.intervals(plan)
            store.showPlayer = true
        }
    }
}
