import Foundation
import HealthKit

// Apple Health, two ways in:
//  1. Direct (HealthKit) — needs the HealthKit entitlement, which stock iloader doesn't request. Tried first; fails cleanly.
//  2. Shortcuts bridge — App Intents in Intents.swift; a daily Shortcut automation sends the numbers.
// Both end in HealthImport.merge, so the rest of the app doesn't care where the numbers came from.

enum HealthImport {
    /// Merge days in: new non-nil fields win, existing fields stay. A Health weight fills a day with no IronPal weigh-in.
    static func merge(_ incoming: [HealthDay], into d: inout AppData) {
        for n in incoming {
            var cur = d.health.first { $0.day == n.day } ?? HealthDay(day: n.day)
            cur.steps = n.steps ?? cur.steps
            cur.activeKcal = n.activeKcal ?? cur.activeKcal
            cur.exerciseMin = n.exerciseMin ?? cur.exerciseMin
            cur.restingHR = n.restingHR ?? cur.restingHR
            cur.hrv = n.hrv ?? cur.hrv
            cur.sleepH = n.sleepH ?? cur.sleepH
            cur.vo2max = n.vo2max ?? cur.vo2max
            cur.weightKg = n.weightKg ?? cur.weightKg
            if let w = n.workouts { cur.workouts = w }
            cur.source = n.source
            cur.updated = Dates.iso(Date())
            d.health.removeAll { $0.day == n.day }
            d.health.append(cur)
            if let kg = n.weightKg, kg > 20, !d.weights.contains(where: { $0.date == n.day }) {
                d.weights.append(WeightEntry(date: n.day, kg: (kg * 10).rounded() / 10))
            }
        }
        d.health.sort { $0.day < $1.day }
        if d.health.count > 800 { d.health.removeFirst(d.health.count - 800) }
        if let w = d.weights.sorted(by: { $0.date < $1.date }).last { d.profile.weightKg = w.kg }
    }

    static var lastUpdate: (Date, String)? {
        guard let h = AppStore.shared.data.health.max(by: { $0.updated < $1.updated }), let t = Dates.parse(h.updated) else { return nil }
        return (t, h.source)
    }
}

@MainActor
final class HealthSync {
    static let shared = HealthSync()
    private let hk = HKHealthStore()
    var lastError: String?

