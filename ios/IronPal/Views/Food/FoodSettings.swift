import SwiftUI

/// Food → ⋯ → Targets + food settings. Every number editable; today's targets explained line by line.
struct FoodSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = Targets.make(store, day: Dates.today)
        let o = store.data.food.prefs.overrides
        Form {
            Section {
                Picker("Goal", selection: modeBinding) {
                    Text("Lean bulk").tag("lean_bulk"); Text("Recomp").tag("maintain"); Text("Cut").tag("cut")
                }
                .pickerStyle(.segmented)
                Text(Targets.mode(store.data).blurb).font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)

            Section("Today's targets") {
                row("Resting burn (BMR)", t.bmr.map { "\(Int($0)) kcal" } ?? "add birth date, height, weight", "Mifflin-St Jeor formula")
                row("Maintenance", "\(Int(t.maintenance)) kcal", t.maintenanceSource)
                row("\(Targets.mode(store.data).label), \(t.dayType) day", "\(t.pct >= 0 ? "+" : "")\(fmt(t.pct, 1))%")
                if t.cardioKcal > 0 { row("Cardio add-back", "+\(Int(t.cardioAdded)) kcal", "of \(Int(t.cardioKcal)) kcal burned") }
                row("Calories", "\(Int(t.kcal)) kcal").bold()
                row("Protein", "\(Int(t.protein)) g", "\(fmt(o["protein_g_per_kg"] ?? Targets.mode(store.data).protein, 1)) g per kg")
                row("Fat · Carbs", "\(Int(t.fat)) g · \(Int(t.carbs)) g")
                ForEach(t.guardrails, id: \.self) { g in Label(g, systemImage: "shield.lefthalf.filled").font(.caption).foregroundStyle(Theme.warn) }
            }
            .listRowBackground(Theme.card)

            Section {
                stepper("Protein", key: "protein_g_per_kg", def: Targets.mode(store.data).protein, range: 1.6...3, step: 0.1, unit: "g/kg")
                stepper("Fat", key: "fat_pct", def: 25, range: 15...35, step: 1, unit: "% of kcal")
                stepper("Cardio add-back", key: "cardio_addback_pct", def: Targets.mode(store.data).addback * 100, range: 0...100, step: 25, unit: "%")
                stepper("Maintenance", key: "maintenance_kcal", def: t.maintenance, range: 1200...5000, step: 50, unit: "kcal")
                stepper("Water", key: "water_ml", def: 2000, range: 1000...5000, step: 250, unit: "ml")
                stepper("Sodium limit", key: "sodium_max_mg", def: 2000, range: 1000...3000, step: 100, unit: "mg")
                if !o.isEmpty {
                    Button("Reset to starting defaults", role: .destructive) { store.change("Food targets reset") { $0.food.prefs.overrides = [:] } }
                }
            } header: { Text("Adjust") } footer: { Text("Guardrails always apply: calories never below BMR or more than 20% under maintenance, protein never under 1.6 g/kg.") }
            .listRowBackground(Theme.card)

            if let a = Adaptive.estimate(store.data) {
                Section {
                    row("From your logs", "\(Int(a.kcal)) kcal", "\(a.days) days logged, \(a.weighIns) weigh-ins, weight \(a.slopeKgPerWeek >= 0 ? "+" : "")\(fmt(a.slopeKgPerWeek, 2)) kg/week")
                    row("Formula", "\(Int(t.maintenance)) kcal")
                    Button("Use \(Int(a.kcal)) kcal as my maintenance") { store.change("Maintenance set to \(Int(a.kcal)) kcal") { $0.food.prefs.overrides["maintenance_kcal"] = a.kcal } }
                } header: { Text("Your real maintenance") } footer: { Text("Average intake minus weight change (7,700 kcal per kg). An estimate: needs honest logging.") }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    Text("After 14 days of logging and 4 weigh-ins (last 4 weeks), IronPal estimates your real maintenance here.").font(.caption).foregroundStyle(.secondary)
                } header: { Text("Your real maintenance") }
                .listRowBackground(Theme.card)
            }
            if let off = o["kcal_offset"], off != 0 {
                Section {
                    row("Check-in adjustment", "\(off > 0 ? "+" : "")\(Int(off)) kcal")
                    Button("Remove adjustment", role: .destructive) { store.change("Adjustment removed") { $0.food.prefs.overrides.removeValue(forKey: "kcal_offset") } }
                }
                .listRowBackground(Theme.card)
            }

            Section("Eating pattern") {
                Toggle("Fasting timer on the Today screen", isOn: fastingBinding)
                NavigationLink("Veg days: \(vegText)") { VegDaysPicker() }
                Toggle("Eggs ok on veg days", isOn: eggsBinding)
                Picker("Activity (for maintenance)", selection: activityBinding) {
                    ForEach(["sedentary", "light", "moderate", "very", "extra"], id: \.self) { k in Text(activityText(k)).tag(k) }
                }
            }
            .listRowBackground(Theme.card)

            Section {
                TextField("Cooking style, e.g. South Indian home cooking", text: textBinding(\.cuisine))
                TextField("Where you shop, e.g. your city", text: textBinding(\.shopsIn))
                NavigationLink("Kitchen: \(store.data.food.prefs.kitchen.isEmpty ? "not set" : store.data.food.prefs.kitchen.joined(separator: ", "))") { KitchenPicker() }
            } header: { Text("For Claude's recipes") } footer: { Text("Only used in what IronPal sends to Claude, so recipes fit how and where you cook.") }
            .listRowBackground(Theme.card)

            Section("Where the numbers come from") {
                Text("Foods: Singapore FoodID (HPB), IFCT 2017 (NIN India), USDA FoodData Central, Open Food Facts (ODbL), your labels.").font(.caption)
                ForEach(Array(Set(t.refs.values.map(\.title))).sorted(), id: \.self) { title in
                    if let r = t.refs.values.first(where: { $0.title == title }), let u = r.url, let url = URL(string: u) {
                        Link(title, destination: url).font(.caption)
                    } else { Text(title).font(.caption) }
                }
                Text("Estimates for a healthy adult, not medical advice.").font(.caption2).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Food targets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
    }

    private func textBinding(_ k: WritableKeyPath<FoodPrefs, String>) -> Binding<String> {
        Binding(get: { store.data.food.prefs[keyPath: k] }, set: { v in store.change("Updated", silent: true) { $0.food.prefs[keyPath: k] = v } })
    }
    private var fastingBinding: Binding<Bool> {
        Binding(get: { store.data.food.fastingOn }, set: { v in store.change(v ? "Fasting timer on" : "Fasting timer off", silent: true) { $0.food.fastingOn = v } })
    }
    private var modeBinding: Binding<String> {
        Binding(get: { store.data.food.prefs.mode },
                set: { v in
                    let name = Targets.modes[v]?.label ?? v
                    store.change("Goal: " + name) { $0.food.prefs.mode = v }
                })
    }
    private var eggsBinding: Binding<Bool> {
        Binding(get: { store.data.food.prefs.eggsOnVegDays },
                set: { v in store.change(v ? "Eggs ok on veg days" : "No eggs on veg days", silent: true) { $0.food.prefs.eggsOnVegDays = v } })
    }
    private var activityBinding: Binding<String> {
        Binding(get: { BodyStats.activityKey(store.data.profile) },
                set: { v in store.change("Activity updated", silent: true) { $0.profile.activityLevel = v } })
    }
    private func activityText(_ k: String) -> String { k.capitalized + " · " + (BodyStats.activity[k]?.1 ?? "") }
    private var vegText: String {
        let v = store.data.food.prefs.vegDays
        return v.count == 7 ? "every day" : v.isEmpty ? "none" : v.map { $0.capitalized }.joined(separator: ", ")
    }
    private func row(_ l: String, _ v: String, _ sub: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l)
                if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(v).monospacedDigit().foregroundStyle(.secondary)
        }
    }
    private func stepper(_ l: String, key: String, def: Double, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        let v = store.data.food.prefs.overrides[key] ?? def
        let b = Binding<Double>(get: { v }, set: { x in
            let r = (x * 10).rounded() / 10
            store.change(l + " updated", silent: true) { $0.food.prefs.overrides[key] = r }
        })
        return Stepper(value: b, in: range, step: step) {
            HStack {
                Text(l)
                Spacer()
                Text("\(fmt(v, 1)) \(unit)").monospacedDigit().foregroundStyle(store.data.food.prefs.overrides[key] == nil ? .secondary : Theme.accentSoft)
            }
        }
    }
}

struct KitchenPicker: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        List(Kitchen.all, id: \.self) { k in
            Button {
                store.change("Kitchen updated", silent: true) { d in
                    if let i = d.food.prefs.kitchen.firstIndex(of: k) { d.food.prefs.kitchen.remove(at: i) } else { d.food.prefs.kitchen.append(k) }
                }
            } label: {
                HStack { Text(k); Spacer(); if store.data.food.prefs.kitchen.contains(k) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } }
            }
            .foregroundStyle(.primary)
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Kitchen")
    }
}
