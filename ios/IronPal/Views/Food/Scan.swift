import SwiftUI
import PhotosUI
import Vision
import VisionKit

// ---------------------------------------------------------------- barcode → your foods / database / Open Food Facts
struct BarcodeFlow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    var onAdded: (Int) -> Void
    @State private var code: String?
    @State private var typed = ""
    @State private var busy = false
    @State private var found: FoodItem?
    @State private var draft: CustomFood?
    @State private var pending: FoodItem?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if code == nil {
                    if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                        BarcodeScannerView { c in if code == nil { Haptics.success(); lookup(c) } }
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.accent.opacity(0.6), lineWidth: 2))
                            .frame(maxHeight: 360)
                        Text("Point at the barcode. It reads on its own.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        ContentUnavailableView("Camera scanning isn't available", systemImage: "barcode.viewfinder", description: Text("Type the numbers under the barcode instead."))
                    }
                    HStack {
                        TextField("Or type the barcode", text: $typed).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                        Button("Look up") { lookup(typed) }.buttonStyle(.borderedProminent).disabled(typed.count < 8)
                    }
                } else if busy {
                    ProgressView("Looking up \(code ?? "")…").padding(.top, 60)
                } else if let message {
                    ContentUnavailableView("Not found", systemImage: "questionmark.square.dashed", description: Text(message))
                    VStack(spacing: 10) {
                        Button { draft = CustomFood(id: 0, name: "", barcode: code) } label: { Label("Enter it from the label", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                            .buttonStyle(BigButton())
                        Button("Scan another") { reset() }
                    }
                }
                Spacer()
            }
            .padding()
            .themedScreen()
            .navigationTitle("Scan barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(item: $found, onDismiss: { dismiss() }) { f in AmountSheet(food: f, day: day, meal: meal) { onAdded(1) } }
            .sheet(item: $draft, onDismiss: { if let p = pending { pending = nil; found = p } }) { d in
                CustomFoodEditor(food: d) { saved in pending = FoodDB.asItem(saved) }
            }
        }
    }

    private func reset() { code = nil; message = nil; typed = ""; busy = false }
    private func lookup(_ c: String) {
        let c = c.filter(\.isNumber)
        guard c.count >= 8 else { return }
        code = c
        if let f = FoodDB.barcode(c, store.data) { found = f; return }
        busy = true
        Task {
            do {
                if let off = try await OpenFoodFacts.lookup(c) { draft = off; busy = false; message = nil }
                else { busy = false; message = "Open Food Facts doesn't know \(c) yet. Enter it from the label once and IronPal remembers it." }
            } catch {
                busy = false
                message = "Couldn't reach Open Food Facts (\(error.localizedDescription)). You can enter it from the label."
            }
        }
    }
}

/// VisionKit live scanner for EAN/UPC barcodes.
struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced, recognizesMultipleItems: false,
                                           isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let b) = item, let s = b.payloadStringValue { onCode(s); return }
            }
        }
    }
}

// ---------------------------------------------------------------- nutrition label → read on the phone → your food
struct LabelScanFlow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    var onAdded: (Int) -> Void
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var busy = false
    @State private var draft: CustomFood?
    @State private var pending: FoodItem?
    @State private var logFood: FoodItem?
    @State private var lastRead: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "doc.text.viewfinder").font(.system(size: 54)).foregroundStyle(Theme.accentSoft).padding(.top, 30)
                Text("Photograph the Nutrition Information Panel").font(.headline).multilineTextAlignment(.center)
                Text("Flat and straight-on, the whole table in frame. IronPal reads it on your phone (nothing is uploaded), then you check the numbers.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if busy { ProgressView("Reading the label…") }
                if let lastRead { Text(lastRead).font(.footnote).foregroundStyle(Theme.warn).multilineTextAlignment(.center) }
                Spacer()
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Take photo", systemImage: "camera").frame(maxWidth: .infinity) }.buttonStyle(BigButton())
                }
                PhotosPicker(selection: $item, matching: .images) { Label("Choose from Photos", systemImage: "photo").frame(maxWidth: .infinity) }
                    .buttonStyle(SoftButton())
            }
            .padding()
            .themedScreen()
            .navigationTitle("Scan label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .fullScreenCover(isPresented: $camera) { CameraPicker { img in read(img) }.ignoresSafeArea() }
            .onChange(of: item) { _, it in
                guard let it else { return }
                Task { if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { read(img) } }
            }
            .sheet(item: $draft, onDismiss: { if let p = pending { pending = nil; logFood = p } }) { d in
                CustomFoodEditor(food: d) { saved in pending = FoodDB.asItem(saved) }
            }
            .sheet(item: $logFood, onDismiss: { dismiss() }) { f in AmountSheet(food: f, day: day, meal: meal) { onAdded(1) } }
        }
    }

    private func read(_ img: UIImage) {
        busy = true
        Task {
            let rows = await TextReader.rows(img)
            let r = LabelParser.parse(rows)
            busy = false
            if r.per100.isEmpty {
                lastRead = "Couldn't find nutrition numbers in that photo. Try again closer, or type them in."
                draft = CustomFood(id: 0, name: "", src: "my_label")
            } else {
                var c = CustomFood(id: 0, name: "", per100: r.per100, src: "my_label", notes: "Read from label (\(r.basis))")
                if let s = r.servingG { c.servings = [.init(label: "1 serving", grams: s)] }
                draft = c
            }
        }
    }
}

