import Foundation

// Everything IronPal keeps about you. Saved as one JSON file in the app's Documents folder
// (visible in the Files app → On My iPhone → IronPal) and imported from tools/make_ios_data.py output.

struct DumbbellSpec: Codable, Hashable {
    var type: String            // "fixed" | "adjustable"
    var pairsKg: [Double]?
    var minKg: Double?
    var maxKg: Double?
    var stepKg: Double?
}

struct EqProfile: Codable, Hashable {
    var items: [String]
    var dumbbell: DumbbellSpec?
    var kettlebellKg: [Double]
    var barbellMaxKg: Double?
    var notes: String
}

struct Equipment: Codable, Hashable {
    var active: String
    var profiles: [String: EqProfile]
    var current: EqProfile { profiles[active] ?? profiles.values.first ?? EqProfile(items: ["mat"], dumbbell: nil, kettlebellKg: [], barbellMaxKg: nil, notes: "") }
}

struct Profile: Codable, Hashable {
    var name: String
    var sex: String?
    var birthDate: String?
    var heightCm: Double?
    var weightKg: Double?
    var goal: String?
    var level: String?
    var place: String?
    var daysPerWeek: Int?
    var sessionMinutes: Int?
    var focusAreas: [String]
    var injuries: [String]
    var activityLevel: String?
    var notes: [String]
}

struct AppSettings: Codable, Hashable {
    var tempoVoice: Bool
    var voiceRate: Double
    var restBeep: Bool
    var vibrate: Bool
    var keepAwake: Bool
    var autoRestTimer: Bool
    var defaultRestSeconds: Int
    var supersetRestSeconds: Int
    var theme: String
    var soundMode: String       // "loud" (ignores silent switch, ducks music) | "mix" (plays over your music)
}

struct PlannedExercise: Codable, Hashable, Identifiable {
    var id: Int
    var exerciseId: Int
    var name: String
    var comment: String
    var sets: Int
    var repMin: Int
    var repMax: Int
    var weightKg: Double?
    var restSeconds: Int
    var rir: Double?
    var supersetGroup: String?
}

struct RoutineDay: Codable, Hashable, Identifiable {
    var id: Int
    var order: Int
    var name: String
    var description: String
    var isRest: Bool
    var exercises: [PlannedExercise]
}

struct Routine: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var description: String
    var start: String?
    var end: String?
    var days: [RoutineDay]
}

struct LoggedSet: Codable, Hashable, Identifiable {
    var id: String
    var exerciseId: Int
    var name: String
    var at: String
    var reps: Double?
    var seconds: Double?
    var metres: Double?
    var weightKg: Double?
    var rir: Double?
    var date: Date { Dates.parse(at) ?? .distantPast }
}

struct Workout: Codable, Hashable, Identifiable {
    var id: String
    var routineId: Int?
    var dayId: Int?
    var title: String
    var start: String
    var end: String?
    var notes: String
    var impression: Int?
    var kcal: Double?
    var sets: [LoggedSet]
    var startDate: Date { Dates.parse(start) ?? .distantPast }
    var endDate: Date? { end.flatMap(Dates.parse) }
    var minutes: Double? {
        guard let e = endDate, e > startDate else { return nil }
        return e.timeIntervalSince(startDate) / 60
    }
    var day: String { Dates.dayString(startDate) }
}

struct WeightEntry: Codable, Hashable { var date: String; var kg: Double }
struct MeasureEntry: Codable, Hashable { var date: String; var value: Double; var notes: String }
struct BodyMeasurement: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var unit: String
    var entries: [MeasureEntry]
}

struct CardioPlanState: Codable, Hashable { var started: String?; var active: Bool }

