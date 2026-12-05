import Foundation

// Ports of fitai/recovery.py, progression.py, routines.pick_next_day / estimate_minutes, today.today_workout.

enum Recovery {
    static let groups = ["Chest", "Biceps", "Abs", "Shoulders", "Quads", "Triceps", "Glutes", "Hamstrings", "Lats", "Forearms", "Traps", "Calves"]
    static let tau: [String: Double] = ["Chest": 40, "Lats": 40, "Quads": 44, "Hamstrings": 44, "Glutes": 42, "Shoulders": 34,
                                         "Traps": 32, "Biceps": 30, "Triceps": 30, "Abs": 26, "Calves": 26, "Forearms": 26]
    static let capacity: [String: Double] = ["Chest": 5, "Lats": 5, "Quads": 5.5, "Hamstrings": 4.5, "Glutes": 5.5, "Shoulders": 4.5,
                                              "Traps": 5, "Biceps": 4, "Triceps": 4, "Abs": 5, "Calves": 5, "Forearms": 4]

    struct State: Hashable { var recovery: Int; var fatigue: Double; var lastTrained: Date? }

    static func stimulus(_ rir: Double?) -> Double {
        guard let rir else { return 0.85 }
        let rpe = max(1, min(10, 10 - rir))
        return max(0.3, min(1, rpe / 10))
    }

    static func map(_ workouts: [Workout], now: Date = Date(), days: Int = 7) -> [String: State] {
        var fat = Dictionary(uniqueKeysWithValues: groups.map { ($0, 0.0) })
        var last: [String: Date] = [:]
        let since = now.addingTimeInterval(-Double(days + 1) * 86400)
        let lib = Library.shared
        for w in workouts where w.startDate >= since {
            for s in w.sets where (s.reps ?? 0) > 0 || (s.seconds ?? 0) > 0 {
                let hours = now.timeIntervalSince(s.date) / 3600
                if hours < 0 { continue }
                guard let ex = lib[s.exerciseId] else { continue }
                let stim = stimulus(s.rir)
                for (muscles, weight) in [(ex.rprimary, 1.0), (ex.rsecondary, 0.5)] {
                    for m in muscles where fat[m] != nil {
                        fat[m]! += weight * stim * exp(-hours / tau[m]!)
                        if last[m] == nil || s.date > last[m]! { last[m] = s.date }
                    }
                }
            }
        }
        var out: [String: State] = [:]
        for m in groups {
            let pct = 100 * (1 - fat[m]! / capacity[m]!)
            out[m] = State(recovery: Int(max(0, min(100, pct.rounded()))), fatigue: fat[m]!, lastTrained: last[m])
        }
        return out
    }

    static func ready(_ map: [String: State], threshold: Int = 80) -> [String] {
        groups.filter { (map[$0]?.recovery ?? 100) >= threshold }
    }

    static func projectedDrop(_ primary: [String], _ secondary: [String], sets: Int, current: [String: State]) -> [String: Int] {
        let stim = stimulus(nil)
        var out: [String: Int] = [:]
        for (muscles, weight) in [(primary, 1.0), (secondary, 0.5)] {
            for m in muscles where capacity[m] != nil && out[m] == nil {
                var drop = 100 * Double(sets) * weight * stim / capacity[m]!
                if let c = current[m] { drop = min(drop, Double(c.recovery)) }
                out[m] = Int(drop.rounded())
            }
        }
        return out
    }
}

enum Progression {
    struct Suggestion: Hashable { var action: String; var kg: Double?; var reps: Int; var advice: String }
    static let lowerBody: Set<String> = ["Quads", "Hamstrings", "Glutes", "Calves"]