/// Vision text recognition, grouped into rows (top → bottom, left → right).
enum TextReader {
    static func rows(_ image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { cont in
            let req = VNRecognizeTextRequest { req, _ in
                let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                let items = obs.compactMap { o -> (CGRect, String)? in o.topCandidates(1).first.map { (o.boundingBox, $0.string) } }
                cont.resume(returning: group(items))
            }
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(cgImage: cg, orientation: orientation).perform([req]) }
                catch { cont.resume(returning: []) }
            }
        }
    }
    static func group(_ items: [(CGRect, String)]) -> [String] {
        let sorted = items.sorted { $0.0.midY > $1.0.midY }
        var rows: [[(CGRect, String)]] = []
        for it in sorted {
            if let last = rows.last, let ref = last.first, abs(ref.0.midY - it.0.midY) < max(ref.0.height, it.0.height) * 0.6 {
                rows[rows.count - 1].append(it)
            } else { rows.append([it]) }
        }
        return rows.map { $0.sorted { $0.0.minX < $1.0.minX }.map(\.1).joined(separator: "  ") }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// System camera (falls back to the photo library on the simulator).
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

// ---------------------------------------------------------------- "3 idli, 1 cup sambar"
struct DescribeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    var initial = ""
    var onAdded: (Int) -> Void
    @State private var text = ""
    @State private var items: [ParsedFood]?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let items {
                    ConfirmItemsView(items: items, day: day, meal: meal, src: "describe") { n in onAdded(n); dismiss() }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Type what you ate, like you'd say it.").font(.headline)
                        TextField("3 idli, 1 cup sambar, coconut chutney, filter coffee", text: $text, axis: .vertical)
                            .lineLimit(3...6).padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 14)).focused($focused)
                        Text(OnDeviceAI.available ? "Read by Apple Intelligence on your iPhone, then matched to the food database. Nothing leaves the phone."
                                                  : "Matched to the food database on your phone. Amounts: pieces, cups, bowls, tbsp, grams.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button { parse() } label: {
                            if busy { ProgressView().frame(maxWidth: .infinity) } else { Label("Find these foods", systemImage: "sparkle.magnifyingglass").frame(maxWidth: .infinity) }
                        }
                        .buttonStyle(BigButton()).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                        Spacer()
                    }
                    .padding()
                    .themedScreen()
                }
            }
            .navigationTitle("Describe it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { text = initial; focused = true }
        }
    }
    private func parse() {
        busy = true
        Task {
            let raw = await OnDeviceAI.parseMeal(text) ?? DescribeParser.split(text)
            items = DescribeParser.match(raw, store.data, day: day)
            busy = false
        }
    }
}

/// Check each matched food + amount, then add them all.
struct ConfirmItemsView: View {
    @Environment(AppStore.self) private var store
    @State var items: [ParsedFood]
    var day: String
    var meal: String
    var src: String
    var onDone: (Int) -> Void
    @State private var searching: UUID?