// ---------------------------------------------------------------- food
struct FoodLog: Codable, Hashable, Identifiable {
    var id: Int
    var day: String
    var meal: String
    var foodId: Int?
    var name: String
    var grams: Double?
    var label: String
    var values: [String: Double]
    var src: String? = nil          // quick | claude | describe | barcode | label …  (nil = database search)
    var time: String? = nil         // ISO time it was logged (orders the day's timeline)
}
/// A food you made yourself (typed in, scanned label, or a barcode from Open Food Facts). Values per 100 g.
struct CustomFood: Codable, Hashable, Identifiable {
    var id: Int                     // ≥ FoodDB.customBase
    var name: String
    var brand: String = ""
    var barcode: String? = nil
    var servings: [FoodItem.Serving] = []
    var per100: [String: Double] = [:]
    var src: String = "my_food"     // my_food | my_label | off
    var diet: String = "vegetarian" // vegan | vegetarian | egg | non_veg
    var notes: String = ""
    var created: String = Dates.iso(Date())
}
struct WaterLog: Codable, Hashable { var day: String; var ml: Double }
struct MealItem: Codable, Hashable { var foodId: Int?; var name: String; var grams: Double?; var label: String }
struct SavedMeal: Codable, Hashable, Identifiable { var id: Int; var name: String; var items: [MealItem] }
struct Ingredient: Codable, Hashable { var foodId: Int; var grams: Double; var label: String }
struct Recipe: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var servings: Double
    var cookedWeightG: Double?
    var steps: [String]
    var notes: String
    var hidden: Bool
    var ingredients: [Ingredient]
}
struct Habit: Codable, Hashable, Identifiable { var id: Int; var name: String; var unit: String; var target: Double?; var active: Bool }
struct HabitLog: Codable, Hashable { var habitId: Int; var day: String; var value: Double }
struct FoodPrefs: Codable, Hashable {
    var vegDays: [String]
    var eggsOnVegDays: Bool
    var targetWeightKg: Double?
    var mode: String                // lean_bulk | maintain | cut
    var overrides: [String: Double]
    // for Claude's recipes (your own words; empty = not mentioned)
    @Default<EmptyText> var cuisine: String = ""          // e.g. "South Indian home cooking"
    @Default<EmptyText> var shopsIn: String = ""          // e.g. "Singapore"
    @Default<Empty<String>> var kitchen: [String] = []    // appliances you have
}
struct FoodData: Codable, Hashable {
    var logs: [FoodLog]
    var water: [WaterLog]
    var savedMeals: [SavedMeal]
    var recipes: [Recipe]
    var habits: [Habit]
    var habitLogs: [HabitLog]
    var prefs: FoodPrefs
    @Default<Empty<CustomFood>> var customFoods: [CustomFood] = []
    @Default<Empty<PlanItem>> var plan: [PlanItem] = []              // meal plan (any day, any meal)
    @Default<Empty<PantryItem>> var pantry: [PantryItem] = []        // things I already have at home
    @Default<Empty<String>> var groceryDone: [String] = []           // ticked grocery lines (by name)
    @Default<Empty<FastLog>> var fasts: [FastLog] = []               // fasting timer history (+ the running one)
    @Default<Empty<CheckIn>> var checkIns: [CheckIn] = []            // weekly reviews
    @Default<False> var fastingOn: Bool = false                     // show the fasting card
    @Default<Empty<GroceryExtra>> var groceryExtra: [GroceryExtra] = []   // items added by hand or by Claude
}

struct ProgressPhoto: Codable, Hashable, Identifiable {
    var id: String = newId()
    var day: String
    var file: String                // Documents/ProgressPhotos/<file>
    var pose: String = "front"      // front | side | back
    var kg: Double? = nil
}

struct GroceryExtra: Codable, Hashable, Identifiable {
    var id: String = newId()
    var name: String
    var grams: Double? = nil
    var shop: String = "Supermarket"
    var source: String = "me"       // me | claude
}

struct PlanItem: Codable, Hashable, Identifiable {
    var id: String = newId()
    var day: String
    var meal: String
    var kind: String                // recipe | food | saved
    var refId: Int                  // recipe id / food id / saved meal id
    var name: String
    var grams: Double? = nil        // foods
    var servings: Double = 1        // recipes / saved meals
}
struct PantryItem: Codable, Hashable, Identifiable { var id: String = newId(); var name: String; var have: Bool = true }
struct FastLog: Codable, Hashable, Identifiable {
    var id: String = newId()
    var start: String
    var end: String? = nil
    var targetH: Double = 16
}
struct CheckIn: Codable, Hashable, Identifiable {
    var id: String = newId()
    var day: String
    var weightAvg: Double?
    var weightChangeKg: Double?
    var waistChangeCm: Double?
    var kcalAvg: Double?
    var proteinAvg: Double?
    var daysLogged: Int
    var sessions: Int
    var advice: String
    var kcalChange: Double          // what was applied (0 = kept)
}

// ---------------------------------------------------------------- Apple Health (through the Shortcut bridge or HealthKit)
struct HealthDay: Codable, Hashable, Identifiable {
    var day: String
    var steps: Double? = nil
    var activeKcal: Double? = nil
    var exerciseMin: Double? = nil
    var restingHR: Double? = nil
    var hrv: Double? = nil
    var sleepH: Double? = nil
    var vo2max: Double? = nil
    var weightKg: Double? = nil
    var workouts: [HealthWorkout]? = nil
    var source: String = "shortcut"
    var updated: String = Dates.iso(Date())
    var id: String { day }
}
struct HealthWorkout: Codable, Hashable { var type: String; var minutes: Double; var kcal: Double?; var start: String? }

// ---------------------------------------------------------------- root
struct AppData: Codable, Hashable {
    var format: String
    var version: Int
    var exportedAt: String
    var profile: Profile
    var equipment: Equipment
    var settings: AppSettings
    var routines: [Routine]
    var activeRoutineId: Int?
    var workouts: [Workout]
    var weights: [WeightEntry]
    var measurements: [BodyMeasurement]
    var favourites: [Int]
    var cardioPlan: CardioPlanState?
    var food: FoodData
    var equipmentFixes: [String: [String]]?     // exercise id → required kit, your own corrections
    @Default<Empty<LibExercise>> var customExercises: [LibExercise] = []
    @Default<EmptyMap<Cues>> var cues: [String: Cues] = [:]     // form tips you added (exercise id → cues)
    @Default<Empty<HealthDay>> var health: [HealthDay] = []     // daily Apple Health numbers
    @Default<True> var healthWriteFood: Bool = true             // write daily food + water totals to Apple Health (direct access only)
    @Default<False> var claudeShortcutReady: Bool = false       // the "IronPal Claude" shortcut is set up (automatic route)
    @Default<DefaultReminders> var reminders: ReminderPrefs = ReminderPrefs()
    @Default<Empty<ProgressPhoto>> var photos: [ProgressPhoto] = []

