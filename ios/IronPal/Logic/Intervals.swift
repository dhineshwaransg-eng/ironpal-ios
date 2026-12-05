import Foundation

// Interval workouts (Tabata, HIIT, rope) + the 6-week cardio plan. Ports of web/src/lib/intervals.ts and fitai/cardio.py.

struct IvExercise: Codable, Hashable { var exerciseId: Int; var name: String }

struct IntervalPlan: Codable, Hashable {
    var key: String?
    var title: String
    var work: Int
    var rest: Int
    var rounds: Int
    var blocks: Int
    var blockRest: Int
    var exercises: [IvExercise]
    var perBlock: Bool
    var met: Double
    var music: Bool
}

struct Segment: Hashable {
    enum Kind: String { case ready, work, rest, brk }
    var kind: Kind
    var sec: Int
    var round: Int
    var block: Int
    var ex: Int?
}

/// The run clock: accumulated ms + since (running) — pausing/leaving the app keeps time right.
struct IvRun: Codable, Hashable {
    var acc: Double = 0
    var since: Date?
    var finished = false
    func elapsed(_ now: Date = Date()) -> Double { acc + (since.map { now.timeIntervalSince($0) } ?? 0) }
}

enum Intervals {
    static let readySec = 10
    static let restMET = 3.0

    static func exIndex(_ p: IntervalPlan, _ block: Int, _ round: Int) -> Int? {
        let n = p.exercises.count
        guard n > 0 else { return nil }
        return p.perBlock ? (block - 1) % n : ((block - 1) * p.rounds + (round - 1)) % n
    }

    static func segments(_ p: IntervalPlan) -> [Segment] {
        var out = [Segment(kind: .ready, sec: readySec, round: 1, block: 1, ex: exIndex(p, 1, 1))]
        for b in 1...max(1, p.blocks) {
            for r in 1...max(1, p.rounds) {
                out.append(Segment(kind: .work, sec: p.work, round: r, block: b, ex: exIndex(p, b, r)))
                if r < p.rounds && p.rest > 0 { out.append(Segment(kind: .rest, sec: p.rest, round: r, block: b, ex: exIndex(p, b, r + 1))) }
            }
            if b < p.blocks && p.blockRest > 0 { out.append(Segment(kind: .brk, sec: p.blockRest, round: p.rounds, block: b, ex: exIndex(p, b + 1, 1))) }
        }
        return out
    }

    static func total(_ p: IntervalPlan) -> Int { segments(p).reduce(0) { $0 + $1.sec } }

    struct Pos { var i: Int; var seg: Segment; var left: Double; var done: Bool; var startSec: Double }
    static func position(_ segs: [Segment], _ sec: Double) -> Pos {
        var t = 0.0
        for (i, s) in segs.enumerated() {
            let end = t + Double(s.sec)
            if sec < end { return Pos(i: i, seg: s, left: end - sec, done: false, startSec: t) }
            t = end
        }
        return Pos(i: segs.count - 1, seg: segs.last!, left: 0, done: true, startSec: t)
    }

    /// seconds of work / rest so far, and work seconds per exercise index
    static func split(_ segs: [Segment], _ sec: Double) -> (work: Double, rest: Double, perEx: [Int: Double]) {
        var t = 0.0, work = 0.0, rest = 0.0
        var per: [Int: Double] = [:]
        for s in segs {
            let d = max(0, min(Double(s.sec), sec - t))
            if d <= 0 { break }
            if s.kind == .work { work += d; if let e = s.ex { per[e, default: 0] += d } } else if s.kind != .ready { rest += d }
            t += Double(s.sec)
        }
        return (work, rest, per)
    }

    static func kcal(_ p: IntervalPlan, kg: Double, work: Double, rest: Double) -> Int {
        Int((p.met * kg * work / 3600 + restMET * kg * rest / 3600).rounded())
    }

    /// Every beep still to come: 3-2-1 before each switch, high for go, low for rest, triple at the end.
    static func cues(_ segs: [Segment], _ run: IvRun, now: Date = Date()) -> [SoundEngine.Cue] {
        guard let since = run.since else { return [] }
        let startAt = since.addingTimeInterval(-run.acc)
        var out: [SoundEngine.Cue] = []
        var t = 0.0
        for (i, s) in segs.enumerated() {
            t += Double(s.sec)
            let end = startAt.addingTimeInterval(t)
            if end < now.addingTimeInterval(-0.03) { continue }
            let next = i + 1 < segs.count ? segs[i + 1] : nil
            let freq = next == nil || next!.kind == .work ? 990.0 : 660.0
            out += SoundEngine.countdown(end: end, endFreq: freq, endTimes: next == nil ? 3 : 1, from: max(0, min(3, s.sec - 1)))
        }
        return out.filter { $0.at > now.addingTimeInterval(-0.03) }
    }

