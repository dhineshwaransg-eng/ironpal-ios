import Foundation

/// Screenshot mode for CI (no Mac here, so the simulator screenshots are how screens get reviewed).
/// Launch arguments: `-demo` (sample data, nothing saved), `-shot <route>` (open a screen), `-theme <id>`.
enum Shots {
    static let args = ProcessInfo.processInfo.arguments
    static var isDemo: Bool { args.contains("-demo") }
    static var route: String? { value("-shot") }
    static var theme: String? { value("-theme") }

    private static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Route → tab index. Sub-routes ("food.add") are read by the screen itself through `Shots.route`.
    static func tab(for route: String) -> Int {
        switch route.split(separator: ".").first.map(String.init) ?? route {
        case "routines": return 1
        case "progress": return 2
        case "exercises": return 3
        case "food": return 4
        default: return 0
        }
    }
    static func wants(_ r: String) -> Bool { route == r }

    static let sampleClaudeReply = """
    Here are three high-protein vegetarian dinners for your pressure cooker.
    ```json
    {"ironpal": {"recipes": [
      {"name": "Soya chunk kurma", "servings": 3, "ingredients": [{"name": "soya chunks", "grams": 100}, {"name": "onion", "grams": 120}, {"name": "tomato", "grams": 150}, {"name": "coconut, grated", "grams": 40}, {"name": "salt", "grams": 5}, {"name": "groundnut oil", "grams": 12}], "steps": ["Soak soya 15 min, squeeze", "Grind coconut with spices", "Pressure cook everything 2 whistles"]},
      {"name": "Paneer bhurji with peas", "servings": 2, "ingredients": [{"name": "paneer", "grams": 200}, {"name": "green peas", "grams": 100}, {"name": "onion", "grams": 80}, {"name": "salt", "grams": 3}, {"name": "ghee", "grams": 8}], "steps": ["Crumble paneer", "Saute onion, peas, add paneer"]}
    ],
    "plan": [{"date": "\(Dates.addDays(Dates.today, 1))", "meal": "dinner", "recipe": "Soya chunk kurma", "servings": 1},
             {"date": "\(Dates.addDays(Dates.today, 2))", "meal": "dinner", "recipe": "Paneer bhurji with peas", "servings": 1}],
    "grocery": [{"name": "soya chunks", "grams": 500, "shop": "Indian grocery"}, {"name": "paneer", "grams": 400, "shop": "Supermarket"}, {"name": "curry leaves", "shop": "Wet market"}]
    }}
    ```
    """
}

