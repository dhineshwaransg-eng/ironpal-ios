import Foundation

// Fields added after v1 use `@Default<…>` so an older saved file (or an older import) still decodes:
// a missing key gets its default instead of failing the whole file. Rule for every new field from now on:
// either make it Optional or wrap it in @Default. Never add a plain non-optional field to a Codable model.

protocol DefaultProvider {
    associatedtype Value: Codable & Hashable
    static var value: Value { get }
}

@propertyWrapper
struct Default<P: DefaultProvider>: Codable, Hashable {
    var wrappedValue: P.Value
    init(wrappedValue: P.Value = P.value) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        wrappedValue = (try? c.decode(P.Value.self)) ?? P.value
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    func decode<P>(_ type: Default<P>.Type, forKey key: Key) throws -> Default<P> {
        (try? decodeIfPresent(type, forKey: key)) ?? Default()
    }
}

enum Empty<T: Codable & Hashable>: DefaultProvider { static var value: [T] { [] } }
enum EmptyMap<T: Codable & Hashable>: DefaultProvider { static var value: [String: T] { [:] } }
enum False: DefaultProvider { static var value: Bool { false } }
enum True: DefaultProvider { static var value: Bool { true } }
enum ZeroInt: DefaultProvider { static var value: Int { 0 } }
enum EmptyText: DefaultProvider { static var value: String { "" } }
