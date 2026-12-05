import SwiftUI
import UniformTypeIdentifiers

struct ProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var shareURL: URL?
    @State private var confirmImport: URL?

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Ask Claude") {
                NavigationLink { ClaudeHubView() } label: { Label("Claude: recipes, meal plan, groceries, training", systemImage: "sparkles") }
            }
            .listRowBackground(Theme.card)
            Section("iPhone") {
                NavigationLink { PhoneFeaturesView() } label: { Label("Widgets, Siri, Live Activities", systemImage: "square.grid.2x2") }
                NavigationLink { RemindersView() } label: { Label("Reminders", systemImage: "bell") }
            }
            .listRowBackground(Theme.card)
            Section("Appearance") {
                ThemePicker()
            }
            .listRowBackground(Theme.card)
            Section("You") {
                LabeledContent("Name") { TextField("Your name", text: $store.data.profile.name).multilineTextAlignment(.trailing) }
                Picker("Goal", selection: Binding(get: { store.data.profile.goal ?? "build_muscle" }, set: { v in store.change("Goal updated", silent: true) { $0.profile.goal = v } })) {
                    Text("Build muscle").tag("build_muscle"); Text("Lose weight").tag("lose_weight"); Text("Toned").tag("toned")
                    Text("Strength").tag("strength"); Text("Endurance").tag("endurance")
                }
                Picker("Level", selection: Binding(get: { store.data.profile.level ?? "beginner" }, set: { v in store.change("Level updated", silent: true) { $0.profile.level = v } })) {
                    Text("Beginner").tag("beginner"); Text("Intermediate").tag("intermediate"); Text("Advanced").tag("advanced")
                }
                Stepper("Days a week: \(store.data.profile.daysPerWeek ?? 3)", value: Binding(get: { store.data.profile.daysPerWeek ?? 3 }, set: { v in store.change("Days updated", silent: true) { $0.profile.daysPerWeek = v } }), in: 1...7)
                Stepper("Session: \(store.data.profile.sessionMinutes ?? 45) min", value: Binding(get: { store.data.profile.sessionMinutes ?? 45 }, set: { v in store.change("Session length updated", silent: true) { $0.profile.sessionMinutes = v } }), in: 10...180, step: 5)
                HStack {
                    Text("Height")
                    Spacer()
                    TextField("cm", value: heightBinding, format: .number.precision(.fractionLength(0...1))).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(width: 80)
                    Text("cm").foregroundStyle(.secondary)
                }
                NavigationLink("Focus areas: \(store.data.profile.focusAreas.joined(separator: ", "))") { FocusPicker() }
                Picker("Sex (for BMR)", selection: sexBinding) { Text("Male").tag("male"); Text("Female").tag("female"); Text("Other").tag("other") }
                DatePicker("Birth date", selection: birthBinding, in: ...Date(), displayedComponents: .date)
                NavigationLink { BodyWeightQuick() } label: { LabeledContent("Weight", value: store.latestWeight.map { "\(fmt($0, 1)) kg" } ?? "add") }
                TextField("Injuries or limits (e.g. left shoulder)", text: injuriesBinding, axis: .vertical)
            }
            .listRowBackground(Theme.card)
            Section {
                BodyNumbersCard().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            .listRowBackground(Theme.card)
            Section("Equipment") {
                Picker("Training at", selection: Binding(get: { store.data.equipment.active }, set: { v in store.change("Now using \(v) kit") { $0.equipment.active = v } })) {
                    ForEach(store.data.equipment.profiles.keys.sorted(), id: \.self) { Text($0) }
                }
                ForEach(store.data.equipment.profiles.keys.sorted(), id: \.self) { k in
                    NavigationLink("Edit \(k)") { EquipmentEditor(name: k) }
                }
            }
            .listRowBackground(Theme.card)
            Section("Workout sounds") {
                Toggle("Rest timer beeps", isOn: $store.data.settings.restBeep)
                Toggle("Vibrate", isOn: $store.data.settings.vibrate)
                Toggle("Spoken cues", isOn: $store.data.settings.tempoVoice)
                Toggle("Keep screen on", isOn: $store.data.settings.keepAwake)
                Toggle("Start rest timer after each set", isOn: $store.data.settings.autoRestTimer)
                Stepper("Superset switch: \(store.data.settings.supersetRestSeconds) s", value: $store.data.settings.supersetRestSeconds, in: 0...60, step: 5)
                Picker("With my music", selection: $store.data.settings.soundMode) {
                    Text("Beep loud over it").tag("loud"); Text("Lower my music").tag("duck"); Text("Soft beeps").tag("soft")
                }
                Button("Test beep") {
                    SoundEngine.shared.configureSession(mode: store.data.settings.soundMode)
                    SoundEngine.shared.hold("test")
                    SoundEngine.shared.schedule(SoundEngine.countdown(end: Date().addingTimeInterval(3.2), endTimes: 2), group: "test")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { SoundEngine.shared.release("test") }
                }
            }
            .listRowBackground(Theme.card)
            Section("Food") {
                Picker("Goal", selection: $store.data.food.prefs.mode) {
                    Text("Lean bulk").tag("lean_bulk"); Text("Recomp").tag("maintain"); Text("Cut").tag("cut")
                }
                NavigationLink("Veg days: \(store.data.food.prefs.vegDays.count == 7 ? "every day" : store.data.food.prefs.vegDays.joined(separator: ", "))") { VegDaysPicker() }
                Toggle("Eggs ok on veg days", isOn: $store.data.food.prefs.eggsOnVegDays)
            }
            .listRowBackground(Theme.card)
            Section("Your data") {
                if let s = store.backupFile() {
                    ShareLink(item: s) { Label("Back up now (save to Files / Drive)", systemImage: "square.and.arrow.up") }
                }
                Button { importing = true } label: { Label("Import a backup / export", systemImage: "square.and.arrow.down") }
                NavigationLink { RecentChanges() } label: { Label("Recent changes (undo)", systemImage: "arrow.uturn.backward") }
                Text("A copy is also saved every day in Files → On My iPhone → IronPal → Backups.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
            Section {
                Text("IronPal \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · \(Library.shared.all.count) exercises · exercise pictures from wger.de / free-exercise-db (CC licences)").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Profile")
        .toolbar { Button("Done") { store.save(); SoundEngine.shared.configureSession(mode: store.data.settings.soundMode); dismiss() } }
        .onDisappear { store.save() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in if case .success(let u) = r { confirmImport = u } }
        .confirmationDialog("Replace everything on this phone with that file?", isPresented: Binding(get: { confirmImport != nil }, set: { if !$0 { confirmImport = nil } }), titleVisibility: .visible) {
            Button("Replace (you can undo)", role: .destructive) {
                if let u = confirmImport { do { store.toast = try store.importFile(u) } catch { store.toast = "Couldn't import: \(error.localizedDescription)" } }
            }
        }
    }
}

extension ProfileView {
    var heightBinding: Binding<Double?> {
        Binding(get: { store.data.profile.heightCm }, set: { v in
            guard let v, v >= 120, v <= 230 else { return }
            store.change("Height updated", silent: true) { $0.profile.heightCm = v }
        })
    }
    var sexBinding: Binding<String> {
        Binding(get: { store.data.profile.sex ?? "male" }, set: { v in store.change("Updated", silent: true) { $0.profile.sex = v } })
    }
    var birthBinding: Binding<Date> {
        Binding(get: { store.data.profile.birthDate.flatMap(Dates.day) ?? Calendar.current.date(byAdding: .year, value: -25, to: Date())! },
                set: { v in store.change("Birth date updated", silent: true) { $0.profile.birthDate = Dates.dayString(v) } })
    }
    var injuriesBinding: Binding<String> {
        Binding(get: { store.data.profile.injuries.joined(separator: "; ") },
                set: { v in store.change("Injuries updated", silent: true) { $0.profile.injuries = v.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } } })
    }
}

/// Profile → Weight: today's weigh-in.
struct BodyWeightQuick: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var kg = 70.0
    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("kg", value: $kg, format: .number.precision(.fractionLength(0...1))).keyboardType(.decimalPad).font(.title.bold())
                    Text("kg").foregroundStyle(.secondary)
                }
                Stepper("±0.1 kg", value: $kg, in: 30...250, step: 0.1)
            } footer: { Text("Saved as today's weigh-in. See the trend in Progress → Body.") }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Weight today")
        .toolbar {
            Button("Save") {
                let day = Dates.today
                store.change("Weight \(fmt(kg, 1)) kg saved") { d in
                    d.weights.removeAll { $0.date == day }
                    d.weights.append(WeightEntry(date: day, kg: (kg * 10).rounded() / 10))
                    d.profile.weightKg = (kg * 10).rounded() / 10
                }
                dismiss()
            }.bold()
        }
        .onAppear { kg = store.latestWeight ?? 70 }
    }
}

