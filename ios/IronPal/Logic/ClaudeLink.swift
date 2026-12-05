import Foundation
import UIKit
import UniformTypeIdentifiers

// IronPal ↔ Claude. No API key, no server: requests go to the Claude iPhone app (your Claude plan), either
//  • automatically through a 3-step Shortcut ("IronPal Claude": Get Clipboard → Ask Claude → Send Claude Reply to IronPal), or
//  • by hand: share sheet to Claude, copy the reply, paste it back.
// Claude only writes names, amounts and steps. Every nutrient number comes from IronPal's food database.

enum ClaudeTask: String, CaseIterable, Identifiable, Codable {
    case recipes, proteinGap, groceries, weekPlan, training, question
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recipes: return "New recipes to cook"
        case .proteinGap: return "Close today's protein gap"
        case .groceries: return "Grocery list for my plan"
        case .weekPlan: return "Plan my week of meals"
        case .training: return "Change my training routine"
        case .question: return "Ask anything"
        }
    }
    var icon: String {
        switch self {
        case .recipes: return "frying.pan"
        case .proteinGap: return "bolt.heart"
        case .groceries: return "cart"
        case .weekPlan: return "calendar"
        case .training: return "dumbbell"
        case .question: return "bubble.left.and.text.bubble.right"
        }
    }
    var blurb: String {
        switch self {
        case .recipes: return "Recipes for your kitchen and targets. They're saved as your recipes, with the shopping added to the grocery list."
        case .proteinGap: return "One or two dishes for what's left today."
        case .groceries: return "Claude checks this week's plan and pantry and fills the grocery list."
        case .weekPlan: return "A week of lunches and dinners from your recipes (and new ones), placed into the meal plan."
        case .training: return "Claude adjusts your routine; you review it before it's saved."
        case .question: return "Your question with a summary of your training and food."
        }
    }
    var placeholder: String {
        switch self {
        case .recipes: return "e.g. 3 high-protein dinners, under 40 min, use paneer and soya"
        case .proteinGap: return "e.g. something light, no cooking"
        case .groceries: return "e.g. I shop at Mustafa on Sunday"
        case .weekPlan: return "e.g. batch-cook on Sunday, simple weekday breakfasts"
        case .training: return "e.g. only 30 minutes on weekdays"
        case .question: return "Ask anything about your training or food"
        }
    }
}

/// Kitchen kit you can tick in Food → Targets, so Claude only suggests what you can cook.
enum Kitchen {
    static let all = ["Stove", "Pressure cooker", "Rice cooker", "Mixer-grinder", "Blender", "Oven", "Air fryer", "Microwave", "Fridge", "Freezer"]
    static let notableIfMissing: Set<String> = ["Oven", "Air fryer", "Microwave", "Pressure cooker", "Blender"]
}

enum ClaudeLink {
    static let shortcutName = "IronPal Claude"

    // ------------------------------------------------------------ prompts
    static func prompt(_ task: ClaudeTask, details: String, store: AppStore) -> String {
        var p: [String] = []
        switch task {
        case .training:
            p.append(CoachContext.summary(store))
            if !details.isEmpty { p.append("\nWhat I want: \(details)") }
            return p.joined(separator: "\n")
        case .question:
            p.append(CoachContext.summary(store))
            p.append(foodContext(store))
            p.append(format(recipes: true, plan: true, grocery: true))
            p.append("\nMy question: \(details)")
            return p.joined(separator: "\n")
        default: break
        }
        p.append("You are my home-cooking nutrition coach. My data from my IronPal app (\(Dates.today)):")
        p.append(foodContext(store))
        switch task {
        case .recipes:
            p.append("\nTask: suggest 3 recipes I can cook this week that fit my targets and kitchen. Prefer high protein. Reuse my pantry items.")
        case .proteinGap:
            let fd = FoodDay.make(store.data, Dates.today), t = Targets.make(store, day: Dates.today)
            p.append("\nTask: I still need about \(Int(max(0, t.protein - (fd.totals["protein_g"] ?? 0)))) g protein and \(Int(max(0, t.kcal - (fd.totals["energy_kcal"] ?? 0)))) kcal today. Suggest 1–2 quick dishes or snacks that cover it, as recipes.")
        case .groceries:
            p.append("\nTask: write my grocery list for this week's plan (below). Recipes already in IronPal expand automatically, so add only what's missing: staples, extras for new dishes, fruit/veg. Leave out what's in my pantry.")
        case .weekPlan:
            p.append("\nTask: plan lunch and dinner for the next 7 days (start \(Dates.today)). Use my recipes by their exact names where they fit; add up to 3 new recipes if needed. Batch-cook friendly. Add the grocery items the new recipes need.")
        default: break
        }
        if !details.isEmpty { p.append("Also: \(details)") }
        p.append(format(recipes: true, plan: task == .weekPlan || task == .recipes, grocery: true))
        return p.joined(separator: "\n")
    }

