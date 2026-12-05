import SwiftUI
import PhotosUI

/// Exercises → + : your own exercise, with a photo, muscles and kit. It joins the library, search and plans.
struct CustomExerciseEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var editing: LibExercise? = nil
    @State private var name = ""
    @State private var type = "strength"
    @State private var level = "beginner"
    @State private var primary: Set<String> = []
    @State private var secondary: Set<String> = []
    @State private var kit: Set<String> = ["bodyweight"]
    @State private var steps = ""
    @State private var photo: UIImage?
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var liftSec = 1.0
    @State private var lowerSec = 2.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Picker("Type", selection: $type) { ForEach(["strength", "bodyweight", "cardio", "plyometric", "stretching"], id: \.self) { Text($0.capitalized).tag($0) } }
                    Picker("Level", selection: $level) { ForEach(["beginner", "intermediate", "advanced"], id: \.self) { Text($0.capitalized).tag($0) } }
                }
                .listRowBackground(Theme.card)
                Section("Photo") {
                    if let photo { Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 200).clipShape(RoundedRectangle(cornerRadius: 12)) }
                    HStack {
                        Button { camera = true } label: { Label("Camera", systemImage: "camera") }.buttonStyle(.borderless)
                        Spacer()
                        PhotosPicker(selection: $item, matching: .images) { Label("Photos", systemImage: "photo") }.buttonStyle(.borderless)
                    }
                }
                .listRowBackground(Theme.card)
                Section("Main muscles") { muscleGrid($primary, other: $secondary) }.listRowBackground(Theme.card)
                Section("Also works") { muscleGrid($secondary, other: $primary) }.listRowBackground(Theme.card)
                Section("Kit it needs") {
                    ForEach(EquipmentKit.keys, id: \.self) { k in
                        Button {
                            if kit.contains(k) { kit.remove(k) } else { kit.insert(k) }
                        } label: {
                            HStack { Text("\(EquipmentKit.labels[k]?.1 ?? "") \(EquipmentKit.label(k))"); Spacer(); if kit.contains(k) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } }
                        }
                        .foregroundStyle(.primary)
                    }
                }
                .listRowBackground(Theme.card)
                Section("Tempo for the demo") {
                    Stepper("Up \(fmt(liftSec))s", value: $liftSec, in: 0.5...5, step: 0.5)
                    Stepper("Down \(fmt(lowerSec))s", value: $lowerSec, in: 0.5...6, step: 0.5)
                }
                .listRowBackground(Theme.card)
                Section("How to (one step per line)") {
                    TextField("Stand tall, feet hip-width…", text: $steps, axis: .vertical).lineLimit(3...10)
                }
                .listRowBackground(Theme.card)
                if let e = editing {
                    Section {
                        Button("Delete this exercise", role: .destructive) {
                            store.change("Removed \(e.name)") { $0.customExercises.removeAll { $0.id == e.id } }
                            dismiss()
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedList()
            .navigationTitle(editing == nil ? "My exercise" : "Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.bold().disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || primary.isEmpty) }
            }
            .fullScreenCover(isPresented: $camera) { CameraPicker { photo = $0 }.ignoresSafeArea() }
            .onChange(of: item) { _, it in
                guard let it else { return }
                Task { if let d = try? await it.loadTransferable(type: Data.self) { photo = UIImage(data: d) } }
            }
            .onAppear(perform: load)
        }
    }

    private func muscleGrid(_ sel: Binding<Set<String>>, other: Binding<Set<String>>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
            ForEach(Recovery.groups, id: \.self) { m in
                let on = sel.wrappedValue.contains(m)
                Button {
                    if on { sel.wrappedValue.remove(m) } else { sel.wrappedValue.insert(m); other.wrappedValue.remove(m) }
                    Haptics.tap()
                } label: {
                    Text(m).font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(on ? Theme.accent : Theme.card2, in: Capsule()).foregroundStyle(on ? .white : .primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func load() {
        guard let e = editing else { return }
        name = e.name; type = e.type; level = e.level
        primary = Set(e.rprimary); secondary = Set(e.rsecondary); kit = Set(e.equipment)
        steps = e.steps.joined(separator: "\n")
        liftSec = e.cues?.liftSec ?? 1; lowerSec = e.cues?.lowerSec ?? 2
        if let f = e.images.first { photo = Library.shared.image(f) }
    }

    private func save() {
        let id = editing?.id ?? max(Library.customBase, (store.data.customExercises.map(\.id).max() ?? Library.customBase - 1) + 1)
        var images = editing?.images ?? []
        if let photo, let jpg = photo.resized(maxSide: 900).jpegData(compressionQuality: 0.8) {
            let file = "user-\(id).jpg"
            try? jpg.write(to: Library.photosDir.appendingPathComponent(file), options: .atomic)
            Library.shared.forget(file)
            images = [file]
        }
        let n = name.trimmingCharacters(in: .whitespaces)
        let lvl = ["beginner": 1, "intermediate": 3, "advanced": 5][level] ?? 2
        let ex = LibExercise(id: id, name: n, aliases: [], primary: primary.sorted(), secondary: secondary.sorted(),
                             rprimary: primary.sorted(), rsecondary: secondary.sorted(), level: level, levelScore: lvl, levelSource: "me",
                             type: type, mechanic: "", force: "", equipment: kit.sorted(), images: images,
                             steps: steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                             license: "Your own", author: "", cues: Cues(breathing: nil, liftSec: liftSec, lowerSec: lowerSec, pauseSec: nil, do: nil, dont: nil, mistake: nil),
                             nameTokens: FoodLibrary.tokens(n), aliasTokens: [])
        store.change(editing == nil ? "Added \(n)" : "Updated \(n)") { d in
            d.customExercises.removeAll { $0.id == id }
            d.customExercises.append(ex)
        }
        dismiss()
    }
}
