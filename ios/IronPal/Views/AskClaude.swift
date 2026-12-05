import SwiftUI
import UIKit

/// "Ask Claude": builds a summary of your training data + your question, and hands it to the Claude app
/// (share sheet / clipboard). Claude's plan can come back: copy its reply, tap "Paste Claude's plan".
enum CoachContext {
    static func summary(_ store: AppStore) -> String {
        let d = store.data
        let p = d.profile
        var out: [String] = []
        out.append("You are my strength & conditioning coach. My data from my IronPal app (\(Dates.today)):")
        var me = "- Me: \(p.sex ?? "")"
        if let b = p.birthDate, let bd = Dates.day(b) { me += ", \(Int(Date().timeIntervalSince(bd) / 31_557_600)) y" }
        if let h = p.heightCm { me += ", \(fmt(h)) cm" }
        if let w = store.latestWeight { me += ", \(fmt(w, 1)) kg" }
        me += ". Goal: \(p.goal ?? "-"), level: \(p.level ?? "-"), \(p.daysPerWeek ?? 0) days/week, \(p.sessionMinutes ?? 0) min sessions."
        out.append(me)
        if !p.focusAreas.isEmpty { out.append("- Focus: \(p.focusAreas.joined(separator: ", "))") }
        if !p.injuries.isEmpty { out.append("- Injuries: \(p.injuries.joined(separator: "; "))") }
        let eq = d.equipment.current
        var kit = "- Kit (\(d.equipment.active)): \(eq.items.map(EquipmentKit.label).joined(separator: ", "))"
        let dbs = EquipmentKit.dumbbellWeights(eq)
        if !dbs.isEmpty { kit += "; dumbbells \(dbs.map { fmt($0) }.joined(separator: "/")) kg" }
        if !eq.kettlebellKg.isEmpty { kit += "; kettlebells \(eq.kettlebellKg.map { fmt($0) }.joined(separator: "/")) kg" }
        out.append(kit)
        if let r = store.activeRoutine {
            out.append("- Active routine: \(r.name)")
            for day in r.days.sorted(by: { $0.order < $1.order }) {
                out.append("  • \(day.name)\(day.isRest ? " (rest)" : ""): " + day.exercises.map { "\($0.name) \(plannedText($0))" }.joined(separator: "; "))
            }
        }
        let recent = d.workouts.filter { $0.startDate > Date().addingTimeInterval(-21 * 86400) }.sorted { $0.startDate < $1.startDate }
        if !recent.isEmpty {
            out.append("- Last 3 weeks of workouts:")
            for w in recent {
                let byEx = Dictionary(grouping: w.sets, by: \.name)
                let ex = byEx.keys.sorted().map { n in "\(n) " + (byEx[n] ?? []).map(setText).joined(separator: ",") }.joined(separator: "; ")
                out.append("  • \(w.day) \(w.title)\(w.minutes.map { " \(Int($0)) min" } ?? ""): \(ex.isEmpty ? w.notes : ex)")
            }
        }
        let rmap = Recovery.map(d.workouts)
        let low = Recovery.groups.compactMap { m -> String? in let r = rmap[m]?.recovery ?? 100; return r < 100 ? "\(m) \(r)%" : nil }
        if !low.isEmpty { out.append("- Recovery now: \(low.joined(separator: ", "))") }
        let cw = CardioPlan.summary(store)
        out.append("- Cardio this week: \(cw.minutes)/\(cw.target) min\(cw.week.map { " (6-week plan, week \($0))" } ?? "")")
        let today = d.food.logs.filter { $0.day == Dates.today }
        let t = Targets.make(store, day: Dates.today)
        let k = today.reduce(0) { $0 + ($1.values["energy_kcal"] ?? 0) }, pr = today.reduce(0) { $0 + ($1.values["protein_g"] ?? 0) }
        out.append("- Food today: \(Int(k))/\(Int(t.kcal)) kcal, \(Int(pr))/\(Int(t.protein)) g protein. Veg day: \(Nutrition.isVegDay(store.data, Dates.today) ? "yes" : "no") (eggs \(store.data.food.prefs.eggsOnVegDays ? "ok" : "no")).")
        let prs = Analytics.prs(d.workouts).prefix(8).map { "\($0.name) \($0.bestKg.map { "\(fmt($0)) kg×" } ?? "")\(fmt($0.bestReps))" }
        if !prs.isEmpty { out.append("- Bests: \(prs.joined(separator: "; "))") }
        out.append("")
        out.append("""
        If you suggest a new or changed routine, add it at the end as a JSON code block in exactly this shape so I can paste it into the app:
        ```json
        {"ironpal_routine": {"name": "…", "days": [{"name": "Mon Chest", "exercises": [{"name": "Push-Up", "sets": 4, "reps": "8-12", "rest": 60, "note": "3 s down"}]}]}}
        ```
        Only use exercises my kit allows.
        """)
        return out.joined(separator: "\n")
    }

    struct PastedRoutine: Codable {
        struct Ex: Codable { var name: String; var sets: Int?; var reps: String?; var rest: Int?; var note: String? }
        struct Day: Codable { var name: String; var exercises: [Ex] }
        var name: String
        var days: [Day]
    }

