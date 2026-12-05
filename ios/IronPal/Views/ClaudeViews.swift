import SwiftUI

/// Profile → Claude, Food → ⋯ → Claude: everything Claude can do for you, in one place.
struct ClaudeHubView: View {
    @Environment(AppStore.self) private var store
    @State private var task: ClaudeTask?
    @State private var guide = false

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "sparkles").font(.title2).foregroundStyle(Theme.accentSoft)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.data.claudeShortcutReady ? "Automatic: one tap, Claude answers, IronPal opens the result." : "Set up the IronPal Claude shortcut once for one-tap answers.")
                            .font(.subheadline.weight(.semibold))
                        Text("Uses the Claude app on your plan. Claude writes recipes, plans and lists; IronPal does all the nutrition numbers.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button { guide = true } label: { Label(store.data.claudeShortcutReady ? "Shortcut set up ✓ (see steps)" : "Set up the shortcut (3 steps)", systemImage: "square.2.layers.3d") }
            }
            .listRowBackground(Theme.card)
            Section("Food") {
                if store.data.food.prefs.kitchen.isEmpty || store.data.food.prefs.cuisine.isEmpty {
                    Label("Tip: add your cooking style and kitchen in Food → ⋯ → Targets, so Claude's recipes fit you.", systemImage: "lightbulb")
                        .font(.caption).foregroundStyle(Theme.warn)
                }
                ForEach([ClaudeTask.recipes, .proteinGap, .weekPlan, .groceries]) { t in row(t) }
            }
            .listRowBackground(Theme.card)
            Section("Training + anything") {
                ForEach([ClaudeTask.training, .question]) { t in row(t) }
            }
            .listRowBackground(Theme.card)
            Section {
                Button { pasteNow() } label: { Label("Paste a Claude reply", systemImage: "doc.on.clipboard") }
            } footer: { Text("Copied a reply from the Claude app yourself? Paste it here: IronPal finds the recipes, plan, grocery items or routine in it.") }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Claude")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $task) { t in ClaudeTaskSheet(task: t) }
        .sheet(isPresented: $guide) { NavigationStack { ClaudeShortcutGuide() } }
        .onAppear { if Shots.wants("claude.task") { task = .recipes } }
    }

    private func row(_ t: ClaudeTask) -> some View {
        Button { task = t } label: {
            HStack(spacing: 12) {
                Image(systemName: t.icon).font(.title3).foregroundStyle(Theme.accentSoft).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.subheadline.weight(.semibold))
                    Text(t.blurb).font(.caption).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }
    private func pasteNow() {
        guard let t = UIPasteboard.general.string, !t.isEmpty else { store.toast = "The clipboard is empty."; return }
        store.pendingClaudeReply = t
    }
}

/// One request: optional details, then Ask Claude (automatic) or share + paste.
struct ClaudeTaskSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var task: ClaudeTask
    @State private var details = ""
    @State private var share: [Any]?
    @State private var error: String?
    @State private var guide = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(task.blurb).font(.subheadline).foregroundStyle(.secondary)
                    TextField(task.placeholder, text: $details, axis: .vertical).lineLimit(2...6)
                }
                .listRowBackground(Theme.card)
                Section {
                    if store.data.claudeShortcutReady {
                        Button { Task { await auto() } } label: { Label("Ask Claude", systemImage: "sparkles").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton()).disabled(task == .question && details.isEmpty)
                        Text("Shortcuts runs Claude and brings the answer back here to review.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button { guide = true } label: { Label("Set up one-tap answers (3 steps)", systemImage: "square.2.layers.3d") }
                    }
                    Button { share = [prompt]; ClaudeLink.copyPrivately(prompt) } label: { Label(store.data.claudeShortcutReady ? "Or send with the share sheet" : "Send to the Claude app", systemImage: "square.and.arrow.up") }
                        .disabled(task == .question && details.isEmpty)
                    Button { paste() } label: { Label("Paste Claude's reply", systemImage: "doc.on.clipboard") }
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.warn) }
                }
                .listRowBackground(Theme.card)
                Section {
                    DisclosureGroup("What IronPal sends") {
                        Text(prompt).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) { ShareSheet(items: share ?? []) }
            .sheet(isPresented: $guide) { NavigationStack { ClaudeShortcutGuide() } }
        }
    }
    private var prompt: String { ClaudeLink.prompt(task, details: details.trimmingCharacters(in: .whitespacesAndNewlines), store: store) }
    private func auto() async {
        let ok = await ClaudeLink.runShortcut(prompt: prompt)
        if ok { dismiss() } else { error = "Couldn't open Shortcuts. Is the “\(ClaudeLink.shortcutName)” shortcut there?" }
    }
    private func paste() {
        guard let t = UIPasteboard.general.string, !t.isEmpty else { error = "The clipboard is empty: copy Claude's whole reply first."; return }
        guard t != prompt else { error = "That's IronPal's own request. Copy Claude's reply instead."; return }
        store.pendingClaudeReply = t
        dismiss()
    }
}

