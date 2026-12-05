import Foundation

// ---------------------------------------------------------------- the bundled food library
struct FoodItem: Codable, Hashable, Identifiable {
    struct Serving: Codable, Hashable { var label: String; var grams: Double }
    var id: Int
    var name: String
    var brand: String
    var cat: String
    var diet: String
    var state: String
    var src: String
    var n: [Double?]
    var aliases: [String]
    var servings: [Serving]
    var barcode: String? = nil
}

struct NutrientMeta: Codable, Hashable { var code: String; var name: String; var unit: String }
struct NutritionRef: Codable, Hashable {
    var key: String
    var code: String
    var kind: String            // min | max
    var sex: String?
    var age_min: Double?
    var age_max: Double?
    var value: Double?
    var value_max: Double?
    var pct_kcal: Double?
    var unit: String
    var title: String
    var url: String?
}

/// 17k foods (Singapore FoodID, IFCT, USDA, packaged). Nutrients per 100 g, 20 codes (see `nutrients`).
final class FoodLibrary {
    static let shared = FoodLibrary()
    private(set) var foods: [FoodItem] = []
    private(set) var nutrients: [String] = []
    private(set) var meta: [String: NutrientMeta] = [:]
    private(set) var refs: [NutritionRef] = []
    private var byId: [Int: FoodItem] = [:]
    private var byBarcode: [String: Int] = [:]
    private var words: [[String]] = []
    private var index: [String: Int] = [:]
    private var loaded = false
    private let lock = NSLock()