    /// Find {"ironpal_routine": …} in pasted text and turn it into a routine (names matched to the library).
    static func routine(from text: String, store: AppStore) -> (Routine, [String])? {
        guard let start = text.range(of: "{\"ironpal_routine\"") ?? text.range(of: "{ \"ironpal_routine\"") else { return nil }
        var depth = 0
        var end: String.Index?
        for i in text[start.lowerBound...].indices {
            if text[i] == "{" { depth += 1 } else if text[i] == "}" { depth -= 1; if depth == 0 { end = i; break } }
        }
        guard let e = end, let data = String(text[start.lowerBound...e]).data(using: .utf8) else { return nil }
        struct Wrap: Codable { var ironpal_routine: PastedRoutine }
        guard let w = try? JSONDecoder().decode(Wrap.self, from: data) else { return nil }
        let prof = store.data.equipment.current
        var missing: [String] = []
        var dayId = store.nextDayId(), pid = store.nextPlannedId()
        var days: [RoutineDay] = []
        for (n, d) in w.ironpal_routine.days.enumerated() {
            var exs: [PlannedExercise] = []
            for x in d.exercises {
                let hit = Search.rank(x.name, Library.shared.all, canDo: { EquipmentKit.canDo(Library.shared.required($0), prof) }).first?.1
                guard let ex = hit else { missing.append(x.name); continue }
                let parts = (x.reps ?? "10").split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                exs.append(PlannedExercise(id: pid, exerciseId: ex.id, name: ex.name, comment: x.note ?? "", sets: x.sets ?? 3, repMin: parts.first ?? 10,
                                           repMax: parts.last ?? parts.first ?? 10, weightKg: nil, restSeconds: x.rest ?? 90, rir: 2, supersetGroup: nil))
                pid += 1
            }
            days.append(RoutineDay(id: dayId, order: n + 1, name: d.name, description: "", isRest: exs.isEmpty, exercises: exs))
            dayId += 1
        }
        return (Routine(id: store.nextRoutineId(), name: w.ironpal_routine.name, description: "From Claude, \(Dates.today)", start: Dates.today, end: nil, days: days), missing)
    }
}

struct AskClaudeView: View {
    @Environment(AppStore.self) private var store
    @State private var question = ""
    @State private var share: [Any]?
    @State private var pasted: (Routine, [String])?
    @State private var pasteError: String?

    private let starters = ["How do I build more stamina in the next 6 weeks?", "Is my weekly volume right for my goal?",
                            "Adjust my plan: I only have 30 minutes on weekdays.", "Am I eating enough protein?",
                            "Which muscles am I under-training?", "Give me a 4-week fat-loss cardio add-on."]

    var body: some View {
        Form {
            Section {
                Text("Your question goes to the Claude app together with a summary of your workouts, plan, recovery and food. Free with your Claude plan.").font(.footnote).foregroundStyle(.secondary)
                TextField("Ask anything about your training", text: $question, axis: .vertical).lineLimit(3...8)
            }
            .listRowBackground(Theme.card)
            Section("Ideas") {
                ForEach(starters, id: \.self) { s in Button(s) { question = s }.font(.subheadline) }
            }
            .listRowBackground(Theme.card)
            Section {
                Button { send() } label: { Label("Send to Claude", systemImage: "paperplane.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(BigButton()).disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                Button { ClaudeLink.copyPrivately(full); store.toast = "Copied. Paste it into Claude." } label: { Label("Copy instead", systemImage: "doc.on.doc") }
            }
            .listRowBackground(Theme.card)
            Section("Got a plan back?") {
                Button { paste() } label: { Label("Paste Claude's plan", systemImage: "doc.on.clipboard") }
                if let e = pasteError { Text(e).font(.footnote).foregroundStyle(Theme.warn) }
                Text("Copy Claude's whole reply first. IronPal finds the routine in it and shows it before saving.").font(.caption).foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.card)
        }
        .themedList()
        .navigationTitle("Ask Claude")
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) { ShareSheet(items: share ?? []) }
        .sheet(isPresented: Binding(get: { pasted != nil }, set: { if !$0 { pasted = nil } })) {
            if let pr = pasted {
                let r = pr.0, missing = pr.1
                NavigationStack {
                    List {
                        if !missing.isEmpty { Text("Not found in the library (skipped): \(missing.joined(separator: ", "))").foregroundStyle(Theme.warn) }
                        ForEach(r.days) { d in Section(d.name) { ForEach(d.exercises) { e in Text("\(e.name) · \(plannedText(e))") } }
.listRowBackground(Theme.card) }
                    }
                    .themedList()
                    .navigationTitle(r.name)
                    .toolbar {
                        Button("Save + make active") {
                            store.change("Added \(r.name) from Claude") { d in d.routines.append(r); d.activeRoutineId = r.id }
                            pasted = nil
                        }
                    }
                }
            }
        }
    }

    private var full: String { CoachContext.summary(store) + "\n\nMy question: " + question }

    private func send() {
        ClaudeLink.copyPrivately(full)
        share = [full]
    }
    private func paste() {
        guard let t = UIPasteboard.general.string, !t.isEmpty else { pasteError = "The clipboard is empty."; return }
        if let r = CoachContext.routine(from: t, store: store) { pasted = r; pasteError = nil }
        else { pasteError = "No IronPal routine found in what you copied." }
    }
}
