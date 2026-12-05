import SwiftUI

struct PlanTemplate: Codable, Identifiable, Hashable {
    struct Slot: Codable, Hashable { var muscle: String; var kind: String; var setsDelta: Int; var types: [String] }
    struct Day: Codable, Hashable { var name: String; var slots: [Slot] }
    var id: String { slug }
    var slug: String
    var name: String
    var goal: String
    var level: String
    var scheme: String
    var weeks: Int
    var constraint: String?
    var blurb: String
    var days: [Day]

    static let all: [PlanTemplate] = {
        guard let u = Bundle.main.url(forResource: "templates", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([PlanTemplate].self, from: d)) ?? []
    }()
    static let schemes: [String: (sets: Int, rmin: Int, rmax: Int, rest: Int, rir: Double)] = [
        "hypertrophy": (3, 8, 12, 90, 2), "strength": (4, 4, 6, 180, 2), "endurance": (3, 15, 20, 45, 2),
        "beginner": (2, 10, 12, 75, 3), "circuit": (3, 12, 15, 30, 2)]

    /// Fill every slot with the best move your kit allows (rule-based, instant).
    func build(store: AppStore) -> Routine {
        let prof = store.data.equipment.current
        let lib = Library.shared
        let sch = Self.schemes[scheme] ?? Self.schemes["hypertrophy"]!
        var used = Set<Int>()
        var dayId = store.nextDayId(), pid = store.nextPlannedId()
        var days: [RoutineDay] = []
        for (n, d) in days_.enumerated() {
            var exs: [PlannedExercise] = []
            for sl in d.slots {
                let cands = lib.all.filter { e in
                    e.primary.first == sl.muscle && sl.types.contains(e.type) && !e.images.isEmpty && !used.contains(e.id)
                        && EquipmentKit.canDo(lib.required(e), prof) && (constraint == nil || lib.required(e).contains(constraint!) || lib.required(e).isEmpty)
                }
                guard let best = cands.max(by: { Planner.score($0, sl.kind) < Planner.score($1, sl.kind) }) else { continue }
                used.insert(best.id)
                exs.append(PlannedExercise(id: pid, exerciseId: best.id, name: best.name, comment: "", sets: max(1, sch.sets + sl.setsDelta),
                                           repMin: sch.rmin, repMax: sch.rmax, weightKg: nil, restSeconds: sch.rest, rir: sch.rir, supersetGroup: nil))
                pid += 1
            }
            days.append(RoutineDay(id: dayId, order: n + 1, name: d.name, description: "", isRest: false, exercises: exs))
            dayId += 1
        }
        let start = Dates.today
        return Routine(id: store.nextRoutineId(), name: name, description: blurb, start: start, end: Dates.addDays(start, weeks * 7), days: days)
    }
    private var days_: [Day] { days }
}

struct RoutinesTab: View {
    @Environment(AppStore.self) private var store
    @Binding var showProfile: Bool
    @State private var showTemplates = false
    @State private var newName = ""
    @State private var askName = false

