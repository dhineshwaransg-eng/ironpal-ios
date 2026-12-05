import Foundation
import ActivityKit

/// Applies actions queued by widget / Control Center buttons (and runs them directly when the intent fires inside the app).
enum WidgetActions {
    static func apply(_ actions: [PendingAction]) {
        guard !actions.isEmpty else { return }
        let store = AppStore.shared
        for a in actions {
            switch a.kind {
            case "water":
                store.change("+\(Int(a.amount)) ml water", silent: true) { $0.food.water.append(WaterLog(day: Dates.dayString(a.at), ml: a.amount)) }
            case "start":
                store.startTodayRequested = true
            default: break
            }
        }
    }
    static func applyQueued() { apply(SharedBox.takeQueue()) }
}

/// Keeps the widgets' snapshot in step with the app (debounced after every save).
enum WidgetSync {
    private static var pending: DispatchWorkItem?

    static func schedule(_ store: AppStore) {
        guard !store.demo else { return }
        pending?.cancel()
        let w = DispatchWorkItem { push(store) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }

    static func snapshot(_ store: AppStore) -> WidgetSnapshot {
        let fd = FoodDay.make(store.data, Dates.today)
        let t = Targets.make(store, day: Dates.today)
        let plan = Planner.today(store)
        return WidgetSnapshot(day: Dates.today, kcal: fd.totals["energy_kcal"] ?? 0, kcalTarget: t.kcal,
                              protein: fd.totals["protein_g"] ?? 0, proteinTarget: t.protein, waterMl: fd.waterMl, waterTarget: t.waterMl,
                              nextTitle: plan.map { $0.day.name }, nextDetail: plan.map { "\($0.exercises.count) exercises · ~\(Planner.estimateMinutes($0.exercises)) min" },
                              trainedToday: plan?.trainedToday ?? store.data.workouts.contains { $0.day == Dates.today && !$0.sets.isEmpty },
                              weekStreak: Analytics.streakWeeks(store.data.workouts), accentHex: Theme.accentHex, updated: Date())
    }

    static func push(_ store: AppStore) {
        guard SharedBox.groupURL != nil else { return }
        SharedBox.write(snapshot(store))
        SharedBox.reloadWidgets()
    }
}

/// Lock Screen + Dynamic Island while you train or fast.
enum LiveActivities {
    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func syncWorkout(_ s: LiveSession?) {
        guard enabled else { return }
        let existing = Activity<WorkoutActivityAttributes>.activities
        guard let s, s.kind == "strength", !s.exercises.isEmpty else {
            for a in existing { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let content = ActivityContent(state: state(s), staleDate: Date().addingTimeInterval(3 * 3600))
        if let a = existing.first(where: { abs($0.attributes.startedAt.timeIntervalSince(s.startedAt)) < 1 }) {
            Task { await a.update(content) }
        } else {
            for a in existing { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            let attrs = WorkoutActivityAttributes(workoutTitle: s.title, startedAt: s.startedAt, accentHex: Theme.accentHex)
            _ = try? Activity.request(attributes: attrs, content: content, pushType: nil)
        }
    }

    static func state(_ s: LiveSession) -> WorkoutActivityAttributes.ContentState {
        let ex = s.exercises.indices.contains(s.current) ? s.exercises[s.current] : s.exercises.first
        var detail = ""
        if let ex {
            let i = ex.sets.firstIndex { !$0.done } ?? max(0, ex.sets.count - 1)
            let set = ex.sets.indices.contains(i) ? ex.sets[i] : nil
            var what = ""
            if let r = set?.reps { what = "\(fmt(r)) reps" }
            if let kg = set?.weightKg, kg > 0 { what += " × \(fmt(kg)) kg" }
            if let sec = set?.seconds { what = sec >= 120 ? "\(fmt(sec / 60, 1)) min" : "\(fmt(sec)) s" }
            detail = "Set \(i + 1) of \(ex.sets.count)" + (what.isEmpty ? "" : " · \(what)")
        }
        let restStart = s.rest.map { $0.until.addingTimeInterval(-Double($0.total)) }
        let restLive = (s.rest?.until ?? .distantPast) > Date()
        return .init(exercise: ex?.name ?? s.title, detail: detail, restStart: restLive ? restStart : nil, restEnd: restLive ? s.rest?.until : nil,
                     nextUp: s.rest?.next, doneSets: s.doneSets, totalSets: s.totalSets)
    }

    /// At launch / foreground: end Live Activities that no longer match what the app knows (e.g. the app was closed
    /// right after a discard, before the activity could end).
    static func reconcile(_ store: AppStore) {
        syncWorkout(store.session)
        if Fasting.running(store.data) == nil { endFast() }
    }

    static func startFast(_ f: FastLog) {
        guard enabled, let start = Dates.parse(f.start) else { return }
        for a in Activity<FastActivityAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        let attrs = FastActivityAttributes(start: start, targetHours: f.targetH, accentHex: Theme.accentHex)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: .init(end: start.addingTimeInterval(f.targetH * 3600)), staleDate: nil), pushType: nil)
    }
    static func endFast() {
        for a in Activity<FastActivityAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}
