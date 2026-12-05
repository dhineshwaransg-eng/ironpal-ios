import Foundation

// The workout in progress. Saved after every tap (AppStore.session → Documents/ironpal-live-workout.json),
// so closing the app or a crash never loses a set.

struct LiveSet: Codable, Hashable {
    var reps: Double?
    var weightKg: Double?
    var seconds: Double?
    var rir: Double?
    var done = false
    var doneAt: Date?
    var kcal: Double?
}

struct LiveExercise: Codable, Hashable, Identifiable {
    var id: String
    var exerciseId: Int
    var name: String
    var comment: String
    var repMin: Int
    var repMax: Int
    var restSeconds: Int
    var supersetGroup: String?
    var mode: String              // reps | seconds | minutes (cardio)
    var sets: [LiveSet]
    var advice: String?
    var swappedFrom: String?
    var timerEnd: Date?            // a running countdown for a timed set (plank, rope…)
    var open: Bool { sets.contains { !$0.done } }
}

struct RestTimer: Codable, Hashable {
    var until: Date
    var total: Int
    var next: String
    var kind: String              // rest | switch
}

struct LiveSession: Codable, Hashable {
    var id: String
    var title: String
    var routineId: Int?
    var dayId: Int?
    var startedAt: Date
    var exercises: [LiveExercise]
    var current: Int
    var rest: RestTimer?
    var notes: String
    var kind: String              // strength | intervals
    var intervals: IntervalPlan?
    var ivRun: IvRun?
    var extraNotes: [String] = []