    /// Safe from any thread; the app starts it in the background at launch so the Food tab opens instantly.
    func load() {
        lock.lock(); defer { lock.unlock() }
        guard !loaded else { return }
        loaded = true
        struct File: Codable { var nutrients: [String]; var meta: [NutrientMeta]?; var refs: [NutritionRef]?; var foods: [FoodItem] }
        guard let u = Bundle.main.url(forResource: "foods", withExtension: "json"), let d = try? Data(contentsOf: u),
              let f = try? JSONDecoder().decode(File.self, from: d) else { return }
        foods = f.foods.map { var x = $0; x.name = FoodLibrary.clean(x.name); return x }
        nutrients = f.nutrients
        index = Dictionary(f.nutrients.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        meta = Dictionary((f.meta ?? []).map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
        refs = f.refs ?? []
        byId = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byBarcode = Dictionary(foods.compactMap { f in f.barcode.map { ($0, f.id) } }, uniquingKeysWith: { a, _ in a })
        words = foods.map { FoodLibrary.tokens($0.name + " " + $0.brand + " " + $0.aliases.joined(separator: " ")) }
    }
    subscript(id: Int) -> FoodItem? { load(); return byId[id] }
    func barcode(_ code: String) -> FoodItem? { load(); return byBarcode[code].flatMap { byId[$0] } }

    /// USDA's "NFS" (not further specified) means nothing to a person.
    static func clean(_ name: String) -> String { name.replacingOccurrences(of: ", NFS", with: "").replacingOccurrences(of: " NFS", with: "") }
    static func tokens(_ s: String) -> [String] {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    func per100(_ f: FoodItem, _ code: String) -> Double? {
        load()
        guard let i = index[code], i < f.n.count else { return nil }
        return f.n[i]
    }
    func values(_ f: FoodItem, grams: Double) -> [String: Double] {
        load()
        var out: [String: Double] = [:]
        for (i, code) in nutrients.enumerated() where i < f.n.count {
            if let v = f.n[i] { out[code] = (v * grams / 100 * 100).rounded() / 100 }
        }
        return out
    }

    /// Token search: every query word must match a word (or a word prefix). Typo tolerance: one edit on words ≥ 5 letters.
    func search(_ q: String, limit: Int = 60) -> [FoodItem] {
        load()
        let qs = FoodLibrary.tokens(q)
        guard !qs.isEmpty else { return [] }
        var hits: [(Double, Int)] = []
        for (i, w) in words.enumerated() {
            var score = 0.0
            var ok = true
            for t in qs {
                if w.contains(t) { score += 10 }
                else if w.contains(where: { $0.hasPrefix(t) }) { score += 6 }
                else if t.count >= 5, w.contains(where: { FoodLibrary.oneEdit($0, t) }) { score += 4 }
                else { ok = false; break }
            }
            guard ok else { continue }
            let f = foods[i]
            if f.name.lowercased().hasPrefix(qs[0]) { score += 4 }
            if f.src == "my_label" { score += 8 } else if f.src == "sgfoodid" { score += 3 }
            score -= Double(f.name.count) / 25
            hits.append((score, i))
        }
        return hits.sorted { $0.0 > $1.0 }.prefix(limit).map { foods[$0.1] }
    }

    static func oneEdit(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 || x == y { return x == y }
        var i = 0, j = 0, edits = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (x.count - i) + (y.count - j) <= 1
    }
}

// ---------------------------------------------------------------- one door to every food: bundled, mine, recipes
enum FoodDB {
    static let customBase = 9_000_000
    static let recipeBase = 8_000_000
    static var lib: FoodLibrary { FoodLibrary.shared }

    static func item(_ id: Int, _ d: AppData) -> FoodItem? {
        if id >= customBase { return d.food.customFoods.first { $0.id == id }.map(asItem) }
        if id >= recipeBase { return d.food.recipes.first { $0.id == id - recipeBase }.flatMap { recipeItem($0, d) } }
        return lib[id]
    }

    static func asItem(_ c: CustomFood) -> FoodItem {
        lib.load()
        return FoodItem(id: c.id, name: c.name, brand: c.brand, cat: c.src == "off" ? "Scanned product" : "My foods", diet: c.diet,
                        state: "as_sold", src: c.src, n: lib.nutrients.map { c.per100[$0] }, aliases: [], servings: c.servings, barcode: c.barcode)
    }

    /// A recipe as one food: nutrients of all ingredients per 100 g of the pot (cooked weight if known, else raw total).
    static func recipeItem(_ r: Recipe, _ d: AppData) -> FoodItem? {
        lib.load()
        var total: [String: Double] = [:]
        var raw = 0.0
        var diets: [String] = []
        for ing in r.ingredients {
            guard ing.foodId < recipeBase || ing.foodId >= customBase, let f = item(ing.foodId, d) else { continue }
            for (k, v) in lib.values(f, grams: ing.grams) { total[k, default: 0] += v }
            raw += ing.grams
            diets.append(f.diet)
        }
        let weight = r.cookedWeightG ?? raw
        guard weight > 0 else { return nil }
        let serving = weight / max(r.servings, 1)
        return FoodItem(id: recipeBase + r.id, name: r.name, brand: "", cat: "My recipes", diet: Diet.worst(diets), state: "cooked",
                        src: "recipe", n: lib.nutrients.map { total[$0].map { $0 * 100 / weight } }, aliases: [],
                        servings: [.init(label: "1 serving", grams: (serving * 10).rounded() / 10)], barcode: nil)
    }

    static func values(_ f: FoodItem, grams: Double) -> [String: Double] { lib.values(f, grams: grams) }

    static func search(_ q: String, _ d: AppData, limit: Int = 60) -> [FoodItem] {
        let qs = FoodLibrary.tokens(q)
        guard !qs.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            let w = FoodLibrary.tokens(text)
            return qs.allSatisfy { t in w.contains { $0.hasPrefix(t) } }
        }
        let mine = d.food.customFoods.filter { matches($0.name + " " + $0.brand) }.map(asItem)
        let recipes = d.food.recipes.filter { !$0.hidden && matches($0.name) }.compactMap { recipeItem($0, d) }
        return Array((mine + recipes + lib.search(q, limit: limit)).prefix(limit))
    }

    static func barcode(_ code: String, _ d: AppData) -> FoodItem? {
        if let c = d.food.customFoods.first(where: { $0.barcode == code }) { return asItem(c) }
        return lib.barcode(code)
    }

    static func nextCustomId(_ d: AppData) -> Int { max(customBase, (d.food.customFoods.map(\.id).max() ?? customBase - 1) + 1) }
    static func nextRecipeId(_ d: AppData) -> Int { (d.food.recipes.map(\.id).max() ?? 0) + 1 }

    /// A log entry for `grams` of a food.
    static func log(_ f: FoodItem, grams: Double, label: String, day: String, meal: String, id: Int, src: String? = nil) -> FoodLog {
        FoodLog(id: id, day: day, meal: meal, foodId: f.id, name: f.name, grams: grams, label: label,
                values: values(f, grams: grams), src: src, time: Dates.iso(Date()))
    }
}

enum Diet {
    static let order = ["vegan", "vegetarian", "egg", "non_veg"]
    static func worst(_ list: [String]) -> String { list.max { (order.firstIndex(of: $0) ?? 1) < (order.firstIndex(of: $1) ?? 1) } ?? "vegetarian" }
    static func label(_ d: String) -> String { ["vegan": "Vegan", "vegetarian": "Vegetarian", "egg": "Has egg", "non_veg": "Non-veg"][d] ?? d.capitalized }
}

// ---------------------------------------------------------------- meals + nutrients
enum Meals {
    static let all = ["breakfast", "lunch", "snack", "dinner", "pre_workout", "post_workout"]
    static let core = ["breakfast", "lunch", "snack", "dinner"]
    static func label(_ m: String) -> String {
        ["breakfast": "Breakfast", "lunch": "Lunch", "dinner": "Dinner", "snack": "Snacks", "snacks": "Snacks",
         "pre_workout": "Pre-workout", "post_workout": "Post-workout"][m] ?? m.capitalized
    }
    static func icon(_ m: String) -> String {
        ["breakfast": "sunrise", "lunch": "sun.max", "dinner": "moon.stars", "snack": "carrot", "snacks": "carrot",
         "pre_workout": "bolt", "post_workout": "figure.cooldown"][m] ?? "fork.knife"
    }
    /// Default meal for "now".
    static func now(_ date: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 4..<11: return "breakfast"
        case 11..<15: return "lunch"
        case 15..<18: return "snack"
        default: return "dinner"
        }
    }
    static func normal(_ m: String) -> String { m == "snacks" ? "snack" : m }
}

enum Nutrition {
    static let macros = ["energy_kcal", "protein_g", "carbs_g", "fat_g"]
    static let watch = ["fibre_g", "sugar_g", "added_sugar_g", "satfat_g", "sodium_mg", "cholesterol_mg"]
    static let micros = ["calcium_mg", "iron_mg", "vit_b12_ug", "vit_d_ug", "potassium_mg", "magnesium_mg", "zinc_mg",
                         "vit_c_mg", "vit_a_rae_ug", "folate_ug"]
    static func name(_ c: String) -> String {
        let fixed = ["energy_kcal": "Calories", "protein_g": "Protein", "carbs_g": "Carbs", "fat_g": "Fat", "fibre_g": "Fibre",
                     "sugar_g": "Sugar", "satfat_g": "Saturated fat", "sodium_mg": "Sodium", "added_sugar_g": "Added sugar",
                     "folate_ug": "Folate", "vit_a_rae_ug": "Vitamin A"]
        return fixed[c] ?? FoodLibrary.shared.meta[c]?.name ?? c
    }
    static func unit(_ c: String) -> String {
        if c == "energy_kcal" { return "kcal" }
        if c.hasSuffix("_mg") { return "mg" }
        if c.hasSuffix("_ug") { return "µg" }
        return "g"
    }
    static func isVegDay(_ d: AppData, _ day: String) -> Bool { d.food.prefs.vegDays.contains(Dates.weekdayKey(day)) }
    static func allowed(_ f: FoodItem, _ d: AppData, day: String) -> Bool {
        guard isVegDay(d, day) else { return true }
        if f.diet == "non_veg" { return false }
        if f.diet == "egg" { return d.food.prefs.eggsOnVegDays }
        return true
    }
}

// ---------------------------------------------------------------- a day of food
struct FoodDay {
    var day: String
    var logs: [FoodLog]
    var totals: [String: Double]
    var withData: [String: Int]          // how many entries have a value for each nutrient
    var waterMl: Double
    var count: Int { logs.count }
    func coverage(_ code: String) -> String? {
        let n = withData[code] ?? 0
        return n < count ? "\(n) of \(count) foods have data" : nil
    }
    func perMeal(_ meal: String) -> [FoodLog] { logs.filter { Meals.normal($0.meal) == meal } }
    func sum(_ logs: [FoodLog], _ code: String) -> Double { logs.reduce(0) { $0 + (FoodDay.full($1)[code] ?? 0) } }

