import SwiftUI
import Charts

/// Food → Today. Everything for one day on one scroll: rings, macros, advice, meals, water, vitamins + minerals, the week.
struct FoodTab: View {
    @Environment(AppStore.self) private var store
    @Binding var showProfile: Bool
    @State private var day = Dates.today
    @State private var logMeal: MealKey?
    @State private var editing: FoodLog?
    @State private var explore: String?
    @State private var saveMeal: MealKey?
    @State private var showSettings = false
    @State private var showMine = false
    @State private var section = 0
    @State private var checkIn = false
    @State private var claude = false
    @State private var shareItems: [Any]?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $section) { Text("Today").tag(0); Text("Plan").tag(1); Text("Recipes").tag(2) }
                .pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 6)
            switch section {
            case 1: MealPlanView()
            case 2: MyFoodView(embedded: true)
            default: today
            }
        }
        .themedScreen()
        .navigationTitle(section == 1 ? "Meal plan" : section == 2 ? "Recipes" : day == Dates.today ? "Today" : Dates.pretty(day))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button { showSettings = true } label: { Label("Targets + food settings", systemImage: "slider.horizontal.3") }
                    Button { checkIn = true } label: { Label("Weekly check-in", systemImage: "checklist") }
                    Button { claude = true } label: { Label("Ask Claude: recipes, plan, groceries", systemImage: "sparkles") }
                    Button { if let img = ShareRender.image(FoodShareCard(day: day), store: store) { shareItems = [img] } } label: { Label("Share today's food", systemImage: "square.and.arrow.up") }
                    Divider()
                    Button { copyDay(from: Dates.addDays(day, -1)) } label: { Label("Copy yesterday into this day", systemImage: "doc.on.doc") }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("More options")
            }
            ToolbarItem(placement: .topBarTrailing) { ProfileButton(show: $showProfile) }
        }
        .sheet(item: $logMeal) { k in LogFoodSheet(day: day, meal: k.meal) }
        .sheet(item: $editing) { l in
            if let fid = l.foodId, let f = FoodDB.item(fid, store.data) { AmountSheet(food: f, day: day, meal: l.meal, editing: l) }
            else { QuickAddSheet(day: day, meal: l.meal, editing: l) }
        }
        .sheet(item: Binding(get: { explore.map { NutrientKey(code: $0) } }, set: { explore = $0?.code })) { k in NutrientExplorer(code: k.code, day: day) }
        .sheet(item: $saveMeal) { k in SaveMealSheet(day: day, meal: k.meal) }
        .sheet(isPresented: $showSettings) { NavigationStack { FoodSettingsView() } }
        .sheet(isPresented: $showMine) { NavigationStack { MyFoodView() } }
        .sheet(isPresented: $checkIn) { CheckInSheet() }
        .sheet(isPresented: $claude) { NavigationStack { ClaudeHubView() } }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) { ShareSheet(items: shareItems ?? []) }
        .onChange(of: store.logFoodRequested) { _, v in
            guard v else { return }
            store.logFoodRequested = false
            section = 0
            logMeal = MealKey(meal: day == Dates.today ? Meals.now() : "snack")
        }
        .onAppear {
            if store.logFoodRequested { store.logFoodRequested = false; logMeal = MealKey(meal: Meals.now()) }
            switch Shots.route {
            case "food.log": logMeal = MealKey(meal: "lunch")
            case "food.settings": showSettings = true
            case "food.mine": showMine = true
            case "food.plan": section = 1
            case "food.recipes": section = 2
            case "food.checkin": checkIn = true
            case "food.claude": claude = true
            default: break
            }
        }
    }

    private var today: some View {
        let fd = FoodDay.make(store.data, day)
        let t = Targets.make(store, day: day)
        return ScrollView {
            VStack(spacing: 14) {
                WeekStrip(day: $day)
                badges(t)
                ringsCard(fd, t)
                adviceCard(fd, t)
                if day == Dates.today && WeeklyReview.due(store.data) {
                    Button { checkIn = true } label: {
                        Label("Weekly check-in is ready: see how the week went", systemImage: "checklist")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
                macroCard(fd, t)
                ForEach(mealsToShow(fd), id: \.self) { m in mealCard(m, fd) }
                waterCard(fd, t)
                if store.data.food.fastingOn || Fasting.running(store.data) != nil { FastingCard() }
                HabitsCard(day: day)
                StreaksRow()
                nutrientsCard(fd, t)
                FoodWeekChart(endDay: day)
                Spacer(minLength: 90)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .overlay(alignment: .bottomTrailing) {
            if #unavailable(iOS 26.0) { FloatingAdd { logMeal = MealKey(meal: day == Dates.today ? Meals.now() : "snack") } }
        }
    }

    // ------------------------------------------------------------ pieces
    private func badges(_ t: DayTargets) -> some View {
        let veg = Nutrition.isVegDay(store.data, day)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if veg { Badge(text: store.data.food.prefs.eggsOnVegDays ? "Veg + egg" : "Veg, no egg", icon: "leaf.fill", color: Theme.good) }
                switch t.dayType {
                case "training": Badge(text: "Training", icon: "dumbbell.fill", color: Theme.accentSoft)
                case "cardio": Badge(text: "Cardio", icon: "figure.run", color: Theme.water)
                default: Badge(text: "Rest", icon: "bed.double.fill", color: Theme.neutral)
                }
                Badge(text: Targets.mode(store.data).label, icon: "target", color: Theme.warn)
            }
        }
    }

    private func ringsCard(_ fd: FoodDay, _ t: DayTargets) -> some View {
        Card {
            HStack(spacing: 4) {
                RingStat(title: "Calories", value: fd.totals["energy_kcal"] ?? 0, target: t.kcal, unit: "kcal", color: Theme.accent)
                RingStat(title: "Protein", value: fd.totals["protein_g"] ?? 0, target: t.protein, unit: "g", color: Theme.good)
                Button { addWater(250) } label: { RingStat(title: "Water", value: fd.waterMl, target: t.waterMl, unit: "ml", color: Theme.water) }
                    .buttonStyle(.plain).accessibilityHint("Adds 250 ml")
                RingStat(title: "Sodium", value: fd.totals["sodium_mg"] ?? 0, target: t.limits["sodium_mg"] ?? 2000, unit: "mg", color: Theme.neutral, limit: true)
            }
            let kLeft = max(0, t.kcal - (fd.totals["energy_kcal"] ?? 0)), pLeft = max(0, t.protein - (fd.totals["protein_g"] ?? 0))
            Text("\(Int(kLeft)) kcal and \(Int(pLeft)) g protein left\(t.cardioAdded > 0 ? " (target includes +\(Int(t.cardioAdded)) for cardio)" : "") · tap water for +250 ml")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }

    private func adviceCard(_ fd: FoodDay, _ t: DayTargets) -> some View {
        let a = FoodAdvice.make(store, fd, t)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: a.icon).font(.title3).foregroundStyle(Theme.accentSoft).frame(width: 28)
            Text(a.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.accentFaint, in: RoundedRectangle(cornerRadius: 16))
    }

    private func macroCard(_ fd: FoodDay, _ t: DayTargets) -> some View {
        Card {
            HStack(spacing: 14) {
                macro("Carbs", fd.totals["carbs_g"] ?? 0, t.carbs, Theme.accentSoft)
                macro("Fat", fd.totals["fat_g"] ?? 0, t.fat, Theme.warn)
                macro("Fibre", fd.totals["fibre_g"] ?? 0, t.mins["fibre_g"] ?? 26, Theme.good)
            }
            Divider().overlay(Theme.line)
            NutrientBar(name: "Saturated fat", value: fd.totals["satfat_g"], target: t.limits["satfat_g"], unit: "g", limit: true, note: fd.coverage("satfat_g"))
            NutrientBar(name: "Sugar", value: fd.totals["sugar_g"], target: t.limits["added_sugar_g"], unit: "g", limit: true,
                        note: t.limits["added_sugar_g"] != nil ? "Limit is for added sugar (HPB); total sugar shown." : nil)
        }
    }
    private func macro(_ name: String, _ v: Double, _ target: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text("\(Int(v.rounded()))").font(.title3.bold().monospacedDigit()) + Text(" / \(Int(target)) g").font(.caption).foregroundStyle(.secondary)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.opacity(0.18))
                    Capsule().fill(c).frame(width: g.size.width * min(1, target > 0 ? v / target : 0))
                }
            }.frame(height: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mealsToShow(_ fd: FoodDay) -> [String] {
        Meals.all.filter { Meals.core.contains($0) || !fd.perMeal($0).isEmpty }
    }

    private func mealCard(_ meal: String, _ fd: FoodDay) -> some View {
        let logs = fd.perMeal(meal)
        let kcal = fd.sum(logs, "energy_kcal"), prot = fd.sum(logs, "protein_g")
        return Card(padding: 14) {
            HStack {
                Image(systemName: Meals.icon(meal)).foregroundStyle(Theme.accentSoft)
                Text(Meals.label(meal)).font(.headline)
                Spacer()
                if !logs.isEmpty {
                    Text("\(Int(kcal)) kcal · \(Int(prot)) g protein").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Menu {
                    Button { logMeal = MealKey(meal: meal) } label: { Label("Add food", systemImage: "plus") }
                    if !logs.isEmpty {
                        Button { saveMeal = MealKey(meal: meal) } label: { Label("Save as a meal", systemImage: "star") }
                        if day != Dates.today { Button { copyMeal(meal, from: day, to: Dates.today) } label: { Label("Copy to today", systemImage: "doc.on.doc") } }
                    }
                    Button { copyMeal(meal, from: Dates.addDays(day, -1), to: day) } label: { Label("Same as yesterday", systemImage: "arrow.uturn.backward") }
                } label: { Image(systemName: "ellipsis").frame(width: 30, height: 30) }
                .accessibilityLabel("\(Meals.label(meal)) options")
            }
            if logs.isEmpty {
                Button { logMeal = MealKey(meal: meal) } label: {
                    Label("Add \(Meals.label(meal).lowercased())", systemImage: "plus.circle").font(.subheadline)
                }
                .buttonStyle(.plain).foregroundStyle(Theme.accentSoft)
            }
            ForEach(logs) { l in
                Button { editing = l } label: { logRow(l) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editing = l } label: { Label("Edit amount", systemImage: "pencil") }
                        if day != Dates.today { Button { copy([l], to: Dates.today, meal: l.meal) } label: { Label("Add again today", systemImage: "doc.on.doc") } }
                        Button(role: .destructive) { store.change("Removed \(l.name)") { $0.food.logs.removeAll { $0.id == l.id } } } label: { Label("Delete", systemImage: "trash") }
                    }
            }
        }
    }

    private func logRow(_ l: FoodLog) -> some View {
        let v = FoodDay.full(l)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.name).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(l.label).font(.caption).foregroundStyle(.secondary)
                    if let s = l.src, let tag = srcTag(s) { Text(tag).font(.caption2.weight(.semibold)).foregroundStyle(Theme.warn) }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int((v["energy_kcal"] ?? 0).rounded())) kcal").font(.subheadline.monospacedDigit())
                Text("\(fmt(v["protein_g"] ?? 0, 1)) g P").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
    private func srcTag(_ s: String) -> String? { ["quick": "quick add", "estimate": "estimate"][s] }

    private func waterCard(_ fd: FoodDay, _ t: DayTargets) -> some View {
        let glasses = Int(t.waterMl / 250)
        let have = Int(fd.waterMl / 250)
        return Card(padding: 14) {
            HStack {
                Label("Water", systemImage: "drop.fill").font(.headline).foregroundStyle(Theme.water)
                Spacer()
                Text("\(Int(fd.waterMl)) / \(Int(t.waterMl)) ml").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(0..<max(glasses, have), id: \.self) { i in
                    Image(systemName: i < have ? "drop.fill" : "drop").font(.title3)
                        .foregroundStyle(i < have ? Theme.water : Theme.water.opacity(0.35))
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 10) {
                Button { addWater(-250) } label: { Image(systemName: "minus").frame(maxWidth: .infinity) }.buttonStyle(SoftButton()).disabled(fd.waterMl <= 0).accessibilityLabel("Less")
                Button { addWater(250) } label: { Text("+250 ml").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                Button { addWater(500) } label: { Text("+500 ml").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
            }
        }
    }

    private func nutrientsCard(_ fd: FoodDay, _ t: DayTargets) -> some View {
        let veg = Nutrition.isVegDay(store.data, day)
        let cols = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]
        return Card {
            HStack {
                Text("Vitamins + minerals").font(.headline)
                Spacer()
                if veg { Text("B12 · iron · calcium matter most on veg days").font(.caption2).foregroundStyle(Theme.good).multilineTextAlignment(.trailing) }
            }
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(Nutrition.micros + ["cholesterol_mg"], id: \.self) { c in
                    Button { explore = c } label: {
                        NutrientBar(name: Nutrition.name(c), value: fd.totals[c], target: t.mins[c] ?? t.limits[c], unit: Nutrition.unit(c),
                                    limit: t.isLimit(c), note: fd.coverage(c),
                                    color: veg && ["vit_b12_ug", "iron_mg", "calcium_mg"].contains(c) ? Theme.good : Theme.accentSoft)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Targets: Singapore HPB guidelines for your age and sex. Tap a nutrient to see which foods gave it.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }

    // ------------------------------------------------------------ actions
    private func addWater(_ ml: Double) {
        Haptics.tap()
        store.change(ml > 0 ? "+\(Int(ml)) ml water" : "−250 ml water", silent: true) { d in
            if ml > 0 { d.food.water.append(WaterLog(day: day, ml: ml)) }
            else if let i = d.food.water.lastIndex(where: { $0.day == day }) {
                if d.food.water[i].ml > 250 { d.food.water[i].ml -= 250 } else { d.food.water.remove(at: i) }
            }
        }
    }
    private func copy(_ logs: [FoodLog], to target: String, meal: String) {
        guard !logs.isEmpty else { return }
        store.change("Added \(logs.count) item\(logs.count == 1 ? "" : "s")") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            for l in logs { var n = l; n.id = id; n.day = target; n.meal = meal; n.time = Dates.iso(Date()); d.food.logs.append(n); id += 1 }
        }
        Haptics.success()
    }
    private func copyMeal(_ meal: String, from: String, to: String) {
        let logs = store.data.food.logs.filter { $0.day == from && Meals.normal($0.meal) == meal }
        if logs.isEmpty { store.toast = "Nothing logged for \(Meals.label(meal).lowercased()) on \(Dates.pretty(from))."; return }
        copy(logs, to: to, meal: meal)
    }
    private func copyDay(from: String) {
        let logs = store.data.food.logs.filter { $0.day == from }
        if logs.isEmpty { store.toast = "Nothing logged on \(Dates.pretty(from))."; return }
        store.change("Copied \(logs.count) items from \(Dates.pretty(from))") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            for l in logs { var n = l; n.id = id; n.day = day; d.food.logs.append(n); id += 1 }
        }
    }
}

struct MealKey: Identifiable { var meal: String; var id: String { meal } }
struct NutrientKey: Identifiable { var code: String; var id: String { code } }

/// Sun–Sat strip of the current week with a tiny calorie ring per day.
struct WeekStrip: View {
    @Environment(AppStore.self) private var store
    @Binding var day: String
    var body: some View {
        let start = Dates.weekStart(day)
        let target = Targets.make(store, day: Dates.today).kcal
        HStack(spacing: 0) {
            Button { day = Dates.addDays(day, -7) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 44) }
                .accessibilityLabel("Previous week")
            ForEach(0..<7, id: \.self) { i in
                let d = Dates.addDays(start, i)
                let kcal = store.data.food.logs.filter { $0.day == d }.reduce(0) { $0 + ($1.values["energy_kcal"] ?? 0) }
                let future = d > Dates.today
                Button { if !future { day = d; Haptics.tap() } } label: {
                    VStack(spacing: 4) {
                        Text(Dates.pretty(d, style: "EEEEE")).font(.caption2).foregroundStyle(.secondary)
                        ZStack {
                            Ring(value: kcal, target: target, color: Theme.accent, lineWidth: 3)
                            Text(Dates.pretty(d, style: "d")).font(.caption.weight(d == day ? .bold : .regular))
                        }
                        .frame(width: 34, height: 34)
                        .background(d == day ? Theme.accentFaint : .clear, in: Circle())
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(future ? 0.35 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Dates.pretty(d, style: "EEEE d MMMM"))\(d == day ? ", selected" : "")")
            }
            Button { day = min(Dates.today, Dates.addDays(day, 7)) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 44) }
                .disabled(Dates.weekStart(day) >= Dates.weekStart(Dates.today))
                .accessibilityLabel("Next week")
        }
        .padding(.vertical, 6)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Last 7 days: calories and protein against target.
struct FoodWeekChart: View {
    @Environment(AppStore.self) private var store
    var endDay: String
    @State private var metric = "energy_kcal"
    var body: some View {
        let days = (0..<7).map { Dates.addDays(endDay, $0 - 6) }
        let t = Targets.make(store, day: endDay)
        let target = metric == "energy_kcal" ? t.kcal : t.protein
        let rows = days.map { d -> (String, Double, Double) in
            let total = store.data.food.logs.filter { $0.day == d }.reduce(0.0) { $0 + (FoodDay.full($1)[metric] ?? 0) }
            return (d, total, target)
        }
        let logged = rows.filter { $0.1 > 0 }
        let avg = logged.isEmpty ? 0 : logged.reduce(0) { $0 + $1.1 } / Double(logged.count)
        Card {
            HStack {
                Text("Last 7 days").font(.headline)
                Spacer()
                Picker("", selection: $metric) { Text("Calories").tag("energy_kcal"); Text("Protein").tag("protein_g") }
                    .pickerStyle(.segmented).frame(width: 190)
            }
            Text("Average \(Int(avg)) \(metric == "energy_kcal" ? "kcal" : "g") on \(logged.count) logged day\(logged.count == 1 ? "" : "s")")
                .font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(rows, id: \.0) { r in
                    BarMark(x: .value("Day", Dates.pretty(r.0, style: "EEE")), y: .value("Amount", r.1))
                        .foregroundStyle(r.1 > r.2 * 1.1 && metric == "energy_kcal" ? Theme.warn : Theme.accent)
                        .cornerRadius(4)
                }
                if let t = rows.last?.2 {
                    RuleMark(y: .value("Target", t)).foregroundStyle(Theme.neutral.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .trailing) { Text("target").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 160)
        }
    }
}
