import SwiftUI

enum LogMode: String, Identifiable { case barcode, label, describe, photo, quick; var id: String { rawValue } }

/// The + sheet: pick the meal, then search / suggestions / my foods / saved meals, or scan, describe, photo, quick add.
struct LogFoodSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    @State private var meal: String
    @State private var q = ""
    @State private var results: [FoodItem] = []
    @State private var tab = 0
    @State private var picked: FoodItem?
    @State private var mode: LogMode?
    @State private var added = 0
    @State private var justAdded: Set<String> = []
    @State private var showAll = false

    init(day: String, meal: String) {
        self.day = day
        _meal = State(initialValue: Meals.normal(meal))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    mealChips
                    modeGrid
                }
                .listRowBackground(Theme.card)
                if q.isEmpty {
                    Section {
                        Picker("", selection: $tab) { Text("For you").tag(0); Text("Recent").tag(1); Text("Mine").tag(2); Text("Meals").tag(3) }
                            .pickerStyle(.segmented)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                    switch tab {
                    case 0: suggested
                    case 1: recent
                    case 2: mine
                    default: savedMeals
                    }
                } else {
                    let shown = showAll ? results : results.filter { Nutrition.allowed($0, store.data, day: day) }
                    Section {
                        ForEach(shown) { f in
                            foodRow(f, grams: f.servings.first?.grams ?? 100, label: f.servings.first?.label ?? "100 g")
                        }
                        Button { mode = .describe } label: { Label("Can't find it? Describe it or add your own", systemImage: "text.badge.plus") }
                    } header: {
                        HStack {
                            Text("\(shown.count) foods")
                            Spacer()
                            if Nutrition.isVegDay(store.data, day), results.count != shown.count || showAll {
                                Button(showAll ? "Veg only" : "Show all \(results.count)") { showAll.toggle() }.font(.caption.weight(.semibold)).textCase(nil)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search 17,000 foods + yours")
            .task(id: q) {
                try? await Task.sleep(for: .milliseconds(180))
                results = FoodDB.search(q, store.data)
            }
            .navigationTitle(added > 0 ? "\(added) added" : "Log food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.bold() } }
            .sheet(item: $picked) { f in AmountSheet(food: f, day: day, meal: meal) { added += 1 } }
            .sheet(item: $mode) { m in
                switch m {
                case .barcode: BarcodeFlow(day: day, meal: meal) { added += $0 }
                case .label: LabelScanFlow(day: day, meal: meal) { added += $0 }
                case .describe: DescribeSheet(day: day, meal: meal, initial: q) { added += $0 }
                case .photo: PhotoClaudeSheet(day: day, meal: meal) { added += $0 }
                case .quick: QuickAddSheet(day: day, meal: meal) { added += 1 }
                }
            }
        }
    }

    // ------------------------------------------------------------ top
    private var mealChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Meals.all, id: \.self) { m in
                    Button { meal = m; Haptics.tap() } label: {
                        Text(Meals.label(m)).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(meal == m ? Theme.accent : Theme.card2, in: Capsule())
                            .foregroundStyle(meal == m ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var modeGrid: some View {
        HStack(spacing: 8) {
            modeButton("Barcode", "barcode.viewfinder", .barcode)
            modeButton("Label", "doc.text.viewfinder", .label)
            modeButton("Describe", "text.bubble", .describe)
            modeButton("Photo", "camera", .photo)
            modeButton("Quick", "bolt", .quick)
        }
        .padding(.vertical, 4)
    }
    private func modeButton(_ t: String, _ icon: String, _ m: LogMode) -> some View {
        Button { mode = m } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3).foregroundStyle(Theme.accentSoft).frame(height: 24)
                Text(t).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t == "Photo" ? "Photo of a meal, read by Claude" : t)
    }

    // ------------------------------------------------------------ lists
    @ViewBuilder private var suggested: some View {
        let picks = FoodSuggest.forMeal(store.data, meal: meal, day: day).filter { Nutrition.allowed($0.food, store.data, day: day) }
        let yday = store.data.food.logs.filter { $0.day == Dates.addDays(day, -1) && Meals.normal($0.meal) == meal }
        Section {
            if !yday.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Same as yesterday's \(Meals.label(meal).lowercased())").font(.subheadline.weight(.semibold))
                        Text(yday.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    addButton(key: "yday-\(meal)") { copyYesterday(yday) }
                }
            }
            if picks.isEmpty { Text("Foods you log often at \(Meals.label(meal).lowercased()) show up here.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(picks) { p in foodRow(p.food, grams: p.grams, label: p.label) }
        } header: { Text("Usual for \(Meals.label(meal).lowercased())") }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var recent: some View {
        Section {
            ForEach(FoodSuggest.recent(store.data), id: \.id) { l in
                if let fid = l.foodId, let f = FoodDB.item(fid, store.data) {
                    foodRow(f, grams: l.grams ?? 100, label: l.label)
                } else {
                    HStack {
                        VStack(alignment: .leading) { Text(l.name).font(.subheadline); Text(l.label).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        addButton(key: "log\(l.id)") { againQuick(l) }
                    }
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var mine: some View {
        let d = store.data
        Section {
            if d.food.customFoods.isEmpty && d.food.recipes.filter({ !$0.hidden }).isEmpty {
                Button { mode = .barcode } label: { Label("Scan your first packet", systemImage: "barcode.viewfinder") }
                Text("Foods you scan or make, and your recipes, appear here.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(d.food.recipes.filter { !$0.hidden }) { r in
                if let f = FoodDB.recipeItem(r, d) { foodRow(f, grams: f.servings.first?.grams ?? 100, label: "1 serving") }
            }
            ForEach(d.food.customFoods.sorted { $0.name < $1.name }) { c in
                let f = FoodDB.asItem(c)
                foodRow(f, grams: f.servings.first?.grams ?? 100, label: f.servings.first?.label ?? "100 g")
            }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var savedMeals: some View {
        Section {
            if store.data.food.savedMeals.isEmpty { Text("Save any logged meal (⋯ on a meal card) and log it again in one tap.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(store.data.food.savedMeals) { sm in
                let kcal = sm.items.reduce(0.0) { acc, it in
                    acc + (it.foodId.flatMap { FoodDB.item($0, store.data) }.map { FoodDB.values($0, grams: it.grams ?? 100)["energy_kcal"] ?? 0 } ?? 0)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sm.name).font(.subheadline.weight(.semibold))
                        Text(sm.items.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Text("\(Int(kcal)) kcal").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    addButton(key: "meal\(sm.id)") { addSaved(sm) }
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    // ------------------------------------------------------------ rows + actions
    private func foodRow(_ f: FoodItem, grams: Double, label: String) -> some View {
        let kcal = FoodDB.values(f, grams: grams)["energy_kcal"] ?? 0
        let ok = Nutrition.allowed(f, store.data, day: day)
        return HStack(spacing: 10) {
            Button { picked = f } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text("\(label) · \(Int(kcal)) kcal").font(.caption).foregroundStyle(.secondary)
                            if f.src == "recipe" { Text("recipe").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accentSoft) }
                            else if f.id >= FoodDB.customBase { Text("mine").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accentSoft) }
                            if !ok { Label("not veg", systemImage: "leaf").font(.caption2).foregroundStyle(Theme.warn) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            addButton(key: "\(f.id)|\(label)") { quickLog(f, grams: grams, label: label) }
        }
    }

    private func addButton(key: String, _ action: @escaping () -> Void) -> some View {
        Button {
            action()
            justAdded.insert(key)
            Haptics.success()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { justAdded.remove(key) }
        } label: {
            Image(systemName: justAdded.contains(key) ? "checkmark.circle.fill" : "plus.circle.fill")
                .font(.title2).foregroundStyle(justAdded.contains(key) ? Theme.good : Theme.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add")
    }

    private func copyYesterday(_ logs: [FoodLog]) {
        store.change("Added yesterday's \(Meals.label(meal).lowercased())") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            for l in logs { var n = l; n.id = id; n.day = day; n.meal = meal; n.time = Dates.iso(Date()); d.food.logs.append(n); id += 1 }
        }
        added += logs.count
    }

    private func quickLog(_ f: FoodItem, grams: Double, label: String) {
        store.change("Added \(f.name)") { d in
            let id = (d.food.logs.map(\.id).max() ?? 0) + 1
            d.food.logs.append(FoodDB.log(f, grams: grams, label: label, day: day, meal: meal, id: id))
        }
        added += 1
    }
    private func againQuick(_ l: FoodLog) {
        store.change("Added \(l.name)") { d in
            var n = l
            n.id = (d.food.logs.map(\.id).max() ?? 0) + 1; n.day = day; n.meal = meal; n.time = Dates.iso(Date())
            d.food.logs.append(n)
        }
        added += 1
    }
    private func addSaved(_ sm: SavedMeal) {
        store.change("Added \(sm.name)") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            for it in sm.items {
                let f = it.foodId.flatMap { FoodDB.item($0, d) }
                let vals = f.map { FoodDB.values($0, grams: it.grams ?? 100) } ?? [:]
                d.food.logs.append(FoodLog(id: id, day: day, meal: meal, foodId: it.foodId, name: it.name, grams: it.grams, label: it.label,
                                           values: vals, src: nil, time: Dates.iso(Date())))
                id += 1
            }
        }
        added += sm.items.count
    }
}

/// How much? Serving chips, quantity, grams, live nutrients. Also edits an existing entry.
struct AmountSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var food: FoodItem
    var day: String
    @State var meal: String
    var editing: FoodLog? = nil
    var onAdded: (() -> Void)? = nil

    @State private var serving: FoodItem.Serving? = nil
    @State private var qty = 1.0
    @State private var grams = 100.0
    @State private var showAll = false

    init(food: FoodItem, day: String, meal: String, editing: FoodLog? = nil, onAdded: (() -> Void)? = nil) {
        self.food = food; self.day = day; self.editing = editing; self.onAdded = onAdded
        _meal = State(initialValue: Meals.normal(meal))
    }

    var body: some View {
        NavigationStack {
            let vals = FoodDB.values(food, grams: grams)
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(food.name).font(.headline)
                        HStack(spacing: 6) {
                            if !food.brand.isEmpty { Text(food.brand).font(.caption).foregroundStyle(.secondary) }
                            Text(source).font(.caption2.weight(.semibold)).foregroundStyle(Theme.accentSoft)
                            Text(Diet.label(food.diet)).font(.caption2).foregroundStyle(.secondary)
                        }
                        if !Nutrition.allowed(food, store.data, day: day) {
                            Label("Today is a veg day and this isn't veg.", systemImage: "leaf").font(.caption).foregroundStyle(Theme.warn)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Amount") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chips, id: \.label) { s in
                                Button { serving = s; qty = 1; grams = s.grams; Haptics.tap() } label: {
                                    Text(s.label == "100 g" ? "100 g" : "\(s.label) · \(fmt(s.grams, 0)) g").font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .background(serving?.label == s.label ? Theme.accent : Theme.card2, in: Capsule())
                                        .foregroundStyle(serving?.label == s.label ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if let s = serving {
                        HStack {
                            Text("How many")
                            Spacer()
                            ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { m in
                                Button(m == 0.5 ? "½" : m == 1.5 ? "1½" : fmt(m)) { qty = m; grams = s.grams * m; Haptics.tap() }
                                    .buttonStyle(.bordered).tint(qty == m ? Theme.accent : .gray).controlSize(.small)
                            }
                        }
                    }
                    HStack {
                        Text("Grams")
                        Spacer()
                        TextField("g", value: $grams, format: .number.precision(.fractionLength(0...1))).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).frame(width: 90).font(.body.monospacedDigit())
                        Stepper("", value: $grams, in: 1...5000, step: 10).labelsHidden()
                    }
                    Picker("Meal", selection: $meal) { ForEach(Meals.all, id: \.self) { Text(Meals.label($0)).tag($0) } }
                }
                .listRowBackground(Theme.card)
                Section {
                    HStack(spacing: 0) {
                        big("\(Int((vals["energy_kcal"] ?? 0).rounded()))", "kcal")
                        big(fmt(vals["protein_g"] ?? 0, 1), "protein g")
                        big(fmt(vals["carbs_g"] ?? 0, 1), "carbs g")
                        big(fmt(vals["fat_g"] ?? 0, 1), "fat g")
                    }
                    DisclosureGroup("All nutrients", isExpanded: $showAll) {
                        ForEach(Nutrition.watch + Nutrition.micros, id: \.self) { c in
                            HStack {
                                Text(Nutrition.name(c)).font(.subheadline)
                                Spacer()
                                Text(vals[c].map { "\(fmt($0, 1)) \(Nutrition.unit(c))" } ?? "no data").font(.subheadline.monospacedDigit())
                                    .foregroundStyle(vals[c] == nil ? .tertiary : .secondary)
                            }
                        }
                    }
                } footer: { Text("Per 100 g: \(Int(FoodLibrary.shared.per100(food, "energy_kcal") ?? 0)) kcal, \(fmt(FoodLibrary.shared.per100(food, "protein_g") ?? 0, 1)) g protein.") }
                .listRowBackground(Theme.card)
                if let e = editing {
                    Section {
                        Button("Delete this entry", role: .destructive) {
                            store.change("Removed \(e.name)") { $0.food.logs.removeAll { $0.id == e.id } }
                            dismiss()
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle(editing == nil ? "How much?" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? "Add" : "Save") { save() }.bold().disabled(grams <= 0) }
            }
            .onAppear(perform: setup)
        }
        .presentationDetents([.large])
    }

    private var chips: [FoodItem.Serving] {
        var out = food.servings
        if !out.contains(where: { $0.grams == 100 }) { out.append(.init(label: "100 g", grams: 100)) }
        return out
    }
    private var source: String {
        switch food.src {
        case "sgfoodid": return "SG FoodID"
        case "ifct": return "IFCT 2017"
        case "usda": return "USDA"
        case "off": return "Open Food Facts"
        case "my_label": return "my label"
        case "my_food": return "my food"
        case "recipe": return "my recipe"
        default: return food.src
        }
    }
    private func big(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.title3.bold().monospacedDigit()); Text(l).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }
    private func setup() {
        if let e = editing {
            grams = e.grams ?? 100
            serving = food.servings.first { abs($0.grams - grams) < 0.5 }
            if let s = food.servings.first(where: { e.label.contains($0.label) }), s.grams > 0 { serving = s; qty = grams / s.grams }
        } else if let s = food.servings.first {
            serving = s; grams = s.grams
        }
    }
    private func label() -> String {
        if let s = serving, abs(s.grams * qty - grams) < 0.5, s.label != "100 g" {
            return qty == 1 ? s.label : "\(qty == 0.5 ? "½" : qty == 1.5 ? "1½" : fmt(qty)) × \(s.label)"
        }
        return "\(fmt(grams, 0)) g"
    }
    private func save() {
        let l = label()
        if let e = editing {
            store.change("Updated \(food.name)") { d in
                guard let i = d.food.logs.firstIndex(where: { $0.id == e.id }) else { return }
                d.food.logs[i].grams = grams
                d.food.logs[i].label = l
                d.food.logs[i].meal = meal
                d.food.logs[i].values = FoodDB.values(food, grams: grams)
            }
        } else {
            store.change("Added \(food.name)") { d in
                let id = (d.food.logs.map(\.id).max() ?? 0) + 1
                d.food.logs.append(FoodDB.log(food, grams: grams, label: l, day: day, meal: meal, id: id))
            }
            Haptics.success()
            onAdded?()
        }
        dismiss()
    }
}

/// Calories + macros without a food (restaurant meal, a guess).
struct QuickAddSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    var editing: FoodLog? = nil
    var onAdded: (() -> Void)? = nil
    @State private var name = ""
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What was it? (optional)", text: $name)
                    num("Calories", "kcal", $kcal)
                    num("Protein", "g", $protein)
                    num("Carbs", "g", $carbs)
                    num("Fat", "g", $fat)
                } footer: { Text("Saved as a quick add (tagged in your log). For real nutrient data, search or scan the food instead.") }
                .listRowBackground(Theme.card)
                if let e = editing {
                    Section { Button("Delete this entry", role: .destructive) { store.change("Removed \(e.name)") { $0.food.logs.removeAll { $0.id == e.id } }; dismiss() } }
                        .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle("Quick add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(editing == nil ? "Add" : "Save") { save() }.bold().disabled((kcal ?? 0) <= 0) }
            }
            .onAppear {
                if let e = editing {
                    name = e.name; kcal = e.values["energy_kcal"]; protein = e.values["protein_g"]; carbs = e.values["carbs_g"]; fat = e.values["fat_g"]
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
    private func num(_ t: String, _ u: String, _ b: Binding<Double?>) -> some View {
        HStack {
            Text(t)
            Spacer()
            TextField("0", value: b, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
            Text(u).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }
    private func save() {
        var v: [String: Double] = ["energy_kcal": kcal ?? 0]
        if let protein { v["protein_g"] = protein }
        if let carbs { v["carbs_g"] = carbs }
        if let fat { v["fat_g"] = fat }
        let n = name.isEmpty ? "Quick add" : name
        if let e = editing {
            store.change("Updated \(n)") { d in
                guard let i = d.food.logs.firstIndex(where: { $0.id == e.id }) else { return }
                d.food.logs[i].name = n; d.food.logs[i].values = v; d.food.logs[i].label = "\(Int(kcal ?? 0)) kcal"
            }
        } else {
            store.change("Added \(n)") { d in
                let id = (d.food.logs.map(\.id).max() ?? 0) + 1
                d.food.logs.append(FoodLog(id: id, day: day, meal: meal, foodId: nil, name: n, grams: nil, label: "\(Int(kcal ?? 0)) kcal",
                                           values: v, src: "quick", time: Dates.iso(Date())))
            }
            onAdded?()
        }
        dismiss()
    }
}

/// Save a logged meal as a ⭐ saved meal.
struct SaveMealSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    @State private var name = ""
    var body: some View {
        let logs = store.data.food.logs.filter { $0.day == day && Meals.normal($0.meal) == meal }
        NavigationStack {
            Form {
                Section { TextField("Name", text: $name) }.listRowBackground(Theme.card)
                Section("\(logs.count) items") { ForEach(logs) { l in HStack { Text(l.name).lineLimit(1); Spacer(); Text(l.label).foregroundStyle(.secondary) }.font(.subheadline) } }
                    .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Save meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.change("Saved \(name)") { d in
                            let id = (d.food.savedMeals.map(\.id).max() ?? 0) + 1
                            d.food.savedMeals.append(SavedMeal(id: id, name: name, items: logs.map { MealItem(foodId: $0.foodId, name: $0.name, grams: $0.grams, label: $0.label) }))
                        }
                        dismiss()
                    }.bold().disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { name = "My \(Meals.label(meal).lowercased())" }
        }
        .presentationDetents([.medium])
    }
}

/// Which foods gave me this nutrient today, plus good sources you already eat.
struct NutrientExplorer: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var code: String
    var day: String
    var body: some View {
        let fd = FoodDay.make(store.data, day)
        let t = Targets.make(store, day: day)
        let rows = fd.logs.map { ($0, FoodDay.full($0)[code]) }.sorted { ($0.1 ?? -1) > ($1.1 ?? -1) }
        let total = fd.totals[code] ?? 0
        NavigationStack {
            List {
                Section {
                    NutrientBar(name: Nutrition.name(code), value: fd.totals[code], target: t.target(code), unit: Nutrition.unit(code), limit: t.isLimit(code), note: fd.coverage(code))
                    if let r = t.refs[code] {
                        if let u = r.url, let url = URL(string: u) { Link(destination: url) { Text("Target from: \(r.title)").font(.caption) } }
                        else { Text("Target from: \(r.title)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .listRowBackground(Theme.card)
                Section("From today's food") {
                    ForEach(rows, id: \.0.id) { l, v in
                        HStack {
                            VStack(alignment: .leading) { Text(l.name).font(.subheadline).lineLimit(1); Text(l.label).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if let v {
                                VStack(alignment: .trailing) {
                                    Text("\(fmt(v, 1)) \(Nutrition.unit(code))").font(.subheadline.monospacedDigit())
                                    if total > 0 { Text("\(Int(v / total * 100))%").font(.caption2).foregroundStyle(.secondary) }
                                }
                            } else { Text("no data").font(.caption).foregroundStyle(.tertiary) }
                        }
                    }
                }
                .listRowBackground(Theme.card)
                let best = sources()
                if !best.isEmpty {
                    Section("Rich in \(Nutrition.name(code).lowercased()), from foods you eat") {
                        ForEach(best, id: \.0.id) { f, v in
                            HStack { Text(f.name).font(.subheadline).lineLimit(1); Spacer(); Text("\(fmt(v, 1)) \(Nutrition.unit(code)) / 100 g").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle(Nutrition.name(code))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
    private func sources() -> [(FoodItem, Double)] {
        var ids = Set<Int>()
        for l in store.data.food.logs { if let f = l.foodId { ids.insert(f) } }
        return ids.compactMap { FoodDB.item($0, store.data) }
            .filter { Nutrition.allowed($0, store.data, day: day) }
            .compactMap { f in FoodLibrary.shared.per100(f, code).map { (f, $0) } }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(6).map { $0 }
    }
}