    /// Diet, kitchen, targets, what I eat, recipes, pantry, plan.
    static func foodContext(_ store: AppStore) -> String {
        let d = store.data
        var o: [String] = []
        let vegDays = d.food.prefs.vegDays
        let diet = vegDays.count == 7 ? "vegetarian every day\(d.food.prefs.eggsOnVegDays ? " (eggs ok)" : ", NO eggs")"
            : vegDays.isEmpty ? "non-vegetarian" : "vegetarian on \(vegDays.joined(separator: ", "))\(d.food.prefs.eggsOnVegDays ? " (eggs ok)" : " (no eggs those days)")"
        let pr = d.food.prefs
        var dietLine = "- Diet: \(diet)."
        if !pr.cuisine.isEmpty { dietLine += " Cooking: \(pr.cuisine)." }
        if !pr.shopsIn.isEmpty { dietLine += " Groceries from: \(pr.shopsIn)." }
        o.append(dietLine)
        if !pr.kitchen.isEmpty {
            let missing = Kitchen.all.filter { !pr.kitchen.contains($0) && Kitchen.notableIfMissing.contains($0) }
            o.append("- Kitchen: \(pr.kitchen.joined(separator: ", "))." + (missing.isEmpty ? "" : " I do NOT have: \(missing.joined(separator: ", "))."))
        }
        let t = Targets.make(store, day: Dates.today)
        o.append("- Daily targets: \(Int(t.kcal)) kcal, \(Int(t.protein)) g protein, fibre ≥ \(Int(t.mins["fibre_g"] ?? 26)) g, sodium ≤ \(Int(t.limits["sodium_mg"] ?? 2000)) mg. Goal: \(Targets.mode(d).label) (waist guard: keep the surplus small).")
        let days = (1...7).map { Dates.addDays(Dates.today, -$0) }
        let logged = days.map { FoodDay.make(d, $0) }.filter { $0.count > 0 }
        if !logged.isEmpty {
            let k = logged.reduce(0) { $0 + ($1.totals["energy_kcal"] ?? 0) } / Double(logged.count)
            let pr = logged.reduce(0) { $0 + ($1.totals["protein_g"] ?? 0) } / Double(logged.count)
            o.append("- Last 7 days (\(logged.count) logged): \(Int(k)) kcal and \(Int(pr)) g protein a day on average.")
        }
        var freq: [String: Int] = [:]
        for l in d.food.logs.suffix(300) { freq[l.name, default: 0] += 1 }
        let usual = freq.sorted { $0.value > $1.value }.prefix(12).map { FoodLibrary.clean($0.key) }
        if !usual.isEmpty { o.append("- I often eat: \(usual.joined(separator: "; ")).") }
        let recipes = d.food.recipes.filter { !$0.hidden }.map(\.name)
        if !recipes.isEmpty { o.append("- My recipes in IronPal: \(recipes.joined(separator: "; ")).") }
        let pantry = d.food.pantry.filter(\.have).map(\.name)
        if !pantry.isEmpty { o.append("- Pantry (already have): \(pantry.joined(separator: ", ")).") }
        let ws = Dates.today, we = Dates.addDays(ws, 6)
        let plan = d.food.plan.filter { $0.day >= ws && $0.day <= we }.sorted { ($0.day, $0.meal) < ($1.day, $1.meal) }
        if !plan.isEmpty {
            o.append("- Meal plan next 7 days: " + plan.map { "\(Dates.pretty($0.day, style: "EEE d")) \(Meals.label($0.meal).lowercased()): \($0.name)" }.joined(separator: "; ") + ".")
        }
        if !d.food.groceryExtra.isEmpty { o.append("- Already on my grocery list: \(d.food.groceryExtra.map(\.name).joined(separator: ", ")).") }
        return o.joined(separator: "\n")
    }

