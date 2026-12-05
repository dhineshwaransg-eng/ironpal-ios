import AppIntents
import Foundation

// Siri phrases, Spotlight actions and the Action button (Settings → Action Button → Shortcut → IronPal).

struct LogWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Water"
    static var description = IntentDescription("Adds water to today in IronPal.")
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Millilitres", default: 250) var ml: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        store.change("+\(ml) ml water", silent: true) { $0.food.water.append(WaterLog(day: Dates.today, ml: Double(ml))) }
        let fd = FoodDay.make(store.data, Dates.today)
        let t = Targets.make(store, day: Dates.today)
        return .result(dialog: "Added \(ml) ml. \(Int(fd.waterMl)) of \(Int(t.waterMl)) ml today.")
    }
}

struct WhatsLeftIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Left Today"
    static var description = IntentDescription("Calories, protein and water left today.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let store = AppStore.shared
        let fd = FoodDay.make(store.data, Dates.today)
        let t = Targets.make(store, day: Dates.today)
        let k = Int(max(0, t.kcal - (fd.totals["energy_kcal"] ?? 0))), p = Int(max(0, t.protein - (fd.totals["protein_g"] ?? 0)))
        let w = Int(max(0, t.waterMl - fd.waterMl))
        let text = "\(k.formatted()) kcal and \(p) g protein left today\(w > 0 ? ", plus \(w) ml water" : "")."
        return .result(value: text, dialog: "\(text)")
    }
}

struct StartWorkoutIntent: AppIntent {
    static var title: LocalizedStringResource = "Start My Workout"
    static var description = IntentDescription("Opens IronPal and starts today's planned workout (or resumes the one in progress).")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppStore.shared.startTodayRequested = true
        return .result()
    }
}

struct LogWeightIntent: AppIntent {
    static var title: LocalizedStringResource = "Log My Weight"
    static var description = IntentDescription("Saves today's body weight in IronPal.")
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Weight (kg)", requestValueDialog: "What do you weigh, in kilograms?") var kg: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = (kg * 10).rounded() / 10
        AppStore.shared.change("Weight \(fmt(v, 1)) kg saved", silent: true) { d in
            d.weights.removeAll { $0.date == Dates.today }
            d.weights.append(WeightEntry(date: Dates.today, kg: v))
            d.profile.weightKg = v
        }
        return .result(dialog: "Saved \(fmt(v, 1)) kg for today.")
    }
}

struct IronPalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogWaterIntent(), phrases: ["Log water in \(.applicationName)", "Add a glass of water in \(.applicationName)"],
                    shortTitle: "Log water", systemImageName: "drop.fill")
        AppShortcut(intent: WhatsLeftIntent(), phrases: ["What's left today in \(.applicationName)", "How much protein is left in \(.applicationName)"],
                    shortTitle: "What's left", systemImageName: "fork.knife")
        AppShortcut(intent: StartWorkoutIntent(), phrases: ["Start my workout in \(.applicationName)", "Start training with \(.applicationName)"],
                    shortTitle: "Start workout", systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: LogWeightIntent(), phrases: ["Log my weight in \(.applicationName)"],
                    shortTitle: "Log weight", systemImageName: "scalemass")
    }
}