    /// The stored values, topped up from the database for nutrients older entries didn't store.
    static var dataRef: AppData?
    static func full(_ l: FoodLog) -> [String: Double] {
        guard let fid = l.foodId, let g = l.grams, let d = dataRef, let f = FoodDB.item(fid, d) else { return l.values }
        var v = l.values
        for (k, x) in FoodDB.values(f, grams: g) where v[k] == nil { v[k] = x }
        return v
    }

    static func make(_ d: AppData, _ day: String) -> FoodDay {
        dataRef = d
        let logs = d.food.logs.filter { $0.day == day }.sorted { ($0.time ?? "", $0.id) < ($1.time ?? "", $1.id) }
        var totals: [String: Double] = [:], have: [String: Int] = [:]
        for l in logs {
            for (k, v) in full(l) { totals[k, default: 0] += v; have[k, default: 0] += 1 }
        }
        let water = d.food.water.filter { $0.day == day }.reduce(0) { $0 + $1.ml }
        return FoodDay(day: day, logs: logs, totals: totals, withData: have, waterMl: water)
    }
}

// ---------------------------------------------------------------- body numbers (port of fitai/body.py)
enum BodyStats {
    static let activity: [String: (Double, String)] = [
        "sedentary": (1.2, "Little or no exercise"), "light": (1.375, "1–3 sessions a week"),
        "moderate": (1.55, "3–5 sessions a week"), "very": (1.725, "6–7 sessions a week"), "extra": (1.9, "Hard training + physical job"),
    ]
    static let idealFormulas: [(String, Double, Double, Double, Double)] = [   // name, men base, men/in, women base, women/in
        ("Devine", 50, 2.3, 45.5, 2.3), ("Robinson", 52, 1.9, 49, 1.7), ("Miller", 56.2, 1.41, 53.1, 1.36), ("Hamwi", 48, 2.7, 45.5, 2.2),
    ]
    static func age(_ p: Profile, on day: Date = Date()) -> Int? {
        guard let b = p.birthDate, let bd = Dates.day(b) else { return nil }
        return Calendar.current.dateComponents([.year], from: bd, to: day).year
    }
    static func bySex(_ sex: String?, _ m: Double, _ w: Double) -> Double { sex == "male" ? m : sex == "female" ? w : (m + w) / 2 }
    static func bmi(_ kg: Double, _ cm: Double) -> Double { let m = cm / 100; return (kg / (m * m) * 10).rounded() / 10 }
    static func bmiCategory(_ v: Double) -> String { v < 18.5 ? "Underweight" : v < 25 ? "Healthy" : v < 30 ? "Overweight" : "Obese" }
    static func healthyRange(_ cm: Double) -> (Double, Double) { let m = cm / 100; return ((18.5 * m * m * 10).rounded() / 10, (24.9 * m * m * 10).rounded() / 10) }
    static func ideal(_ cm: Double, _ sex: String?) -> [(String, Double)] {
        let inches = max(0, cm / 2.54 - 60)
        return idealFormulas.map { ($0.0, (bySex(sex, $0.1 + $0.2 * inches, $0.3 + $0.4 * inches) * 10).rounded() / 10) }
    }
    static func bmr(_ kg: Double, _ cm: Double, _ age: Int, _ sex: String?) -> Double {
        let base = 10 * kg + 6.25 * cm - 5 * Double(age)
        return bySex(sex, base + 5, base - 161).rounded()
    }
    static func activityKey(_ p: Profile) -> String {
        if let a = p.activityLevel, activity[a] != nil { return a }
        let d = p.daysPerWeek ?? 0
        return d <= 1 ? "sedentary" : d <= 3 ? "light" : d <= 5 ? "moderate" : "very"
    }
}

// ---------------------------------------------------------------- targets (port of fitai/nutrition/targets.py)
struct DayTargets {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var limits: [String: Double]      // max: sodium, satfat, added sugar
    var mins: [String: Double]        // min: fibre + vitamins/minerals (HPB)
    var waterMl: Double
    var dayType: String               // training | cardio | rest
    var bmr: Double?
    var maintenance: Double
    var maintenanceSource: String
    var pct: Double
    var cardioKcal: Double
    var cardioAdded: Double
    var guardrails: [String]
    var refs: [String: NutritionRef]

