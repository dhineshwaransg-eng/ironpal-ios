import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// Apple Intelligence on the phone (iOS 26+, supported iPhones with Apple Intelligence turned on).
// Used only to split free text into food items; numbers always come from the food database.

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct FMFoodItem {
    @Guide(description: "The food in plain common words, singular, for example: idli, sambar, coconut chutney, boiled egg, filter coffee")
    var name: String
    @Guide(description: "How many units were eaten. 1 if not said.")
    var quantity: Double
    @Guide(description: "Unit: piece, cup, bowl, glass, plate, tbsp, tsp, slice, scoop, serving, g or ml. Use piece for countable foods.")
    var unit: String
}

@available(iOS 26.0, *)
@Generable
struct FMMeal {
    @Guide(description: "Every separate food or drink mentioned, in order")
    var items: [FMFoodItem]
}
#endif

enum OnDeviceAI {
    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// "3 idli, sambar 1 cup and a coffee" → items, or nil when the model isn't available (the rule parser runs instead).
    static func parseMeal(_ text: String) async -> [ParsedFood]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), available {
            let session = LanguageModelSession(instructions: """
                You split a short description of what someone ate into separate foods with quantity and unit. \
                Never add foods that were not mentioned. Keep local dish names exactly as written.
                """)
            if let r = try? await session.respond(to: text, generating: FMMeal.self) {
                let items = r.content.items.map { i in
                    ParsedFood(query: i.name, qty: i.quantity > 0 ? i.quantity : 1, unit: DescribeParser.units[i.unit.lowercased()])
                }
                if !items.isEmpty { return items }
            }
        }
        #endif
        return nil
    }
}
