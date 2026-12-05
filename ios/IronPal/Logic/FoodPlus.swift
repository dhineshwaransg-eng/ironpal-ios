import Foundation

// ---------------------------------------------------------------- meal plan → grocery list
enum Grocery {
    struct Line: Identifiable, Hashable { var id: String { name }; var name: String; var grams: Double; var shop: String; var have: Bool }

    /// Everything the plan needs in [from, to]: recipes expand to their ingredients (scaled by servings), foods as is.
    static func lines(_ d: AppData, from: String, to: String) -> [Line] {
        var need: [String: (Double, String)] = [:]
        func add(_ f: FoodItem, _ g: Double) {
            let key = FoodLibrary.clean(f.name)
            need[key] = ((need[key]?.0 ?? 0) + g, shop(f))
        }
        for p in d.food.plan where p.day >= from && p.day <= to {
            switch p.kind {
            case "recipe":
                guard let r = d.food.recipes.first(where: { $0.id == p.refId }) else { continue }
                let k = p.servings / max(1, r.servings)
                for ing in r.ingredients { if let f = FoodDB.item(ing.foodId, d) { add(f, ing.grams * k) } }
            case "saved":
                guard let m = d.food.savedMeals.first(where: { $0.id == p.refId }) else { continue }
                for it in m.items { if let fid = it.foodId, let f = FoodDB.item(fid, d) { add(f, (it.grams ?? 100) * p.servings) } }
            default:
                if let f = FoodDB.item(p.refId, d) { add(f, p.grams ?? f.servings.first?.grams ?? 100) }
            }
        }
        let pantry = Set(d.food.pantry.filter(\.have).map { $0.name.lowercased() })
        return need.map { Line(name: $0.key, grams: $0.value.0, shop: $0.value.1, have: pantry.contains($0.key.lowercased())) }
            .sorted { ($0.shop, $0.name) < ($1.shop, $1.name) }
    }

    /// Where it's usually bought in Singapore (rough, from the food's category).
    static func shop(_ f: FoodItem) -> String {
        let c = (f.cat + " " + f.name).lowercased()
        if ["pulse", "legume", "dal", "spice", "condiment", "millet", "masala", "ghee", "jaggery", "tamarind", "curry leaves"].contains(where: c.contains) { return "Indian grocery" }
        if ["vegetable", "leafy", "fruit", "gourd", "drumstick", "tuber", "herb"].contains(where: c.contains) { return "Wet market" }
        return "Supermarket"
    }