    var body: some View {
        List {
            Section {
                ForEach($items) { $it in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("“\(it.query)”").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(role: .destructive) { items.removeAll { $0.id == it.id } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("Remove")
                        }
                        Menu {
                            ForEach(it.alternatives) { f in Button(f.name) { it.food = f } }
                            Divider()
                            Button { searching = it.id } label: { Label("Search…", systemImage: "magnifyingglass") }
                        } label: {
                            HStack {
                                Text(it.food?.name ?? "No match: tap to search").font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                                    .foregroundStyle(it.food == nil ? Theme.warn : .primary)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let f = it.food {
                            let g = it.resolvedGrams
                            HStack {
                                Text(it.label).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Stepper("\(Int(g)) g", value: Binding(get: { it.resolvedGrams }, set: { it.grams = max(1, $0) }), in: 1...3000, step: 10)
                                    .font(.caption.monospacedDigit()).fixedSize()
                            }
                            Text("\(Int(FoodDB.values(f, grams: g)["energy_kcal"] ?? 0)) kcal · \(fmt(FoodDB.values(f, grams: g)["protein_g"] ?? 0, 1)) g protein")
                                .font(.caption.monospacedDigit()).foregroundStyle(Theme.accentSoft)
                            if !Nutrition.allowed(f, store.data, day: day) { Label("Not veg", systemImage: "leaf").font(.caption2).foregroundStyle(Theme.warn) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } footer: { Text("Amounts without a serving size use rough household weights. Adjust grams if needed.") }
            .listRowBackground(Theme.card)
            Section {
                Button { addAll() } label: { Text("Add \(items.filter { $0.food != nil }.count) to \(Meals.label(meal).lowercased())").frame(maxWidth: .infinity) }
                    .buttonStyle(BigButton()).disabled(items.allSatisfy { $0.food == nil })
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .themedList()
        .sheet(item: Binding(get: { searching.map { SearchKey(id: $0) } }, set: { searching = $0?.id })) { k in
            FoodSearchPicker(initial: items.first { $0.id == k.id }?.query ?? "") { f in
                if let i = items.firstIndex(where: { $0.id == k.id }) { items[i].food = f }
            }
        }
    }
    private func addAll() {
        let ok = items.filter { $0.food != nil }
        store.change("Added \(ok.count) item\(ok.count == 1 ? "" : "s")") { d in
            var id = (d.food.logs.map(\.id).max() ?? 0) + 1
            for it in ok {
                d.food.logs.append(FoodDB.log(it.food!, grams: it.resolvedGrams, label: it.label, day: day, meal: meal, id: id, src: src))
                id += 1
            }
        }
        Haptics.success()
        onDone(ok.count)
    }
}
struct SearchKey: Identifiable { var id: UUID }

/// Pick one food from a search (used to fix a match, and to add recipe ingredients).
struct FoodSearchPicker: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var initial = ""
    var title = "Pick a food"
    var onPick: (FoodItem) -> Void
    @State private var q = ""
    @State private var results: [FoodItem] = []
    var body: some View {
        NavigationStack {
            List(results) { f in
                Button { onPick(f); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.subheadline).lineLimit(2)
                        Text("\(Int(FoodLibrary.shared.per100(f, "energy_kcal") ?? 0)) kcal · \(fmt(FoodLibrary.shared.per100(f, "protein_g") ?? 0, 1)) g protein per 100 g")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.card)
            }
            .themedList()
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always))
            .task(id: q) { try? await Task.sleep(for: .milliseconds(180)); results = FoodDB.search(q, store.data) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear { q = initial }
        }
    }
}

// ---------------------------------------------------------------- meal photo → Claude app → paste back
struct PhotoClaudeSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: String
    var meal: String
    var onAdded: (Int) -> Void
    @State private var image: UIImage?
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var share: [Any]?
    @State private var items: [ParsedFood]?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let items {
                    ConfirmItemsView(items: items, day: day, meal: meal, src: "claude") { n in onAdded(n); dismiss() }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            step(1, "Take or pick a photo of your plate")
                            if let image {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240).clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            HStack(spacing: 10) {
                                Button { camera = true } label: { Label("Camera", systemImage: "camera").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                                PhotosPicker(selection: $item, matching: .images) { Label("Photos", systemImage: "photo").frame(maxWidth: .infinity) }.buttonStyle(SoftButton())
                            }
                            step(2, "Send it to the Claude app")
                            Button { send() } label: { Label("Ask Claude what's on the plate", systemImage: "sparkles").frame(maxWidth: .infinity) }
                                .buttonStyle(BigButton()).disabled(image == nil)
                            Text("Pick Claude in the share sheet. The question goes with the photo. Uses your Claude plan, no extra cost.")
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            step(3, "Copy Claude's whole reply, come back, paste")
                            Button { paste() } label: { Label("Paste Claude's reply", systemImage: "doc.on.clipboard").frame(maxWidth: .infinity) }
                                .buttonStyle(SoftButton())
                            if let error { Text(error).font(.footnote).foregroundStyle(Theme.warn).multilineTextAlignment(.center) }
                            Text("Claude only names the foods and guesses grams. All nutrition numbers come from IronPal's database, and you confirm each item.")
                                .font(.caption2).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                        }
                        .padding()
                    }
                    .themedScreen()
                }
            }
            .navigationTitle("Photo → Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .fullScreenCover(isPresented: $camera) { CameraPicker { image = $0 }.ignoresSafeArea() }
            .onChange(of: item) { _, it in
                guard let it else { return }
                Task { if let d = try? await it.loadTransferable(type: Data.self) { image = UIImage(data: d) } }
            }
            .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) { ShareSheet(items: share ?? []) }
        }
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(spacing: 10) {
            Text("\(n)").font(.caption.bold()).frame(width: 24, height: 24).background(Theme.accent, in: Circle()).foregroundStyle(.white)
            Text(t).font(.subheadline.weight(.semibold))
            Spacer()
        }
    }
    private func send() {
        guard let image else { return }
        let small = image.resized(maxSide: 1500)
        ClaudeLink.copyPrivately(ClaudeFood.prompt(store.data, meal: meal))
        share = [ClaudeFood.prompt(store.data, meal: meal), small]
    }
    private func paste() {
        guard let text = UIPasteboard.general.string, let parsed = ClaudeFood.parse(text), !parsed.isEmpty else {
            error = "No food list found on the clipboard. In Claude, tap Copy under the reply (the whole reply), then try again."
            return
        }
        items = DescribeParser.match(parsed, store.data, day: day)
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let s = max(size.width, size.height)
        guard s > maxSide else { return self }
        let k = maxSide / s
        let target = CGSize(width: size.width * k, height: size.height * k)
        return UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
