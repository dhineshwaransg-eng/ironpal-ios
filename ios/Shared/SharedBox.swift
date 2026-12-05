import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

// Shared by the app and the widget extension (widgets, Live Activities, Control Center buttons).
// The app writes a small snapshot of today into the App Group container iloader creates
// ("group.<bundle id>"); widgets read it. Widget buttons queue actions the app applies when it opens,
// so the app's own data file stays the single source of truth.

struct WidgetSnapshot: Codable, Hashable {
    var day: String
    var kcal: Double
    var kcalTarget: Double
    var protein: Double
    var proteinTarget: Double
    var waterMl: Double
    var waterTarget: Double
    var nextTitle: String?          // "Legs"
    var nextDetail: String?         // "5 exercises · ~42 min"
    var trainedToday: Bool
    var weekStreak: Int
    var accentHex: String
    var updated: Date

    static let sample = WidgetSnapshot(day: "", kcal: 1315, kcalTarget: 2671, protein: 86, proteinTarget: 148, waterMl: 1250, waterTarget: 2000,
                                       nextTitle: "Legs", nextDetail: "5 exercises · ~42 min", trainedToday: false, weekStreak: 6, accentHex: "7f4ff0", updated: Date())
}

struct PendingAction: Codable, Hashable {
    var kind: String                // water | start
    var amount: Double = 0
    var at: Date = Date()
}

enum SharedBox {
    /// group.com.ironpal.app.<TEAMID> (the extension's id ends in ".widgets": strip it). nil when not signed with a group (simulator).
    static var groupURL: URL? {
        guard var id = Bundle.main.bundleIdentifier else { return nil }
        if id.hasSuffix(".widgets") { id = String(id.dropLast(".widgets".count)) }
        for g in ["group.\(id)", "group.com.ironpal.app"] {
            if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) { return u }
        }
        return nil
    }
    private static var snapURL: URL? { groupURL?.appendingPathComponent("widget-snapshot.json") }
    private static var queueURL: URL? { groupURL?.appendingPathComponent("widget-actions.json") }

    static func write(_ s: WidgetSnapshot) {
        guard let u = snapURL, let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: u, options: .atomic)
    }
    static func read() -> WidgetSnapshot? {
        guard let u = snapURL, let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
    static func queue(_ a: PendingAction) {
        guard let u = queueURL else { return }
        var list = (try? JSONDecoder().decode([PendingAction].self, from: Data(contentsOf: u))) ?? []
        list.append(a)
        if let d = try? JSONEncoder().encode(list) { try? d.write(to: u, options: .atomic) }
    }
    static func takeQueue() -> [PendingAction] {
        guard let u = queueURL, let d = try? Data(contentsOf: u) else { return [] }
        try? FileManager.default.removeItem(at: u)
        return (try? JSONDecoder().decode([PendingAction].self, from: d)) ?? []
    }
    /// Make a widget button feel instant: bump the snapshot before the app has applied the action.
    static func bumpWater(_ ml: Double) {
        guard var s = read() else { return }
        s.waterMl += ml
        write(s)
    }
    static func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func todayString(_ d: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}