struct FocusPicker: View {
    @Environment(AppStore.self) private var store
    let all = ["abs", "biceps", "triceps", "shoulders", "chest", "back", "legs", "glutes"]
    var body: some View {
        List(all, id: \.self) { f in
            Button {
                store.change("Focus updated", silent: true) { d in
                    if let i = d.profile.focusAreas.firstIndex(of: f) { d.profile.focusAreas.remove(at: i) } else { d.profile.focusAreas.append(f) }
                }
            } label: {
                HStack { Text(f.capitalized); Spacer(); if store.data.profile.focusAreas.contains(f) { Image(systemName: "checkmark") } }
            }
            .foregroundStyle(.primary)
        }
        .themedList()
        .navigationTitle("Focus areas")
    }
}

struct VegDaysPicker: View {
    @Environment(AppStore.self) private var store
    let days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    var body: some View {
        List(days, id: \.self) { d in
            Button {
                store.change("Veg days updated", silent: true) { data in
                    if let i = data.food.prefs.vegDays.firstIndex(of: d) { data.food.prefs.vegDays.remove(at: i) } else { data.food.prefs.vegDays.append(d) }
                }
            } label: {
                HStack { Text(d.capitalized); Spacer(); if store.data.food.prefs.vegDays.contains(d) { Image(systemName: "leaf.fill").foregroundStyle(Theme.good) } }
            }
            .foregroundStyle(.primary)
        }
        .themedList()
        .navigationTitle("Veg days")
    }
}