    /// past: this exercise's past workouts, oldest first, each the list of (kg, reps) working sets.
    static func suggest(past: [[(Double?, Double)]], repMin: Int, repMax: Int, lower: Bool, uses: String, profile: EqProfile) -> Suggestion {
        guard let last = past.last, !last.isEmpty else {
            return Suggestion(action: "start", kg: nil, reps: repMin, advice: "First time: pick a weight you can lift for \(repMax) clean reps, do \(repMin)-\(repMax).")
        }
        let kg = last.map { $0.0 ?? 0 }.max() ?? 0
        let bw = kg == 0
        if last.allSatisfy({ $0.1 >= Double(repMax) }) {
            if bw { return Suggestion(action: "harder", kg: nil, reps: repMax + 2, advice: "All sets hit \(repMax). Add 2 reps, slow the lowering to 3 s, or use a harder variation.") }
            let step = EquipmentKit.nextLoad(kg, inc: lower ? 5 : 2.5, profile, uses: uses)
            if step.capped { return Suggestion(action: "capped", kg: kg, reps: repMax + 2, advice: step.advice) }
            return Suggestion(action: "increase", kg: step.kg, reps: repMin, advice: "All sets hit \(repMax) reps. \(step.advice) and start again at \(repMin) reps.")
        }
        let recent = past.suffix(2)
        if recent.count == 2, recent.allSatisfy({ w in w.contains { $0.1 < Double(repMin) } }), !bw {
            let target = (kg * 0.9 * 100).rounded() / 100
            var new = EquipmentKit.snapToOwned(target, profile, uses: uses)
            if uses != "dumbbell" && uses != "kettlebell" { new = (target / 1.25).rounded() * 1.25 }
            return Suggestion(action: "deload", kg: new, reps: repMin, advice: "Missed \(repMin) reps two workouts in a row. Drop to \(fmt(new)) kg (−10%) and build back up.")
        }
        let best = Int(last.map { $0.1 }.min() ?? 0)
        let target = min(repMax, best + 1)
        return Suggestion(action: "repeat", kg: kg > 0 ? kg : nil, reps: target, advice: "Same weight, aim for \(target)+ reps on every set.")
    }

    static func forExercise(_ id: Int, workouts: [Workout], repMin: Int, repMax: Int, profile: EqProfile) -> Suggestion {
        var past: [[(Double?, Double)]] = []
        for w in workouts.sorted(by: { $0.startDate < $1.startDate }) {
            let sets = w.sets.filter { $0.exerciseId == id && ($0.reps ?? 0) > 0 }.map { ($0.weightKg, $0.reps ?? 0) }
            if !sets.isEmpty { past.append(sets) }
        }
        let ex = Library.shared[id]
        let lower = !(Set(ex?.rprimary ?? []).isDisjoint(with: lowerBody))
        let uses = EquipmentKit.uses(ex.map { Library.shared.required($0) } ?? [])
        return suggest(past: past, repMin: repMin, repMax: repMax, lower: lower, uses: uses, profile: profile)
    }
}

enum Planner {
    static func estimateMinutes(_ ex: [PlannedExercise]) -> Int {
        var t = 0.0
        for e in ex {
            let sets = Double(max(1, e.sets)), reps = Double(e.repMax > 0 ? e.repMax : 10), rest = Double(e.restSeconds > 0 ? e.restSeconds : 90)
            t += 60 + sets * reps * 3.5 + max(0, sets - 1) * rest
        }
        return max(5, Int((t / 60).rounded()))
    }

    struct TodayPlan {
        var routine: Routine
        var day: RoutineDay
        var reason: String
        var exercises: [PlannedExercise]
        var swapped: [Int: String]        // planned id → original name (session-only swap for your kit)
        var cannotDo: Set<Int>
        var daysSinceLast: Int?
        var trainedToday: Bool
    }

    static func readiness(_ d: RoutineDay, _ rmap: [String: Recovery.State]) -> Double {
        let vals = d.exercises.flatMap { e in (Library.shared[e.exerciseId]?.rprimary ?? []).compactMap { rmap[$0]?.recovery } }
        return vals.isEmpty ? 100 : Double(vals.reduce(0, +)) / Double(vals.count)
    }

