import SwiftUI

/// The 6-week stamina + fat-loss plan: this week's sessions, minutes vs target, start buttons.
struct CardioPlanCard: View {
    @Environment(AppStore.self) private var store
    var onLog: (Int) -> Void
    @State private var showAll = false

    var body: some View {
        let w = CardioPlan.summary(store)
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.week.map { "Cardio plan · week \($0) of \(CardioPlan.weeks)" } ?? "Cardio this week").font(.headline)
                    Text("\(w.minutes) / \(w.target) min · \(w.kcal) kcal").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "heart.fill").foregroundStyle(Theme.bad)
            }
            ProgressView(value: Double(min(w.minutes, w.target)), total: Double(max(1, w.target))).tint(Theme.accent)
            if w.week != nil {
                let next = w.sessions.first { !w.done.contains($0.key) }
                if let n = next { sessionRow(n, done: false, highlight: true) } else { Text("All sessions done this week 🎉").font(.subheadline) }
                if showAll {
                    ForEach(w.sessions.filter { $0.key != next?.key }) { s in sessionRow(s, done: w.done.contains(s.key), highlight: false) }
                }
                HStack {
                    Button(showAll ? "Less" : "All sessions") { withAnimation { showAll.toggle() } }.font(.subheadline)
                    Spacer()
                    Button("Stop plan") { store.change("Cardio plan stopped") { $0.cardioPlan?.active = false } }.font(.caption).foregroundStyle(.secondary)
                }
            } else {
                HStack {
                    Text("6-week stamina + fat-loss plan: Tabata, HIIT, rope, Zone 2.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Start") { store.change("Cardio plan started") { $0.cardioPlan = CardioPlanState(started: Dates.weekStart(Dates.today), active: true) } }
                        .buttonStyle(SoftButton())
                }
            }
        }
    }

    private func sessionRow(_ s: CardioPlan.Session, done: Bool, highlight: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : s.kind == "steady" ? "figure.walk" : "timer")
                .foregroundStyle(done ? Theme.good : Theme.accent).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(s.title) · \(s.minutes) min").font(.subheadline.weight(.semibold))
                Text(s.desc).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !done {
                Button(s.kind == "steady" ? "Log" : "Start") { start(s) }
                    .buttonStyle(highlight ? AnyButtonStyle(BigButton()) : AnyButtonStyle(SoftButton()))
            }
        }
    }

    private func start(_ s: CardioPlan.Session) {
        guard var plan = s.plan else { onLog(s.minutes); return }
        plan.exercises = CardioPlan.resolve(pool: s.pool ?? "hiit", profile: store.data.equipment.current)
        store.session = LiveSession.intervals(plan)
        store.showPlayer = true
    }
}

struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

/// Build your own interval timer.
struct IntervalSetup: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var work = 20.0
    @State private var rest = 10.0
    @State private var rounds = 8.0
    @State private var blocks = 1.0
    @State private var blockRest = 60.0
    @State private var pool = "abs"
    @State private var music = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Presets") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Intervals.presets) { p in
                                Button(p.label) { work = Double(p.work); rest = Double(p.rest); rounds = Double(p.rounds); blocks = Double(p.blocks); blockRest = Double(p.blockRest) }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Timing") {
                    Stepper("Work: \(Int(work)) s", value: $work, in: 5...300, step: 5)
                    Stepper("Rest: \(Int(rest)) s", value: $rest, in: 0...300, step: 5)
                    Stepper("Rounds: \(Int(rounds))", value: $rounds, in: 1...40)
                    Stepper("Blocks: \(Int(blocks))", value: $blocks, in: 1...8)
                    if blocks > 1 { Stepper("Between blocks: \(Int(blockRest)) s", value: $blockRest, in: 0...300, step: 15) }
                }
                .listRowBackground(Theme.card)
                Section("Moves") {
                    Picker("Exercises", selection: $pool) {
                        Text("Abs").tag("abs"); Text("Full body").tag("hiit"); Text("Rope").tag("rope"); Text("Timer only").tag("none")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Music", isOn: $music)
                }
                .listRowBackground(Theme.card)
                Section {
                    let total = Intervals.total(plan)
                    Text("Total \(mmss(Double(total)))").foregroundStyle(.secondary)
                    Button { go() } label: { Text("Start").frame(maxWidth: .infinity) }.buttonStyle(BigButton())
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Intervals")
            .toolbar { Button("Close") { dismiss() } }
        }
    }

    private var plan: IntervalPlan {
        let title = pool == "abs" ? "Abs Tabata" : pool == "rope" ? "Rope intervals" : pool == "hiit" ? "HIIT Burn" : "Intervals"
        return IntervalPlan(key: nil, title: title, work: Int(work), rest: Int(rest), rounds: Int(rounds), blocks: Int(blocks), blockRest: Int(blockRest),
                            exercises: [], perBlock: pool == "abs", met: 8, music: music)
    }

    private func go() {
        var p = plan
        if pool != "none" { p.exercises = CardioPlan.resolve(pool: pool, profile: store.data.equipment.current) }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            store.session = LiveSession.intervals(p)
            store.showPlayer = true
        }
    }
}

