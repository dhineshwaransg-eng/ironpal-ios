import Foundation
import UserNotifications

struct ReminderPrefs: Codable, Hashable {
    var training = false
    var trainingTime = "18:00"
    var water = false
    var waterTimes = ["11:00", "14:00", "17:00", "20:00"]
    var weighIn = false
    var weighTime = "07:30"
    var waist = false
}
enum DefaultReminders: DefaultProvider { static var value: ReminderPrefs { ReminderPrefs() } }

/// Local notifications for the next 7 days, re-planned whenever data changes:
/// today's training reminder disappears once you've trained, water ones once you hit the target, etc.
enum Reminders {
    private static var pending: DispatchWorkItem?
    static let prefix = "ir."

    static func schedule(_ store: AppStore) {
        guard !store.demo else { return }
        pending?.cancel()
        let w = DispatchWorkItem { refresh(store) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }

    static func refresh(_ store: AppStore) {
        let d = store.data
        let p = d.reminders
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix(prefix) })
            DispatchQueue.main.async { add(store, p, d) }
        }
    }

    private static func add(_ store: AppStore, _ p: ReminderPrefs, _ d: AppData) {
        let today = Dates.today
        let trainedToday = d.workouts.contains { $0.day == today && !$0.sets.isEmpty }
        let fd = FoodDay.make(d, today)
        let waterTarget = Targets.make(store, day: today).waterMl
        let weighedToday = d.weights.contains { $0.date == today }
        let plan = Planner.today(store)
        for offset in 0..<7 {
            let day = Dates.addDays(today, offset)
            if p.training, !(offset == 0 && trainedToday) {
                let title = offset == 0 ? (plan.map { "Time to train: \($0.day.name)" } ?? "Time to train") : "Time to train"
                post("train.\(day)", day, p.trainingTime, title, offset == 0 ? (plan.map { "\($0.exercises.count) exercises, about \(Planner.estimateMinutes($0.exercises)) min." } ?? "Open IronPal for today's plan.") : "Open IronPal for today's plan.")
            }
            if p.water, !(offset == 0 && fd.waterMl >= waterTarget) {
                for (i, t) in p.waterTimes.enumerated() { post("water.\(day).\(i)", day, t, "Water check", "A glass now keeps you on track for \(Int(waterTarget)) ml.") }
            }
            if p.weighIn, !(offset == 0 && weighedToday) {
                post("weigh.\(day)", day, p.weighTime, "Morning weigh-in", "Same time, after waking. The 7-day average is what counts.")
            }
            if p.waist, Dates.weekdayKey(day) == "sun" {
                let waist = d.measurements.first { $0.name.lowercased().contains("waist") }?.entries.last?.date ?? "2000-01-01"
                if Dates.daysBetween(waist, day) >= 6 { post("waist.\(day)", day, "08:00", "Waist check", "Measure at the belly button before breakfast: your lean bulk guard.") }
            }
        }
    }

    private static func post(_ id: String, _ day: String, _ time: String, _ title: String, _ body: String) {
        let hm = time.split(separator: ":").compactMap { Int($0) }
        guard hm.count == 2, let base = Dates.day(day) else { return }
        var c = Calendar.current.dateComponents([.year, .month, .day], from: base)
        c.hour = hm[0]; c.minute = hm[1]
        guard let when = Calendar.current.date(from: c), when > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: prefix + id, content: content,
                                                                     trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: false)))
    }
}