/// Believable sample data built from the bundled library and food database (ids always valid).
enum DemoData {
    static func make() -> AppData {
        var d = AppData.fresh()
        let today = Dates.today
        d.profile = Profile(name: "Sam", sex: "male", birthDate: "1990-06-15", heightCm: 175, weightKg: 74,
                            goal: "build_muscle", level: "intermediate", place: "home", daysPerWeek: 5, sessionMinutes: 50,
                            focusAreas: ["chest", "abs"], injuries: [], activityLevel: "moderate", notes: [])
        d.settings.theme = Shots.theme ?? "violet"
        d.equipment.active = "Home"
        d.equipment.profiles["Home"] = EqProfile(items: ["mat", "bodyweight", "dumbbell", "flat_bench", "incline_bench", "pull_up_bar", "kettlebell"],
                                                  dumbbell: DumbbellSpec(type: "fixed", pairsKg: [5, 7.5, 10, 12.5, 15, 20], minKg: nil, maxKg: nil, stepKg: nil),
                                                  kettlebellKg: [12, 16], barbellMaxKg: nil, notes: "Home")

        // routine: push / pull / legs from real library moves
        let lib = Library.shared.all.filter { !$0.images.isEmpty }
        func ex(_ names: [String]) -> LibExercise? {
            for n in names {
                if let e = lib.first(where: { $0.name.lowercased() == n.lowercased() }) { return e }
            }
            for n in names {
                if let e = lib.first(where: { $0.name.lowercased().contains(n.lowercased()) }) { return e }
            }
            return nil
        }
        let plan: [(String, [([String], Int, Int, Int, Double?)])] = [
            ("Push", [(["Dumbbell Bench Press", "Dumbbell Bench Press with Neutral Grip"], 4, 8, 12, 17.5), (["Push-Up"], 3, 10, 15, nil),
                      (["Seated Dumbbell Press", "Single-arm dumbbell shoulder press"], 3, 8, 12, 12.5), (["Side Lateral Raise"], 3, 12, 15, 5),
                      (["Dumbbell Triceps Extension"], 3, 10, 12, 7.5)]),
            ("Pull", [(["Pullups"], 4, 5, 8, nil), (["Bent Over Dumbbell Rows (Single Arm)"], 4, 8, 12, 20),
                      (["Reverse Fly Standing", "Incline Bench Reverse Fly"], 3, 12, 15, 5), (["Biceps Curls With Dumbbell", "Dumbbell Alternate Bicep Curl"], 3, 10, 12, 10)]),
            ("Legs", [(["Goblet Squat"], 4, 8, 12, 16), (["Romanian Deadlift"], 3, 8, 12, 20),
                      (["Bulgarian Split Squat (Custom)", "Dumbbell Lunges"], 3, 8, 10, 10), (["Standing Calf Raises"], 3, 15, 20, nil),
                      (["Plank"], 3, 30, 60, nil)]),
        ]
        var days: [RoutineDay] = []
        var pid = 1
        for (i, (name, items)) in plan.enumerated() {
            var exs: [PlannedExercise] = []
            for (names, sets, lo, hi, kg) in items {
                guard let e = ex(names) else { continue }
                exs.append(PlannedExercise(id: pid, exerciseId: e.id, name: e.name, comment: "", sets: sets, repMin: lo, repMax: hi,
                                           weightKg: kg, restSeconds: 90, rir: 2, supersetGroup: nil))
                pid += 1
            }
            days.append(RoutineDay(id: i + 1, order: i, name: name, description: "", isRest: false, exercises: exs))
        }
        d.routines = [Routine(id: 1, name: "Push Pull Legs · Home", description: "Dumbbells + bar", start: Dates.addDays(today, -42), end: nil, days: days)]
        d.activeRoutineId = 1

        // 6 weeks of training, 4–5 sessions a week, slow progression
        var workouts: [Workout] = []
        var cycle = 0
        for back in stride(from: 41, through: 1, by: -1) {
            let day = Dates.addDays(today, -back)
            let wd = Dates.weekdayKey(day)
            guard ["mon", "tue", "thu", "fri", "sat"].contains(wd), !(back % 9 == 0) else { continue }
            let rd = days[cycle % days.count]; cycle += 1
            let progress = Double(41 - back) / 41
            guard let start = Dates.day(day)?.addingTimeInterval(7 * 3600 + Double(back % 3) * 1800) else { continue }
            var t = start
            var sets: [LoggedSet] = []
            for pe in rd.exercises {
                for s in 0..<pe.sets {
                    t = t.addingTimeInterval(110)
                    let timed = Library.shared[pe.exerciseId]?.isTimed ?? false
                    let reps = Double(pe.repMax - (s > 1 ? 2 : 0) - (progress < 0.5 ? 1 : 0))
                    let kg = pe.weightKg.map { $0 * (0.85 + 0.15 * progress) }.map { ($0 / 2.5).rounded() * 2.5 }
                    sets.append(LoggedSet(id: newId(), exerciseId: pe.exerciseId, name: pe.name, at: Dates.iso(t),
                                          reps: timed ? nil : reps, seconds: timed ? Double(30 + Int(progress * 30)) : nil, metres: nil,
                                          weightKg: kg, rir: 2))
                }
            }
            workouts.append(Workout(id: newId(), routineId: 1, dayId: rd.id, title: rd.name, start: Dates.iso(start),
                                    end: Dates.iso(t.addingTimeInterval(300)), notes: "", impression: 3, kcal: nil, sets: sets))
        }
        d.workouts = workouts

        // weight + waist trend
        d.weights = (0..<42).compactMap { back -> WeightEntry? in
            guard back % 2 == 0 else { return nil }
            let kg = 73.0 + Double(42 - back) * 0.025 + sin(Double(back)) * 0.3
            return WeightEntry(date: Dates.addDays(today, -back), kg: (kg * 10).rounded() / 10)
        }.reversed()
        d.measurements = [
            BodyMeasurement(id: "waist", name: "Waist", unit: "cm", entries: stride(from: 42, through: 0, by: -7).map {
                MeasureEntry(date: Dates.addDays(today, -$0), value: 84 + Double(42 - $0) * 0.01, notes: "") }),
            BodyMeasurement(id: "hips", name: "Hips", unit: "cm", entries: stride(from: 42, through: 0, by: -7).map {
                MeasureEntry(date: Dates.addDays(today, -$0), value: 96, notes: "") }),
        ]

        // food: a South Indian week
        let menu: [(String, String, Double)] = [
            ("breakfast", "idli", 160), ("breakfast", "sambar", 150), ("breakfast", "coconut chutney", 40),
            ("lunch", "rice cooked", 200), ("lunch", "dal tadka", 180), ("lunch", "yogurt plain", 150),
            ("snack", "banana ripe robusta", 120), ("snack", "whey protein", 30),
            ("dinner", "chapati", 120), ("dinner", "dal", 200), ("dinner", "paneer", 80),
        ]
        var fid = 1
        for back in 0..<7 {
            let day = Dates.addDays(today, -back)
            for (meal, q, g) in menu {
                if back == 0 && meal == "dinner" { continue }
                guard let f = FoodLibrary.shared.search(q, limit: 1).first else { continue }
                d.food.logs.append(FoodLog(id: fid, day: day, meal: meal, foodId: f.id, name: f.name, grams: g, label: "\(Int(g)) g",
                                           values: FoodLibrary.shared.values(f, grams: g)))
                fid += 1
            }
            d.food.water.append(WaterLog(day: day, ml: back == 0 ? 1250 : 2500))
        }
        d.food.prefs = FoodPrefs(vegDays: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"], eggsOnVegDays: false, targetWeightKg: 76, mode: "lean_bulk", overrides: [:])

        // recipes + a meal plan + grocery basics
        func food(_ q: String) -> FoodItem? { FoodLibrary.shared.search(q, limit: 1).first }
        func ing(_ q: String, _ g: Double) -> Ingredient? { IngredientMatcher.rank(q, d, freq: [:]).first.map { Ingredient(foodId: $0.id, grams: g, label: q) } }
        d.food.recipes = [
            Recipe(id: 1, name: "Mixed dal drumstick sambar", servings: 4, cookedWeightG: nil, steps: ["Pressure cook dal 3 whistles", "Boil drumstick with tamarind", "Mix, temper"], notes: "", hidden: false,
                   ingredients: [ing("toor dal", 150), ing("drumstick", 120), ing("tamarind", 15), ing("onion", 80), ing("tomato", 100), ing("salt", 6), ing("oil", 10)].compactMap { $0 }),
            Recipe(id: 2, name: "Paneer pattani masala", servings: 2, cookedWeightG: nil, steps: [], notes: "", hidden: false,
                   ingredients: [ing("paneer", 200), ing("peas green", 100), ing("onion", 100), ing("tomato", 120), ing("oil", 12), ing("salt", 4)].compactMap { $0 }),
        ]
        let ws = Dates.weekStart(today)
        for i in 0..<7 {
            let day = Dates.addDays(ws, i)
            d.food.plan.append(PlanItem(day: day, meal: "lunch", kind: "recipe", refId: i % 2 == 0 ? 1 : 2, name: i % 2 == 0 ? "Mixed dal drumstick sambar" : "Paneer pattani masala", servings: 1))
            if let idli = food("idli") { d.food.plan.append(PlanItem(day: day, meal: "breakfast", kind: "food", refId: idli.id, name: idli.name, grams: 160)) }
        }
        d.food.pantry = [PantryItem(name: "Salt"), PantryItem(name: "Tamarind")]
        d.food.habits = [Habit(id: 1, name: "Sleep", unit: "h", target: nil, active: true), Habit(id: 2, name: "Creatine", unit: "", target: nil, active: true),
                         Habit(id: 3, name: "Whey protein", unit: "", target: nil, active: true), Habit(id: 4, name: "Fruit", unit: "servings", target: nil, active: true)]
        d.food.habitLogs = [HabitLog(habitId: 1, day: today, value: 7), HabitLog(habitId: 2, day: today, value: 1), HabitLog(habitId: 4, day: today, value: 1)]
        d.food.fastingOn = true

        // Apple Health: 6 weeks of believable numbers
        d.health = (0..<42).map { back -> HealthDay in
            let day = Dates.addDays(today, -back)
            let x = Double(back)
            var h = HealthDay(day: day, steps: (8200 + 2200 * sin(x * 1.3)).rounded(), activeKcal: (520 + 140 * sin(x * 0.9)).rounded(),
                              exerciseMin: (38 + 14 * sin(x)).rounded(), restingHR: (59 + 2.5 * sin(x * 0.5)).rounded(), hrv: (58 + 9 * cos(x * 0.7)).rounded(),
                              sleepH: ((6.9 + 0.8 * sin(x * 1.7)) * 10).rounded() / 10, vo2max: 46.5, weightKg: nil, workouts: nil, source: "healthkit")
            if back % 7 == 3 { h.workouts = [HealthWorkout(type: "Run", minutes: 32, kcal: 330, start: Dates.iso(Dates.day(day)!.addingTimeInterval(6.5 * 3600)))] }
            return h
        }.reversed()
        return d
    }
}