/// Full-screen interval player: big demo, ring, music, 3-2-1 beeps on the sample clock (works locked).
struct IntervalPlayerView: View {
    @Environment(AppStore.self) private var store
    @State private var showSummary = false
    @State private var musicOn = true
    @State private var volume = 0.55

    private var plan: IntervalPlan { store.session?.intervals ?? IntervalPlan(key: nil, title: "", work: 20, rest: 10, rounds: 1, blocks: 1, blockRest: 0, exercises: [], perBlock: false, met: 8, music: false) }
    private var run: IvRun { store.session?.ivRun ?? IvRun() }

    var body: some View {
        let segs = Intervals.segments(plan)
        TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
            let el = run.elapsed(ctx.date)
            let pos = Intervals.position(segs, el)
            VStack(spacing: 14) {
                HStack {
                    Button { store.showPlayer = false } label: { Image(systemName: "chevron.down").font(.title3.bold()).frame(width: 44, height: 44) }.accessibilityLabel("Minimise")
                    Spacer()
                    Text(plan.title).font(.headline)
                    Spacer()
                    Button("End") { pause(); showSummary = true }.frame(height: 44)
                }
                .padding(.horizontal, 12)
                if let e = pos.seg.ex, plan.exercises.indices.contains(e) {
                    ExerciseImage(exerciseId: plan.exercises[e].exerciseId, height: 300).padding(.horizontal)
                    Text((pos.seg.kind == .work ? "" : "Next: ") + plan.exercises[e].name).font(.title3.bold()).multilineTextAlignment(.center)
                } else {
                    Spacer().frame(height: 40)
                }
                Text(label(pos.seg.kind)).font(.title2.weight(.heavy)).foregroundStyle(color(pos.seg.kind))
                ZStack {
                    Circle().stroke(Theme.card2, lineWidth: 16)
                    Circle().trim(from: 0, to: max(0, min(1, pos.left / Double(max(1, pos.seg.sec)))))
                        .stroke(color(pos.seg.kind), style: StrokeStyle(lineWidth: 16, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack {
                        Text(mmss(pos.left)).font(.system(size: 60, weight: .bold, design: .rounded).monospacedDigit())
                        Text("Round \(pos.seg.round)/\(plan.rounds)" + (plan.blocks > 1 ? " · Block \(pos.seg.block)/\(plan.blocks)" : "")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 220, height: 220)
                Text("\(mmss(Double(Intervals.total(plan)) - el)) left").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Button { skip(segs, pos) } label: { Image(systemName: "forward.end.fill").frame(width: 56, height: 56) }.buttonStyle(SoftButton()).accessibilityLabel("Skip")
                    Button { run.since == nil ? resume() : pause() } label: {
                        Image(systemName: run.since == nil ? "play.fill" : "pause.fill").font(.title).frame(width: 80, height: 64)
                    }
                    .buttonStyle(BigButton())
                    Button { musicOn.toggle(); applyMusic() } label: { Image(systemName: musicOn ? "music.note" : "speaker.slash").frame(width: 56, height: 56) }.buttonStyle(SoftButton()).accessibilityLabel(musicOn ? "Music on" : "Music off")
                }
                if musicOn && plan.music {
                    HStack { Image(systemName: "speaker.fill"); Slider(value: $volume, in: 0...1); Image(systemName: "speaker.wave.3.fill") }
                        .padding(.horizontal, 40).foregroundStyle(.secondary)
                        .onChange(of: volume) { _, v in SoundEngine.shared.musicVolume = Float(v) }
                }
                Spacer()
            }
            .onChange(of: pos.done) { _, d in if d && run.since != nil { pause(); showSummary = true; Haptics.success() } }
            .onChange(of: pos.i) { _, _ in announce(pos) }
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            musicOn = plan.music
            volume = Double(SoundEngine.shared.musicVolume)
            if run.since == nil && run.acc == 0 { resume() } else if run.since != nil { arm() }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showSummary) { IntervalSummary(onClose: close) }
    }

    private func label(_ k: Segment.Kind) -> String { ["ready": "GET READY", "work": "WORK", "rest": "REST", "brk": "BREAK"][k.rawValue] ?? "" }
    private func color(_ k: Segment.Kind) -> Color { k == .work ? Theme.good : k == .ready ? Theme.warn : Theme.accent }

    private func update(_ f: (inout IvRun) -> Void) {
        guard var s = store.session, var r = s.ivRun else { return }
        f(&r)
        s.ivRun = r
        store.session = s
    }

    private func resume() {
        update { r in if r.since == nil { r.since = Date() } }
        arm()
    }
    private func pause() {
        update { r in if let since = r.since { r.acc += Date().timeIntervalSince(since); r.since = nil } }
        SoundEngine.shared.cancel("iv")
        SoundEngine.cancelNotification("iv-end")
        Music.shared.stop()
        SoundEngine.shared.release("intervals")
    }
    private func skip(_ segs: [Segment], _ pos: Intervals.Pos) {
        let target = pos.startSec + Double(pos.seg.sec) + 0.01
        update { r in r.acc += target - r.elapsed() }
        if run.since != nil { arm() }
    }
    private func arm() {
        let segs = Intervals.segments(plan)
        SoundEngine.shared.hold("intervals")
        SoundEngine.shared.cancel("iv")
        SoundEngine.shared.schedule(Intervals.cues(segs, run), group: "iv")
        if let since = run.since {
            let end = since.addingTimeInterval(Double(Intervals.total(plan)) - run.acc)
            SoundEngine.notify(at: end, title: "\(plan.title) done", body: "Nice work. Open IronPal to save it.", id: "iv-end")
        }
        applyMusic()
    }
    private func applyMusic() {
        guard musicOn, plan.music, run.since != nil else { Music.shared.stop(); return }
        let segs = Intervals.segments(plan)
        let r = run
        Music.shared.start { date in
            let p = Intervals.position(segs, r.elapsed(date))
            if p.done { return (.off, 0, 0) }
            let ph: Music.Phase = p.seg.kind == .work ? .work : p.seg.kind == .ready ? .ready : .rest
            return (ph, p.seg.block - 1, p.left)
        }
    }
    private func announce(_ pos: Intervals.Pos) {
        guard run.since != nil, store.data.settings.tempoVoice || pos.seg.kind == .work else { return }
        if pos.seg.kind == .work, let e = pos.seg.ex, plan.exercises.indices.contains(e), pos.seg.round == 1 || !plan.perBlock {
            Voice2.shared.say(plan.exercises[e].name)
        }
    }
    private func close() {
        pause()
        store.endSession()
    }
}

struct IntervalSummary: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onClose: () -> Void

    var body: some View {
        NavigationStack {
            if let s = store.session, let p = s.intervals, let r = s.ivRun {
                let segs = Intervals.segments(p)
                let sp = Intervals.split(segs, r.elapsed())
                let kg = store.latestWeight ?? 70
                let kcal = Intervals.kcal(p, kg: kg, work: sp.work, rest: sp.rest)
                let mins = (sp.work + sp.rest) / 60
                VStack(spacing: 16) {
                    Text("\(p.title)").font(.title2.bold())
                    HStack {
                        VStack { Text(mmss(sp.work + sp.rest)).font(.title.bold()); Text("time").font(.caption) }.frame(maxWidth: .infinity)
                        VStack { Text("~\(kcal)").font(.title.bold()); Text("kcal").font(.caption) }.frame(maxWidth: .infinity)
                    }
                    Button { save(p, sp, kcal: kcal, mins: mins) } label: { Text("Save workout").frame(maxWidth: .infinity) }
                        .buttonStyle(BigButton()).disabled(sp.work < 10)
                    Button("Keep going") { dismiss() }
                    Button("Discard", role: .destructive) { dismiss(); onClose() }
                }
                .padding()
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }

    private func save(_ p: IntervalPlan, _ sp: (work: Double, rest: Double, perEx: [Int: Double]), kcal: Int, mins: Double) {
        guard let s = store.session else { return }
        let end = Date()
        var sets: [LoggedSet] = []
        for (i, secs) in sp.perEx.sorted(by: { $0.key < $1.key }) where p.exercises.indices.contains(i) {
            sets.append(LoggedSet(id: newId(), exerciseId: p.exercises[i].exerciseId, name: p.exercises[i].name, at: Dates.iso(end),
                                  reps: nil, seconds: secs.rounded(), metres: nil, weightKg: nil, rir: nil))
        }
        let w = Workout(id: s.id, routineId: nil, dayId: nil, title: p.title, start: Dates.iso(s.startedAt), end: Dates.iso(end),
                        notes: "\(p.title): \(Int(mins.rounded())) min, ~\(kcal) kcal (MET estimate)", impression: nil, kcal: Double(kcal), sets: sets)
        store.change("Saved: \(p.title) \(Int(mins.rounded())) min") { $0.workouts.append(w) }
        dismiss()
        onClose()
    }
}
