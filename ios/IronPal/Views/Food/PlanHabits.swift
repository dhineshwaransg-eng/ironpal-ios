import SwiftUI
import UserNotifications

// ================================================================ meal plan
struct MealPlanView: View {
    @Environment(AppStore.self) private var store
    @State private var weekStart = Dates.weekStart(Dates.today)
    @State private var adding: PlanSlot?
    @State private var grocery = false
    @State private var askClaude = false

    var body: some View {
        let days = (0..<7).map { Dates.addDays(weekStart, $0) }
        let items = store.data.food.plan.filter { $0.day >= weekStart && $0.day <= days.last! }
        let prep = Dictionary(grouping: items.filter { $0.kind == "recipe" }, by: \.refId).filter { $0.value.count >= 2 }
        ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Button { weekStart = Dates.addDays(weekStart, -7) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous")
                    Spacer()
                    Text("Week of \(Dates.pretty(weekStart, style: "d MMM"))").font(.headline)
                    Spacer()
                    Button { weekStart = Dates.addDays(weekStart, 7) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("Next")
                }
                HStack(spacing: 10) {
                    Button { grocery = true } label: { Label("Grocery list", systemImage: "cart").frame(maxWidth: .infinity) }.buttonStyle(BigButton())
                    Menu {
                        Button { askClaude = true } label: { Label("Ask Claude to plan my week", systemImage: "sparkles") }
                        Button("Copy last week's plan into this week") { copyWeek(from: Dates.addDays(weekStart, -7)) }
                        Button("Clear this week", role: .destructive) { store.change("Plan cleared") { d in d.food.plan.removeAll { $0.day >= weekStart && $0.day <= Dates.addDays(weekStart, 6) } } }
                    } label: { Image(systemName: "ellipsis").frame(width: 50, height: 50).background(Theme.card2, in: RoundedRectangle(cornerRadius: 16)) }.accessibilityLabel("More options")
                }
                if !prep.isEmpty {
                    Card {
                        Label("Meal prep", systemImage: "frying.pan").font(.headline)
                        ForEach(prep.keys.sorted(), id: \.self) { rid in
                            let list = prep[rid]!
                            let n = list.reduce(0) { $0 + $1.servings }
                            Text("Cook \(list.first?.name ?? "") once: \(fmt(n, 1)) servings for \(list.count) meals").font(.subheadline)
                        }
                        Text("Batch-cook on the first day and keep portions in the fridge or freezer.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(days, id: \.self) { d in dayCard(d, items.filter { $0.day == d }) }
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 16)
        }
        .sheet(item: $adding) { s in PlanAddSheet(day: s.day, meal: s.meal) }
        .sheet(isPresented: $grocery) { NavigationStack { GroceryView(from: weekStart, to: Dates.addDays(weekStart, 6)) } }
        .sheet(isPresented: $askClaude) { ClaudeTaskSheet(task: .weekPlan) }
    }

    private func dayCard(_ d: String, _ list: [PlanItem]) -> some View {
        let kcal = list.reduce(0.0) { $0 + kcalOf($1) }
        return Card(padding: 14) {
            HStack {
                Text(Dates.pretty(d, style: "EEEE d")).font(.headline).foregroundStyle(d == Dates.today ? Theme.accentSoft : .primary)
                if Nutrition.isVegDay(store.data, d) { Image(systemName: "leaf.fill").font(.caption).foregroundStyle(Theme.good) }
                Spacer()
                if kcal > 0 { Text("≈ \(Int(kcal)) kcal").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                Button { adding = PlanSlot(day: d, meal: Meals.now()) } label: { Image(systemName: "plus.circle.fill").font(.title3) }.accessibilityLabel("Plan a meal")
            }
            if list.isEmpty { Text("Nothing planned").font(.caption).foregroundStyle(.tertiary) }
            ForEach(Meals.all, id: \.self) { m in
                ForEach(list.filter { Meals.normal($0.meal) == m }) { p in
                    HStack {
                        Text(Meals.label(m)).font(.caption).foregroundStyle(.secondary).frame(width: 78, alignment: .leading)
                        Text(p.name).font(.subheadline).lineLimit(2)
                        Spacer()
                        Text(p.kind == "food" ? "\(Int(p.grams ?? 0)) g" : "×\(fmt(p.servings, 1))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button { logIt(p) } label: { Image(systemName: "checkmark.circle").font(.title3).foregroundStyle(Theme.accentSoft).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Log \(p.name) now")
                    }
                    .contextMenu {
                        Button { logIt(p) } label: { Label("Log it now", systemImage: "checkmark.circle") }
                        Button(role: .destructive) { store.change("Removed from plan") { $0.food.plan.removeAll { $0.id == p.id } } } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            }
        }
    }

    private func kcalOf(_ p: PlanItem) -> Double {
        let d = store.data
        switch p.kind {
        case "recipe":
            guard let r = d.food.recipes.first(where: { $0.id == p.refId }), let f = FoodDB.recipeItem(r, d), let g = f.servings.first?.grams else { return 0 }
            return (FoodDB.values(f, grams: g)["energy_kcal"] ?? 0) * p.servings
        case "saved":
            guard let m = d.food.savedMeals.first(where: { $0.id == p.refId }) else { return 0 }
            return m.items.reduce(0.0) { acc, it in acc + (it.foodId.flatMap { FoodDB.item($0, d) }.map { FoodDB.values($0, grams: it.grams ?? 100)["energy_kcal"] ?? 0 } ?? 0) } * p.servings
        default:
            guard let f = FoodDB.item(p.refId, d) else { return 0 }
            return FoodDB.values(f, grams: p.grams ?? 100)["energy_kcal"] ?? 0
        }
    }

    private func logIt(_ p: PlanItem) {
        store.change("Logged \(p.name)") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            func add(_ f: FoodItem, _ g: Double, _ label: String) {
                d.food.logs.append(FoodDB.log(f, grams: g, label: label, day: p.day, meal: p.meal, id: id)); id += 1
            }
            switch p.kind {
            case "recipe":
                if let r = d.food.recipes.first(where: { $0.id == p.refId }), let f = FoodDB.recipeItem(r, d), let g = f.servings.first?.grams {
                    add(f, g * p.servings, p.servings == 1 ? "1 serving" : "\(fmt(p.servings, 1)) servings")
                }
            case "saved":
                if let m = d.food.savedMeals.first(where: { $0.id == p.refId }) {
                    for it in m.items { if let fid = it.foodId, let f = FoodDB.item(fid, d) { add(f, (it.grams ?? 100) * p.servings, it.label) } }
                }
            default:
                if let f = FoodDB.item(p.refId, d) { add(f, p.grams ?? 100, "\(Int(p.grams ?? 100)) g") }
            }
        }
        Haptics.success()
    }

    private func copyWeek(from: String) {
        let src = store.data.food.plan.filter { $0.day >= from && $0.day <= Dates.addDays(from, 6) }
        guard !src.isEmpty else { store.toast = "Last week has no plan."; return }
        store.change("Copied \(src.count) planned meals") { d in
            for p in src { var n = p; n.id = newId(); n.day = Dates.addDays(p.day, 7); d.food.plan.append(n) }
        }
    }
}

struct PlanSlot: Identifiable { var day: String; var meal: String; var id: String { day + meal } }

/// Plan one meal: a recipe, a saved meal, or any food.
struct PlanAddSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    @State var meal: String
    @State private var servings = 1.0
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Meal", selection: $meal) { ForEach(Meals.all, id: \.self) { Text(Meals.label($0)).tag($0) } }
                    Stepper("Servings: \(fmt(servings, 1))", value: $servings, in: 0.5...10, step: 0.5)
                }
                .listRowBackground(Theme.card)
                Section("My recipes") {
                    ForEach(store.data.food.recipes.filter { !$0.hidden }) { r in
                        Button { add(kind: "recipe", id: r.id, name: r.name) } label: { Text(r.name) }.foregroundStyle(.primary)
                    }
                    if store.data.food.recipes.filter({ !$0.hidden }).isEmpty { Text("No recipes yet").foregroundStyle(.secondary) }
                }
                .listRowBackground(Theme.card)
                Section("Saved meals") {
                    ForEach(store.data.food.savedMeals) { m in
                        Button { add(kind: "saved", id: m.id, name: m.name) } label: { Text(m.name) }.foregroundStyle(.primary)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    Button { searching = true } label: { Label("Any food…", systemImage: "magnifyingglass") }
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Plan \(Dates.pretty(day, style: "EEE d"))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(isPresented: $searching) {
                FoodSearchPicker(title: "Plan a food") { f in
                    let g = (f.servings.first?.grams ?? 100) * servings
                    store.change("Planned \(f.name)") { $0.food.plan.append(PlanItem(day: day, meal: meal, kind: "food", refId: f.id, name: f.name, grams: g)) }
                    dismiss()
                }
            }
        }
    }
    private func add(kind: String, id: Int, name: String) {
        store.change("Planned \(name)") { $0.food.plan.append(PlanItem(day: day, meal: meal, kind: kind, refId: id, name: name, servings: servings)) }
        Haptics.success()
        dismiss()
    }
}

// ================================================================ grocery list + pantry
struct GroceryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var from: String
    var to: String
    @State private var share: [Any]?
    @State private var newItem = ""
    @State private var newShop = "Supermarket"
    @State private var askClaude = false

    var body: some View {
        let lines = Grocery.lines(store.data, from: from, to: to)
        let extras = store.data.food.groceryExtra
        let shops = Array(Set(lines.map(\.shop) + extras.map(\.shop))).sorted()
        List {
            if lines.isEmpty && extras.isEmpty {
                Text("Plan some meals for this week, add items below, or ask Claude to write the list.").foregroundStyle(.secondary).listRowBackground(Theme.card)
            }
            ForEach(shops, id: \.self) { shop in
                Section(shop) {
                    ForEach(lines.filter { $0.shop == shop }) { l in planRow(l) }
                    ForEach(extras.filter { $0.shop == shop }) { x in extraRow(x) }
                }
                .listRowBackground(Theme.card)
            }
            Section("Add an item") {
                TextField("e.g. curry leaves", text: $newItem)
                Picker("Where", selection: $newShop) { ForEach(["Supermarket", "Wet market", "Indian grocery"], id: \.self) { Text($0) } }
                Button("Add") {
                    let n = newItem.trimmingCharacters(in: .whitespaces)
                    store.change("Added \(n)") { $0.food.groceryExtra.append(GroceryExtra(name: n, shop: newShop)) }
                    newItem = ""
                }.disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .listRowBackground(Theme.card)
            if !store.data.food.groceryDone.isEmpty {
                Section {
                    Button("Clear ticks") { store.change("Ticks cleared") { $0.food.groceryDone = [] } }
                    Button("Remove ticked extra items", role: .destructive) {
                        store.change("Removed bought items") { d in let done = Set(d.food.groceryDone); d.food.groceryExtra.removeAll { done.contains($0.name) } }
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedList()
        .navigationTitle("Grocery list")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { askClaude = true } label: { Label("Ask Claude to complete the list", systemImage: "sparkles") }
                    Button { share = [Grocery.text(lines, extras: extras)] } label: { Label("Share the list", systemImage: "square.and.arrow.up") }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More options")
            }
        }
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) { ShareSheet(items: share ?? []) }
        .sheet(isPresented: $askClaude) { ClaudeTaskSheet(task: .groceries) }
    }

    private func tick(_ name: String) -> some View {
        let done = store.data.food.groceryDone.contains(name)
        return Button {
            store.change(done ? "Unticked" : "Ticked", silent: true) { d in
                if done { d.food.groceryDone.removeAll { $0 == name } } else { d.food.groceryDone.append(name) }
            }
            Haptics.tap()
        } label: { Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(done ? Theme.good : .secondary) }
        .buttonStyle(.plain)
    }

    private func planRow(_ l: Grocery.Line) -> some View {
        let done = store.data.food.groceryDone.contains(l.name)
        return HStack {
            tick(l.name)
            VStack(alignment: .leading) {
                Text(l.name).strikethrough(done).foregroundStyle(done || l.have ? .secondary : .primary)
                if l.have { Text("in your pantry").font(.caption2).foregroundStyle(Theme.good) }
            }
            Spacer()
            Text(amount(l.grams)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
        .swipeActions { Button(l.have ? "Need it" : "Have it") { togglePantry(l.name) }.tint(l.have ? .orange : Theme.good) }
    }

    private func extraRow(_ x: GroceryExtra) -> some View {
        let done = store.data.food.groceryDone.contains(x.name)
        return HStack {
            tick(x.name)
            VStack(alignment: .leading) {
                Text(x.name).strikethrough(done).foregroundStyle(done ? .secondary : .primary)
                Text(x.source == "claude" ? "added by Claude" : "added by you").font(.caption2).foregroundStyle(x.source == "claude" ? Theme.accentSoft : .secondary)
            }
            Spacer()
            if let g = x.grams { Text(amount(g)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .swipeActions { Button("Remove", role: .destructive) { store.change("Removed \(x.name)") { $0.food.groceryExtra.removeAll { $0.id == x.id } } } }
    }

    private func amount(_ g: Double) -> String { g >= 1000 ? "\(fmt(g / 1000, 1)) kg" : "\(Int(g.rounded())) g" }
    private func togglePantry(_ name: String) {
        store.change("Pantry updated", silent: true) { d in
            if let i = d.food.pantry.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) { d.food.pantry[i].have.toggle() }
            else { d.food.pantry.append(PantryItem(name: name)) }
        }
    }
}

// ================================================================ recipe import from a link
struct RecipeImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var busy = false
    @State private var error: String?
    @State private var draft: Recipe?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button { if let s = UIPasteboard.general.string { link = s } } label: { Label("Paste link", systemImage: "doc.on.clipboard") }
                } footer: { Text("Works with recipe sites that publish a recipe card (most big sites). Ingredients are matched to the food database; you check them before saving.") }
                .listRowBackground(Theme.card)
                Section {
                    Button { go() } label: { if busy { ProgressView() } else { Text("Import") } }.disabled(link.isEmpty || busy)
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.warn) }
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Import recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(item: $draft, onDismiss: { dismiss() }) { r in RecipeEditor(recipeId: 0, draft: r) }
        }
    }
    private func go() {
        busy = true; error = nil
        Task {
            do {
                let d = try await RecipeImport.fetch(link)
                let matched = RecipeImport.ingredients(d.lines, store.data)
                let ings = matched.compactMap { p -> Ingredient? in p.food.map { Ingredient(foodId: $0.id, grams: (p.resolvedGrams * 10).rounded() / 10, label: p.query) } }
                draft = Recipe(id: 0, name: d.name, servings: d.servings, cookedWeightG: nil, steps: d.steps, notes: "From \(d.url)", hidden: false, ingredients: ings)
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

// ================================================================ habits + supplements
struct HabitsCard: View {
    @Environment(AppStore.self) private var store
    var day: String
    @State private var edit = false

    var body: some View {
        let habits = store.data.food.habits.filter(\.active)
        Card(padding: 14) {
            HStack {
                Label("Habits", systemImage: "checklist").font(.headline)
                Spacer()
                Button("Edit") { edit = true }.font(.subheadline)
            }
            if habits.isEmpty { Text("Track supplements, sleep, fruit and veg. Tap Edit.").font(.caption).foregroundStyle(.secondary) }
            ForEach(habits) { h in
                let v = value(h)
                HStack {
                    Text(h.name).font(.subheadline)
                    Spacer()
                    if h.unit.isEmpty {
                        Button { set(h, v > 0 ? 0 : 1) } label: {
                            Image(systemName: v > 0 ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(v > 0 ? Theme.good : .secondary)
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(h.name) \(v > 0 ? "done" : "not done")")
                    } else {
                        let step = h.unit == "h" ? 0.5 : 1
                        Button { set(h, max(0, v - step)) } label: { Image(systemName: "minus.circle").font(.title3) }.buttonStyle(.plain).disabled(v <= 0).accessibilityLabel("Less")
                        Text("\(fmt(v, 1)) \(h.unit)").font(.subheadline.monospacedDigit()).frame(minWidth: 74)
                        Button { set(h, v + step) } label: { Image(systemName: "plus.circle.fill").font(.title3) }.buttonStyle(.plain).accessibilityLabel("More")
                    }
                }
            }
        }
        .sheet(isPresented: $edit) { HabitEditor() }
    }
    private func value(_ h: Habit) -> Double { store.data.food.habitLogs.first { $0.habitId == h.id && $0.day == day }?.value ?? 0 }
    private func set(_ h: Habit, _ v: Double) {
        Haptics.tap()
        store.change("\(h.name) updated", silent: true) { d in
            d.food.habitLogs.removeAll { $0.habitId == h.id && $0.day == day }
            if v > 0 { d.food.habitLogs.append(HabitLog(habitId: h.id, day: day, value: v)) }
        }
    }
}

struct HabitEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unit = ""
    var body: some View {
        NavigationStack {
            List {
                Section("Your habits") {
                    ForEach(store.data.food.habits) { h in
                        Toggle(isOn: Binding(get: { h.active }, set: { v in store.change("Habits updated", silent: true) { d in
                            if let i = d.food.habits.firstIndex(where: { $0.id == h.id }) { d.food.habits[i].active = v } } })) {
                            VStack(alignment: .leading) { Text(h.name); Text(h.unit.isEmpty ? "tick box" : "counted in \(h.unit)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Add") {
                    TextField("Name (e.g. Creatine, Steps outside)", text: $name)
                    Picker("Type", selection: $unit) { Text("Tick box").tag(""); Text("Hours").tag("h"); Text("Servings").tag("servings"); Text("Glasses").tag("glasses") }
                    Button("Add habit") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        store.change("Added \(n)") { d in d.food.habits.append(Habit(id: (d.food.habits.map(\.id).max() ?? 0) + 1, name: n, unit: unit, target: nil, active: true)) }
                        name = ""
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Habits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

// ================================================================ fasting timer
struct FastingCard: View {
    @Environment(AppStore.self) private var store
    @State private var target = 16.0

    var body: some View {
        let run = Fasting.running(store.data)
        Card(padding: 14) {
            HStack {
                Label("Fasting", systemImage: "moon.zzz").font(.headline)
                Spacer()
                if run == nil {
                    Picker("Target", selection: $target) { ForEach([12.0, 14, 16, 18, 20], id: \.self) { Text("\(Int($0)) h").tag($0) } }.pickerStyle(.menu)
                }
            }
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                HStack(spacing: 16) {
                    let h = run.map { Fasting.hours($0, now: ctx.date) } ?? 0
                    let tg = run?.targetH ?? target
                    ZStack {
                        Ring(value: h, target: tg, color: h >= tg ? Theme.good : Theme.accentSoft, lineWidth: 9)
                        VStack(spacing: 0) {
                            Text(run == nil ? "Not fasting" : "\(Int(h))h \(Int((h - Double(Int(h))) * 60))m").font(run == nil ? .caption.bold() : .subheadline.bold().monospacedDigit())
                            Text(run == nil ? "target \(Int(tg)) h" : "of \(Int(tg)) h").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 86, height: 86)
                    VStack(alignment: .leading, spacing: 8) {
                        if let r = run, let s = Dates.parse(r.start) {
                            Text("Started \(s.formatted(date: .omitted, time: .shortened)) · ends \(s.addingTimeInterval(r.targetH * 3600).formatted(date: .omitted, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            Button { stop() } label: { Text("End fast").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                        } else {
                            Text(lastText).font(.caption).foregroundStyle(.secondary)
                            Button { start() } label: { Text("Start fast").frame(maxWidth: .infinity) }.buttonStyle(BigButton())
                        }
                    }
                }
            }
        }
    }
    private var lastText: String {
        guard let l = store.data.food.fasts.last(where: { $0.end != nil }) else { return "You get a notification at the target." }
        return "Last: \(fmt(Fasting.hours(l), 1)) h"
    }
    private func start() {
        let f = FastLog(start: Dates.iso(Date()), targetH: target)
        store.change("Fast started") { $0.food.fasts.append(f) }
        LiveActivities.startFast(f)
        let c = UNMutableNotificationContent()
        c.title = "Fast complete"
        c.body = "\(Int(target)) hours done. Break it with protein."
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "fast", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: target * 3600, repeats: false)))
        Haptics.success()
    }
    private func stop() {
        store.change("Fast ended") { d in
            if let i = d.food.fasts.lastIndex(where: { $0.end == nil }) { d.food.fasts[i].end = Dates.iso(Date()) }
        }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["fast"])
        LiveActivities.endFast()
    }
}

// ================================================================ streaks
struct StreaksRow: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        let s = FoodStreaks.make(store)
        HStack(spacing: 10) {
            StatTile(value: "\(s.logged)", label: "days logged in a row", icon: "flame.fill", tint: Theme.warn)
            StatTile(value: "\(s.protein)", label: "days protein hit", icon: "bolt.heart", tint: Theme.good)
            StatTile(value: "\(s.water)", label: "days water hit", icon: "drop.fill", tint: Theme.water)
        }
    }
}

// ================================================================ weekly check-in
struct CheckInSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let r = WeeklyReview.make(store)
        let c = r.check
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        StatTile(value: c.weightAvg.map { "\(fmt($0, 1)) kg" } ?? "–", label: "average weight this week")
                        StatTile(value: c.weightChangeKg.map { "\($0 >= 0 ? "+" : "")\(fmt($0, 2)) kg" } ?? "–", label: "vs last week")
                        StatTile(value: c.waistChangeCm.map { "\($0 >= 0 ? "+" : "")\(fmt($0, 1)) cm" } ?? "–", label: "waist in 4 weeks")
                        StatTile(value: "\(c.sessions)", label: "training days")
                        StatTile(value: c.kcalAvg.map { "\(Int($0))" } ?? "–", label: "kcal a day (logged days)")
                        StatTile(value: c.proteinAvg.map { "\(Int($0)) g" } ?? "–", label: "protein a day")
                    }
                    Card {
                        Label("This week", systemImage: "checklist").font(.headline)
                        Text(c.advice).font(.subheadline)
                        Text("\(c.daysLogged) of 7 days logged.").font(.caption).foregroundStyle(.secondary)
                    }
                    if r.suggestKcal != 0 {
                        Button { save(c, apply: r.suggestKcal) } label: {
                            Text("Apply \(r.suggestKcal > 0 ? "+" : "")\(Int(r.suggestKcal)) kcal to my daily target").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BigButton())
                    }
                    Button { save(c, apply: 0) } label: { Text(r.suggestKcal == 0 ? "Done" : "Keep my target").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                    if !store.data.food.checkIns.isEmpty {
                        Card {
                            Text("Earlier check-ins").font(.headline)
                            ForEach(store.data.food.checkIns.suffix(6).reversed()) { x in
                                HStack(alignment: .top) {
                                    Text(Dates.pretty(x.day, style: "d MMM")).font(.caption).frame(width: 50, alignment: .leading)
                                    Text(x.advice + (x.kcalChange != 0 ? " Applied \(Int(x.kcalChange)) kcal." : "")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .themedScreen()
            .navigationTitle("Weekly check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
    private func save(_ c: CheckIn, apply: Double) {
        var x = c
        x.kcalChange = apply
        store.change(apply == 0 ? "Check-in saved" : "Target changed by \(Int(apply)) kcal") { d in
            d.food.checkIns.append(x)
            if apply != 0 { d.food.prefs.overrides["kcal_offset"] = (d.food.prefs.overrides["kcal_offset"] ?? 0) + apply }
        }
        dismiss()
    }
}