    var body: some View {
        List {
            if store.data.routines.isEmpty {
                Text("No routines yet. Start from a template or build your own.").foregroundStyle(.secondary)
            }
            ForEach(store.data.routines) { r in
                NavigationLink { RoutineDetail(routineId: r.id) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(r.name).font(.headline)
                            if r.id == store.data.activeRoutineId { Pill(text: "Active", color: Theme.accent.opacity(0.5)) }
                        }
                        Text("\(r.days.filter { !$0.isRest }.count) training days · \(r.days.reduce(0) { $0 + $1.exercises.count }) exercises").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        store.change("Deleted routine \(r.name)") { d in
                            d.routines.removeAll { $0.id == r.id }
                            if d.activeRoutineId == r.id { d.activeRoutineId = d.routines.first?.id }
                        }
                    }
                }
            }
            Section {
                Button { showTemplates = true } label: { Label("Start from a template", systemImage: "square.grid.2x2") }
                Button { askName = true } label: { Label("Build my own", systemImage: "plus") }
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Routines")
        .toolbar { ProfileButton(show: $showProfile) }
        .sheet(isPresented: $showTemplates) { TemplatesSheet() }
        .alert("New routine", isPresented: $askName) {
            TextField("Name", text: $newName)
            Button("Create") {
                let r = Routine(id: store.nextRoutineId(), name: newName.isEmpty ? "My routine" : newName, description: "", start: Dates.today, end: nil,
                                days: [RoutineDay(id: store.nextDayId(), order: 1, name: "Day 1", description: "", isRest: false, exercises: [])])
                store.change("Created \(r.name)") { d in d.routines.append(r); if d.activeRoutineId == nil { d.activeRoutineId = r.id } }
                newName = ""
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct TemplatesSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var preview: PlanTemplate?

    var body: some View {
        NavigationStack {
            List(PlanTemplate.all) { t in
                Button { preview = t } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.name).font(.headline)
                        Text(t.blurb).font(.caption).foregroundStyle(.secondary)
                        Text("\(t.days.count) days · \(t.weeks) weeks · \(t.level)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .themedList()
            .navigationTitle("Templates")
            .toolbar { Button("Close") { dismiss() } }
            .sheet(item: $preview) { t in
                let r = t.build(store: store)
                NavigationStack {
                    List {
                        Text("Picked for your \(store.data.equipment.active) kit.").font(.footnote).foregroundStyle(.secondary)
                        ForEach(r.days) { d in
                            Section(d.name) { ForEach(d.exercises) { e in HStack { Thumb(exerciseId: e.exerciseId, size: 40); VStack(alignment: .leading) { Text(e.name); Text(plannedText(e)).font(.caption).foregroundStyle(.secondary) } } } }
                            .listRowBackground(Theme.card)
                        }
                    }
                    .themedList()
                    .navigationTitle(t.name)
                    .toolbar {
                        Button("Use this") {
                            store.change("Added \(r.name) (active)") { d in d.routines.append(r); d.activeRoutineId = r.id }
                            preview = nil
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

struct RoutineDetail: View {
    @Environment(AppStore.self) private var store
    var routineId: Int
    @State private var rename = false
    @State private var name = ""

    var body: some View {
        if let ri = store.data.routines.firstIndex(where: { $0.id == routineId }) {
            let r = store.data.routines[ri]
            List {
                Section {
                    if r.id != store.data.activeRoutineId {
                        Button("Make this my active plan") { store.change("\(r.name) is now active") { $0.activeRoutineId = r.id } }
                    } else {
                        Label("Your active plan", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                    }
                    if !r.description.isEmpty { Text(r.description).font(.subheadline).foregroundStyle(.secondary) }
                }
                .listRowBackground(Theme.card)
                ForEach(r.days.sorted { $0.order < $1.order }) { d in
                    NavigationLink { DayEditor(routineId: r.id, dayId: d.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.name).font(.headline)
                            Text(d.isRest ? "Rest day" : "\(d.exercises.count) exercises · ~\(Planner.estimateMinutes(d.exercises)) min").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    let sorted = r.days.sorted { $0.order < $1.order }
                    let ids = idx.map { sorted[$0].id }
                    store.change("Removed day") { d in d.routines[ri].days.removeAll { ids.contains($0.id) } }
                }
                Button { store.change("Added a day") { d in
                    let n = (d.routines[ri].days.map(\.order).max() ?? 0) + 1
                    d.routines[ri].days.append(RoutineDay(id: store.nextDayId(), order: n, name: "Day \(n)", description: "", isRest: false, exercises: []))
                } } label: { Label("Add day", systemImage: "plus") }
            }
            .themedList()
            .navigationTitle(r.name)
            .toolbar { Button("Rename") { name = r.name; rename = true } }
            .alert("Rename routine", isPresented: $rename) {
                TextField("Name", text: $name)
                Button("Save") { store.change("Renamed to \(name)") { $0.routines[ri].name = name } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

struct DayEditor: View {
    @Environment(AppStore.self) private var store
    var routineId: Int
    var dayId: Int
    @State private var adding = false
    @State private var editing: PlannedExercise?
    @State private var swapping: PlannedExercise?

    private var idx: (Int, Int)? {
        guard let ri = store.data.routines.firstIndex(where: { $0.id == routineId }),
              let di = store.data.routines[ri].days.firstIndex(where: { $0.id == dayId }) else { return nil }
        return (ri, di)
    }

    var body: some View {
        if let ix = idx {
            let ri = ix.0, di = ix.1
            let d = store.data.routines[ri].days[di]
            List {
                Section {
                    TextField("Day name", text: Binding(get: { d.name }, set: { v in store.change("Renamed day", silent: true) { $0.routines[ri].days[di].name = v } }))
                    Toggle("Rest day", isOn: Binding(get: { d.isRest }, set: { v in store.change("Changed day") { $0.routines[ri].days[di].isRest = v } }))
                }
                .listRowBackground(Theme.card)
                Section("Exercises") {
                    ForEach(d.exercises) { e in
                        Button { editing = e } label: {
                            HStack(spacing: 10) {
                                Thumb(exerciseId: e.exerciseId, size: 44)
                                VStack(alignment: .leading) {
                                    Text(e.name).font(.subheadline.weight(.semibold))
                                    Text(plannedText(e)).font(.caption).foregroundStyle(.secondary)
                                    if !e.comment.isEmpty { Text(e.comment).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                                }
                                Spacer()
                                if let g = e.supersetGroup { Pill(text: g) }
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) { Button("Swap") { swapping = e }.tint(Theme.accent) }
                    }
                    .onMove { from, to in store.change("Reordered") { $0.routines[ri].days[di].exercises.move(fromOffsets: from, toOffset: to) } }
                    .onDelete { i in store.change("Removed exercise") { $0.routines[ri].days[di].exercises.remove(atOffsets: i) } }
                    Button { adding = true } label: { Label("Add exercise", systemImage: "plus") }
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(d.name)
            .toolbar { EditButton() }
            .sheet(isPresented: $adding) {
                ExercisePicker(title: "Add to \(d.name)") { ex in
                    let p = PlannedExercise(id: store.nextPlannedId(), exerciseId: ex.id, name: ex.name, comment: "", sets: 3, repMin: 8, repMax: 12,
                                            weightKg: nil, restSeconds: store.data.settings.defaultRestSeconds, rir: 2, supersetGroup: nil)
                    store.change("Added \(ex.name)") { $0.routines[ri].days[di].exercises.append(p) }
                }
            }
            .sheet(item: $editing) { e in PlannedEditor(planned: e) { n in
                store.change("Updated \(n.name)") { data in
                    if let k = data.routines[ri].days[di].exercises.firstIndex(where: { $0.id == n.id }) { data.routines[ri].days[di].exercises[k] = n }
                }
            } }
            .sheet(item: $swapping) { e in SwapSheet(exerciseId: e.exerciseId) { ex in
                store.change("Swapped \(e.name) → \(ex.name)") { data in
                    if let k = data.routines[ri].days[di].exercises.firstIndex(where: { $0.id == e.id }) {
                        data.routines[ri].days[di].exercises[k].exerciseId = ex.id
                        data.routines[ri].days[di].exercises[k].name = ex.name
                    }
                }
            } }
        }
    }
}

struct PlannedEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var planned: PlannedExercise
    var onSave: (PlannedExercise) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section { HStack { Thumb(exerciseId: planned.exerciseId); Text(planned.name).font(.headline) } }
                .listRowBackground(Theme.card)
                Stepper("Sets: \(planned.sets)", value: $planned.sets, in: 1...10)
                Stepper("Reps from: \(planned.repMin)", value: $planned.repMin, in: 1...100)
                Stepper("Reps to: \(planned.repMax)", value: $planned.repMax, in: planned.repMin...100)
                Stepper("Rest: \(planned.restSeconds) s", value: $planned.restSeconds, in: 0...600, step: 15)
                Stepper("Weight: \(planned.weightKg.map { "\(fmt($0)) kg" } ?? "none")",
                        onIncrement: { planned.weightKg = (planned.weightKg ?? 0) + 2.5 },
                        onDecrement: { let w = (planned.weightKg ?? 0) - 2.5; planned.weightKg = w > 0 ? w : nil })
                Picker("Superset", selection: Binding(get: { planned.supersetGroup ?? "" }, set: { planned.supersetGroup = $0.isEmpty ? nil : $0 })) {
                    Text("None").tag(""); ForEach(["A", "B", "C", "D"], id: \.self) { Text($0).tag($0) }
                }
                TextField("Note (e.g. 3 s down)", text: $planned.comment, axis: .vertical)
            }
            .themedList()
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(planned); dismiss() } }
            }
        }
    }
}