    static func today(_ store: AppStore) -> TodayPlan? {
        guard let r = store.activeRoutine else { return nil }
        let train = r.days.filter { !$0.isRest && !$0.exercises.isEmpty }.sorted { $0.order < $1.order }
        guard !train.isEmpty else { return nil }
        let mine = store.data.workouts.filter { $0.routineId == r.id && $0.dayId != nil }.sorted { $0.startDate < $1.startDate }
        let last = mine.last
        let rmap = Recovery.map(store.data.workouts)
        var next = train[0]
        var reason = "First day of the plan."
        if let ld = last?.dayId, let i = train.firstIndex(where: { $0.id == ld }) {
            next = train[(i + 1) % train.count]
            reason = "Next in rotation."
        }
        let rn = readiness(next, rmap)
        if rn < 50, let best = train.max(by: { readiness($0, rmap) < readiness($1, rmap) }), best.id != next.id, readiness(best, rmap) >= 80 {
            reason = "\(next.name) muscles are only ~\(Int(rn))% recovered, so \(best.name) (~\(Int(readiness(best, rmap)))%) is first today."
            next = best
        }
        let prof = store.data.equipment.current
        var exs: [PlannedExercise] = []
        var swapped: [Int: String] = [:]
        var cannot = Set<Int>()
        for e in next.exercises {
            guard let ex = Library.shared[e.exerciseId] else { exs.append(e); continue }
            if EquipmentKit.canDo(Library.shared.required(ex), prof) { exs.append(e); continue }
            if let alt = Search.alternatives(e.exerciseId, profile: prof, limit: 1).first {
                var n = e
                n.exerciseId = alt.id
                n.name = alt.name
                swapped[e.id] = e.name
                exs.append(n)
            } else {
                cannot.insert(e.id)
                exs.append(e)
            }
        }
        let today = Dates.today
        let daysSince = last.map { Dates.daysBetween($0.day, today) }
        let trainedToday = store.data.workouts.contains { $0.day == today && !$0.sets.isEmpty }
        return TodayPlan(routine: r, day: next, reason: reason, exercises: exs, swapped: swapped, cannotDo: cannot,
                         daysSinceLast: daysSince, trainedToday: trainedToday)
    }

    static let goalScheme: [String: (sets: Int, rmin: Int, rmax: Int, rest: Int)] = [
        "strength": (4, 4, 6, 150), "endurance": (3, 15, 20, 45), "lose_weight": (3, 12, 15, 40),
        "toned": (3, 10, 15, 60), "build_muscle": (3, 8, 12, 90)]
    static let big: Set<String> = ["Chest", "Lats", "Quads", "Hamstrings", "Glutes"]

    /// "Ready Muscle Workout": one tap, muscles ≥ 80 % recovered, only moves your kit allows.
    static func readyWorkout(_ store: AppStore) -> (title: String, exercises: [PlannedExercise])? {
        let rmap = Recovery.map(store.data.workouts)
        let ready = Recovery.ready(rmap)
        guard !ready.isEmpty else { return nil }
        let p = store.data.profile
        let minutes = p.sessionMinutes ?? 45
        let focusMap = ["abs": "Abs", "biceps": "Biceps", "triceps": "Triceps", "shoulders": "Shoulders", "chest": "Chest", "back": "Lats", "legs": "Quads", "glutes": "Glutes"]
        let focus = Set(p.focusAreas.compactMap { focusMap[$0] })
        let week = Analytics.muscleSets(store.data.workouts, from: Dates.addDays(Dates.today, -6), to: Dates.today)
        let order = ready.sorted { a, b in
            let ka = (focus.contains(a) ? 0 : 1, week[a] ?? 0, big.contains(a) ? 0 : 1)
            let kb = (focus.contains(b) ? 0 : 1, week[b] ?? 0, big.contains(b) ? 0 : 1)
            return ka < kb
        }
        let sch = goalScheme[p.goal ?? "build_muscle"] ?? goalScheme["build_muscle"]!
        let prof = store.data.equipment.current
        let lib = Library.shared
        let pool = lib.all.filter { ["strength", "bodyweight"].contains($0.type) && !$0.primary.isEmpty && !$0.images.isEmpty && EquipmentKit.canDo(lib.required($0), prof) }
        var out: [PlannedExercise] = []
        var used = Set<Int>()
        var pid = 900_000
        for m in order {
            let kinds = big.contains(m) ? ["compound", "isolation"] : ["any"]
            for kind in kinds {
                let cands = pool.filter { $0.primary.first == m && !used.contains($0.id) }
                guard let best = cands.max(by: { score($0, kind) < score($1, kind) }) else { continue }
                used.insert(best.id)
                pid += 1
                out.append(PlannedExercise(id: pid, exerciseId: best.id, name: best.name, comment: "", sets: sch.sets, repMin: sch.rmin,
                                           repMax: sch.rmax, weightKg: nil, restSeconds: sch.rest, rir: 2, supersetGroup: nil))
                if estimateMinutes(out) > minutes { out.removeLast(); break }
            }
            if estimateMinutes(out) >= minutes - 5 { break }
        }
        guard !out.isEmpty else { return nil }
        let trained = Array(Set(out.compactMap { lib[$0.exerciseId]?.primary.first })).sorted()
        return ("Ready Muscle Workout: " + trained.prefix(4).joined(separator: ", "), out)
    }

