import SwiftUI
import PhotosUI

/// Progress photos live only on this phone (Documents/ProgressPhotos), never in the JSON backups.
enum PhotoStore {
    /// Private app storage (not visible in the Files app). Photos saved by earlier versions in Documents are moved here once.
    static let dir: URL = {
        let fm = FileManager.default
        let u = AppStore.privateDir.appendingPathComponent("ProgressPhotos", isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        let old = AppStore.docs.appendingPathComponent("ProgressPhotos", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(atPath: old.path) {
            for f in files { try? fm.moveItem(at: old.appendingPathComponent(f), to: u.appendingPathComponent(f)) }
            try? fm.removeItem(at: old)
        }
        return u
    }()
    static func save(_ img: UIImage) -> String? {
        let file = "photo-\(newId()).jpg"
        guard let jpg = img.resized(maxSide: 1600).jpegData(compressionQuality: 0.82) else { return nil }
        do { try jpg.write(to: dir.appendingPathComponent(file), options: [.atomic, .completeFileProtection]) } catch { return nil }
        return file
    }
    static func image(_ file: String) -> UIImage? { UIImage(contentsOfFile: dir.appendingPathComponent(file).path) }
    static func delete(_ file: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(file)) }
}

struct ProgressPhotosCard: View {
    @Environment(AppStore.self) private var store
    @State private var adding = false
    @State private var compare = false
    @State private var viewing: ProgressPhoto?

    var body: some View {
        let photos = store.data.photos.sorted { $0.day > $1.day }
        Card {
            HStack {
                Text("Progress photos").font(.headline)
                Spacer()
                if photos.count >= 2 { Button("Compare") { compare = true }.font(.subheadline) }
                Button { adding = true } label: { Image(systemName: "plus") }.buttonStyle(SoftButton()).accessibilityLabel("Add a progress photo")
            }
            if photos.isEmpty {
                Text("Same spot, same light, every 2–4 weeks: the mirror shows what the scale can't. Photos stay on this phone.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(photos.prefix(6)) { p in
                        Button { viewing = p } label: {
                            ZStack(alignment: .bottomLeading) {
                                if let img = PhotoStore.image(p.file) { Image(uiImage: img).resizable().scaledToFill() } else { Theme.card2 }
                                Text(Dates.pretty(p.day, style: "d MMM")).font(.caption2.bold()).padding(4).background(.black.opacity(0.5), in: Capsule()).padding(4)
                            }
                            .frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(isPresented: $adding) { AddPhotoSheet() }
        .sheet(isPresented: $compare) { NavigationStack { PhotoCompareView() } }
        .sheet(item: $viewing) { p in PhotoViewer(photo: p) }
    }
}

struct AddPhotoSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var pose = "front"
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Pose", selection: $pose) { Text("Front").tag("front"); Text("Side").tag("side"); Text("Back").tag("back") }.pickerStyle(.segmented)
                    if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 320).clipShape(RoundedRectangle(cornerRadius: 12)) }
                    HStack {
                        Button { camera = true } label: { Label("Camera", systemImage: "camera") }.buttonStyle(.borderless)
                        Spacer()
                        PhotosPicker(selection: $item, matching: .images) { Label("Photos", systemImage: "photo") }.buttonStyle(.borderless)
                    }
                } footer: { Text("Tip: use the timer, phone at chest height, relaxed stance, same place each time.") }
                .listRowBackground(Theme.card)
            }
            .themedList()
            .navigationTitle("Progress photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.bold().disabled(image == nil) }
            }
            .fullScreenCover(isPresented: $camera) { CameraPicker { image = $0 }.ignoresSafeArea() }
            .onChange(of: item) { _, it in
                guard let it else { return }
                Task { if let d = try? await it.loadTransferable(type: Data.self) { image = UIImage(data: d) } }
            }
        }
    }
    private func save() {
        guard let image, let file = PhotoStore.save(image) else { return }
        let p = ProgressPhoto(day: Dates.today, file: file, pose: pose, kg: store.latestWeight)
        store.change("Photo saved") { $0.photos.append(p) }
        dismiss()
    }
}

struct PhotoViewer: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var photo: ProgressPhoto
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            VStack {
                if let img = PhotoStore.image(photo.file) { Image(uiImage: img).resizable().scaledToFit() }
                Text("\(Dates.pretty(photo.day, style: "EEEE d MMMM yyyy")) · \(photo.pose)\(photo.kg.map { " · \(fmt($0, 1)) kg" } ?? "")")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .themedScreen()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) { Button(role: .destructive) { confirm = true } label: { Image(systemName: "trash") }.accessibilityLabel("Delete photo") }
            }
            .confirmationDialog("Delete this photo from the phone?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    PhotoStore.delete(photo.file)
                    store.change("Photo deleted") { $0.photos.removeAll { $0.id == photo.id } }
                    dismiss()
                }
            }
        }
    }
}

/// Two photos side by side, or one over the other with a drag slider.
struct PhotoCompareView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var a: String?
    @State private var b: String?
    @State private var slider = false
    @State private var split: CGFloat = 0.5

    var body: some View {
        let photos = store.data.photos.sorted { $0.day < $1.day }
        let pa = photos.first { $0.id == a } ?? photos.first, pb = photos.first { $0.id == b } ?? photos.last
        VStack(spacing: 12) {
            Picker("", selection: $slider) { Text("Side by side").tag(false); Text("Slider").tag(true) }.pickerStyle(.segmented).padding(.horizontal)
            if let pa, let pb, let ia = PhotoStore.image(pa.file), let ib = PhotoStore.image(pb.file) {
                if slider {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Image(uiImage: ib).resizable().scaledToFit().frame(width: g.size.width, height: g.size.height)
                            Image(uiImage: ia).resizable().scaledToFit().frame(width: g.size.width, height: g.size.height)
                                .mask(HStack(spacing: 0) { Rectangle().frame(width: g.size.width * split); Spacer(minLength: 0) })
                            Rectangle().fill(.white).frame(width: 2).offset(x: g.size.width * split - 1)
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in split = min(1, max(0, v.location.x / g.size.width)) })
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(uiImage: ia).resizable().scaledToFit()
                        Image(uiImage: ib).resizable().scaledToFit()
                    }
                }
                HStack {
                    label(pa); Spacer(); label(pb)
                }
                .padding(.horizontal)
            }
            HStack {
                Menu("Before") { ForEach(photos) { p in Button(Dates.pretty(p.day) + " · " + p.pose) { a = p.id } } }
                Spacer()
                Menu("After") { ForEach(photos) { p in Button(Dates.pretty(p.day) + " · " + p.pose) { b = p.id } } }
            }
            .padding(.horizontal)
        }
        .padding(.vertical)
        .themedScreen()
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
    }
    private func label(_ p: ProgressPhoto) -> some View {
        VStack(alignment: .leading) {
            Text(Dates.pretty(p.day, style: "d MMM yyyy")).font(.caption.bold())
            if let kg = p.kg { Text("\(fmt(kg, 1)) kg").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