    func target(_ code: String) -> Double? {
        switch code {
        case "energy_kcal": return kcal
        case "protein_g": return protein
        case "carbs_g": return carbs
        case "fat_g": return fat
        default: return limits[code] ?? mins[code]
        }
    }
    func isLimit(_ code: String) -> Bool { limits[code] != nil }
}

enum Targets {
    struct Mode { var label: String; var training: Double; var rest: Double; var protein: Double; var addback: Double; var blurb: String }
    static let modes: [String: Mode] = [
        "lean_bulk": .init(label: "Lean bulk", training: 5, rest: 5, protein: 2.0, addback: 1.0,
                           blurb: "Small surplus (+5%) to build muscle while keeping waist and hips nearly flat."),
        "maintain": .init(label: "Recomp", training: 0, rest: -10, protein: 2.0, addback: 0.5,
                          blurb: "Maintenance on training days, about 10% under on rest days."),
        "cut": .init(label: "Cut", training: -17.5, rest: -17.5, protein: 2.2, addback: 0.25,
                     blurb: "About 17.5% under maintenance, high protein to hold strength."),
    ]
    static func mode(_ d: AppData) -> Mode { modes[d.food.prefs.mode] ?? modes["lean_bulk"]! }

    static func dayType(_ store: AppStore, _ day: String) -> (String, Double) {
        let ws = store.data.workouts.filter { $0.day == day }
        // IronPal cardio logs + Apple Health workouts that aren't strength (e.g. a run tracked on the Watch)
        let healthCardio = (store.data.health.first { $0.day == day }?.workouts ?? [])
            .filter { !$0.type.lowercased().contains("strength") }.reduce(0.0) { $0 + ($1.kcal ?? 0) }
        let cardio = ws.reduce(0) { $0 + ($1.kcal ?? 0) } + healthCardio
        let strength = ws.contains { w in w.sets.contains { s in !(Library.shared[s.exerciseId]?.isCardio ?? false) && (s.reps ?? 0) > 0 } }
        if strength { return ("training", cardio) }
        if day == Dates.today, let p = Planner.today(store), !p.day.isRest, !p.exercises.isEmpty { return ("training", cardio) }
        return (cardio > 0 ? "cardio" : "rest", cardio)
    }