struct EquipmentEditor: View {
    @Environment(AppStore.self) private var store
    var name: String
    @State private var newWeight = 5.0

    var body: some View {
        let p = store.data.equipment.profiles[name] ?? EqProfile(items: [], dumbbell: nil, kettlebellKg: [], barbellMaxKg: nil, notes: "")
        List {
            Section("What you have") {
                ForEach(EquipmentKit.keys.filter { !EquipmentKit.optional.contains($0) }, id: \.self) { k in
                    Button {
                        store.change("\(name) kit updated", silent: true) { d in
                            var q = d.equipment.profiles[name] ?? p
                            if let i = q.items.firstIndex(of: k) { q.items.remove(at: i) } else { q.items.append(k); q.items.sort() }
                            d.equipment.profiles[name] = q
                        }
                    } label: {
                        HStack {
                            Text("\(EquipmentKit.labels[k]?.1 ?? "") \(EquipmentKit.label(k))")
                            Spacer()
                            if p.items.contains(k) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            .listRowBackground(Theme.card)
            if p.items.contains("dumbbell") {
                Section("Dumbbell pairs (kg)") {
                    Text(EquipmentKit.dumbbellWeights(p).map { fmt($0) }.joined(separator: ", ").ifEmpty("None yet"))
                    Stepper("Add \(fmt(newWeight)) kg", value: $newWeight, in: 0.5...80, step: 0.5)
                    Button("Add pair") {
                        store.change("Added \(fmt(newWeight)) kg dumbbells") { d in
                            var q = d.equipment.profiles[name] ?? p
                            var pairs = q.dumbbell?.type == "fixed" ? (q.dumbbell?.pairsKg ?? []) : []
                            if !pairs.contains(newWeight) { pairs.append(newWeight) }
                            q.dumbbell = DumbbellSpec(type: "fixed", pairsKg: pairs.sorted(), minKg: nil, maxKg: nil, stepKg: nil)
                            d.equipment.profiles[name] = q
                        }
                    }
                    Button("Clear dumbbell weights", role: .destructive) {
                        store.change("Cleared dumbbell weights") { d in d.equipment.profiles[name]?.dumbbell = nil }
                    }
                }
                .listRowBackground(Theme.card)
            }
            if p.items.contains("kettlebell") {
                Section("Kettlebells (kg)") {
                    Text(p.kettlebellKg.map { fmt($0) }.joined(separator: ", ").ifEmpty("None yet"))
                    Stepper("Add \(fmt(newWeight)) kg", value: $newWeight, in: 2...48, step: 2)
                    Button("Add kettlebell") {
                        store.change("Added \(fmt(newWeight)) kg kettlebell") { d in
                            var q = d.equipment.profiles[name] ?? p
                            if !q.kettlebellKg.contains(newWeight) { q.kettlebellKg.append(newWeight); q.kettlebellKg.sort() }
                            d.equipment.profiles[name] = q
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            Section("Notes") {
                TextField("Notes", text: Binding(get: { p.notes }, set: { v in store.change("Notes", silent: true) { $0.equipment.profiles[name]?.notes = v } }), axis: .vertical)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle(name)
    }
}

extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

struct RecentChanges: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        List {
            if store.history.isEmpty { Text("No changes since the app opened.").foregroundStyle(.secondary) }
            ForEach(Array(store.history.enumerated()), id: \.offset) { i, h in
                HStack {
                    VStack(alignment: .leading) {
                        Text(h.label).font(.subheadline)
                        Text(h.at.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if i == 0 { Button("Undo") { store.undo() }.buttonStyle(.bordered) }
                }
            }
        }
        .themedList()
        .navigationTitle("Recent changes")
    }
}
