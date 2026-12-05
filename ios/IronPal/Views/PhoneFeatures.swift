import SwiftUI

/// Profile → Reminders.
struct RemindersView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let p = store.data.reminders
        Form {
            if !(p.training || p.water || p.weighIn || p.waist) {
                Section {
                    Button { usual() } label: { Label("Turn on the usual set", systemImage: "bell.badge") }
                } footer: { Text("Training 6 pm, water through the day, 7:30 am weigh-in, Sunday waist check. Change any of it below.") }
                .listRowBackground(Theme.card)
            }
            Section {
                Toggle("Training", isOn: bind(\.training))
                time("Time", \.trainingTime).disabled(!p.training).opacity(p.training ? 1 : 0.45)
            } footer: { Text("Skipped on days you've already trained.") }
            .listRowBackground(Theme.card)
            Section {
                Toggle("Water", isOn: bind(\.water))
                Text("At " + p.waterTimes.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            } footer: { Text("Stops for the day once you reach your water target.") }
            .listRowBackground(Theme.card)
            Section {
                Toggle("Morning weigh-in", isOn: bind(\.weighIn))
                time("Time", \.weighTime).disabled(!p.weighIn).opacity(p.weighIn ? 1 : 0.45)
                Toggle("Sunday waist check", isOn: bind(\.waist))
            } footer: { Text("Your lean bulk guard needs a weekly waist number and a few weigh-ins.") }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Reminders")
    }
    private func usual() {
        store.change("Reminders on") { d in d.reminders.training = true; d.reminders.water = true; d.reminders.weighIn = true; d.reminders.waist = true }
    }
    private func bind(_ k: WritableKeyPath<ReminderPrefs, Bool>) -> Binding<Bool> {
        Binding(get: { store.data.reminders[keyPath: k] }, set: { v in store.change("Reminders updated", silent: true) { $0.reminders[keyPath: k] = v } })
    }
    private func time(_ label: String, _ k: WritableKeyPath<ReminderPrefs, String>) -> some View {
        DatePicker(label, selection: Binding(get: {
            let hm = store.data.reminders[keyPath: k].split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: hm.first ?? 18, minute: hm.last ?? 0, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            store.change("Reminder time updated", silent: true) { $0.reminders[keyPath: k] = String(format: "%02d:%02d", c.hour ?? 18, c.minute ?? 0) }
        }), displayedComponents: .hourAndMinute)
    }
}

/// Profile → Widgets, Siri + Action button: what the phone can do with IronPal, with live previews.
struct PhoneFeaturesView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let snap = WidgetSync.snapshot(store)
        List {
            Section("Home Screen widgets") {
                HStack(spacing: 12) {
                    preview { TodaySmallView(s: snap) }.frame(width: 150, height: 150)
                    preview { WaterSmallView(s: snap) }.frame(width: 150, height: 150)
                }
                .frame(maxWidth: .infinity)
                preview { TodayMediumView(s: snap) }.frame(height: 150)
                Text("Long-press the Home Screen → Edit → Add Widget → IronPal. The buttons work right on the widget.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section("Lock Screen + StandBy") {
                HStack(spacing: 18) {
                    LockCircularView(s: snap).frame(width: 64, height: 64)
                    LockRectView(s: snap).frame(width: 170, alignment: .leading)
                }
                Text("Long-press the Lock Screen → Customize → Lock Screen → add IronPal. The small widgets also show in StandBy while charging.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section("Live Activities") {
                WorkoutActivityView(title: "Push", accentHex: Theme.accentHex,
                                    state: .init(exercise: "Dumbbell Bench Press", detail: "Set 3 of 4 · 10 reps × 17.5 kg", restStart: Date(), restEnd: Date().addingTimeInterval(90), nextUp: "Set 4", doneSets: 7, totalSets: 16))
                    .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 18))
                Text("Start a workout or a fast: the rest timer and set show on the Lock Screen and in the Dynamic Island. Turn on in Settings → IronPal → Live Activities if they don't appear.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section("Siri + Action button") {
                ForEach(["“Log water in IronPal”", "“What's left today in IronPal”", "“Start my workout in IronPal”", "“Log my weight in IronPal”"], id: \.self) { Text($0).font(.subheadline) }
                Text("Action button: Settings → Action Button → Shortcut → pick an IronPal action (Log water is handy).").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section("Control Center") {
                Text("Swipe down → + → Add a Control → IronPal: Log water, Start workout. They also work on the Lock Screen corners.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section("Search") {
                Text("Every exercise is in iPhone search: swipe down on the Home Screen and type e.g. “goblet squat”.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Widgets, Siri + more")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func preview<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        v().padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(WidgetPalette.bg, in: RoundedRectangle(cornerRadius: 22))
    }
}

/// Shown once after an update that adds features.
struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss
    static let version = "2026-12-phase5"
    static var shouldShow: Bool {
        !Shots.isDemo && UserDefaults.standard.string(forKey: "whatsnew.seen") != version
    }
    var body: some View {
        NavigationStack {
            List {
                row("square.grid.2x2", "Widgets", "Calories, protein, water and today's workout on your Home and Lock Screen, with buttons.")
                row("platter.filled.top.and.arrow.up.iphone", "Live Activities", "Rest timer and current set on the Lock Screen and Dynamic Island. Fasting too.")
                row("mic", "Siri + Action button", "“Log water in IronPal”, “What's left today”, “Start my workout”.")
                row("switch.2", "Control Center", "Log water or start a workout from Control Center.")
                row("sparkles", "Claude, one tap", "Recipes, a week's meal plan and the grocery list from Claude, saved straight into IronPal.")
                row("bell", "Reminders", "Training, water, weigh-in and waist reminders that know what you've done.")
                row("photo.on.rectangle", "Progress photos", "Side-by-side or slider compare. Stay on this phone.")
                row("square.and.arrow.up", "Share cards", "Share a workout, your week, recovery or today's food as an image.")
            }
            .themedList()
            .navigationTitle("New in IronPal")
            .toolbar { Button("Got it") { UserDefaults.standard.set(Self.version, forKey: "whatsnew.seen"); dismiss() }.bold() }
        }
    }
    private func row(_ icon: String, _ t: String, _ d: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.accentSoft).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.headline); Text(d).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.card)
    }
}