    static func make(_ store: AppStore, day: String) -> DayTargets {
        let d = store.data
        let p = d.profile
        let o = d.food.prefs.overrides
        let kg = store.latestWeight ?? 70
        let cm = p.heightCm ?? 175
        let age = BodyStats.age(p) ?? 30
        let bmr = BodyStats.bmr(kg, cm, age, p.sex)
        let act = BodyStats.activity[BodyStats.activityKey(p)]?.0 ?? 1.55
        let formula = (bmr * act).rounded()
        let maint = o["maintenance_kcal"] ?? formula
        let m = mode(d)
        let (type, cardio) = dayType(store, day)
        var pct = type == "training" ? m.training : m.rest
        if let v = o[type == "training" ? "kcal_pct_training" : "kcal_pct_rest"] { pct = v }
        let addback = (o["cardio_addback_pct"].map { $0 / 100 }) ?? m.addback
        var kcal = maint * (1 + pct / 100) + cardio * addback + (o["kcal_offset"] ?? 0)
        var guards: [String] = []
        if kcal < bmr { kcal = bmr; guards.append("Raised to your BMR (\(Int(bmr)) kcal): never below it.") }
        if kcal < maint * 0.8 { kcal = maint * 0.8; guards.append("Raised to 20% under maintenance: never lower.") }
        var protKg = o["protein_g_per_kg"] ?? m.protein
        if protKg < 1.6 { protKg = 1.6; guards.append("Protein kept at 1.6 g/kg minimum.") }
        let protein = (protKg * kg).rounded()
        let fatPct = o["fat_pct"] ?? 25
        let fat = (kcal * fatPct / 100 / 9).rounded()
        let carbs = max(0, ((kcal - protein * 4 - fat * 9) / 4).rounded())

        // HPB references for my sex + age
        var refs: [String: NutritionRef] = [:]
        for r in FoodLibrary.shared.refs {
            if let s = r.sex, !s.isEmpty, s != "any", s != (p.sex ?? "male") { continue }
            if let lo = r.age_min, Double(age) < lo { continue }
            if let hi = r.age_max, Double(age) > hi { continue }
            let code = r.code == "folate_dfe_ug" ? "folate_ug" : r.code
            refs[code] = r
        }
        var mins: [String: Double] = [:], limits: [String: Double] = [:]
        for (code, r) in refs {
            if r.kind == "max" {
                if let v = r.value { limits[code] = v }
                else if let pk = r.pct_kcal { limits[code] = (kcal * pk / 100 / (code == "added_sugar_g" ? 4 : 9)).rounded() }
            } else if let v = r.value, code.hasSuffix("_g") || code.hasSuffix("_mg") || code.hasSuffix("_ug") {
                mins[code] = v
            }
        }
        limits.removeValue(forKey: "fat_g")           // fat has its own target
        limits.removeValue(forKey: "alcohol_g")
        if let s = o["sodium_max_mg"] { limits["sodium_mg"] = s }
        let water = o["water_ml"] ?? 2000
        return DayTargets(kcal: kcal.rounded(), protein: protein, carbs: carbs, fat: fat, limits: limits, mins: mins, waterMl: water,
                          dayType: type, bmr: bmr, maintenance: maint,
                          maintenanceSource: o["maintenance_kcal"] != nil ? "your number" : "formula (Mifflin-St Jeor × \(BodyStats.activityKey(p)))",
                          pct: pct, cardioKcal: cardio, cardioAdded: (cardio * addback).rounded(), guardrails: guards, refs: refs)
    }
}

// ---------------------------------------------------------------- the one advice card (rule-based, no AI)
enum FoodAdvice {
    static func make(_ store: AppStore, _ fd: FoodDay, _ t: DayTargets) -> (icon: String, text: String) {
        let d = store.data
        let isToday = fd.day == Dates.today
        let hour = Calendar.current.component(.hour, from: Date())
        let protLeft = t.protein - (fd.totals["protein_g"] ?? 0)
        let kcal = fd.totals["energy_kcal"] ?? 0
        let sodium = fd.totals["sodium_mg"] ?? 0
        if fd.count == 0 { return ("sparkles", isToday ? "Nothing logged yet. Tap + to add your first meal, or scan a packet." : "Nothing logged on this day.") }
        if let lim = t.limits["sodium_mg"], sodium > lim * 1.15 {
            return ("drop.triangle", "Sodium is high today (\(Int(sodium)) of \(Int(lim)) mg). Easy on salt and pickle tonight.")
        }
        if kcal > t.kcal * 1.1 { return ("gauge.with.dots.needle.67percent", "\(Int(kcal - t.kcal)) kcal over today's target. One day doesn't matter; the weekly average does.") }
        if isToday, protLeft > 20, hour >= 14 {
            return ("bolt.heart", "\(Int(protLeft)) g protein to go: " + proteinIdeas(store, left: protLeft))
        }
        if isToday, hour >= 12 {
            let expected = t.waterMl * min(1, Double(hour - 6) / 14)
            if fd.waterMl < expected - 500 { return ("drop", "Water is behind: \(Int(fd.waterMl)) of \(Int(t.waterMl)) ml. Two glasses now gets you back on track.") }
        }
        if let f = t.mins["fibre_g"], (fd.totals["fibre_g"] ?? 0) < f * 0.5, hour >= 17 || !isToday {
            return ("leaf", "Fibre is low (\(Int(fd.totals["fibre_g"] ?? 0)) of \(Int(f)) g). Add a fruit, salad or a bowl of sundal.")
        }
        if protLeft <= 0 { return ("checkmark.seal", "Protein target hit. Nice.") }
        if isToday, protLeft > 20 { return ("bolt.heart", "\(Int(protLeft)) g protein to go: " + proteinIdeas(store, left: protLeft)) }
        _ = d
        return ("checkmark.circle", "On track. \(Int(max(0, t.kcal - kcal))) kcal and \(Int(max(0, protLeft))) g protein left today.")
    }

    /// Protein ideas that fit today (veg day, eggs), from your own frequent foods first.
    static func proteinIdeas(_ store: AppStore, left: Double) -> String {
        let d = store.data
        let day = Dates.today
        var counts: [Int: Int] = [:]
        for l in d.food.logs.suffix(400) { if let f = l.foodId { counts[f, default: 0] += 1 } }
        let mine = counts.sorted { $0.value > $1.value }.compactMap { FoodDB.item($0.key, d) }
            .filter { (FoodLibrary.shared.per100($0, "protein_g") ?? 0) >= 10 && Nutrition.allowed($0, d, day: day) }
        let names = mine.prefix(2).map { $0.name.components(separatedBy: ",").first ?? $0.name }
        if !names.isEmpty { return names.joined(separator: " or ") + " would cover a good part of it." }
        let veg = Nutrition.isVegDay(d, day)
        if veg && !d.food.prefs.eggsOnVegDays { return "paneer (100 g ≈ 18 g), curd, dal or a whey shake." }
        return "eggs, paneer, curd, dal or a whey shake."
    }
}

// ---------------------------------------------------------------- suggestions for the log sheet
enum FoodSuggest {
    struct Pick: Identifiable, Hashable { var id: String; var food: FoodItem; var grams: Double; var label: String; var times: Int }
    /// What you usually eat at this meal (last 60 days), most frequent first, then recent.
    static func forMeal(_ d: AppData, meal: String, day: String, limit: Int = 12) -> [Pick] {
        let since = Dates.addDays(day, -60)
        var count: [String: (FoodLog, Int)] = [:]
        for l in d.food.logs where l.day >= since && l.foodId != nil {
            let k = "\(l.foodId!)|\(l.label)"
            let w = Meals.normal(l.meal) == meal ? 3 : 1
            count[k] = (l, (count[k]?.1 ?? 0) + w)
        }
        return count.values.sorted { $0.1 > $1.1 }.compactMap { (l, n) -> Pick? in
            guard let f = FoodDB.item(l.foodId!, d) else { return nil }
            return Pick(id: "\(f.id)|\(l.label)", food: f, grams: l.grams ?? f.servings.first?.grams ?? 100, label: l.label, times: n)
        }.prefix(limit).map { $0 }
    }
    static func recent(_ d: AppData, limit: Int = 20) -> [FoodLog] {
        var seen = Set<String>()
        return d.food.logs.sorted { ($0.day, $0.id) > ($1.day, $1.id) }.filter { seen.insert($0.name + $0.label).inserted }.prefix(limit).map { $0 }
    }
}

// ---------------------------------------------------------------- "3 idli, 1 cup sambar, 2 boiled eggs"
struct ParsedFood: Identifiable, Hashable {
    var id = UUID()
    var query: String
    var qty: Double
    var unit: String?
    var grams: Double?                 // given directly (photo / Claude)
    var food: FoodItem?
    var alternatives: [FoodItem] = []

