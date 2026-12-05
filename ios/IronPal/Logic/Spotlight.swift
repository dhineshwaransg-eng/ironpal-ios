import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// Exercises (and your recipes) in iPhone search. Tapping a result opens it in IronPal.
enum Spotlight {
    static let activityType = CSSearchableItemActionType
    private static let versionKey = "spotlight.indexed"
    private static let version = "3"

    static func indexIfNeeded() {
        let store = AppStore.shared
        guard !store.demo else { return }
        let stamp = "\(version)-\(store.data.customExercises.count)-\(store.data.food.recipes.count)"
        guard UserDefaults.standard.string(forKey: versionKey) != stamp else { return }
        DispatchQueue.global(qos: .utility).async {
            var items: [CSSearchableItem] = []
            for ex in Library.shared.all {
                let a = CSSearchableItemAttributeSet(contentType: .content)
                a.title = ex.name
                a.contentDescription = ([ex.primary.joined(separator: ", "), ex.equipment.map(EquipmentKit.label).joined(separator: ", ")]).filter { !$0.isEmpty }.joined(separator: " · ")
                a.keywords = ["exercise", "workout"] + ex.primary + ex.aliases
                if let f = ex.images.first { a.thumbnailURL = Library.imageURL(f) }
                items.append(CSSearchableItem(uniqueIdentifier: "ex-\(ex.id)", domainIdentifier: "ironpal.exercise", attributeSet: a))
            }
            CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: ["ironpal.exercise"]) { _ in
                CSSearchableIndex.default().indexSearchableItems(items) { err in
                    if err == nil { UserDefaults.standard.set(stamp, forKey: versionKey) }
                }
            }
        }
    }

    static func exerciseId(from a: NSUserActivity) -> Int? {
        guard let id = a.userInfo?[CSSearchableItemActivityIdentifier] as? String, id.hasPrefix("ex-") else { return nil }
        return Int(id.dropFirst(3))
    }
}

struct SpotlightKey: Identifiable { var id: Int }
