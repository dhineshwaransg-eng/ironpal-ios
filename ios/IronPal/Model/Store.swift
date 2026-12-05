import Foundation
import Observation

/// The single source of truth. Every change goes through `change(_:_:)`, which saves to disk and keeps
/// an undo snapshot (the "Undo" in the toast and in Settings → Recent changes).
@Observable
final class AppStore {
    /// One store for the app and for Shortcuts / Siri actions (App Intents run in the app's process).
    static let shared = AppStore(demo: Shots.isDemo)
    var data: AppData
    var hasData: Bool
    private var live: LiveSession?
    /// the workout in progress; every change is written to disk straight away
    var session: LiveSession? {
        get { live }
        set { live = newValue; saveSession() }
    }
    var toast: String?
    var showPlayer = false
    /// Claude's reply waiting for review (from the Shortcut action or a paste)
    var pendingClaudeReply: String?
    /// set by Siri / widget / Control Center "start workout": the Workout tab starts today's plan
    var startTodayRequested = false
    /// deep links (ironpal://food …) ask the root view to switch tab
    var requestedTab: Int?
    /// quick bar "Log food": the Food tab opens its log sheet
    var logFoodRequested = false
    /// a request went to Claude through the shortcut; show "Paste Claude's reply" until an answer arrives
    var awaitingClaude = false
    var claudeError: String?
    /// a .json file was opened with IronPal: ask before replacing everything
    var pendingImport: URL?
    private(set) var history: [(label: String, at: Date, before: AppData)] = []

    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    /// Application Support: private to the app, not shown in Files → On My iPhone (photos, transient files).
    static let privateDir: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("IronPal", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let dataURL = docs.appendingPathComponent("ironpal-data.json")
    static let sessionURL = docs.appendingPathComponent("ironpal-live-workout.json")

    /// Set when the saved file exists but can't be read. The file is never overwritten in that case.
    var loadError: String?
    /// Screenshot / demo mode: sample data in memory, nothing is ever written to disk.
    let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
        if demo {
            data = DemoData.make()
            hasData = true
        } else if let raw = try? Data(contentsOf: Self.dataURL) {
            do {
                data = try JSONDecoder().decode(AppData.self, from: raw)
                hasData = true
            } catch {
                // Keep a copy of the unreadable file and refuse to save over it until the user imports or restores.
                let dir = Self.docs.appendingPathComponent("Backups", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let keep = dir.appendingPathComponent("unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? raw.write(to: keep, options: .atomic)
                data = AppData.fresh()
                hasData = false
                loadError = "IronPal couldn't read your saved data (\(error.localizedDescription)). Nothing was deleted: a copy is in Files → On My iPhone → IronPal → Backups. Import your latest backup to continue."
            }
        } else {
            data = AppData.fresh()
            hasData = false
        }
        if !demo, let raw = try? Data(contentsOf: Self.sessionURL) {
            live = try? JSONDecoder().decode(LiveSession.self, from: raw)
        }
        synced()
    }

    /// Keep the singletons that mirror settings in step with `data` (after load, change, undo, import).
    private func synced() {
        Library.shared.fixes = data.equipmentFixes ?? [:]
        Library.shared.custom = data.customExercises
        ThemeManager.shared.id = data.settings.theme
    }

    /// End the workout in progress, everywhere: timers, beeps, alerts, music, background audio, Live Activity.
    /// Every finish / discard / replace goes through here so nothing keeps "a workout is running" alive.
    func endSession() {
        if let s = session {
            SoundEngine.shared.cancel("rest")
            SoundEngine.cancelNotification("rest")
            for e in s.exercises {
                SoundEngine.shared.cancel("timed-\(e.id)")
                SoundEngine.cancelNotification("timed-\(e.id)")
            }
            SoundEngine.shared.cancel("iv")
            SoundEngine.cancelNotification("iv-end")
        }
        Music.shared.stop()
        SoundEngine.shared.release("workout")
        SoundEngine.shared.release("intervals")
        session = nil
        showPlayer = false
        LiveActivities.syncWorkout(nil)
    }

    // ------------------------------------------------------------ saving
    func save() {
        guard !demo else { hasData = true; return }
        do {
            let enc = JSONEncoder()
            let raw = try enc.encode(data)
            try raw.write(to: Self.dataURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            hasData = true
        } catch {
            toast = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private func saveSession() {
        guard !demo else { return }
        if let s = session, let raw = try? JSONEncoder().encode(s) {
            try? raw.write(to: Self.sessionURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: Self.sessionURL)
        }
    }

    /// Make a change, save it, remember how to undo it.
    func change(_ label: String, silent: Bool = false, _ f: (inout AppData) -> Void) {
        let before = data
        f(&data)
        guard data != before else { return }
        history.insert((label, Date(), before), at: 0)
        if history.count > 30 { history.removeLast() }
        synced()
        save()
        if !silent { toast = label }
        WidgetSync.schedule(self)
        Reminders.schedule(self)
    }

    func undo() {
        guard !history.isEmpty else { return }
        let h = history.removeFirst()
        data = h.before
        synced()
        save()
        toast = "Undone: \(h.label)"
    }

    // ------------------------------------------------------------ import / export
    func importFile(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: url)
        let d = try JSONDecoder().decode(AppData.self, from: raw)
        guard d.format == "ironpal-ios" else { throw NSError(domain: "IronPal", code: 1, userInfo: [NSLocalizedDescriptionKey: "That isn't an IronPal file."]) }
        let before = data
        data = d
        history.insert(("Import", Date(), before), at: 0)
        loadError = nil
        synced()
        save()
        let sets = d.workouts.reduce(0) { $0 + $1.sets.count }
        return "Imported \(d.workouts.count) workouts (\(sets) sets), \(d.routines.count) routine(s), \(d.food.logs.count) food entries."
    }

    /// A backup file for the share sheet (save to Files / iCloud Drive / Google Drive).
    func backupFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("IronPal-backup-\(Dates.today).json")
        var d = data
        d.exportedAt = Dates.iso(Date())
        guard let raw = try? JSONEncoder().encode(d) else { return nil }
        try? raw.write(to: url, options: .atomic)
        return url
    }

    /// Daily automatic copy kept in Documents/Backups (last 14), so a bad change can always be rolled back.
    func dailyBackup() {
        let dir = Self.docs.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ironpal-\(Dates.today).json")
        guard hasData, !demo, !FileManager.default.fileExists(atPath: url.path), let raw = try? JSONEncoder().encode(data) else { return }
        try? raw.write(to: url, options: .atomic)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("ironpal-") }.sorted()
        for f in files.dropLast(14) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
    }

    // ------------------------------------------------------------ handy reads
    var activeRoutine: Routine? { data.routines.first { $0.id == data.activeRoutineId } }
    var latestWeight: Double? { data.weights.sorted { $0.date < $1.date }.last?.kg ?? data.profile.weightKg }
    func nextRoutineId() -> Int { (data.routines.map(\.id).max() ?? 0) + 1 }
    func nextDayId() -> Int { (data.routines.flatMap { $0.days.map(\.id) }.max() ?? 0) + 1 }
    func nextPlannedId() -> Int { (data.routines.flatMap { $0.days.flatMap { $0.exercises.map(\.id) } }.max() ?? 0) + 1 }
    func nextFoodLogId() -> Int { (data.food.logs.map(\.id).max() ?? 0) + 1 }

    func isFavourite(_ id: Int) -> Bool { data.favourites.contains(id) }
    func toggleFavourite(_ id: Int) {
        change(isFavourite(id) ? "Removed from favourites" : "Added to favourites") { d in
            if let i = d.favourites.firstIndex(of: id) { d.favourites.remove(at: i) } else { d.favourites.append(id) }
        }
    }
}