    static func text(_ lines: [Line], extras: [GroceryExtra] = []) -> String {
        var byShop: [String: [String]] = [:]
        for l in lines where !l.have { byShop[l.shop, default: []].append("• \(l.name) \(Int(l.grams.rounded())) g") }
        for x in extras { byShop[x.shop, default: []].append("• \(x.name)\(x.grams.map { " \(Int($0)) g" } ?? "")") }
        return byShop.sorted { $0.key < $1.key }.map { "\($0.key):\n" + $0.value.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

// ---------------------------------------------------------------- self-correcting maintenance (NUTRITION.md §3.4)
enum Adaptive {
    struct Estimate { var kcal: Double; var intake: Double; var slopeKgPerWeek: Double; var days: Int; var weighIns: Int }
    /// After ≥14 logged days (of the last 28) and ≥4 weigh-ins: maintenance ≈ average intake − weight change × 7,700 kcal/kg.
    static func estimate(_ d: AppData) -> Estimate? {
        let from = Dates.addDays(Dates.today, -27)
        let byDay = Dictionary(grouping: d.food.logs.filter { $0.day >= from && $0.day < Dates.today }, by: \.day)
        let kcal = byDay.values.map { $0.reduce(0) { $0 + ($1.values["energy_kcal"] ?? 0) } }.filter { $0 > 800 }
        let w = d.weights.filter { $0.date >= from }.sorted { $0.date < $1.date }
        guard kcal.count >= 14, w.count >= 4, let first = w.first else { return nil }
        // least-squares slope, kg per day
        let xs = w.map { Double(Dates.daysBetween(first.date, $0.date)) }, ys = w.map(\.kg)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let den = zip(xs, xs).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - mx) }
        guard den > 0 else { return nil }
        let slope = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / den
        let intake = kcal.reduce(0, +) / Double(kcal.count)
        return Estimate(kcal: (intake - slope * 7700).rounded(), intake: intake.rounded(), slopeKgPerWeek: slope * 7, days: kcal.count, weighIns: w.count)
    }
}

// ---------------------------------------------------------------- weekly check-in (NUTRITION.md §3.5 rules)
enum WeeklyReview {
    struct Result { var check: CheckIn; var suggestKcal: Double }
    static func due(_ d: AppData) -> Bool {
        guard let last = d.food.checkIns.map(\.day).max() else { return d.food.logs.count >= 10 }
        return Dates.daysBetween(last, Dates.today) >= 7
    }
    static func make(_ store: AppStore) -> Result {
        let d = store.data
        let today = Dates.today, wk = Dates.addDays(today, -6), prevWk = Dates.addDays(today, -13)
        func avgW(_ from: String, _ to: String) -> Double? {
            let w = d.weights.filter { $0.date >= from && $0.date <= to }
            return w.isEmpty ? nil : w.reduce(0) { $0 + $1.kg } / Double(w.count)
        }
        let now = avgW(wk, today), before = avgW(prevWk, Dates.addDays(wk, -1))
        let waist = d.measurements.first { $0.name.lowercased().contains("waist") }?.entries.sorted { $0.date < $1.date } ?? []
        let wNow = waist.last, wThen = waist.last { Dates.daysBetween($0.date, today) >= 28 }
        let dWaist = (wNow != nil && wThen != nil) ? wNow!.value - wThen!.value : nil
        let days = Dictionary(grouping: d.food.logs.filter { $0.day >= wk && $0.day <= today }, by: \.day)
        let kcal = days.values.map { $0.reduce(0) { $0 + ($1.values["energy_kcal"] ?? 0) } }
        let prot = days.values.map { $0.reduce(0) { $0 + ($1.values["protein_g"] ?? 0) } }
        let sessions = Set(d.workouts.filter { $0.day >= wk && !$0.sets.isEmpty }.map(\.day)).count
        let change = (now != nil && before != nil) ? now! - before! : nil
        let bw = store.latestWeight ?? 70
        var advice = "Keep going: no change."
        var delta = 0.0
        switch d.food.prefs.mode {
        case "lean_bulk":
            let pace = bw * 0.0025
            if let dw = dWaist, dw > 1 { advice = "Waist up \(fmt(dw, 1)) cm in 4 weeks: trim 125 kcal."; delta = -125 }
            else if let c = change, c > pace * 2 { advice = "Gaining \(fmt(c, 2)) kg/week, faster than twice the aim (\(fmt(pace, 2))): trim 125 kcal."; delta = -125 }
            else if let c = change, abs(c) < pace * 0.25 { advice = "Weight flat this week. If it stays flat for 3 weeks with flat strength, add 125 kcal."; delta = 0 }
            else if let dw = dWaist, dw <= 0.5 { advice = "Waist holding (\(fmt(dw, 1)) cm in 4 weeks) and weight moving: keep going." }
        case "maintain":
            if let c = change, c < -bw * 0.007 { advice = "Dropping fast (\(fmt(c, 2)) kg/week): add 125 kcal."; delta = 125 }
        default:
            if let c = change, c < -bw * 0.01 { advice = "Losing over 1%/week: add 125 kcal to hold strength."; delta = 125 }
        }
        if days.count < 4 { advice = "Only \(days.count) days logged this week: log more days before changing anything."; delta = 0 }
        let check = CheckIn(day: today, weightAvg: now, weightChangeKg: change, waistChangeCm: dWaist,
                            kcalAvg: kcal.isEmpty ? nil : kcal.reduce(0, +) / Double(kcal.count),
                            proteinAvg: prot.isEmpty ? nil : prot.reduce(0, +) / Double(prot.count),
                            daysLogged: days.count, sessions: sessions, advice: advice, kcalChange: 0)
        return Result(check: check, suggestKcal: delta)
    }
}

// ---------------------------------------------------------------- streaks
enum FoodStreaks {
    struct S { var logged: Int; var protein: Int; var water: Int }
    static func make(_ store: AppStore) -> S {
        let d = store.data
        func run(_ ok: (String) -> Bool) -> Int {
            var n = 0
            var day = Dates.today
            if !ok(day) { day = Dates.addDays(day, -1) }       // today still in progress
            while ok(day) && n < 365 { n += 1; day = Dates.addDays(day, -1) }
            return n
        }
        let byDay = Dictionary(grouping: d.food.logs, by: \.day)
        let water = Dictionary(grouping: d.food.water, by: \.day).mapValues { $0.reduce(0) { $0 + $1.ml } }
        let t = Targets.make(store, day: Dates.today)
        return S(logged: run { (byDay[$0]?.count ?? 0) >= 2 },
                 protein: run { (byDay[$0] ?? []).reduce(0) { $0 + ($1.values["protein_g"] ?? 0) } >= t.protein * 0.95 },
                 water: run { (water[$0] ?? 0) >= t.waterMl })
    }
}

// ---------------------------------------------------------------- fasting
enum Fasting {
    static func running(_ d: AppData) -> FastLog? { d.food.fasts.last { $0.end == nil } }
    static func hours(_ f: FastLog, now: Date = Date()) -> Double {
        guard let s = Dates.parse(f.start) else { return 0 }
        return (f.end.flatMap(Dates.parse) ?? now).timeIntervalSince(s) / 3600
    }
}

// ---------------------------------------------------------------- recipe import from a web page (schema.org Recipe)
enum RecipeImport {
    struct Draft { var name: String; var servings: Double; var lines: [String]; var steps: [String]; var url: String }

