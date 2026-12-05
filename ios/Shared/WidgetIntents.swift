import AppIntents
import Foundation

// Buttons in widgets / Control Center. In the widget extension they queue the action for the app;
// when the same intent runs inside the app (e.g. app in the foreground) it changes the data directly.

struct WaterButtonIntent: AppIntent {
    static var title: LocalizedStringResource = "Add 250 ml water"
    static var description = IntentDescription("Adds a glass of water to today in IronPal.")
    static var isDiscoverable: Bool = false
    init() {}

    func perform() async throws -> some IntentResult {
        #if WIDGET_EXTENSION
        SharedBox.queue(PendingAction(kind: "water", amount: 250))
        SharedBox.bumpWater(250)
        #else
        await MainActor.run { WidgetActions.apply([PendingAction(kind: "water", amount: 250)]) }
        #endif
        SharedBox.reloadWidgets()
        return .result()
    }
}

struct StartWorkoutButtonIntent: AppIntent {
    static var title: LocalizedStringResource = "Start today's workout"
    static var description = IntentDescription("Opens IronPal and starts today's planned workout.")
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = true
    init() {}

    func perform() async throws -> some IntentResult {
        #if WIDGET_EXTENSION
        SharedBox.queue(PendingAction(kind: "start"))
        #else
        await MainActor.run { WidgetActions.apply([PendingAction(kind: "start")]) }
        #endif
        return .result()
    }
}