/// Claude's reply, ready to save: tick what to keep. Shown wherever the app is when a reply arrives.
struct ClaudeReviewView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var envDismiss
    var text: String
    var onClose: (() -> Void)? = nil
    private func dismiss() { if let onClose { onClose() } else { envDismiss() } }
    @State private var bundle: ClaudeBundle?
    @State private var parsed = false
    @State private var fixing: (Int, Int)?
    @State private var keepRoutine = true

    var body: some View {
        NavigationStack {
            Group {
                if let b = bundle { content(b) }
                else if parsed {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("No IronPal data in this reply", systemImage: "questionmark.circle").font(.headline)
                            Text("Claude answered in plain text. Here it is:").font(.subheadline).foregroundStyle(.secondary)
                            Text(text).font(.subheadline).textSelection(.enabled)
                        }
                        .padding()
                    }
                    .themedScreen()
                } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).themedScreen() }
            }
            .navigationTitle("From Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Discard") { dismiss() } }
                if bundle != nil { ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.bold() } }
            }
            .task {
                guard !parsed else { return }
                bundle = ClaudeImport.parse(text, store: store)
                parsed = true
            }
            .sheet(isPresented: Binding(get: { fixing != nil }, set: { if !$0 { fixing = nil } })) {
                if case let (ri, ii)? = fixing, let b = bundle, ri < b.recipes.count, ii < b.recipes[ri].items.count {
                    FoodSearchPicker(initial: b.recipes[ri].items[ii].query, title: "Match ingredient") { f in bundle?.recipes[ri].items[ii].food = f }
                }
            }
        }
    }

    @ViewBuilder private func content(_ b: ClaudeBundle) -> some View {
        List {
            if !b.recipes.isEmpty {
                ForEach(b.recipes.indices, id: \.self) { ri in
                    Section {
                        recipeHeader(ri)
                        ForEach(b.recipes[ri].items.indices, id: \.self) { ii in ingredientRow(ri, ii) }
                        if !b.recipes[ri].steps.isEmpty {
                            DisclosureGroup("\(b.recipes[ri].steps.count) steps") {
                                ForEach(Array(b.recipes[ri].steps.enumerated()), id: \.offset) { i, s in Text("\(i + 1). \(s)").font(.caption) }
                            }
                        }
                    } header: { Text(ri == 0 ? "Recipes" : "") }
                    .listRowBackground(Theme.card)
                }
            }
            if !b.plan.isEmpty {
                Section("Meal plan") {
                    ForEach(b.plan.indices, id: \.self) { i in
                        Toggle(isOn: Binding(get: { bundle?.plan[i].include ?? false }, set: { bundle?.plan[i].include = $0 })) {
                            VStack(alignment: .leading) {
                                Text(b.plan[i].recipe).font(.subheadline)
                                Text("\(Dates.pretty(b.plan[i].day)) · \(Meals.label(b.plan[i].meal)) · ×\(fmt(b.plan[i].servings, 1))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            if !b.grocery.isEmpty {
                Section("Grocery list") {
                    ForEach(b.grocery.indices, id: \.self) { i in
                        Toggle(isOn: Binding(get: { bundle?.grocery[i].include ?? false }, set: { bundle?.grocery[i].include = $0 })) {
                            VStack(alignment: .leading) {
                                Text(b.grocery[i].name).font(.subheadline)
                                Text("\(b.grocery[i].grams.map { "\(Int($0)) g · " } ?? "")\(b.grocery[i].shop)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            if case let (r, missing)? = b.routine {
                Section("Training routine") {
                    Toggle("Save “\(r.name)” and make it active", isOn: $keepRoutine)
                    ForEach(r.days) { d in Text("\(d.name): \(d.exercises.map(\.name).joined(separator: ", "))").font(.caption) }
                    if !missing.isEmpty { Text("Not in the library (skipped): \(missing.joined(separator: ", "))").font(.caption).foregroundStyle(Theme.warn) }
                }
                .listRowBackground(Theme.card)
            }
            Section {
                Text("Nutrition comes from IronPal's food database (orange = no match yet; tap it to pick the right food). Everything can be undone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
    }

    private func recipeHeader(_ ri: Int) -> some View {
        let dr = bundle!.recipes[ri]
        let item = FoodDB.recipeItem(dr.recipe(id: 0), store.data)
        let v = item.flatMap { i in i.servings.first.map { FoodDB.values(i, grams: $0.grams) } } ?? [:]
        let allowed = item.map { Nutrition.allowed($0, store.data, day: Dates.today) } ?? true
        return Toggle(isOn: Binding(get: { bundle?.recipes[ri].include ?? false }, set: { bundle?.recipes[ri].include = $0 })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(dr.name).font(.headline)
                Text("\(fmt(dr.servings, 0)) servings · \(Int(v["energy_kcal"] ?? 0)) kcal · \(fmt(v["protein_g"] ?? 0, 1)) g protein each")
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.accentSoft)
                if !allowed { Label("Has a non-veg ingredient: tap it below to swap", systemImage: "leaf").font(.caption).foregroundStyle(Theme.warn).lineLimit(2) }
                let unmatched = dr.items.filter { $0.food == nil }.count
                if unmatched > 0 { Text("\(unmatched) ingredient\(unmatched == 1 ? "" : "s") not matched yet (skipped unless you pick a food)").font(.caption).foregroundStyle(Theme.warn) }
            }
        }
    }

    private func ingredientRow(_ ri: Int, _ ii: Int) -> some View {
        let p = bundle!.recipes[ri].items[ii]
        return Button { fixing = (ri, ii) } label: {
            HStack {
                Text("\(Int(p.resolvedGrams)) g").font(.caption.monospacedDigit()).frame(width: 52, alignment: .leading).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.query).font(.subheadline)
                    Text(p.food.map { "→ \($0.name)" } ?? "Choose a food").font(.caption).foregroundStyle(p.food == nil ? Theme.warn : .secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: p.food == nil ? "exclamationmark.circle.fill" : "chevron.right").font(.caption).foregroundStyle(p.food == nil ? Theme.warn : Color.secondary.opacity(0.5))
            }
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard let b = bundle else { return }
        var msg = ClaudeImport.save(b, store: store)
        if keepRoutine, case let (r, _)? = b.routine {
            store.change("Added \(r.name) from Claude") { d in d.routines.append(r); d.activeRoutineId = r.id }
            msg += (msg == "Nothing selected" ? "Saved" : ",") + " routine \(r.name)"
        }
        store.toast = msg
        Haptics.success()
        dismiss()
    }
}

/// 3 steps, once: Get Clipboard → Ask Claude → Send Claude Reply to IronPal.
struct ClaudeShortcutGuide: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section {
                Text("IronPal puts its request on the clipboard and runs this shortcut. The shortcut asks the Claude app and hands the answer back to IronPal.")
                    .font(.subheadline)
            }
            .listRowBackground(Theme.card)
            Section("Make the shortcut") {
                step(1, "Open Shortcuts → + . Name it exactly “\(ClaudeLink.shortcutName)”.")
                step(2, "Add action Get Clipboard.")
                step(3, "Add action Ask Claude (from the Claude app). Tap its prompt and choose Clipboard.")
                step(4, "Add action Send Claude Reply to IronPal (search “IronPal”). Tap Reply and choose the Ask Claude result.")
                step(5, "Done. Back in IronPal, flip the switch below. After Claude answers, Shortcuts brings you back to IronPal with the reply ready to review.")
            }
            .listRowBackground(Theme.card)
            Section {
                Toggle("I've made the “\(ClaudeLink.shortcutName)” shortcut", isOn: Binding(get: { store.data.claudeShortcutReady },
                                                                                            set: { v in store.change("Updated", silent: true) { $0.claudeShortcutReady = v } }))
            } footer: { Text("Needs the Claude app installed and signed in. If Ask Claude asks for permission the first time, allow it.") }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("One-tap Claude")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.caption.bold()).frame(width: 22, height: 22).background(Theme.accent, in: Circle()).foregroundStyle(.white)
            Text(t).font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}

/// While a Claude request is out: one tap pastes the reply (PasteButton needs no paste-permission prompt),
/// and the shortcut's own error message shows here if it failed.
struct ClaudePasteBanner: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(Theme.accentSoft)
                Text(store.claudeError == nil ? "Waiting for Claude…" : "The shortcut hit a problem").font(.subheadline.weight(.semibold))
                Spacer()
                Button { store.awaitingClaude = false; store.claudeError = nil } label: { Image(systemName: "xmark").font(.caption.bold()) }
                    .accessibilityLabel("Close")
            }
            if let e = store.claudeError {
                Text(e).font(.caption).foregroundStyle(Theme.warn).lineLimit(3)
            }
            Text("If Claude answered in its own app, copy the whole reply there, then:").font(.caption).foregroundStyle(.secondary)
            PasteButton(payloadType: String.self) { strings in
                guard let t = strings.first, !t.isEmpty else { return }
                Task { @MainActor in store.pendingClaudeReply = t }
            }
            .labelStyle(.titleAndIcon)
            .tint(Theme.accent)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