    static func format(recipes: Bool, plan: Bool, grocery: Bool) -> String {
        var keys: [String] = []
        if recipes { keys.append(#""recipes": [{"name": "Soya chunk kurma", "servings": 3, "ingredients": [{"name": "soya chunks, dry", "grams": 100}, {"name": "onion", "grams": 120}, {"name": "salt", "grams": 5}, {"name": "groundnut oil", "grams": 10}], "steps": ["Soak soya 15 min", "…"]}]"#) }
        if plan { keys.append(#""plan": [{"date": "2026-12-08", "meal": "lunch", "recipe": "Soya chunk kurma", "servings": 1}]"#) }
        if grocery { keys.append(#""grocery": [{"name": "soya chunks", "grams": 500, "shop": "Indian grocery"}]"#) }
        return """

        Reply with a short friendly answer, then ONE JSON code block in exactly this shape (leave out keys you don't need):
        ```json
        {"ironpal": {\(keys.joined(separator: ", "))}}
        ```
        Rules for the JSON: ingredient grams are RAW weights for the whole recipe; include salt and oil so sodium and fat are real; \
        use plain common ingredient names; do NOT write any nutrition numbers (IronPal calculates them); meal is breakfast, lunch, snack or dinner; \
        shop is Supermarket, Wet market or Indian grocery.
        """
    }

    // ------------------------------------------------------------ automatic route: run the Shortcut
    /// Puts the request on the clipboard and runs the "IronPal Claude" shortcut through x-callback-url:
    /// Shortcuts comes back to ironpal://claude-done (or claude-error with the real error message). Returns false if Shortcuts can't be opened.
    /// Requests contain your personal data: keep them on this phone (no Universal Clipboard) and clear them after 10 minutes.
    static func copyPrivately(_ text: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
    }

    @MainActor
    static func runShortcut(prompt: String) async -> Bool {
        copyPrivately(prompt)
        let name = shortcutName.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? shortcutName
        let back = "x-success=ironpal://claude-done&x-error=ironpal://claude-error&x-cancel=ironpal://claude-cancel"
        guard let url = URL(string: "shortcuts://x-callback-url/run-shortcut?name=\(name)&\(back)") else { return false }
        AppStore.shared.awaitingClaude = true
        return await UIApplication.shared.open(url)
    }

    // ------------------------------------------------------------ pending reply (from the Shortcut action)
    static let pendingURL = AppStore.privateDir.appendingPathComponent("claude-reply.txt")
    static func savePending(_ text: String) { try? text.write(to: pendingURL, atomically: true, encoding: .utf8) }
    static func takePending() -> String? {
        guard let t = try? String(contentsOf: pendingURL, encoding: .utf8) else { return nil }
        try? FileManager.default.removeItem(at: pendingURL)
        return t.isEmpty ? nil : t
    }
}

// ---------------------------------------------------------------- reading Claude's reply
struct DraftRecipe: Identifiable {
    var id = UUID()
    var name: String
    var servings: Double
    var cookedWeightG: Double?
    var steps: [String]
    var items: [ParsedFood]
    var include = true
    /// as a Recipe (only matched ingredients)
    func recipe(id: Int) -> Recipe {
        Recipe(id: id, name: name, servings: max(1, servings), cookedWeightG: cookedWeightG, steps: steps, notes: "From Claude, \(Dates.today)", hidden: false,
               ingredients: items.compactMap { p in p.food.map { Ingredient(foodId: $0.id, grams: (p.resolvedGrams * 10).rounded() / 10, label: p.query) } })
    }
}
struct PlanDraft: Identifiable { var id = UUID(); var day: String; var meal: String; var recipe: String; var servings: Double; var include = true }
struct GroceryDraft: Identifiable { var id = UUID(); var name: String; var grams: Double?; var shop: String; var include = true }

struct ClaudeBundle {
    var recipes: [DraftRecipe] = []
    var plan: [PlanDraft] = []
    var grocery: [GroceryDraft] = []
    var routine: (Routine, [String])?
    var isEmpty: Bool { recipes.isEmpty && plan.isEmpty && grocery.isEmpty && routine == nil }
}

enum ClaudeImport {
    /// Finds {"ironpal": {...}} (and the older {"ironpal_routine": …}) in Claude's reply.
    static func parse(_ text: String, store: AppStore) -> ClaudeBundle? {
        var b = ClaudeBundle()
        if let obj = jsonObject(after: "\"ironpal\"", in: text), let root = obj["ironpal"] as? [String: Any] {
            let d = store.data
            for r in (root["recipes"] as? [[String: Any]]) ?? [] {
                guard let name = r["name"] as? String else { continue }
                let lines: [ParsedFood] = ((r["ingredients"] as? [[String: Any]]) ?? []).compactMap { i in
                    guard let n = i["name"] as? String else { return nil }
                    return ParsedFood(query: n, qty: 1, unit: nil, grams: num(i["grams"]))
                }
                b.recipes.append(DraftRecipe(name: name, servings: num(r["servings"]) ?? 2, cookedWeightG: num(r["cooked_weight_g"]),
                                             steps: (r["steps"] as? [String]) ?? [], items: matchIngredients(lines, d)))
            }
            for x in (root["plan"] as? [[String: Any]]) ?? [] {
                guard let rec = x["recipe"] as? String else { continue }
                let day = (x["date"] as? String).flatMap { Dates.day($0) != nil ? $0 : nil } ?? Dates.today
                b.plan.append(PlanDraft(day: day, meal: Meals.normal(((x["meal"] as? String) ?? "lunch").lowercased()), recipe: rec, servings: num(x["servings"]) ?? 1))
            }
            for g in (root["grocery"] as? [[String: Any]]) ?? [] {
                guard let n = g["name"] as? String else { continue }
                let shop = (g["shop"] as? String).flatMap { ["Supermarket", "Wet market", "Indian grocery"].contains($0) ? $0 : nil } ?? "Supermarket"
                b.grocery.append(GroceryDraft(name: n, grams: num(g["grams"]), shop: shop))
            }
            if let r = root["routine"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: ["ironpal_routine": r]),
               let s = String(data: data, encoding: .utf8) {
                b.routine = CoachContext.routine(from: s, store: store)
            }
        }
        if b.routine == nil, let r = CoachContext.routine(from: text, store: store) { b.routine = r }
        return b.isEmpty ? nil : b
    }

    /// Recipe ingredients → foods. Raw ingredients first (recipes use raw weights), exact words, veg-safe, then what you use often.
    static func matchIngredients(_ items: [ParsedFood], _ d: AppData) -> [ParsedFood] {
        var freq: [Int: Int] = [:]
        for l in d.food.logs.suffix(600) { if let f = l.foodId { freq[f, default: 0] += 1 } }
        for r in d.food.recipes { for i in r.ingredients { freq[i.foodId, default: 0] += 2 } }
        return items.map { p in
            var p = p
            let ranked = IngredientMatcher.rank(p.query, d, freq: freq)
            p.food = ranked.first
            p.alternatives = Array(ranked.prefix(8))
            return p
        }
    }

    private static func num(_ x: Any?) -> Double? { (x as? Double) ?? (x as? Int).map(Double.init) ?? (x as? String).flatMap(Double.init) }

    private static func jsonObject(after key: String, in text: String) -> [String: Any]? {
        guard let r = text.range(of: key), let open = text[..<r.lowerBound].lastIndex(of: "{") else { return nil }
        var depth = 0, inString = false, escape = false
        var i = open
        while i < text.endIndex {
            let c = text[i]
            if inString {
                if escape { escape = false } else if c == "\\" { escape = true } else if c == "\"" { inString = false }
            } else if c == "\"" { inString = true }
            else if c == "{" { depth += 1 }
            else if c == "}" { depth -= 1; if depth == 0 { break } }
            i = text.index(after: i)
        }
        guard i < text.endIndex, let data = String(text[open...i]).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Save what was ticked, as one undoable change.
    static func save(_ b: ClaudeBundle, store: AppStore) -> String {
        var counts = (0, 0, 0)
        store.change("Saved from Claude") { d in
            var nameToId: [String: Int] = Dictionary(d.food.recipes.filter { !$0.hidden }.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a })
            for r in b.recipes where r.include {
                let id = FoodDB.nextRecipeId(d)
                d.food.recipes.append(r.recipe(id: id))
                nameToId[r.name.lowercased()] = id
                counts.0 += 1
            }
            for p in b.plan where p.include {
                guard let rid = nameToId[p.recipe.lowercased()] else { continue }
                d.food.plan.append(PlanItem(day: p.day, meal: p.meal, kind: "recipe", refId: rid, name: p.recipe, servings: p.servings))
                counts.1 += 1
            }
            for g in b.grocery where g.include {
                if d.food.groceryExtra.contains(where: { $0.name.lowercased() == g.name.lowercased() }) { continue }
                d.food.groceryExtra.append(GroceryExtra(name: g.name, grams: g.grams, shop: g.shop, source: "claude"))
                counts.2 += 1
            }
        }
        var parts: [String] = []
        if counts.0 > 0 { parts.append("\(counts.0) recipe\(counts.0 == 1 ? "" : "s")") }
        if counts.1 > 0 { parts.append("\(counts.1) planned meal\(counts.1 == 1 ? "" : "s")") }
        if counts.2 > 0 { parts.append("\(counts.2) grocery item\(counts.2 == 1 ? "" : "s")") }
        return parts.isEmpty ? "Nothing selected" : "Added " + parts.joined(separator: ", ")
    }
}

/// Finds the raw ingredient a recipe means ("onion" → Onion, big; not "Onion omelette").
enum IngredientMatcher {
    static let prep: Set<String> = ["grated", "chopped", "sliced", "diced", "minced", "fresh", "finely", "roughly", "crushed", "peeled",
                                    "large", "small", "medium", "big", "whole", "split", "soaked", "boiled", "cooked", "raw", "to", "taste", "optional", "of"]
    /// words that turn a food into something else unless you asked for them
    static let other: [String] = ["oil", "flour", "milk", "water", "powder", "juice", "cream", "chips", "snack", "snacks", "pudding", "sauce",
                                  "omelette", "curry", "fried", "with", "soup", "cake", "biscuit", "candy", "restaurant", "canned",
                                  "green", "flakes", "puffed", "leaves", "paper", "bran"]
    /// Indian kitchen names → the food database's names (IFCT / USDA)
    static let synonyms: [(String, String)] = [
        ("thuvaram paruppu", "red gram dal"), ("toor dal", "red gram dal"), ("tuvar dal", "red gram dal"), ("toovar dal", "red gram dal"),
        ("arhar dal", "red gram dal"), ("tur dal", "red gram dal"), ("masoor dal", "lentil dal"), ("pasi paruppu", "green gram dal"),
        ("moong dal", "green gram dal"), ("mung dal", "green gram dal"), ("kadalai paruppu", "bengal gram dal"), ("chana dal", "bengal gram dal"),
        ("urad dal", "black gram dal"), ("ulundu", "black gram dal"), ("rajma", "rajmah red"), ("thayir", "yogurt plain whole milk"),
        ("dahi", "yogurt plain whole milk"), ("curd", "yogurt plain whole milk"), ("soya chunks", "soy flour defatted"),
        ("soy chunks", "soy flour defatted"), ("meal maker", "soy flour defatted"), ("soya nuggets", "soy flour defatted"),
        ("grated coconut", "coconut kernel fresh"), ("coconut grated", "coconut kernel fresh"), ("fresh coconut", "coconut kernel fresh"),
        ("sooji", "wheat semolina"), ("suji", "wheat semolina"), ("rava", "wheat semolina"), ("atta", "wheat flour atta"),
        ("wheat flour", "wheat flour atta"), ("jeera", "cumin seeds"), ("hing", "asafoetida"), ("raw rice", "rice raw milled"),
        ("white rice", "rice raw milled"), ("ponni rice", "rice raw milled"), ("sona masoori", "rice raw milled"),
    ]
    static func canonical(_ query: String) -> String {
        let q = " " + words(query).joined(separator: " ") + " "
        if q == " rice " { return "rice raw milled" }
        for (k, v) in synonyms where q.contains(" \(k) ") { return v }
        return query
    }

    static func words(_ s: String) -> [String] { FoodLibrary.tokens(s) }

    static func rank(_ query: String, _ d: AppData, freq: [Int: Int]) -> [FoodItem] {
        let qAll = words(canonical(query))
        var q = qAll.filter { !prep.contains($0) }
        if q.isEmpty { q = qAll }
        // try the full name, then singular, then fewer words
        var tries: [[String]] = [q]
        if let last = q.last, last.count > 3, last.hasSuffix("s") { tries.append(Array(q.dropLast()) + [String(last.dropLast())]) }
        if q.count > 1 { tries.append(Array(q.dropLast())); tries.append([q[0]]) }
        let day = Dates.today
        for t in tries {
            let hits = FoodDB.search(t.joined(separator: " "), d, limit: 40).filter { $0.src != "recipe" }
            guard !hits.isEmpty else { continue }
            let scored = hits.map { f -> (FoodItem, Double) in
                let w = words(f.name).filter { !prep.contains($0) }
                var sc = 0.0
                if f.state == "raw" { sc += 6 } else if f.state == "as_sold" { sc += 2 }
                sc += Double(min(freq[f.id] ?? 0, 5))
                if let first = w.first, first == t[0] || first == t[0] + "s" { sc += 3 }
                sc += 2 * Double(t.filter { w.contains($0) }.count)
                sc -= 0.5 * Double(max(0, w.count - t.count))
                for o in other where w.contains(o) && !qAll.contains(o) { sc -= 5 }
                if !Nutrition.allowed(f, d, day: day) { sc -= 30 }
                if f.id >= FoodDB.customBase { sc += 2 }
                return (f, sc)
            }
            return scored.sorted { $0.1 > $1.1 }.map(\.0)
        }
        return []
    }
}