    /// grams for the chosen food: explicit grams, else unit/serving × quantity
    var resolvedGrams: Double {
        if let g = grams { return g }
        guard let f = food else { return 0 }
        if let u = unit {
            if u == "g" || u == "ml" { return qty }
            if u == "kg" || u == "l" { return qty * 1000 }
            if let s = f.servings.first(where: { $0.label.lowercased().contains(u) }) { return s.grams * qty }
            if let est = DescribeParser.unitGrams[u] { return est * qty }
        }
        if let s = f.servings.first { return s.grams * qty }
        return 100 * qty
    }
    var label: String {
        if grams != nil || unit == "g" || unit == "ml" { return "\(Int(resolvedGrams.rounded())) g" }
        let q = qty == qty.rounded() ? String(Int(qty)) : fmt(qty, 1)
        if let u = unit { return "\(q) \(u)" }
        if let s = food?.servings.first { return qty == 1 ? s.label : "\(q) × \(s.label)" }
        return "\(Int(resolvedGrams.rounded())) g"
    }
}

enum DescribeParser {
    static let numberWords: [String: Double] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
                                                "seven": 7, "eight": 8, "nine": 9, "ten": 10, "half": 0.5, "quarter": 0.25, "couple": 2]
    static let units: [String: String] = ["g": "g", "gm": "g", "gms": "g", "gram": "g", "grams": "g", "kg": "kg", "ml": "ml", "l": "l",
                                          "cup": "cup", "cups": "cup", "bowl": "bowl", "bowls": "bowl", "katori": "bowl", "tbsp": "tbsp",
                                          "tablespoon": "tbsp", "tablespoons": "tbsp", "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp",
                                          "piece": "piece", "pieces": "piece", "pc": "piece", "pcs": "piece", "slice": "slice", "slices": "slice",
                                          "plate": "plate", "plates": "plate", "glass": "glass", "glasses": "glass", "scoop": "scoop", "scoops": "scoop",
                                          "handful": "handful", "serving": "serving", "servings": "serving"]
    /// rough household weights when the food has no matching serving (estimates, shown as such)
    static let unitGrams: [String: Double] = ["cup": 240, "bowl": 150, "tbsp": 15, "tsp": 5, "glass": 250, "plate": 300,
                                              "scoop": 30, "handful": 30, "slice": 30, "piece": 50, "serving": 100]

    static func split(_ text: String) -> [ParsedFood] {
        let parts = text.lowercased()
            .replacingOccurrences(of: " and ", with: ",").replacingOccurrences(of: " with ", with: ",")
            .replacingOccurrences(of: "+", with: ",").replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "\n", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.map(parseOne)
    }

