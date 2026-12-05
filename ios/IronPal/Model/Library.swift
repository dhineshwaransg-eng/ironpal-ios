import Foundation
import UIKit

struct Cues: Codable, Hashable {
    var breathing: String?
    var liftSec: Double?
    var lowerSec: Double?
    var pauseSec: Double?
    var `do`: [String]?
    var dont: [String]?
    var mistake: String?
}

struct LibExercise: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var aliases: [String]
    var primary: [String]
    var secondary: [String]
    var rprimary: [String]          // the 12 recovery groups
    var rsecondary: [String]
    var level: String
    var levelScore: Int
    var levelSource: String
    var type: String
    var mechanic: String
    var force: String
    var equipment: [String]         // required kit (as exported)
    var images: [String]
    var steps: [String]
    var license: String
    var author: String
    var cues: Cues?
    var nameTokens: [String]
    var aliasTokens: [String]

    var isCardio: Bool { type == "cardio" }
    var isTimed: Bool { type == "cardio" || type == "stretching" || name.lowercased().contains("plank") || name.lowercased().contains("hold") }
}

/// The exercise library, bundled with the app (library.json + ExerciseImages/).
final class Library {
    static let shared = Library()
    private let bundled: [LibExercise]
    private(set) var all: [LibExercise]
    private(set) var byId: [Int: LibExercise]
    /// your own exercises (AppData.customExercises), merged in front of the bundled library
    var custom: [LibExercise] = [] {
        didSet {
            guard custom != oldValue else { return }
            all = (custom + bundled).sorted { $0.name.lowercased() < $1.name.lowercased() }
            byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }
    static let customBase = 5_000_000
    static let photosDir: URL = {
        let u = AppStore.docs.appendingPathComponent("ExercisePhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    /// your own "what kit this really needs" corrections (from AppData.equipmentFixes)
    var fixes: [String: [String]] = [:]

    private init() {
        if let url = Bundle.main.url(forResource: "library", withExtension: "json"),
           let raw = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([LibExercise].self, from: raw) {
            bundled = list
        } else {
            bundled = []
        }
        all = bundled
        byId = Dictionary(bundled.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    subscript(id: Int) -> LibExercise? { byId[id] }

    func required(_ e: LibExercise) -> [String] { fixes[String(e.id)] ?? e.equipment }

    static func imageURL(_ file: String) -> URL? {
        if file.hasPrefix("user-") { return photosDir.appendingPathComponent(file) }
        return Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "ExerciseImages")
    }
    func forget(_ file: String) { cache.removeObject(forKey: file as NSString) }

    private let cache = NSCache<NSString, UIImage>()
    func image(_ file: String) -> UIImage? {
        if let c = cache.object(forKey: file as NSString) { return c }
        guard let url = Self.imageURL(file), let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: file as NSString)
        return img
    }
}

// ---------------------------------------------------------------- equipment (port of fitai/equipment.py)
enum EquipmentKit {
    static let keys = ["bodyweight", "dumbbell", "barbell", "ez_bar", "kettlebell", "band", "cable", "machine",
                       "flat_bench", "incline_bench", "pull_up_bar", "dip_bars", "mat", "swiss_ball",
                       "medicine_ball", "foam_roller", "smith_machine", "trx", "ab_wheel", "specialty"]
    static let labels: [String: (String, String)] = [
        "bodyweight": ("Bodyweight", "🧍"), "dumbbell": ("Dumbbells", "🏋️"), "barbell": ("Barbell + plates", "🏋️‍♂️"),
        "ez_bar": ("EZ curl bar", "〰️"), "kettlebell": ("Kettlebells", "🔔"), "band": ("Resistance bands", "🪢"),
        "cable": ("Cable machine", "🔗"), "machine": ("Weight machines", "⚙️"), "flat_bench": ("Flat bench", "🛋️"),
        "incline_bench": ("Adjustable / incline bench", "📐"), "pull_up_bar": ("Pull-up bar", "🔝"),
        "dip_bars": ("Dip bars / station", "⏸️"), "mat": ("Exercise mat", "🧘"), "swiss_ball": ("Swiss ball", "🔵"),
        "medicine_ball": ("Medicine ball", "⚫"), "foam_roller": ("Foam roller", "🧻"),
        "smith_machine": ("Smith machine", "🏗️"), "trx": ("Suspension trainer (TRX)", "🎗️"),
        "ab_wheel": ("Ab wheel / roller", "🛞"), "specialty": ("Specialty gym kit (ropes, chains, sled, rings…)", "⛓️"),
    ]
    static let optional: Set<String> = ["bodyweight", "mat"]
    static let homeFriendly: Set<String> = ["bodyweight", "dumbbell", "kettlebell", "band", "flat_bench", "incline_bench",
                                            "pull_up_bar", "dip_bars", "mat", "swiss_ball", "medicine_ball", "foam_roller", "trx", "ez_bar"]

    static func label(_ k: String) -> String { labels[k]?.0 ?? k }

    static func have(_ p: EqProfile) -> Set<String> {
        var h = Set(p.items).union(optional)
        if h.contains("incline_bench") { h.insert("flat_bench") }
        return h
    }
    static func canDo(_ req: [String], _ p: EqProfile) -> Bool { let h = have(p); return req.allSatisfy { h.contains($0) } }
    static func missing(_ req: [String], _ p: EqProfile) -> [String] { let h = have(p); return Array(Set(req.filter { !h.contains($0) })).sorted() }
    static func isHomeFriendly(_ req: [String]) -> Bool { req.allSatisfy { homeFriendly.contains($0) } }

    static func dumbbellWeights(_ p: EqProfile) -> [Double] {
        guard let d = p.dumbbell else { return [] }
        if d.type == "fixed" { return (d.pairsKg ?? []).sorted() }
        let lo = d.minKg ?? 2.5, hi = d.maxKg ?? 10, step = max(0.5, d.stepKg ?? 2.5)
        var out: [Double] = []
        var w = lo
        while w <= hi + 1e-9 { out.append((w * 100).rounded() / 100); w += step }
        return out
    }
    static func weights(_ p: EqProfile, uses: String) -> [Double] {
        uses == "dumbbell" ? dumbbellWeights(p) : uses == "kettlebell" ? p.kettlebellKg.sorted() : []
    }
    static func snapToOwned(_ target: Double, _ p: EqProfile, uses: String) -> Double {
        guard uses == "dumbbell" || uses == "kettlebell" else { return (target * 4).rounded() / 4 }
        let w = weights(p, uses: uses)
        if let below = w.last(where: { $0 <= target + 1e-9 }) { return below }
        return w.first ?? target
    }
    static func nextLoad(_ current: Double, inc: Double, _ p: EqProfile, uses: String) -> (kg: Double, capped: Bool, advice: String) {
        let w = weights(p, uses: uses)
        guard uses == "dumbbell" || uses == "kettlebell", !w.isEmpty else { return (current + inc, false, "+\(fmt(inc)) kg") }
        if let up = w.first(where: { $0 > current }) { return (up, false, "Go up to \(fmt(up)) kg") }
        return (current, true, "Heaviest \(uses) reached. Progress with: +2 reps per set, 3-sec lowering, 1-sec pause at the bottom, or switch to the single-arm/single-leg version.")
    }
    /// which loaded implement an exercise mainly uses (for weight snapping)
    static func uses(_ req: [String]) -> String {
        if req.contains("barbell") { return "barbell" }
        if req.contains("dumbbell") { return "dumbbell" }
        if req.contains("kettlebell") { return "kettlebell" }
        return req.first ?? "bodyweight"
    }
}

func fmt(_ x: Double, _ maxFrac: Int = 2) -> String {
    let f = NumberFormatter()
    f.maximumFractionDigits = maxFrac
    f.minimumFractionDigits = 0
    return f.string(from: NSNumber(value: x)) ?? String(x)
}