    static func score(_ d: LibExercise, _ kind: String) -> Double {
        var s = 0.0
        if kind == "compound" && d.mechanic == "compound" { s += 10 }
        if kind == "isolation" && d.mechanic == "isolation" { s += 10 }
        if d.levelSource != "estimate" { s += 2 }
        s += Double(min(d.steps.count, 5))
        s -= Double(abs(d.levelScore - 2))
        if d.type == "strength" { s += 1 }
        return s
    }
}

enum Analytics {
    /// sets per muscle (primary 1, secondary 0.5) in [from, to] days
    static func muscleSets(_ workouts: [Workout], from: String, to: String) -> [String: Double] {
        var out: [String: Double] = [:]
        for w in workouts where w.day >= from && w.day <= to {
            for s in w.sets where (s.reps ?? 0) > 0 || (s.seconds ?? 0) > 0 {
                guard let ex = Library.shared[s.exerciseId] else { continue }
                for m in ex.rprimary { out[m, default: 0] += 1 }
                for m in ex.rsecondary { out[m, default: 0] += 0.5 }
            }
        }
        return out
    }

    static func volume(_ w: Workout) -> Double { w.sets.reduce(0) { $0 + ($1.weightKg ?? 0) * ($1.reps ?? 0) } }

    /// Epley 1RM estimate for weighted sets; reps for bodyweight.
    static func e1rm(_ s: LoggedSet) -> Double? {
        guard let r = s.reps, r > 0 else { return nil }
        guard let kg = s.weightKg, kg > 0 else { return nil }
        return kg * (1 + r / 30)
    }

    struct PR: Hashable, Identifiable { var id: Int { exerciseId }; var exerciseId: Int; var name: String; var bestKg: Double?; var bestReps: Double; var e1rm: Double?; var day: String }

    static func prs(_ workouts: [Workout]) -> [PR] {
        var best: [Int: PR] = [:]
        for w in workouts {
            for s in w.sets {
                guard let r = s.reps, r > 0 else { continue }
                var p = best[s.exerciseId] ?? PR(exerciseId: s.exerciseId, name: s.name, bestKg: nil, bestReps: 0, e1rm: nil, day: w.day)
                if let e = e1rm(s), e > (p.e1rm ?? 0) { p.e1rm = e; p.bestKg = s.weightKg; p.day = w.day; p.bestReps = r }
                else if p.e1rm == nil && r > p.bestReps { p.bestReps = r; p.day = w.day }
                best[s.exerciseId] = p
            }
        }
        return best.values.sorted { $0.day > $1.day }
    }

    /// (day, best e1RM or best reps) for one exercise, oldest first
    static func trend(_ id: Int, _ workouts: [Workout]) -> [(Date, Double)] {
        var out: [(Date, Double)] = []
        for w in workouts.sorted(by: { $0.startDate < $1.startDate }) {
            let sets = w.sets.filter { $0.exerciseId == id }
            guard !sets.isEmpty else { continue }
            let v = sets.compactMap(e1rm).max() ?? sets.compactMap(\.reps).max() ?? (sets.compactMap(\.seconds).max() ?? 0) / 60
            out.append((w.startDate, v))
        }
        return out
    }

    static func streakWeeks(_ workouts: [Workout]) -> Int {
        let weeks = Set(workouts.filter { !$0.sets.isEmpty }.map { Dates.weekStart($0.day) })
        var n = 0
        var w = Dates.weekStart(Dates.today)
        if !weeks.contains(w) { w = Dates.addDays(w, -7) }
        while weeks.contains(w) { n += 1; w = Dates.addDays(w, -7) }
        return n
    }
}