    var deviceHasHealth: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [HKObjectType.workoutType(), HKCategoryType(.sleepAnalysis)]
        for id: HKQuantityTypeIdentifier in [.stepCount, .activeEnergyBurned, .appleExerciseTime, .restingHeartRate, .heartRateVariabilitySDNN, .vo2Max, .bodyMass] {
            s.insert(HKQuantityType(id))
        }
        return s
    }
    private var writeTypes: Set<HKSampleType> {
        Set([HKQuantityTypeIdentifier.dietaryEnergyConsumed, .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal, .dietarySodium, .dietaryWater].map { HKQuantityType($0) })
    }

    /// Ask for access and pull the last `days` days. Returns false (with `lastError`) when direct access isn't possible.
    @discardableResult
    func sync(_ store: AppStore, days: Int = 30) async -> Bool {
        guard deviceHasHealth else { lastError = "Apple Health isn't available on this device."; return false }
        do {
            try await hk.requestAuthorization(toShare: writeTypes, read: readTypes)
            let fetched = try await read(days: days)
            store.change("Apple Health synced (\(fetched.count) days)", silent: true) { HealthImport.merge(fetched, into: &$0) }
            if store.data.healthWriteFood { try? await writeFood(store.data) }
            lastError = nil
            return true
        } catch {
            let msg = error.localizedDescription
            lastError = msg.lowercased().contains("entitlement")
                ? "Direct access isn't switched on for this install (stock iloader doesn't ask Apple for HealthKit). Use the Shortcut below, or reinstall with the HealthKit build of iloader."
                : "Apple Health: \(msg)"
            return false
        }
    }

    // ------------------------------------------------------------ read
    private func read(days: Int) async throws -> [HealthDay] {
        let cal = Calendar.current
        let end = Date()
        let start = cal.startOfDay(for: cal.date(byAdding: .day, value: -(days - 1), to: end)!)
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        var out: [String: HealthDay] = [:]
        func day(_ k: String) -> HealthDay { out[k] ?? HealthDay(day: k, source: "healthkit") }

        for (k, v) in try await daily(.stepCount, .count(), .cumulativeSum, start, end) { var h = day(k); h.steps = v.rounded(); out[k] = h }
        for (k, v) in try await daily(.activeEnergyBurned, .kilocalorie(), .cumulativeSum, start, end) { var h = day(k); h.activeKcal = v.rounded(); out[k] = h }
        for (k, v) in try await daily(.appleExerciseTime, .minute(), .cumulativeSum, start, end) { var h = day(k); h.exerciseMin = v.rounded(); out[k] = h }
        for (k, v) in try await daily(.restingHeartRate, .count().unitDivided(by: .minute()), .discreteAverage, start, end) { var h = day(k); h.restingHR = (v * 10).rounded() / 10; out[k] = h }
        for (k, v) in try await daily(.heartRateVariabilitySDNN, .secondUnit(with: .milli), .discreteAverage, start, end) { var h = day(k); h.hrv = v.rounded(); out[k] = h }
        for (k, v) in try await daily(.vo2Max, HKUnit(from: "ml/kg*min"), .discreteAverage, start, end) { var h = day(k); h.vo2max = (v * 10).rounded() / 10; out[k] = h }
        for (k, v) in try await daily(.bodyMass, .gramUnit(with: .kilo), .discreteAverage, start, end) { var h = day(k); h.weightKg = (v * 10).rounded() / 10; out[k] = h }

        // sleep: asleep stages, credited to the day you woke up; one source per night (the one with the most sleep)
        let sleeps = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)], sortDescriptors: []).result(for: hk)
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        var bySource: [String: [String: Double]] = [:]
        for s in sleeps where asleep.contains(s.value) {
            let k = Dates.dayString(s.endDate)
            bySource[k, default: [:]][s.sourceRevision.source.bundleIdentifier, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 3600
        }
        for (k, m) in bySource { var h = day(k); h.sleepH = ((m.values.max() ?? 0) * 10).rounded() / 10; out[k] = h }

        // workouts (anything recorded in Apple Health: Watch runs, Fitness+, other apps)
        let ws = try await HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: hk)
        var wmap: [String: [HealthWorkout]] = [:]
        for w in ws {
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            wmap[Dates.dayString(w.startDate), default: []].append(
                HealthWorkout(type: Self.name(w.workoutActivityType), minutes: (w.duration / 60).rounded(), kcal: kcal?.rounded(), start: Dates.iso(w.startDate)))
        }
        for (k, list) in wmap { var h = day(k); h.workouts = list; out[k] = h }
        return out.values.sorted { $0.day < $1.day }
    }

    private func daily(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ opt: HKStatisticsOptions, _ start: Date, _ end: Date) async throws -> [String: Double] {
        let desc = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: opt, anchorDate: start, intervalComponents: DateComponents(day: 1))
        let coll = try await desc.result(for: hk)
        var out: [String: Double] = [:]
        coll.enumerateStatistics(from: start, to: end) { st, _ in
            let q = opt.contains(.cumulativeSum) ? st.sumQuantity() : st.averageQuantity()
            if let q { out[Dates.dayString(st.startDate)] = q.doubleValue(for: unit) }
        }
        return out
    }

    static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .running: return "Run"
        case .walking: return "Walk"
        case .cycling: return "Cycling"
        case .swimming: return "Swim"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "HIIT"
        case .jumpRope: return "Jump rope"
        case .yoga: return "Yoga"
        case .hiking: return "Hike"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .coreTraining: return "Core"
        case .badminton: return "Badminton"
        default: return "Workout"
        }
    }

    // ------------------------------------------------------------ write: daily food + water totals (replaces IronPal's own samples for the day)
    private func writeFood(_ d: AppData) async throws {
        let days = (0..<7).map { Dates.addDays(Dates.today, -$0) }
        for day in days {
            let fd = FoodDay.make(d, day)
            guard fd.count > 0 || fd.waterMl > 0, let date = Dates.day(day)?.addingTimeInterval(12 * 3600) else { continue }
            let meta: [String: Any] = ["ironpal_day": day]
            let rows: [(HKQuantityTypeIdentifier, Double?, HKUnit)] = [
                (.dietaryEnergyConsumed, fd.totals["energy_kcal"], .kilocalorie()), (.dietaryProtein, fd.totals["protein_g"], .gram()),
                (.dietaryCarbohydrates, fd.totals["carbs_g"], .gram()), (.dietaryFatTotal, fd.totals["fat_g"], .gram()),
                (.dietarySodium, fd.totals["sodium_mg"], .gramUnit(with: .milli)), (.dietaryWater, fd.waterMl > 0 ? fd.waterMl : nil, .literUnit(with: .milli)),
            ]
            for (id, v, unit) in rows {
                let type = HKQuantityType(id)
                let old = HKQuery.predicateForObjects(withMetadataKey: "ironpal_day", allowedValues: [day])
                _ = try? await withCheckedThrowingContinuation { (c: CheckedContinuation<Int, Error>) in
                    hk.deleteObjects(of: type, predicate: old) { _, n, e in if let e { c.resume(throwing: e) } else { c.resume(returning: n) } }
                }
                guard let v, v > 0 else { continue }
                try await hk.save(HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: v), start: date, end: date, metadata: meta))
            }
        }
    }
}

