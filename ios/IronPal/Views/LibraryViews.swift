import SwiftUI

struct LibraryTab: View {
    @Environment(AppStore.self) private var store
    @Binding var showProfile: Bool
    @State private var f = Search.Filter()
    @State private var results: [LibExercise] = []
    @State private var limit = 60
    @State private var newExercise = false
    @State private var shotDetail: Int?

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Toggle("My kit", isOn: $f.canDoOnly).toggleStyle(.button)
                        Toggle("★ Favourites", isOn: $f.favouritesOnly).toggleStyle(.button)
                        Menu(f.muscle.isEmpty ? "Muscle" : f.muscle) {
                            Button("Any") { f.muscle = "" }
                            ForEach(Recovery.groups + ["Lower back", "Middle back", "Adductors", "Abductors", "Neck"], id: \.self) { m in Button(m) { f.muscle = m } }
                        }
                        Menu(f.type.isEmpty ? "Type" : f.type.capitalized) {
                            Button("Any") { f.type = "" }
                            ForEach(["strength", "bodyweight", "cardio", "plyometric", "stretching"], id: \.self) { t in Button(t.capitalized) { f.type = t } }
                        }
                        Menu(f.equipment.isEmpty ? "Kit" : EquipmentKit.label(f.equipment)) {
                            Button("Any") { f.equipment = "" }
                            ForEach(EquipmentKit.keys, id: \.self) { k in Button(EquipmentKit.label(k)) { f.equipment = k } }
                        }
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
            .listRowBackground(Theme.card)
            if f.query.isEmpty && f.muscle.isEmpty && f.type.isEmpty && f.equipment.isEmpty && !f.favouritesOnly {
                let recent = recentExercises()
                if !recent.isEmpty {
                    Section("Recent") {
                        ForEach(recent) { ex in NavigationLink { ExerciseDetail(id: ex.id) } label: { ExerciseRow(ex: ex) } }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            Section("\(results.count) exercises") {
                ForEach(results.prefix(limit)) { ex in
                    NavigationLink { ExerciseDetail(id: ex.id) } label: { ExerciseRow(ex: ex) }
                }
                if results.count > limit {
                    Button("Show more") { limit += 80 }
                }
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .listStyle(.insetGrouped)
        .searchable(text: $f.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Try: lower abs, dumbbell chest, hiit")
        .navigationTitle("Exercises")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { newExercise = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add my own exercise")
            }
            ToolbarItem(placement: .topBarTrailing) { ProfileButton(show: $showProfile) }
        }
        .sheet(isPresented: $newExercise) { CustomExerciseEditor() }
        .navigationDestination(item: $shotDetail) { ExerciseDetail(id: $0) }
        .onAppear { if Shots.wants("exercises.detail") { shotDetail = 79 } else if Shots.wants("exercises.new") { newExercise = true } }
        .task(id: key) {
            try? await Task.sleep(for: .milliseconds(200))
            run()
        }
    }

    /// the last 6 different exercises you logged
    private func recentExercises() -> [LibExercise] {
        var seen = Set<Int>(), out: [LibExercise] = []
        for w in store.data.workouts.sorted(by: { $0.startDate > $1.startDate }) {
            for s in w.sets.reversed() where !seen.contains(s.exerciseId) {
                seen.insert(s.exerciseId)
                if let ex = Library.shared[s.exerciseId] { out.append(ex) }
                if out.count >= 6 { return out }
            }
        }
        return out
    }

    private var key: String { "\(store.data.customExercises.count)|\(f.query)|\(f.muscle)|\(f.type)|\(f.equipment)|\(f.canDoOnly)|\(f.favouritesOnly)|\(store.data.equipment.active)|\(store.data.favourites.count)" }

    private func run() {
        let focusMap = ["abs": ["Abs"], "biceps": ["Biceps"], "triceps": ["Triceps"], "shoulders": ["Shoulders"], "chest": ["Chest"],
                        "back": ["Lats", "Traps"], "legs": ["Quads", "Hamstrings", "Calves"], "glutes": ["Glutes"]]
        let focus = Set(store.data.profile.focusAreas.flatMap { focusMap[$0] ?? [] })
        results = Search.search(f, profile: store.data.equipment.current, favourites: Set(store.data.favourites), focus: focus)
        limit = 60
    }
}

struct ExerciseDetail: View {
    @Environment(AppStore.self) private var store
    var id: Int
    @State private var fixKit = false

    var body: some View {
        if let ex = Library.shared[id] {
            let req = Library.shared.required(ex)
            let prof = store.data.equipment.current
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ExerciseDemo(exerciseId: id, height: 300)
                    HStack(spacing: 6) {
                        Pill(text: ex.type.capitalized)
                        if !ex.level.isEmpty { Pill(text: ex.level.capitalized) }
                        if !ex.mechanic.isEmpty { Pill(text: ex.mechanic.capitalized) }
                        Spacer()
                        Button { store.toggleFavourite(id) } label: {
                            Image(systemName: store.isFavourite(id) ? "star.fill" : "star").font(.title3).foregroundStyle(.yellow)
                        }
                    }
                    FormTipsCard(ex: ex)
                    Card {
                        Text("Muscles").font(.headline)
                        HStack(alignment: .center, spacing: 14) {
                            MusclesFigure(primary: ex.rprimary, secondary: ex.rsecondary).frame(height: 150)
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Main", systemImage: "circle.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                                Text(ex.primary.joined(separator: ", ")).font(.subheadline)
                                if !ex.secondary.isEmpty {
                                    Label("Also", systemImage: "circle.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.accentSoft)
                                    Text(ex.secondary.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Card {
                        HStack {
                            Text("Kit").font(.headline)
                            Spacer()
                            Text(EquipmentKit.canDo(req, prof) ? "You can do this with \(store.data.equipment.active)" : "Not with \(store.data.equipment.active)")
                                .font(.caption).foregroundStyle(EquipmentKit.canDo(req, prof) ? Theme.good : Theme.warn)
                        }
                        if req.isEmpty { Text("No equipment").font(.subheadline) }
                        ForEach(req.sorted(), id: \.self) { k in
                            Label(EquipmentKit.label(k), systemImage: EquipmentKit.missing([k], prof).isEmpty ? "checkmark.circle.fill" : "xmark.circle")
                                .font(.subheadline).foregroundStyle(EquipmentKit.missing([k], prof).isEmpty ? Theme.good : .secondary)
                        }
                        Button("This is wrong: fix the kit") { fixKit = true }.font(.caption)
                    }
                    if !ex.steps.isEmpty {
                        Card {
                            Text("How to do it").font(.headline)
                            ForEach(Array(ex.steps.enumerated()), id: \.offset) { i, s in
                                HStack(alignment: .top, spacing: 10) {
                                    Text("\(i + 1)").font(.subheadline.bold()).foregroundStyle(Theme.accent).frame(width: 18)
                                    Text(s).font(.subheadline)
                                }
                            }
                        }
                    }
                    history(ex)
                    if !ex.license.isEmpty { Text("Picture and text: \(ex.license)\(ex.author.isEmpty ? "" : " · \(ex.author)")").font(.caption2).foregroundStyle(.secondary) }
                }
                .padding()
            }
            .themedScreen()
            .navigationTitle(ex.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $fixKit) { KitFixSheet(ex: ex) }
        } else {
            Text("Exercise not found")
        }
    }

    @ViewBuilder private func history(_ ex: LibExercise) -> some View {
        let mine = store.data.workouts.filter { w in w.sets.contains { $0.exerciseId == ex.id } }.sorted { $0.startDate > $1.startDate }
        if !mine.isEmpty {
            Card {
                Text("Your history").font(.headline)
                ForEach(mine.prefix(6)) { w in
                    let sets = w.sets.filter { $0.exerciseId == ex.id }
                    HStack(alignment: .top) {
                        Text(Dates.pretty(w.day)).font(.subheadline).frame(width: 90, alignment: .leading)
                        Text(sets.map(setText).joined(separator: "  ")).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                let t = Analytics.trend(ex.id, store.data.workouts)
                if t.count >= 2 { TrendChart(points: t).frame(height: 120) }
            }
        }
    }
}

func setText(_ s: LoggedSet) -> String {
    if let r = s.reps { return s.weightKg.map { "\(fmt($0))×\(fmt(r))" } ?? "\(fmt(r))" }
    if let sec = s.seconds { return sec >= 120 ? "\(fmt(sec / 60, 1)) min" : "\(fmt(sec)) s" }
    if let m = s.metres { return "\(fmt(m / 1000, 2)) km" }
    return "–"
}

struct KitFixSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var ex: LibExercise
    @State private var sel = Set<String>()
    var body: some View {
        NavigationStack {
            List(EquipmentKit.keys.filter { !EquipmentKit.optional.contains($0) }, id: \.self) { k in
                Button {
                    if sel.contains(k) { sel.remove(k) } else { sel.insert(k) }
                } label: {
                    HStack { Text(EquipmentKit.label(k)); Spacer(); if sel.contains(k) { Image(systemName: "checkmark") } }
                }
                .foregroundStyle(.primary)
            }
            .themedList()
            .navigationTitle("What \(ex.name) needs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Save") {
                    store.change("Kit fixed for \(ex.name)") { d in
                        var f = d.equipmentFixes ?? [:]
                        f[String(ex.id)] = sel.sorted()
                        d.equipmentFixes = f
                    }
                    dismiss()
                }
            }
            .onAppear { sel = Set(Library.shared.required(ex)) }
        }
    }
}

/// Swap: tap a suggestion to see it big (picture plays, how-to), then swap. ✓ swaps straight away.
struct SwapSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var exerciseId: Int
    var onPick: (LibExercise) -> Void
    @State private var anyKit = false
    @State private var preview: Int?
    @State private var query = ""

    var body: some View {
        NavigationStack {
            let alts = query.isEmpty
                ? Search.alternatives(exerciseId, profile: anyKit ? nil : store.data.equipment.current, limit: 25)
                : Search.rank(query, Library.shared.all, canDo: { EquipmentKit.canDo(Library.shared.required($0), store.data.equipment.current) }).prefix(40).map { $0.1 }
            Group {
                if let p = preview, let i = alts.firstIndex(where: { $0.id == p }) {
                    previewView(alts, i)
                } else {
                    List {
                        Toggle("Show moves for any kit", isOn: $anyKit)
                        ForEach(alts) { a in
                            HStack {
                                Button { withAnimation { preview = a.id } } label: { ExerciseRow(ex: a) }.buttonStyle(.plain)
                                Button { pick(a) } label: { Image(systemName: "checkmark.circle").font(.title2) }
                                    .buttonStyle(.borderless).accessibilityLabel("Swap for \(a.name)")
                            }
                        }
                    }
                    .themedList()
                    .searchable(text: $query, prompt: "Search any exercise")
                }
            }
            .navigationTitle("Swap \(Library.shared[exerciseId]?.name ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }

    private func previewView(_ alts: [LibExercise], _ i: Int) -> some View {
        let a = alts[i]
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExerciseDemo(exerciseId: a.id, height: 340)
                HStack {
                    Button { preview = alts[max(0, i - 1)].id } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.disabled(i == 0).accessibilityLabel("Previous")
                    Spacer()
                    Text(a.name).font(.title3.bold()).multilineTextAlignment(.center)
                    Spacer()
                    Button { preview = alts[min(alts.count - 1, i + 1)].id } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(i == alts.count - 1).accessibilityLabel("Next")
                }
                Text(muscleList(a.primary)).foregroundStyle(.secondary)
                Button { pick(a) } label: { Text("Swap for this").frame(maxWidth: .infinity) }.buttonStyle(BigButton())
                ForEach(Array(a.steps.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .top) { Text("\(n + 1).").bold().foregroundStyle(Theme.accent); Text(s) }.font(.subheadline)
                }
                Button("Back to list") { preview = nil }.frame(maxWidth: .infinity)
            }
            .padding()
        }
    }

    private func pick(_ a: LibExercise) { onPick(a); dismiss() }
}

/// Pick any exercise (add to workout / routine).
struct ExercisePicker: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var title: String
    var onPick: (LibExercise) -> Void
    @State private var f = Search.Filter(canDoOnly: true)

    var body: some View {
        NavigationStack {
            let list = Search.search(f, profile: store.data.equipment.current, favourites: Set(store.data.favourites), focus: [])
            List {
                Toggle("Only moves my kit allows", isOn: $f.canDoOnly)
                ForEach(list.prefix(80)) { ex in
                    Button { onPick(ex); dismiss() } label: { ExerciseRow(ex: ex) }.buttonStyle(.plain)
                }
            }
            .themedList()
            .searchable(text: $f.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
}
