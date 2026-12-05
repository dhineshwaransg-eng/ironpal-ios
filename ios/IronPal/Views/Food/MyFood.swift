import SwiftUI

/// Food → ⋯ → My foods, meals + recipes.
struct MyFoodView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var embedded = false
    @State private var tab = 0
    @State private var importLink = false
    @State private var askClaude = false
    @State private var editFood: CustomFood?
    @State private var editRecipe: RecipeKey?
    @State private var logRecipe: FoodItem?

    var body: some View {
        let d = store.data
        List {
            Section {
                Picker("", selection: $tab) { Text("Recipes").tag(0); Text("My foods").tag(1); Text("Saved meals").tag(2) }
                    .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            switch tab {
            case 0:
                Section {
                    if d.food.recipes.filter({ !$0.hidden }).isEmpty {
                        empty("No recipes yet. Build one from ingredients: IronPal adds up the nutrients per serving.")
                        Button { editRecipe = RecipeKey(id: 0) } label: { Label("New recipe", systemImage: "frying.pan") }
                    }
                    ForEach(d.food.recipes.filter { !$0.hidden }) { r in
                        let f = FoodDB.recipeItem(r, d)
                        HStack {
                            Button { editRecipe = RecipeKey(id: r.id) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.name).font(.subheadline.weight(.semibold))
                                    if let f, let g = f.servings.first?.grams {
                                        let v = FoodDB.values(f, grams: g)
                                        Text("\(fmt(r.servings, 0)) servings · \(Int(v["energy_kcal"] ?? 0)) kcal · \(fmt(v["protein_g"] ?? 0, 1)) g protein each")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if let f { Button("Log") { logRecipe = f }.buttonStyle(.bordered).controlSize(.small) }
                        }
                    }
                    .onDelete { idx in
                        let list = d.food.recipes.filter { !$0.hidden }
                        let ids = idx.map { list[$0].id }
                        store.change("Recipe removed") { data in for i in data.food.recipes.indices where ids.contains(data.food.recipes[i].id) { data.food.recipes[i].hidden = true } }
                    }
                }
                .listRowBackground(Theme.card)
            case 1:
                Section {
                    if d.food.customFoods.isEmpty {
                        empty("Foods you scan (barcode or label) or type in live here, and come first in search.")
                        Button { editFood = CustomFood(id: 0, name: "") } label: { Label("New food", systemImage: "square.and.pencil") }
                    }
                    ForEach(d.food.customFoods.sorted { $0.name < $1.name }) { c in
                        Button { editFood = c } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.name).font(.subheadline.weight(.semibold))
                                Text([c.brand, "\(Int(c.per100["energy_kcal"] ?? 0)) kcal / 100 g", c.src == "off" ? "Open Food Facts" : c.src == "my_label" ? "from label" : nil]
                                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { idx in
                        let list = d.food.customFoods.sorted { $0.name < $1.name }
                        let ids = idx.map { list[$0].id }
                        store.change("Food removed") { $0.food.customFoods.removeAll { ids.contains($0.id) } }
                    }
                }
                .listRowBackground(Theme.card)
            default:
                Section {
                    if d.food.savedMeals.isEmpty { empty("On the Food screen, tap ⋯ on a meal and choose Save as a meal.") }
                    ForEach(d.food.savedMeals) { m in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.name).font(.subheadline.weight(.semibold))
                            Text(m.items.map { "\($0.name) (\($0.label))" }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in
                        let ids = idx.map { d.food.savedMeals[$0].id }
                        store.change("Saved meal removed") { $0.food.savedMeals.removeAll { ids.contains($0.id) } }
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedList()
        .titleIf(embedded ? nil : "My food")
        .toolbar {
            if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { editRecipe = RecipeKey(id: 0) } label: { Label("New recipe", systemImage: "frying.pan") }
                    Button { importLink = true } label: { Label("Import a recipe from a link", systemImage: "link") }
                    Button { askClaude = true } label: { Label("Ask Claude for recipes", systemImage: "sparkles") }
                    Button { editFood = CustomFood(id: 0, name: "") } label: { Label("New food", systemImage: "square.and.pencil") }
                } label: { Image(systemName: "plus") }.accessibilityLabel("Add")
            }
        }
        .sheet(item: $editFood) { c in CustomFoodEditor(food: c) { _ in } }
        .sheet(item: $editRecipe) { k in RecipeEditor(recipeId: k.id) }
        .sheet(isPresented: $importLink) { RecipeImportSheet() }
        .sheet(isPresented: $askClaude) { ClaudeTaskSheet(task: .recipes) }
        .sheet(item: $logRecipe) { f in AmountSheet(food: f, day: Dates.today, meal: Meals.now()) }
    }
    private func empty(_ t: String) -> some View { Text(t).font(.subheadline).foregroundStyle(.secondary) }
}

struct RecipeKey: Identifiable { var id: Int }

/// Make or fix one of your foods. Values can be typed per 100 g or per serving.
struct CustomFoodEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var food: CustomFood
    var onSave: (CustomFood) -> Void
    @State private var f = CustomFood(id: 0, name: "")
    @State private var values: [String: Double] = [:]
    @State private var perServing = false
    @State private var servingLabel = "1 serving"
    @State private var servingG: Double?
    @State private var more = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $f.name)
                    TextField("Brand (optional)", text: $f.brand)
                    Picker("Type", selection: $f.diet) { ForEach(Diet.order, id: \.self) { Text(Diet.label($0)).tag($0) } }
                    if let b = f.barcode { LabeledContent("Barcode", value: b) }
                }
                .listRowBackground(Theme.card)
                Section("Serving") {
                    TextField("Label, e.g. 1 packet", text: $servingLabel)
                    HStack {
                        Text("Weight")
                        Spacer()
                        TextField("g", value: $servingG, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                        Text("g").foregroundStyle(.secondary)
                    }
                    Picker("Numbers below are", selection: $perServing) { Text("per 100 g").tag(false); Text("per serving").tag(true) }
                        .disabled((servingG ?? 0) <= 0 && !perServing)
                }
                .listRowBackground(Theme.card)
                Section {
                    ForEach(["energy_kcal", "protein_g", "carbs_g", "fat_g", "satfat_g", "sugar_g", "fibre_g", "sodium_mg"], id: \.self) { field($0) }
                    DisclosureGroup("More nutrients", isExpanded: $more) {
                        ForEach(["added_sugar_g", "cholesterol_mg", "calcium_mg", "iron_mg", "potassium_mg", "magnesium_mg", "zinc_mg", "vit_c_mg", "vit_b12_ug", "vit_d_ug"], id: \.self) { field($0) }
                    }
                } header: { Text("Nutrition") } footer: {
                    Text(f.src == "off" ? "From Open Food Facts (ODbL). Check them against the pack." : f.src == "my_label" ? "Read from your photo. Check each number against the label." : "Leave blank what the label doesn't show (blank = no data, not zero).")
                }
                .listRowBackground(Theme.card)
                if food.id != 0 {
                    Section {
                        Button("Delete this food", role: .destructive) {
                            store.change("Food removed") { $0.food.customFoods.removeAll { $0.id == food.id } }
                            dismiss()
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle(food.id == 0 ? "New food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.bold().disabled(f.name.trimmingCharacters(in: .whitespaces).isEmpty || values["energy_kcal"] == nil || (perServing && (servingG ?? 0) <= 0))
                }
            }
            .onAppear {
                f = food
                values = food.per100
                if let s = food.servings.first { servingLabel = s.label; servingG = s.grams }
            }
        }
    }

    private func field(_ code: String) -> some View {
        HStack {
            Text(Nutrition.name(code))
            Spacer()
            TextField("–", value: Binding(get: { values[code] }, set: { values[code] = $0 }), format: .number)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
            Text(Nutrition.unit(code)).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
        }
    }

    private func save() {
        var out = f
        out.name = out.name.trimmingCharacters(in: .whitespaces)
        if let g = servingG, g > 0 { out.servings = [.init(label: servingLabel.isEmpty ? "1 serving" : servingLabel, grams: g)] } else { out.servings = [] }
        out.per100 = perServing ? values.mapValues { ($0 * 100 / (servingG ?? 100) * 100).rounded() / 100 } : values
        let isNew = out.id == 0
        store.change(isNew ? "Saved \(out.name)" : "Updated \(out.name)") { d in
            if isNew { out.id = FoodDB.nextCustomId(d); d.food.customFoods.append(out) }
            else if let i = d.food.customFoods.firstIndex(where: { $0.id == out.id }) { d.food.customFoods[i] = out }
        }
        if isNew, let saved = store.data.food.customFoods.last { onSave(saved) } else { onSave(out) }
        dismiss()
    }
}

/// Recipe builder: ingredients + raw grams, servings, optional cooked pot weight. Nutrients add up on the phone.
struct RecipeEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var recipeId: Int
    var draft: Recipe? = nil
    @State private var r = Recipe(id: 0, name: "", servings: 4, cookedWeightG: nil, steps: [], notes: "", hidden: false, ingredients: [])
    @State private var steps = ""
    @State private var addIng = false
    @State private var knowsPot = false

    var body: some View {
        NavigationStack {
            let preview = FoodDB.recipeItem(r, store.data)
            Form {
                Section {
                    TextField("Recipe name", text: $r.name)
                    Stepper("Servings: \(fmt(r.servings, 0))", value: $r.servings, in: 1...30)
                    Toggle("I know the cooked pot weight", isOn: $knowsPot)
                    if knowsPot {
                        HStack {
                            Text("Whole pot, cooked")
                            Spacer()
                            TextField("g", value: $r.cookedWeightG, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                            Text("g").foregroundStyle(.secondary)
                        }
                    }
                } footer: { Text(knowsPot ? "Then you can log it by grams on your plate." : "Without it, one serving = raw total ÷ servings.") }
                .listRowBackground(Theme.card)
                Section {
                    ForEach(r.ingredients.indices, id: \.self) { i in
                        let ing = r.ingredients[i]
                        HStack {
                            Text(FoodDB.item(ing.foodId, store.data)?.name ?? ing.label).font(.subheadline).lineLimit(2)
                            Spacer()
                            TextField("g", value: $r.ingredients[i].grams, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 64)
                            Text("g").foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { r.ingredients.remove(atOffsets: $0) }
                    Button { addIng = true } label: { Label("Add ingredient", systemImage: "plus") }
                } header: { Text("Ingredients (raw weights)") } footer: { Text("Add salt and oil too, so sodium and fat are real.") }
                .listRowBackground(Theme.card)
                if let p = preview, let g = p.servings.first?.grams {
                    let v = FoodDB.values(p, grams: g)
                    Section("One serving (\(fmt(g, 0)) g)") {
                        HStack {
                            ForEach([("kcal", v["energy_kcal"]), ("protein", v["protein_g"]), ("carbs", v["carbs_g"]), ("fat", v["fat_g"])], id: \.0) { n, x in
                                VStack { Text(fmt(x ?? 0, n == "kcal" ? 0 : 1)).font(.headline.monospacedDigit()); Text(n).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
                            }
                        }
                        if let s = v["sodium_mg"] { LabeledContent("Sodium", value: "\(Int(s)) mg") }
                        if let fb = v["fibre_g"] { LabeledContent("Fibre", value: "\(fmt(fb, 1)) g") }
                        LabeledContent("Type", value: Diet.label(p.diet))
                    }
                    .listRowBackground(Theme.card)
                }
                Section("Steps (one per line)") {
                    TextField("Soak, pressure cook 3 whistles…", text: $steps, axis: .vertical).lineLimit(4...12)
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(recipeId == 0 ? "New recipe" : "Edit recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.bold().disabled(r.name.isEmpty || r.ingredients.isEmpty) }
            }
            .sheet(isPresented: $addIng) {
                FoodSearchPicker(title: "Add ingredient") { f in
                    r.ingredients.append(Ingredient(foodId: f.id, grams: f.servings.first?.grams ?? 100, label: f.name))
                }
            }
            .onAppear {
                if let x = store.data.food.recipes.first(where: { $0.id == recipeId }) ?? draft { r = x; knowsPot = x.cookedWeightG != nil; steps = x.steps.joined(separator: "\n") }
            }
        }
    }
    private func save() {
        var out = r
        if !knowsPot { out.cookedWeightG = nil }
        out.steps = steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        store.change(recipeId == 0 ? "Saved recipe \(out.name)" : "Updated \(out.name)") { d in
            if let i = d.food.recipes.firstIndex(where: { $0.id == out.id && out.id != 0 }) { d.food.recipes[i] = out }
            else { out.id = FoodDB.nextRecipeId(d); d.food.recipes.append(out) }
        }
        dismiss()
    }
}