// ---------------------------------------------------------------- what the numbers say (rule-based, no AI)
enum HealthInsights {
    struct Item: Identifiable { var id: String { text }; var icon: String; var text: String; var tone: Int }   // tone: 1 good, 0 neutral, -1 watch
    static func make(_ d: AppData) -> [Item] {
        var out: [Item] = []
        let h = Dictionary(d.health.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        let today = Dates.today
        func avg(_ key: KeyPath<HealthDay, Double?>, _ from: Int, _ to: Int) -> Double? {
            let v = (from...to).compactMap { h[Dates.addDays(today, -$0)]?[keyPath: key] }
            return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
        }
        // sleep vs training volume
        let sessions = d.workouts.filter { !$0.sets.isEmpty && $0.day >= Dates.addDays(today, -90) }
        let pairs = sessions.compactMap { w -> (Double, Double)? in h[w.day]?.sleepH.map { ($0, Analytics.volume(w)) } }
        let good = pairs.filter { $0.0 >= 7 }.map(\.1), short = pairs.filter { $0.0 < 7 }.map(\.1)
        if good.count >= 3, short.count >= 3 {
            let a = good.reduce(0, +) / Double(good.count), b = short.reduce(0, +) / Double(short.count)
            if b > 0 {
                let pct = Int(((a - b) / b * 100).rounded())
                out.append(Item(icon: "bed.double", text: pct >= 0
                    ? "After 7 h+ of sleep your sessions averaged \(pct)% more volume (\(good.count) vs \(short.count) sessions)."
                    : "Sleep didn't change your volume much: \(abs(pct))% less after 7 h+ nights.", tone: pct >= 5 ? 1 : 0))
            }
        }
        // resting heart rate vs your usual
        if let now = avg(\.restingHR, 0, 6), let usual = avg(\.restingHR, 7, 34) {
            let diff = now - usual
            if diff >= 4 { out.append(Item(icon: "heart", text: "Resting heart rate is \(Int(diff.rounded())) bpm above your usual. Sleep, stress or a cold can do this: an easier session may pay off.", tone: -1)) }
            else if diff <= -2 { out.append(Item(icon: "heart", text: "Resting heart rate is \(Int((-diff).rounded())) bpm below your usual: fitness is moving the right way.", tone: 1)) }
        }
        // HRV
        if let now = avg(\.hrv, 0, 6), let usual = avg(\.hrv, 7, 34), usual > 0 {
            let pct = (now - usual) / usual * 100
            if pct <= -15 { out.append(Item(icon: "waveform.path.ecg", text: "HRV is \(Int(-pct))% below your usual this week: recovery is lagging.", tone: -1)) }
            else if pct >= 10 { out.append(Item(icon: "waveform.path.ecg", text: "HRV is \(Int(pct))% above your usual: well recovered.", tone: 1)) }
        }
        // steps vs the cardio plan
        if let steps = avg(\.steps, 0, 6) {
            let target = Double(CardioPlan.stepsTarget(CardioPlan.summary(AppStore.shared).week ?? 1))
            out.append(Item(icon: "figure.walk", text: "\(Int(steps).formatted()) steps a day this week (target \(Int(target).formatted())).", tone: steps >= target ? 1 : 0))
        }
        // sleep average
        if let s = avg(\.sleepH, 0, 6) {
            out.append(Item(icon: "moon.zzz", text: "Sleep averaged \(fmt(s, 1)) h this week\(s < 7 ? ": under 7 h makes recovery and appetite control harder." : ".")", tone: s >= 7 ? 1 : -1))
        }
        return out
    }
}