    struct Preset: Identifiable { var id: String; var label: String; var work: Int; var rest: Int; var rounds: Int; var blocks: Int; var blockRest: Int }
    static let presets = [
        Preset(id: "tabata", label: "Tabata 20/10 × 8", work: 20, rest: 10, rounds: 8, blocks: 1, blockRest: 60),
        Preset(id: "hiit30", label: "30/30 × 12", work: 30, rest: 30, rounds: 12, blocks: 1, blockRest: 0),
        Preset(id: "hiit40", label: "40/20 × 10", work: 40, rest: 20, rounds: 10, blocks: 1, blockRest: 0),
        Preset(id: "emom", label: "45/15 × 12", work: 45, rest: 15, rounds: 12, blocks: 1, blockRest: 0),
    ]
}

// ---------------------------------------------------------------- 6-week cardio plan (fitai/cardio.py)
enum CardioPlan {
    static let weeks = 6
    static let pools: [String: [String]] = [
        "abs": ["Crunches", "Mountain climbers", "Russian Twist", "Leg Raise", "Bicycle Crunch", "Flutter Kicks",
                "Plank Jacks", "Reverse Crunch", "Scissor Kick", "Plank Shoulder Taps", "V-Up", "Heel Touch", "Dead Bug"],
        "hiit": ["Jumping Jacks", "High knees", "Mountain climbers", "Burpees", "Squat Jumps", "Skater Jumps",
                 "Butt Kicks", "Plank Jacks", "Lunge Jumps", "Star Jump", "Squat Thrust", "Fast Skipping"],
        "rope": ["Skipping - Standard", "Fast Skipping", "Rope Jumping"],
    ]

    struct Session: Identifiable, Hashable {
        var id: String { key }
        var key: String
        var kind: String          // intervals | steady
        var pool: String?
        var title: String
        var desc: String
        var plan: IntervalPlan?
        var minutes: Int
    }

    static func sessions(week: Int) -> [Session] {
        let w = max(1, min(weeks, week))
        let tb = [1: 2, 2: 2, 3: 3, 4: 3, 5: 4, 6: 4][w]!
        let hiit = [1: (30, 30, 10), 2: (30, 30, 12), 3: (40, 20, 12), 4: (40, 20, 14), 5: (40, 20, 16), 6: (45, 15, 16)][w]!
        let rope = [1: (30, 30, 10), 2: (30, 30, 12), 3: (45, 15, 12), 4: (45, 15, 15), 5: (60, 20, 12), 6: (60, 20, 15)][w]!
        let z2 = [1: 30, 2: 30, 3: 35, 4: 40, 5: 45, 6: 45][w]!
        let z2l = [1: 40, 2: 45, 3: 50, 4: 55, 5: 60, 6: 60][w]!
        var out: [Session] = []
        for n in 1...2 {
            out.append(Session(key: "tabata_abs_\(n)", kind: "intervals", pool: "abs", title: "Abs Tabata",
                               desc: "\(tb) Tabatas: 8 × 20 s all-out / 10 s rest, one ab move per block, 1 min between. With music.",
                               plan: IntervalPlan(key: "tabata_abs_\(n)", title: "Abs Tabata", work: 20, rest: 10, rounds: 8, blocks: tb, blockRest: 60,
                                                  exercises: [], perBlock: true, met: 8, music: true),
                               minutes: Int((Double(tb * 4 * 60 + (tb - 1) * 60 + 10) / 60).rounded())))
        }
        for n in 1...2 {
            let (wk, rs, rd) = hiit
            out.append(Session(key: "hiit_burn_\(n)", kind: "intervals", pool: "hiit", title: "HIIT Burn",
                               desc: "\(rd) rounds of \(wk) s hard / \(rs) s easy, a new move each round. Bodyweight.",
                               plan: IntervalPlan(key: "hiit_burn_\(n)", title: "HIIT Burn", work: wk, rest: rs, rounds: rd, blocks: 1, blockRest: 0,
                                                  exercises: [], perBlock: false, met: 8, music: true),
                               minutes: Int((Double(rd * (wk + rs) - rs + 10) / 60).rounded())))
        }
        let (wk, rs, rd) = rope
        out.append(Session(key: "rope", kind: "intervals", pool: "rope", title: "Rope intervals",
                           desc: "\(rd) × \(wk) s skipping / \(rs) s rest. Shadow rope is fine: wrist circles, light hops on the balls of your feet.",
                           plan: IntervalPlan(key: "rope", title: "Rope intervals", work: wk, rest: rs, rounds: rd, blocks: 1, blockRest: 0,
                                              exercises: [], perBlock: false, met: 8, music: true),
                           minutes: Int((Double(rd * (wk + rs) - rs + 10) / 60).rounded())))
        out.append(Session(key: "zone2_1", kind: "steady", pool: nil, title: "Zone 2",
                           desc: "\(z2) min easy: brisk walk, jog or bike. You can talk in full sentences but you'd rather not sing.", plan: nil, minutes: z2))
        out.append(Session(key: "zone2_long", kind: "steady", pool: nil, title: "Long Zone 2",
                           desc: "\(z2l) min easy, the stamina builder. A long walk outside counts.", plan: nil, minutes: z2l))
        return out
    }