    static func fetch(_ urlString: String) async throws -> Draft {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme?.hasPrefix("http") == true else {
            throw NSError(domain: "IronPal", code: 1, userInfo: [NSLocalizedDescriptionKey: "That isn't a web link."])
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) IronPal/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let html = String(decoding: data, as: UTF8.self)
        guard let r = parse(html) else {
            throw NSError(domain: "IronPal", code: 2, userInfo: [NSLocalizedDescriptionKey: "No recipe data found on that page. Most big recipe sites work; blogs without recipe cards don't."])
        }
        return Draft(name: r.name, servings: r.servings, lines: r.lines, steps: r.steps, url: urlString)
    }

    static func parse(_ html: String) -> (name: String, servings: Double, lines: [String], steps: [String])? {
        let re = try! NSRegularExpression(pattern: #"<script[^>]*application/ld\+json[^>]*>(.*?)</script>"#, options: [.dotMatchesLineSeparators, .caseInsensitive])
        let ns = html as NSString
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let json = ns.substring(with: m.range(at: 1))
            guard let data = json.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
            if let r = findRecipe(obj) {
                let name = (r["name"] as? String) ?? "Imported recipe"
                let lines = (r["recipeIngredient"] as? [String]) ?? (r["ingredients"] as? [String]) ?? []
                var servings = 2.0
                if let y = r["recipeYield"] {
                    let s = (y as? String) ?? (y as? [Any])?.compactMap { $0 as? String }.first ?? (y as? Int).map(String.init) ?? ""
                    if let n = Double(s.filter { $0.isNumber || $0 == "." }.prefix(3)) { servings = max(1, n) }
                }
                var steps: [String] = []
                func walk(_ x: Any) {
                    if let s = x as? String { steps.append(s) }
                    else if let dct = x as? [String: Any] {
                        if let t = dct["text"] as? String { steps.append(t) }
                        if let items = dct["itemListElement"] { walk(items) }
                    } else if let arr = x as? [Any] { arr.forEach(walk) }
                }
                if let ins = r["recipeInstructions"] { walk(ins) }
                return (decode(name), servings, lines.map(decode), steps.map(decode))
            }
        }
        return nil
    }
    private static func findRecipe(_ x: Any) -> [String: Any]? {
        if let d = x as? [String: Any] {
            let t = d["@type"]
            if (t as? String) == "Recipe" || (t as? [String])?.contains("Recipe") == true { return d }
            if let g = d["@graph"] { return findRecipe(g) }
        }
        if let a = x as? [Any] { for e in a { if let r = findRecipe(e) { return r } } }
        return nil
    }
    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Ingredient lines → matched foods with estimated grams.
    static func ingredients(_ lines: [String], _ d: AppData) -> [ParsedFood] {
        let cleaned = lines.map { l -> String in
            var s = l.lowercased()
            s = s.replacingOccurrences(of: "½", with: "0.5").replacingOccurrences(of: "¼", with: "0.25").replacingOccurrences(of: "¾", with: "0.75")
            s = s.replacingOccurrences(of: #"\(.*?\)"#, with: "", options: .regularExpression)
            s = s.components(separatedBy: ",").first ?? s
            for w in ["chopped", "finely", "sliced", "fresh", "to taste", "optional", "large", "small", "medium", "about", "heaped", "level"] {
                s = s.replacingOccurrences(of: w, with: "")
            }
            return s.trimmingCharacters(in: .whitespaces)
        }
        return ClaudeImport.matchIngredients(cleaned.map(DescribeParser.parseOne), d)
    }
}
