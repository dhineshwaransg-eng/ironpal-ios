import AppIntents
import Foundation

// Shortcuts actions (App Intents). They need no entitlement, so they work on a free-Apple-ID install.
// The Apple Health Shortcut (guide in Progress → Health) uses the first three; Siri/widgets build on the rest later.

struct SendHealthDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Health Day to IronPal"
    static var description = IntentDescription("Saves one day of Apple Health numbers in IronPal. Leave out what you don't track.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Date (default today)") var date: Date?
    @Parameter(title: "Steps") var steps: Double?
    @Parameter(title: "Active energy (kcal)") var activeKcal: Double?
    @Parameter(title: "Exercise minutes") var exerciseMin: Double?
    @Parameter(title: "Resting heart rate (bpm)") var restingHR: Double?
    @Parameter(title: "Heart rate variability (ms)") var hrv: Double?
    @Parameter(title: "Sleep (hours)") var sleepH: Double?
    @Parameter(title: "Weight (kg)") var weightKg: Double?
    @Parameter(title: "VO2 max") var vo2max: Double?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let day = Dates.dayString(date ?? Date())
        var sleep = sleepH
        if let s = sleep, s > 24 { sleep = s / 3600 }          // a Shortcut can pass seconds; turn into hours
        let h = HealthDay(day: day, steps: steps, activeKcal: activeKcal, exerciseMin: exerciseMin, restingHR: restingHR, hrv: hrv,
                          sleepH: sleep.map { ($0 * 10).rounded() / 10 }, vo2max: vo2max, weightKg: weightKg, workouts: nil, source: "shortcut")
        AppStore.shared.change("Apple Health day saved", silent: true) { HealthImport.merge([h], into: &$0) }
        var bits: [String] = []
        if let s = steps { bits.append("\(Int(s)) steps") }
        if let a = activeKcal { bits.append("\(Int(a)) kcal active") }
        if let s = sleep { bits.append("\(fmt(s, 1)) h sleep") }
        return .result(dialog: "IronPal saved \(Dates.pretty(day)): \(bits.isEmpty ? "no numbers" : bits.joined(separator: ", ")).")
    }
}

struct SendHealthWorkoutIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Workout to IronPal"
    static var description = IntentDescription("Saves one Apple Health workout (e.g. a Watch run) so its calories count in your food targets.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Type", default: "Workout") var type: String
    @Parameter(title: "Minutes") var minutes: Double
    @Parameter(title: "Active calories") var kcal: Double?
    @Parameter(title: "Start") var start: Date?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = start ?? Date()
        let day = Dates.dayString(s)
        let store = AppStore.shared
        var list = store.data.health.first { $0.day == day }?.workouts ?? []
        list.removeAll { $0.start == Dates.iso(s) }
        list.append(HealthWorkout(type: type, minutes: minutes.rounded(), kcal: kcal?.rounded(), start: Dates.iso(s)))
        store.change("Workout from Apple Health saved", silent: true) { HealthImport.merge([HealthDay(day: day, workouts: list, source: "shortcut")], into: &$0) }
        return .result(dialog: "IronPal saved \(type), \(Int(minutes)) min.")
    }
}

enum FoodTotalKind: String, AppEnum {
    case calories, protein, carbs, fat, sodium, water
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Food total"
    static var caseDisplayRepresentations: [FoodTotalKind: DisplayRepresentation] = [
        .calories: "Calories (kcal)", .protein: "Protein (g)", .carbs: "Carbs (g)", .fat: "Fat (g)", .sodium: "Sodium (mg)", .water: "Water (ml)",
    ]
}

struct GetFoodTotalIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Food Total from IronPal"
    static var description = IntentDescription("Today's (or a date's) total from your IronPal food log, as a number. Use it with Log Health Sample.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Total", default: .calories) var kind: FoodTotalKind
    @Parameter(title: "Date (default today)") var date: Date?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        let fd = FoodDay.make(AppStore.shared.data, Dates.dayString(date ?? Date()))
        let v: Double
        switch kind {
        case .calories: v = fd.totals["energy_kcal"] ?? 0
        case .protein: v = fd.totals["protein_g"] ?? 0
        case .carbs: v = fd.totals["carbs_g"] ?? 0
        case .fat: v = fd.totals["fat_g"] ?? 0
        case .sodium: v = fd.totals["sodium_mg"] ?? 0
        case .water: v = fd.waterMl
        }
        return .result(value: (v * 10).rounded() / 10)
    }
}

// ---------------------------------------------------------------- Claude link (used by the "IronPal Claude" shortcut)
struct ClaudeReplyError: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource {
        "Claude's reply arrived empty. In the shortcut, the Reply field must be the result of Ask Claude."
    }
}

struct SendClaudeReplyIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Claude Reply to IronPal"
    static var description = IntentDescription("Hands Claude's answer (recipes, meal plan, grocery items, routine) to IronPal. IronPal shows it for review when it opens.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Reply") var reply: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ClaudeReplyError() }
        ClaudeLink.savePending(text)
        return .result()
    }
}

enum ClaudeTaskChoice: String, AppEnum {
    case recipes, proteinGap, groceries, weekPlan, training, question
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Claude request"
    static var caseDisplayRepresentations: [ClaudeTaskChoice: DisplayRepresentation] = [
        .recipes: "New recipes", .proteinGap: "Close today's protein gap", .groceries: "Grocery list for my plan",
        .weekPlan: "Plan my week of meals", .training: "Change my routine", .question: "Question",
    ]
}

struct GetClaudeRequestIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Claude Request from IronPal"
    static var description = IntentDescription("The text IronPal would send to Claude for a task, with your data and the reply format. For your own shortcuts.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Task", default: .recipes) var task: ClaudeTaskChoice
    @Parameter(title: "Details") var details: String?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let t = ClaudeTask(rawValue: task.rawValue) ?? .recipes
        return .result(value: ClaudeLink.prompt(t, details: details ?? "", store: AppStore.shared))
    }
}