    static func fresh() -> AppData {
        AppData(
            format: "ironpal-ios", version: 1, exportedAt: Dates.iso(Date()),
            profile: Profile(name: "", sex: nil, birthDate: nil, heightCm: nil, weightKg: nil, goal: "build_muscle",
                             level: "beginner", place: "home", daysPerWeek: 3, sessionMinutes: 45, focusAreas: [],
                             injuries: [], activityLevel: nil, notes: []),
            equipment: Equipment(active: "Home", profiles: [
                "Home": EqProfile(items: ["mat"], dumbbell: nil, kettlebellKg: [], barbellMaxKg: nil, notes: "Tick what you have at home."),
                "Gym": EqProfile(items: EquipmentKit.keys.filter { $0 != "trx" }, dumbbell: nil, kettlebellKg: [], barbellMaxKg: nil, notes: "Full gym."),
            ]),
            settings: AppSettings(tempoVoice: false, voiceRate: 1, restBeep: true, vibrate: true, keepAwake: true,
                                  autoRestTimer: true, defaultRestSeconds: 90, supersetRestSeconds: 15, theme: "violet", soundMode: "loud"),
            routines: [], activeRoutineId: nil, workouts: [], weights: [], measurements: [], favourites: [], cardioPlan: nil,
            food: FoodData(logs: [], water: [], savedMeals: [], recipes: [], habits: [], habitLogs: [],
                           prefs: FoodPrefs(vegDays: [], eggsOnVegDays: true, targetWeightKg: nil, mode: "maintain", overrides: [:])),
            equipmentFixes: nil)
    }
}

// ---------------------------------------------------------------- dates
enum Dates {
    static let tz = TimeZone.current
    private static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let isoPlain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static let dayF: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = tz; return f }()

    /// ISO with offset/Z (any fraction length), "2026-11-22 10:11:32.000000" (naive = UTC), or a plain day.
    static func parse(_ s: String) -> Date? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "T")
        if t.count == 10 { return dayF.date(from: t) }
        // trim fractions to 3 digits (ISO8601DateFormatter only takes milliseconds)
        if let dot = t.firstIndex(of: ".") {
            var end = t.index(after: dot)
            while end < t.endIndex, t[end].isNumber { end = t.index(after: end) }
            let digits = String(t[t.index(after: dot)..<end])
            let ms = String((digits + "000").prefix(3))
            t = String(t[..<dot]) + "." + ms + String(t[end...])
        }
        let hasZone = t.hasSuffix("Z") || t.range(of: #"[+-]\d\d:?\d\d$"#, options: .regularExpression) != nil
        if !hasZone { t += "Z" }
        return isoFrac.date(from: t) ?? isoPlain.date(from: t)
    }
    static func iso(_ d: Date) -> String { isoFrac.string(from: d) }
    static func dayString(_ d: Date) -> String { dayF.string(from: d) }
    static func day(_ s: String) -> Date? { dayF.date(from: s) }
    static var today: String { dayString(Date()) }
    static func addDays(_ day: String, _ n: Int) -> String {
        guard let d = dayF.date(from: day), let r = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return dayF.string(from: r)
    }
    /// Sunday-start week (like the server's gym calendar).
    static func weekStart(_ day: String) -> String {
        guard let d = dayF.date(from: day) else { return day }
        let wd = Calendar(identifier: .gregorian).component(.weekday, from: d)   // 1 = Sunday
        return addDays(day, -(wd - 1))
    }
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = dayF.date(from: a), let y = dayF.date(from: b) else { return 0 }
        return Int(((y.timeIntervalSince(x)) / 86400).rounded())
    }
    static func weekdayKey(_ day: String) -> String {
        guard let d = dayF.date(from: day) else { return "" }
        return ["sun", "mon", "tue", "wed", "thu", "fri", "sat"][Calendar(identifier: .gregorian).component(.weekday, from: d) - 1]
    }
    private static var styled: [String: DateFormatter] = [:]
    private static let styledLock = NSLock()
    static func pretty(_ day: String, style: String = "EEE d MMM") -> String {
        guard let d = dayF.date(from: day) else { return day }
        styledLock.lock(); defer { styledLock.unlock() }
        let f = styled[style] ?? { let f = DateFormatter(); f.dateFormat = style; styled[style] = f; return f }()
        return f.string(from: d)
    }
}

func newId() -> String { UUID().uuidString.lowercased() }