    static func parseOne(_ s: String) -> ParsedFood {
        var words = s.split(separator: " ").map(String.init)
        var qty = 1.0
        var unit: String?
        // "200g rice" / "2x dosa" / "1.5 cups"
        if let first = words.first {
            let m = first.range(of: #"^(\d+(?:[.,]\d+)?)([a-z]*)$"#, options: .regularExpression)
            if m != nil {
                let num = first.prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
                qty = Double(num) ?? 1
                let rest = String(first.dropFirst(first.prefix { $0.isNumber || $0 == "." || $0 == "," }.count))
                if let u = units[rest] { unit = u } else if rest == "x" { unit = nil }
                words.removeFirst()
            } else if let n = numberWords[first] {
                qty = n; words.removeFirst()
            }
        }
        if let u = words.first.flatMap({ units[$0] }) { unit = u; words.removeFirst(); if words.first == "of" { words.removeFirst() } }
        // trailing quantity: "sambar 1 cup", "rice 200g"
        if words.count >= 2, let u = units[words.last!], let n = Double(words[words.count - 2]) { qty = n; unit = u; words.removeLast(2) }
        else if let last = words.last, let r = last.range(of: #"^(\d+(?:\.\d+)?)(g|ml)$"#, options: .regularExpression), r.lowerBound == last.startIndex {
            qty = Double(last.dropLast(last.hasSuffix("ml") ? 2 : 1)) ?? qty; unit = last.hasSuffix("ml") ? "ml" : "g"; words.removeLast()
        }
        let name = words.joined(separator: " ")
        return ParsedFood(query: name.isEmpty ? s : name, qty: qty, unit: unit)
    }

    /// Pick the best food for each item: your own foods / recipes / frequent foods first, then the library.
    static func match(_ items: [ParsedFood], _ d: AppData, day: String) -> [ParsedFood] {
        var freq: [Int: Int] = [:]
        for l in d.food.logs.suffix(600) { if let f = l.foodId { freq[f, default: 0] += 1 } }
        return items.map { p in
            var p = p
            var hits = FoodDB.search(p.query, d, limit: 25)
            hits.sort { a, b in
                let fa = freq[a.id] ?? 0, fb = freq[b.id] ?? 0
                if fa != fb { return fa > fb }
                let oa = Nutrition.allowed(a, d, day: day), ob = Nutrition.allowed(b, d, day: day)
                if oa != ob { return oa }
                return false
            }
            p.food = hits.first
            p.alternatives = Array(hits.prefix(8))
            return p
        }
    }
}

// ---------------------------------------------------------------- Claude's reply for a meal photo
enum ClaudeFood {
    static func prompt(_ d: AppData, meal: String) -> String {
        let veg = Nutrition.isVegDay(d, Dates.today)
        let p = d.food.prefs
        let context = [p.cuisine.isEmpty ? nil : "I usually eat \(p.cuisine)", p.shopsIn.isEmpty ? nil : "I live in \(p.shopsIn)",
                       veg ? "today is a vegetarian day" : nil].compactMap { $0 }.joined(separator: "; ")
        return """
        Look at this photo of my \(Meals.label(meal).lowercased()). List every food you can see with your best estimate of the amount in grams. \
        \(context.isEmpty ? "" : context + ". ")\
        Use plain common names (e.g. "idli", "sambar", "coconut chutney", "curd rice"). Don't give nutrition numbers, my app has its own database.
        Reply with a short sentence, then this JSON code block (keep the key name exactly):
        ```json
        {"ironpal_food": [{"name": "idli", "grams": 120, "note": "3 pieces"}]}
        ```
        """
    }
    /// Find the JSON block in a pasted reply.
    static func parse(_ text: String) -> [ParsedFood]? {
        guard let r = text.range(of: "ironpal_food") else { return nil }
        guard let open = text[..<r.lowerBound].lastIndex(of: "{") else { return nil }
        var depth = 0
        var end: String.Index?
        var i = open
        while i < text.endIndex {
            if text[i] == "{" { depth += 1 } else if text[i] == "}" { depth -= 1; if depth == 0 { end = i; break } }
            i = text.index(after: i)
        }
        guard let e = end, let data = String(text[open...e]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["ironpal_food"] as? [[String: Any]] else { return nil }
        return list.compactMap { x in
            guard let name = x["name"] as? String else { return nil }
            let g = (x["grams"] as? Double) ?? (x["grams"] as? Int).map(Double.init)
            return ParsedFood(query: name, qty: 1, unit: nil, grams: g)
        }
    }
}

// ---------------------------------------------------------------- Open Food Facts (barcodes)
enum OpenFoodFacts {
    static let map: [String: (String, Double)] = [
        "proteins_100g": ("protein_g", 1), "carbohydrates_100g": ("carbs_g", 1), "fat_100g": ("fat_g", 1),
        "saturated-fat_100g": ("satfat_g", 1), "fiber_100g": ("fibre_g", 1), "sugars_100g": ("sugar_g", 1),
        "added-sugars_100g": ("added_sugar_g", 1), "sodium_100g": ("sodium_mg", 1000), "cholesterol_100g": ("cholesterol_mg", 1000),
        "calcium_100g": ("calcium_mg", 1000), "iron_100g": ("iron_mg", 1000), "potassium_100g": ("potassium_mg", 1000),
        "magnesium_100g": ("magnesium_mg", 1000), "zinc_100g": ("zinc_mg", 1000), "vitamin-c_100g": ("vit_c_mg", 1000),
        "vitamin-d_100g": ("vit_d_ug", 1_000_000), "vitamin-b12_100g": ("vit_b12_ug", 1_000_000), "vitamin-a_100g": ("vit_a_rae_ug", 1_000_000),
    ]

