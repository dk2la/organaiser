/// One of the named values of `Value`, or a name this version of the app does not know.
///
/// Views are stored and synced, and a later version can add values, such as a new property to filter by. Such a
/// view must still decode here, and keep the unknown name when it is stored again. `known` is nil for it, and
/// `ListTasks` refuses it with a clear message instead of guessing.
public struct Choice<Value>: Hashable, Sendable
where Value: RawRepresentable & CaseIterable, Value.RawValue == String {
    public let rawValue: String

    public init(_ value: Value) {
        rawValue = value.rawValue
    }

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The value, or nil when this version does not know it.
    public var known: Value? { Value(rawValue: rawValue) }
}

extension Choice: Codable {
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension Choice: ArgumentSchemaProviding {
    /// An Agent sees the known values only.
    public static var argumentSchema: ArgumentSchema { .oneOf(Value.allCases.map(\.rawValue)) }
    public static var schemaPlaceholder: Choice { Choice(rawValue: "") }
}