    var allDone: Bool { !exercises.isEmpty && exercises.allSatisfy { !$0.open } }
    var doneSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.done).count } }
    var totalSets: Int { exercises.reduce(0) { $0 + $1.sets.count } }

    static func mode(for ex: LibExercise?) -> String {
        guard let ex else { return "reps" }
        if ex.isCardio { return "minutes" }
        let n = ex.name.lowercased()
        if ex.type == "stretching" || n.contains("plank") || n.contains("hold") || n.contains("wall sit") || n.contains("hollow") { return "seconds" }
        return "reps"
    }

    static func liveExercise(_ e: PlannedExercise, store: AppStore, swappedFrom: String? = nil) -> LiveExercise {
        let ex = Library.shared[e.exerciseId]
        let m = mode(for: ex)
        var reps = Double(e.repMax), kg = e.weightKg
        var advice: String? = nil
        if m == "reps" {
            let s = Progression.forExercise(e.exerciseId, workouts: store.data.workouts, repMin: e.repMin, repMax: e.repMax, profile: store.data.equipment.current)
            advice = s.advice
            reps = Double(s.reps)
            if let k = s.kg { kg = k }
        }
        let set = LiveSet(reps: m == "reps" ? reps : nil, weightKg: m == "reps" ? kg : nil,
                          seconds: m == "seconds" ? Double(e.repMax) : m == "minutes" ? Double(e.repMax) * 60 : nil, rir: e.rir)
        return LiveExercise(id: newId(), exerciseId: e.exerciseId, name: e.name, comment: e.comment, repMin: e.repMin, repMax: e.repMax,
                            restSeconds: e.restSeconds, supersetGroup: e.supersetGroup, mode: m,
                            sets: Array(repeating: set, count: max(1, e.sets)), advice: advice, swappedFrom: swappedFrom)
    }

    static func start(title: String, routineId: Int?, dayId: Int?, planned: [PlannedExercise], swapped: [Int: String] = [:], store: AppStore) -> LiveSession {
        LiveSession(id: newId(), title: title, routineId: routineId, dayId: dayId, startedAt: Date(),
                    exercises: planned.map { liveExercise($0, store: store, swappedFrom: swapped[$0.id]) },
                    current: 0, rest: nil, notes: "", kind: "strength", intervals: nil, ivRun: nil)
    }

    /// stands in for a session that just ended while a view is still on screen (never saved)
    static let placeholder = LiveSession(id: "", title: "", routineId: nil, dayId: nil, startedAt: Date(), exercises: [], current: 0,
                                         rest: nil, notes: "", kind: "strength", intervals: nil, ivRun: nil)

    static func intervals(_ plan: IntervalPlan) -> LiveSession {
        LiveSession(id: newId(), title: plan.title, routineId: nil, dayId: nil, startedAt: Date(), exercises: [], current: 0,
                    rest: nil, notes: "", kind: "intervals", intervals: plan, ivRun: IvRun())
    }

    /// Tick / untick a set of the current exercise and move on: the partner in a superset round, else the next
    /// exercise that still has sets left (wrapping round to any you skipped).
    mutating func toggle(_ si: Int) {
        guard exercises.indices.contains(current), exercises[current].sets.indices.contains(si) else { return }
        let wasDone = exercises[current].sets[si].done
        exercises[current].sets[si].done.toggle()
        exercises[current].sets[si].doneAt = wasDone ? nil : Date()
        if wasDone { return }
        let g = exercises[current].supersetGroup
        if let g {
            let order = exercises.indices.filter { exercises[$0].supersetGroup == g }
            if let pos = order.firstIndex(of: current) {
                let rot = Array(order[(pos + 1)...]) + Array(order[...pos])
                if let nxt = rot.first(where: { exercises[$0].open }) { current = nxt; return }
            }
        } else if exercises[current].open { return }
        let n = exercises.count
        for k in 1..<max(2, n) {
            let i = (current + k) % n
            if exercises[i].open { current = i; return }
        }
    }

    /// The timer after a ticked set: short switch timer mid-superset, else the exercise's rest. nil = none.
    static func restAfter(before: LiveSession, after: LiveSession, settings: AppSettings, now: Date = Date()) -> RestTimer? {
        guard settings.autoRestTimer, before.exercises.indices.contains(before.current), after.exercises.indices.contains(after.current) else { return nil }
        let ex = before.exercises[before.current], nx = after.exercises[after.current]
        if let g = ex.supersetGroup {
            let keys = before.exercises.filter { $0.supersetGroup == g }.map(\.id)
            if nx.id != ex.id, nx.supersetGroup == g, (keys.firstIndex(of: nx.id) ?? 0) > (keys.firstIndex(of: ex.id) ?? 0) {
                let sec = settings.supersetRestSeconds
                return sec > 0 ? RestTimer(until: now.addingTimeInterval(Double(sec)), total: sec, next: nx.name, kind: "switch") : nil
            }
        }
        let sec = ex.restSeconds
        return sec > 0 ? RestTimer(until: now.addingTimeInterval(Double(sec)), total: sec, next: nx.name, kind: "rest") : nil
    }

    /// Change a value; later sets you haven't done (and that still had the old value) follow along.
    mutating func setValue(_ si: Int, reps: Double? = nil, kg: Double?? = nil, seconds: Double? = nil) {
        guard exercises.indices.contains(current) else { return }
        var e = exercises[current]
        if let reps {
            let old = e.sets[si].reps
            for j in e.sets.indices where j == si || (j > si && !e.sets[j].done && e.sets[j].reps == old) { e.sets[j].reps = reps }
        }
        if let kg {
            let old = e.sets[si].weightKg
            for j in e.sets.indices where j == si || (j > si && !e.sets[j].done && e.sets[j].weightKg == old) { e.sets[j].weightKg = kg }
        }
        if let seconds {
            let old = e.sets[si].seconds
            for j in e.sets.indices where j == si || (j > si && !e.sets[j].done && e.sets[j].seconds == old) { e.sets[j].seconds = seconds }
        }
        exercises[current] = e
    }

    /// The finished workout as it is saved in your history.
    func toWorkout(end: Date = Date(), kcal: Double? = nil) -> Workout {
        var sets: [LoggedSet] = []
        for e in exercises {
            for s in e.sets where s.done {
                sets.append(LoggedSet(id: newId(), exerciseId: e.exerciseId, name: e.name, at: Dates.iso(s.doneAt ?? end),
                                      reps: e.mode == "reps" ? s.reps : nil, seconds: e.mode != "reps" ? s.seconds : nil, metres: nil,
                                      weightKg: e.mode == "reps" ? s.weightKg : nil, rir: s.rir))
            }
        }
        let cardioK = exercises.flatMap { $0.sets.filter(\.done).compactMap(\.kcal) }.reduce(0, +)
        let k = (kcal ?? 0) + cardioK
        let n = ([notes] + extraNotes).filter { !$0.isEmpty }.joined(separator: " · ")
        return Workout(id: id, routineId: routineId, dayId: dayId, title: title, start: Dates.iso(startedAt), end: Dates.iso(end),
                       notes: n, impression: nil, kcal: k > 0 ? k.rounded() : nil, sets: sets)
    }
}