    /// Look a barcode up. Returns a ready-to-review food (not saved yet), or nil when OFF doesn't know it.
    static func lookup(_ code: String) async throws -> CustomFood? {
        var c = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json")!
        c.queryItems = [.init(name: "fields", value: "code,product_name,product_name_en,brands,quantity,serving_size,serving_quantity,nutriments,labels_tags")]
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        req.setValue("IronPal/1.0 (personal iOS app)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode == 404 { return nil }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["status"] as? Int) == 1, let p = obj["product"] as? [String: Any] else { return nil }
        let nm = p["nutriments"] as? [String: Any] ?? [:]
        func num(_ k: String) -> Double? {
            if let d = nm[k] as? Double { return d }
            if let i = nm[k] as? Int { return Double(i) }
            if let s = nm[k] as? String { return Double(s) }
            return nil
        }
        var vals: [String: Double] = [:]
        if let k = num("energy-kcal_100g") { vals["energy_kcal"] = k } else if let kj = num("energy-kj_100g") { vals["energy_kcal"] = kj / 4.184 }
        for (k, (code, factor)) in map { if let v = num(k) { vals[code] = v * factor } }
        if vals["sodium_mg"] == nil, let salt = num("salt_100g") { vals["sodium_mg"] = salt / 2.5 * 1000 }
        let name = ((p["product_name_en"] as? String) ?? (p["product_name"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        let brand = ((p["brands"] as? String) ?? "").split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let labels = (p["labels_tags"] as? [String]) ?? []
        var servings: [FoodItem.Serving] = []
        let sq = (p["serving_quantity"] as? Double) ?? (p["serving_quantity"] as? String).flatMap(Double.init) ?? (p["serving_quantity"] as? Int).map(Double.init)
        if let sq, sq > 0 { servings.append(.init(label: String(((p["serving_size"] as? String) ?? "1 serving").prefix(40)), grams: sq)) }
        return CustomFood(id: 0, name: name.isEmpty ? "Barcode \(code)" : String(name.prefix(120)), brand: String(brand.prefix(60)), barcode: code,
                          servings: servings, per100: vals.mapValues { ($0 * 100).rounded() / 100 }, src: "off",
                          diet: labels.contains("en:vegan") ? "vegan" : labels.contains("en:non-vegetarian") ? "non_veg" : "vegetarian",
                          notes: "Open Food Facts (ODbL) · openfoodfacts.org/product/\(code)")
    }
}

// ---------------------------------------------------------------- nutrition label (Vision text → values)
enum LabelParser {
    static let keys: [(String, [String])] = [
        ("energy_kcal", ["energy", "calorie", "kcal"]), ("protein_g", ["protein"]), ("satfat_g", ["saturated"]),
        ("fat_g", ["total fat", "fat"]), ("cholesterol_mg", ["cholesterol"]), ("sugar_g", ["sugar"]),
        ("fibre_g", ["dietary fibre", "dietary fiber", "fibre", "fiber"]), ("carbs_g", ["carbohydrate", "carbs"]),
        ("sodium_mg", ["sodium"]), ("calcium_mg", ["calcium"]), ("iron_mg", ["iron"]), ("potassium_mg", ["potassium"]),
    ]
    struct Result { var per100: [String: Double]; var servingG: Double?; var basis: String }

    /// `rows`: text lines already grouped left→right, top→bottom.
    static func parse(_ rows: [String]) -> Result {
        var servingG: Double?
        var col100: Int?
        for r in rows.map({ $0.lowercased() }) {
            if r.contains("serving size") || r.contains("per serving") && r.contains("g") {
                if let m = r.range(of: #"(\d+(?:[.,]\d+)?)\s*(g|ml)"#, options: .regularExpression) {
                    servingG = Double(r[m].filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: "."))
                }
            }
            if r.contains("100") && (r.contains("per") || r.contains("/")) {
                let heads = r.components(separatedBy: CharacterSet(charactersIn: "|\t")).count
                _ = heads
                // which column holds "per 100 g": count numbers columns before "100"
                if let i = r.range(of: "100") {
                    col100 = r[..<i.lowerBound].contains("serving") ? 1 : 0
                }
            }
        }
        var vals: [String: Double] = [:]
        var basis = "per 100 g"
        for raw in rows {
            let r = raw.lowercased()
            guard let key = keys.first(where: { k in k.1.contains { r.contains($0) } })?.0, vals[key] == nil else { continue }
            if key == "fat_g" && (r.contains("saturated") || r.contains("trans")) { continue }
            if key == "sugar_g" && r.contains("added") { continue }
            // numbers with units on the line
            let re = try! NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)\s*(kcal|kj|mg|mcg|µg|g)?"#)
            let ns = r as NSString
            var nums: [(Double, String)] = []
            for m in re.matches(in: r, range: NSRange(location: 0, length: ns.length)) {
                let v = Double(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: ".")) ?? 0
                let u = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
                nums.append((v, u))
            }
            if key == "energy_kcal" {
                if let k = nums.filter({ $0.1 == "kcal" }).map(\.0).dropFirst((col100 ?? 0) > 0 ? 1 : 0).first ?? nums.filter({ $0.1 == "kcal" }).first?.0 {
                    vals[key] = k
                } else if let kj = nums.filter({ $0.1 == "kj" }).first?.0 {
                    vals[key] = kj / 4.184
                } else if let v = pick(nums.map(\.0), col100) { vals[key] = v }
                continue
            }
            guard var v = pick(nums.map(\.0), col100) else { continue }
            let u = nums.first?.1 ?? ""
            if key.hasSuffix("_mg") && u == "g" { v *= 1000 }
            if key.hasSuffix("_g") && u == "mg" { v /= 1000 }
            vals[key] = v
        }
        if col100 == nil, let s = servingG, s > 0, !vals.isEmpty, rows.joined().lowercased().contains("per serving") {
            vals = vals.mapValues { $0 * 100 / s }
            basis = "per serving (\(fmt(s)) g), converted to per 100 g"
        }
        return Result(per100: vals.mapValues { ($0 * 100).rounded() / 100 }, servingG: servingG, basis: basis)
    }
    private static func pick(_ nums: [Double], _ col: Int?) -> Double? {
        guard !nums.isEmpty else { return nil }
        if let c = col, c < nums.count { return nums[c] }
        return nums.count >= 2 ? nums[1] : nums[0]
    }
}