    static func minutesTarget(_ week: Int) -> Int { [1: 150, 2: 165, 3: 185, 4: 205, 5: 225, 6: 240][max(1, min(weeks, week))]! }
    static func stepsTarget(_ week: Int) -> Int { [1: 7000, 2: 7500, 3: 8000, 4: 8500, 5: 9000, 6: 10000][max(1, min(weeks, week))]! }

    static func weekNo(_ st: CardioPlanState?, day: String = Dates.today) -> Int? {
        guard let st, st.active, let started = st.started else { return nil }
        return max(1, Dates.daysBetween(Dates.weekStart(started), Dates.weekStart(day)) / 7 + 1)
    }

    /// Exercises for a pool that your kit allows and that have pictures.
    static func resolve(pool: String, profile: EqProfile) -> [IvExercise] {
        let lib = Library.shared
        var out: [IvExercise] = []
        for name in pools[pool] ?? [] {
            let hits = Search.rank(name, lib.all.filter { !$0.images.isEmpty && EquipmentKit.canDo(lib.required($0), profile) }, canDo: { _ in nil })
            if let d = hits.first?.1, !out.contains(where: { $0.exerciseId == d.id }) { out.append(IvExercise(exerciseId: d.id, name: d.name)) }
        }
        return out
    }

    static let titles = ["Abs Tabata", "HIIT Burn", "Rope intervals"]

    /// minutes of cardio in a workout: interval/cardio workouts note "N min"; timed cardio sets count their seconds
    static func cardioMinutes(_ w: Workout) -> Double {
        let cardioSecs = w.sets.filter { Library.shared[$0.exerciseId]?.isCardio == true }.compactMap(\.seconds).reduce(0, +)
        if cardioSecs > 0 { return cardioSecs / 60 }
        if titles.contains(where: { w.title.hasPrefix($0) }) || w.notes.contains("kcal") || w.notes == "Apple Health" || w.title.hasPrefix("Cardio") {
            if let m = w.notes.range(of: #"(\d+(?:\.\d+)?)\s*min\b"#, options: .regularExpression) {
                return Double(w.notes[m].filter { $0.isNumber || $0 == "." }) ?? (w.minutes ?? 0)
            }
            return w.minutes ?? 0
        }
        return 0
    }

    struct Week { var start: String; var week: Int?; var minutes: Int; var kcal: Int; var target: Int; var done: Set<String>; var sessions: [Session] }

    static func summary(_ store: AppStore, day: String = Dates.today) -> Week {
        let ws = Dates.weekStart(day), we = Dates.addDays(ws, 6)
        let list = store.data.workouts.filter { $0.day >= ws && $0.day <= we }
        var minutes = 0.0, kcal = 0.0
        var doneTitles: [String: Int] = [:]
        var steady = 0
        for w in list {
            let m = cardioMinutes(w)
            if m <= 0 { continue }
            minutes += m
            kcal += w.kcal ?? 0
            if let t = titles.first(where: { w.title.hasPrefix($0) }) { doneTitles[t, default: 0] += 1 } else if w.dayId == nil && m >= 20 { steady += 1 }
        }
        let wk = weekNo(store.data.cardioPlan, day: day)
        let sess = sessions(week: wk ?? 1)
        var done = Set<String>()
        var left = doneTitles
        for s in sess {
            if s.kind == "steady" { if steady > 0 { done.insert(s.key); steady -= 1 }; continue }
            if (left[s.title] ?? 0) > 0 { done.insert(s.key); left[s.title]! -= 1 }
        }
        return Week(start: ws, week: wk, minutes: Int(minutes.rounded()), kcal: Int(kcal.rounded()), target: minutesTarget(wk ?? 1), done: done, sessions: sess)
    }

    static func met(for ex: LibExercise?) -> Double {
        let n = ex?.name.lowercased() ?? ""
        if n.contains("rope") || n.contains("skipping") { return 11 }
        if n.contains("run") || n.contains("sprint") { return 9.8 }
        if n.contains("bike") || n.contains("cycl") { return 7 }
        if n.contains("walk") { return 4.3 }
        if ex?.type == "plyometric" { return 8 }
        return ex?.isCardio == true ? 7 : 5
    }
}
