import Foundation

/// Port of fitai/search_query.py: word-by-word search that understands muscles ("lower abs"), kit
/// ("dumbbell chest"), types ("hiit", "stretch"), typos and synonyms. Same scores as the server.
enum Search {
    private static let phrases: [(NSRegularExpression, String)] = ([
        (#"\bpress[ -]?ups?\b"#, "pushup"), (#"\bpush[ -]?ups?\b"#, "pushup"), (#"\bpull[ -]?ups?\b"#, "pullup"),
        (#"\bchin[ -]?ups?\b"#, "chinup"), (#"\bsit[ -]?ups?\b"#, "situp"), (#"\bstep[ -]?ups?\b"#, "stepup"),
        (#"\bmuscle[ -]?ups?\b"#, "muscleup"), (#"\bjumping jacks?\b"#, "jumpingjack"), (#"\bstar jumps?\b"#, "jumpingjack"),
        (#"\bjump(?:ing)? ropes?\b"#, "skipping"), (#"\brope (?:jumping|skipping|skip)\b"#, "skipping"),
        (#"\bmountain climbers?\b"#, "mountainclimber"), (#"\bhigh knees?\b"#, "highknee"), (#"\bbutt kicks?\b"#, "buttkick"),
        (#"\bsix[ -]?pack\b"#, "abs"), (#"\bno equipment\b"#, "bodyweight"), (#"\bbody ?weight\b"#, "bodyweight"),
        (#"\bfat (?:burn|burning|loss)\b"#, "hiit"), (#"\bt[- ]?bar\b"#, "tbar"), (#"\bez[ -]?bar\b"#, "ezbar"),
        (#"\bresistance bands?\b"#, "band"), (#"\bmini bands?\b"#, "band"), (#"\bab (?:wheel|roller)\b"#, "abwheel"),
        (#"\bfarmers?'? (?:walk|carry)\b"#, "farmerwalk"), (#"\bromanian deadlifts?\b"#, "rdl"),
        (#"\boverhead press\b"#, "ohp"), (#"\bmilitary press\b"#, "ohp"),
    ] as [(String, String)]).map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    private static let spell: [String: String] = [
        "dumbell": "dumbbell", "dumbel": "dumbbell", "dumbbel": "dumbbell", "db": "dumbbell", "dbs": "dumbbell",
        "bb": "barbell", "kb": "kettlebell", "kettle": "kettlebell", "bicep": "biceps", "tricep": "triceps",
        "tricept": "triceps", "bicept": "biceps", "abdominal": "abs", "abdominals": "abs", "ab": "abs",
        "excercise": "", "exercise": "", "exercises": "", "workout": "", "the": "", "for": "", "with": "", "and": "",
        "a": "", "my": "", "to": "", "of": "", "on": "", "best": "", "good": "",
        "squats": "squat", "flies": "fly", "flyes": "fly", "flye": "fly", "lunges": "lunge",
        "crunches": "crunch", "presses": "press", "raises": "raise", "burpees": "burpee", "planks": "plank",
        "glute": "glutes", "hammies": "hamstring", "delt": "delts", "pecs": "pec",
    ]
    private static let keep: Set<String> = ["abs", "biceps", "triceps", "glutes", "delts", "press", "lats", "quads", "calves"]

    static func singular(_ w: String) -> String {
        if keep.contains(w) { return w }
        if w.count > 4, w.hasSuffix("ches") || w.hasSuffix("shes") || w.hasSuffix("xes") { return String(w.dropLast(2)) }
        if w.count > 3, w.hasSuffix("s"), !(w.hasSuffix("ss") || w.hasSuffix("us") || w.hasSuffix("is")) { return String(w.dropLast()) }
        return w
    }

    static func normTokens(_ text: String) -> [String] {
        var t = text.lowercased().replacingOccurrences(of: "&", with: " and ")
        t = t.replacingOccurrences(of: #"[-_/,.()\[\]+:;'’"]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        for (re, rep) in phrases {
            t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: rep)
        }
        var out: [String] = []
        for raw in t.split(separator: " ") {
            let w = spell[String(raw)] ?? String(raw)
            if w.isEmpty { continue }
            out.append(singular(w))
        }
        return out
    }

    static let muscleWords: [String: [String]] = [
        "abs": ["Abs"], "core": ["Abs"], "stomach": ["Abs"], "belly": ["Abs"], "tummy": ["Abs"], "oblique": ["Abs"], "waist": ["Abs"],
        "chest": ["Chest"], "pec": ["Chest"], "biceps": ["Biceps"], "triceps": ["Triceps"],
        "shoulder": ["Shoulders"], "delts": ["Shoulders"], "quad": ["Quads"], "quads": ["Quads"], "thigh": ["Quads", "Hamstrings"],
        "hamstring": ["Hamstrings"], "glutes": ["Glutes"], "butt": ["Glutes"], "bum": ["Glutes"], "booty": ["Glutes"],
        "hip": ["Glutes", "Abductors", "Adductors"], "lats": ["Lats"], "lat": ["Lats"],
        "back": ["Lats", "Middle back", "Lower back", "Traps"], "calves": ["Calves"], "calf": ["Calves"],
        "forearm": ["Forearms"], "grip": ["Forearms"], "trap": ["Traps"], "neck": ["Neck"],
        "leg": ["Quads", "Hamstrings", "Glutes", "Calves"], "arm": ["Biceps", "Triceps", "Forearms"],
        "adductor": ["Adductors"], "abductor": ["Abductors"],
    ]
    static let equipWords: [String: String] = [
        "dumbbell": "dumbbell", "barbell": "barbell", "kettlebell": "kettlebell", "cable": "cable", "band": "band",
        "machine": "machine", "bench": "flat_bench", "ezbar": "ez_bar", "trx": "trx", "abwheel": "ab_wheel",
        "smith": "smith_machine", "bodyweight": "bodyweight", "ball": "swiss_ball", "mat": "mat",
    ]
    static let typeWords: [String: [String]] = {
        let cp = ["cardio", "plyometric"]
        return ["hiit": cp, "tabata": cp, "conditioning": cp, "cardio": cp, "stamina": cp, "endurance": cp,
                "stretch": ["stretching"], "stretching": ["stretching"], "mobility": ["stretching"], "yoga": ["stretching"],
                "flexibility": ["stretching"], "warmup": ["stretching", "cardio"], "cooldown": ["stretching"],
                "plyo": ["plyometric"], "plyometric": ["plyometric"], "explosive": ["plyometric"]]
    }()
    static let synonyms: [String: Set<String>] = [
        "skipping": ["skipping", "skip", "rope"], "skip": ["skipping", "skip", "rope"],
        "run": ["run", "running", "jog", "jogging", "treadmill", "sprint"], "running": ["run", "running", "jog", "jogging", "treadmill"],
        "jog": ["jog", "jogging", "run", "running"], "sprint": ["sprint", "run"],
        "bike": ["bike", "cycling", "cycle", "bicycle", "spin"], "cycling": ["bike", "cycling", "cycle", "bicycle"], "cycle": ["bike", "cycling", "cycle"],
        "row": ["row", "rowing", "rower"], "rowing": ["row", "rowing", "rower"],
        "curl": ["curl"], "fly": ["fly", "flye", "crossover"], "raise": ["raise", "lift"],
        "situp": ["situp", "sit"], "rdl": ["rdl", "romanian", "stiff"], "ohp": ["ohp", "overhead", "military", "shoulder"],
        "pushup": ["pushup"], "pullup": ["pullup", "chinup"], "chinup": ["chinup", "pullup"],
        "jumpingjack": ["jumpingjack", "jack"], "twist": ["twist", "rotation"],
    ]
    static let boosts: [([String], Set<String>)] = [
        (["lower", "abs"], ["leg", "raise", "reverse", "flutter", "scissor", "knee", "tuck", "hanging", "vup"]),
        (["upper", "abs"], ["crunch", "situp"]),
        (["side", "abs"], ["oblique", "side", "twist", "woodchop", "windmill"]),
        (["oblique"], ["oblique", "side", "twist", "woodchop", "russian"]),
        (["upper", "chest"], ["incline"]), (["lower", "chest"], ["decline", "dip"]),
        (["inner", "thigh"], ["adductor", "sumo", "copenhagen"]), (["outer", "thigh"], ["abductor", "lateral", "clamshell"]),
        (["hiit"], ["burpee", "mountainclimber", "jumpingjack", "highknee", "skipping", "squat", "jump", "sprint"]),
    ]
    static let soft: Set<String> = ["lower", "upper", "side", "inner", "outer", "home", "easy", "beginner"]

    // Levenshtein-free "ratio" (rapidfuzz indel ratio) for typo matching
    static func ratio(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        if x.isEmpty && y.isEmpty { return 100 }
        if x.isEmpty || y.isEmpty { return 0 }
        var prev = [Int](repeating: 0, count: y.count + 1), cur = prev
        for i in 1...x.count {
            for j in 1...y.count { cur[j] = x[i - 1] == y[j - 1] ? prev[j - 1] + 1 : max(prev[j], cur[j - 1]) }
            swap(&prev, &cur)
        }
        return 100.0 * 2 * Double(prev[y.count]) / Double(x.count + y.count)
    }

    private static func wordScore(_ q: String, _ names: Set<String>, _ alias: Set<String>) -> Double {
        let syn = synonyms[q] ?? [q]
        if !names.isDisjoint(with: syn) { return 1.0 }
        if !alias.isDisjoint(with: syn) { return 0.85 }
        if q.count >= 3, names.contains(where: { $0.hasPrefix(q) }) { return 0.9 }
        if q.count >= 3, alias.contains(where: { $0.hasPrefix(q) }) { return 0.75 }
        if q.count >= 4, synonyms[q] == nil {
            func near(_ s: Set<String>) -> Double {
                s.filter { $0.first == q.first && abs($0.count - q.count) <= 2 }.map { ratio(q, $0) }.max() ?? 0
            }
            if near(names) >= 85 { return 0.7 }
            if near(alias) >= 88 { return 0.6 }
        }
        return 0
    }

    private static func intentScore(_ q: String, _ d: LibExercise, _ req: [String]) -> Double {
        if let m = muscleWords[q] {
            if m.contains(where: { d.primary.contains($0) }) { return 0.8 }
            if m.contains(where: { d.secondary.contains($0) }) { return 0.35 }
        }
        if let key = equipWords[q] {
            if key == "bodyweight" { return req.filter { $0 != "bodyweight" && $0 != "mat" }.isEmpty ? 0.8 : 0 }
            if req.contains(key) { return 0.8 }
        }
        if let t = typeWords[q], t.contains(d.type) { return 0.8 }
        if q == "home" { return EquipmentKit.isHomeFriendly(req) ? 0.5 : 0 }
        return 0
    }

    /// Ranked matches, best first. `canDo` adds a small bonus for moves your kit allows.
    static func rank(_ query: String, _ items: [LibExercise], canDo: (LibExercise) -> Bool?) -> [(Double, LibExercise)] {
        let q = normTokens(query)
        guard !q.isEmpty else { return [] }
        let qset = Set(q)
        var boost = Set<String>()
        for (phrase, words) in boosts where phrase.allSatisfy({ qset.contains($0) }) { boost.formUnion(words) }
        let stretchOK = q.contains { typeWords[$0]?.contains("stretching") == true }
        let qjoined = q.joined(separator: " ")
        let hard = q.filter { !soft.contains($0) }
        guard !hard.isEmpty else { return [] }

        func score(_ d: LibExercise, allowMiss: Int) -> Double? {
            let names = Set(d.nameTokens), alias = Set(d.aliasTokens)
            let req = Library.shared.required(d)
            var total = 0.0, misses = 0, byName = 0, homeMiss = false
            for w in q {
                if soft.contains(w) {
                    if w == "home" && intentScore(w, d, req) == 0 { homeMiss = true }
                    continue
                }
                var s = wordScore(w, names, alias)
                let it = intentScore(w, d, req)
                if muscleWords[w] != nil { s = it >= 0.8 ? 0.8 + (s >= 0.9 ? 0.1 : 0) : min(s, 0.5) }
                else if s >= 0.9 { byName += 1 }
                s = max(s, it)
                if s == 0 { misses += 1; if misses > allowMiss { return nil } }
                total += s
            }
            var sc = 100 * total / Double(hard.count)
            let joined = d.nameTokens.joined(separator: " ")
            if joined == qjoined { sc += 40 } else if joined.hasPrefix(qjoined) { sc += 18 } else if joined.contains(qjoined) { sc += 10 }
            sc += 6 * Double(byName)
            if !boost.isEmpty && !names.isDisjoint(with: boost) { sc += 30 }
            if byName == 0 { sc += (d.mechanic == "compound" ? 3 : 0) + (d.steps.count >= 3 ? 2 : 0) }
            sc += d.images.isEmpty ? -8 : 5
            if canDo(d) == true { sc += 4 }
            if d.type == "stretching" && !stretchOK { sc -= 12 }
            sc -= Double(max(0, d.nameTokens.count - q.count)) * 1.5
            if homeMiss { sc -= 30 }
            return sc - Double(misses) * 25
        }

        for allow in [0, q.count >= 3 ? 1 : 0] {
            var out: [(Double, LibExercise)] = []
            for d in items { if let s = score(d, allowMiss: allow) { out.append((s, d)) } }
            if !out.isEmpty {
                return out.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.name.count < $1.1.name.count }
            }
        }
        // last resort: loose letter match on the name
        let ql = query.lowercased()
        return items.compactMap { d -> (Double, LibExercise)? in
            let r = ratio(ql, d.name.lowercased())
            return r >= 70 ? (r, d) : nil
        }.sorted { $0.0 > $1.0 }
    }

    struct Filter {
        var query = ""
        var muscle = ""
        var equipment = ""
        var type = ""
        var level = ""
        var canDoOnly = false
        var favouritesOnly = false
    }

    static func search(_ f: Filter, profile: EqProfile, favourites: Set<Int>, focus: Set<String>) -> [LibExercise] {
        let lib = Library.shared
        let items = lib.all.filter { d in
            let req = lib.required(d)
            if f.favouritesOnly && !favourites.contains(d.id) { return false }
            if !f.muscle.isEmpty && !d.primary.contains(f.muscle) { return false }
            if !f.equipment.isEmpty && !req.contains(f.equipment) && !(f.equipment == "bodyweight" && req.isEmpty) { return false }
            if !f.type.isEmpty && d.type != f.type { return false }
            if !f.level.isEmpty && d.level != f.level { return false }
            if f.canDoOnly && !EquipmentKit.canDo(req, profile) { return false }
            return true
        }
        if !f.query.trimmingCharacters(in: .whitespaces).isEmpty {
            return rank(f.query, items, canDo: { EquipmentKit.canDo(lib.required($0), profile) }).map { $0.1 }
        }
        func mine(_ d: LibExercise) -> Int {
            (d.primary.contains(where: focus.contains) ? 3 : 0) + (["strength": 2, "bodyweight": 1, "stretching": -2][d.type] ?? 0)
                + (d.levelSource != "estimate" ? 1 : 0) + (d.steps.count >= 3 ? 1 : 0)
        }
        return items.sorted {
            if $0.images.isEmpty != $1.images.isEmpty { return !$0.images.isEmpty }
            let a = mine($0), b = mine($1)
            return a != b ? a > b : $0.name.lowercased() < $1.name.lowercased()
        }
    }

    /// Swap suggestions: same main muscles, similar type/level/mechanic, doable with your kit.
    static func alternatives(_ id: Int, profile: EqProfile?, limit: Int = 12) -> [LibExercise] {
        let lib = Library.shared
        guard let base = lib[id] else { return [] }
        let prim = Set(base.primary)
        guard !prim.isEmpty else { return [] }
        let baseWords = Set(base.name.split(separator: " ").map(String.init))
        var c: [(Double, LibExercise)] = []
        for d in lib.all where d.id != id {
            let dp = Set(d.primary)
            if dp.isDisjoint(with: prim) { continue }
            if let p = profile, !EquipmentKit.canDo(lib.required(d), p) { continue }
            let overlap = Double(dp.intersection(prim).count) / Double(dp.union(prim).count)
            let words = Set(d.name.split(separator: " ").map(String.init))
            let nameSim = Double(words.intersection(baseWords).count) / Double(max(1, words.union(baseWords).count)) * 10
            let sc = overlap * 100 + (d.type == base.type ? 10 : 0) - Double(abs(d.levelScore - base.levelScore)) * 3
                + (!d.mechanic.isEmpty && d.mechanic == base.mechanic ? 5 : 0) + (d.images.isEmpty ? 0 : 3) + nameSim
            c.append((sc, d))
        }
        return c.sorted { $0.0 > $1.0 }.prefix(limit).map { $0.1 }
    }
}
