import Foundation

/// The shape of a command's JSON arguments, as a JSON Schema subset. The MCP server turns it
/// into each tool's `inputSchema`, so an Agent knows how to call every command.
///
/// It is derived from the command's `Decodable` conformance (`arguments(of:)`), so a new
/// command needs no schema code: property names, types and optionality come from its fields,
/// descriptions from `Command.argumentDescriptions`.
public indirect enum ArgumentSchema: Hashable, Sendable {
    /// A string; `format` is a JSON Schema format such as `uuid` or `date-time`.
    case string(format: String? = nil)
    case integer
    case number
    case boolean
    /// A string that must be one of these values.
    case oneOf([String])
    /// A list whose elements all have the `items` schema.
    case array(items: ArgumentSchema)
    /// An object with these properties, in declaration order.
    case object([ArgumentProperty])
}

/// One property of an object argument.
public struct ArgumentProperty: Hashable, Sendable {
    public var name: String
    public var schema: ArgumentSchema
    public var isRequired: Bool
    public var description: String?

    public init(name: String, schema: ArgumentSchema, isRequired: Bool, description: String?) {
        self.name = name
        self.schema = schema
        self.isRequired = isRequired
        self.description = description
    }
}

/// A type used as a command argument that describes its own schema, e.g. a String enum.
/// Needed for types whose `Decodable` conformance cannot be probed with placeholder values.
public protocol ArgumentSchemaProviding: Decodable {
    static var argumentSchema: ArgumentSchema { get }
    /// Any valid value; used while deriving the schema of the type that contains it.
    static var schemaPlaceholder: Self { get }
}

extension ArgumentSchemaProviding where Self: CaseIterable & RawRepresentable, RawValue == String {
    public static var argumentSchema: ArgumentSchema { .oneOf(allCases.map(\.rawValue)) }
    public static var schemaPlaceholder: Self { Array(allCases)[0] }
}

/// An object argument that describes its properties: a `Command`, or a type nested in its arguments.
public protocol ArgumentsDescribing {
    /// A description per property, keyed by JSON name.
    static var argumentDescriptions: [String: String] { get }
}

/// Why a schema could not be derived. The description says how to fix the argument type.
public struct ArgumentSchemaError: Error, CustomStringConvertible, Sendable {
    public let description: String
}

extension ArgumentSchema {
    /// The arguments of `type` (usually a `Command`) as an object schema.
    public static func arguments(of type: any Decodable.Type) throws(ArgumentSchemaError) -> ArgumentSchema {
        let schema = try probe(type, path: String(describing: type)).schema
        guard case .object = schema else {
            throw ArgumentSchemaError(description: "\(type) must decode from a JSON object.")
        }
        return schema
    }

    /// The schema with the descriptions that `type` gives its properties.
    private func described(by type: any Decodable.Type) -> ArgumentSchema {
        guard case .object(var properties) = self,
              let descriptions = (type as? any ArgumentsDescribing.Type)?.argumentDescriptions else { return self }
        for index in properties.indices {
            properties[index].description = descriptions[properties[index].name]
        }
        return .object(properties)
    }

    /// The schema of `type` and a placeholder value of it.
    static func probe<T: Decodable>(_ type: T.Type, path: String) throws(ArgumentSchemaError) -> Probe {
        if let primitiveSchema = primitive(type) { return primitiveSchema }
        if let provider = type as? any ArgumentSchemaProviding.Type {
            return Probe(provider.argumentSchema, provider.schemaPlaceholder)
        }
        if let array = type as? any ArgumentArray.Type {
            return try Probe(.array(items: array.elementSchema(path: path)), array.empty)
        }
        let decoder = SchemaProbingDecoder(path: path)
        do {
            let value = try T(from: decoder)
            if let error = decoder.recorder.error { throw error }
            // A type without fields (a command without arguments) decodes nothing.
            return Probe((decoder.recorder.schema ?? .object([])).described(by: type), value)
        } catch let error as ArgumentSchemaError {
            throw error
        } catch {
            throw ArgumentSchemaError(description: """
                \(path): cannot derive the argument schema of \(T.self). \
                Conform it to ArgumentSchemaProviding (String enums only need the conformance).
                """)
        }
    }

    /// JSON's own types and the Foundation types that are strings in JSON.
    private static func primitive(_ type: Any.Type) -> Probe? {
        switch type {
        case is String.Type: Probe(.string(), "")
        case is UUID.Type: Probe(.string(format: "uuid"), UUID())
        case is Date.Type: Probe(.string(format: "date-time"), Date(timeIntervalSince1970: 0))
        case is URL.Type: Probe(.string(format: "uri"), URL(fileURLWithPath: "/"))
        case is Bool.Type: Probe(.boolean, false)
        case is Int.Type: Probe(.integer, 0)
        case is Double.Type: Probe(.number, 0.0)
        default: nil
        }
    }

    struct Probe {
        var schema: ArgumentSchema
        var placeholder: Any

        init(_ schema: ArgumentSchema, _ placeholder: Any) {
            self.schema = schema
            self.placeholder = placeholder
        }
    }
}

/// Arrays of any probeable element.
protocol ArgumentArray {
    static func elementSchema(path: String) throws(ArgumentSchemaError) -> ArgumentSchema
    static var empty: Self { get }
}

extension Array: ArgumentArray where Element: Decodable {
    static func elementSchema(path: String) throws(ArgumentSchemaError) -> ArgumentSchema {
        try ArgumentSchema.probe(Element.self, path: path + "[]").schema
    }

    static var empty: Self { [] }
}

// MARK: - Probing decoder

/// Collects what a type's `init(from:)` asks for.
private final class SchemaRecorder {
    var properties: [ArgumentProperty] = []
    var single: ArgumentSchema?
    var usedKeyedContainer = false
    var error: ArgumentSchemaError?

    var schema: ArgumentSchema? {
        usedKeyedContainer ? .object(properties) : single
    }
}

/// A decoder that answers every request with a placeholder and records the requested
/// keys and types. Running a type's synthesized `init(from:)` on it reveals its fields.
private struct SchemaProbingDecoder: Decoder {
    let path: String
    let recorder = SchemaRecorder()
    var codingPath: [any CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] = [:]

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        recorder.usedKeyedContainer = true
        return KeyedDecodingContainer(KeyedProbe<Key>(path: path, recorder: recorder))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        throw ArgumentSchemaError(description: "\(path): a custom collection type needs ArgumentSchemaProviding.")
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        SingleValueProbe(path: path, recorder: recorder)
    }
}

private func placeholder<T: Decodable>(_ type: T.Type, path: String) throws -> (ArgumentSchema, T) {
    let probe = try ArgumentSchema.probe(type, path: path)
    guard let value = probe.placeholder as? T else {
        throw ArgumentSchemaError(description: "\(path): no placeholder for \(T.self).")
    }
    return (probe.schema, value)
}

private struct KeyedProbe<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let path: String
    let recorder: SchemaRecorder
    var codingPath: [any CodingKey] = []
    var allKeys: [Key] { [] }

    func contains(_ key: Key) -> Bool { true }

    private func record<T: Decodable>(_ type: T.Type, forKey key: Key, isRequired: Bool) throws -> T {
        let (schema, value) = try placeholder(type, path: "\(path).\(key.stringValue)")
        recorder.properties.append(
            ArgumentProperty(name: key.stringValue, schema: schema, isRequired: isRequired, description: nil))
        return value
    }

    func decodeNil(forKey key: Key) throws -> Bool { false }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        try record(type, forKey: key, isRequired: true)
    }

    func decodeIfPresent<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T? {
        _ = try record(type, forKey: key, isRequired: false)
        return nil
    }

    // The concrete overloads must be implemented; they all funnel into `record`.
    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { try record(type, forKey: key, isRequired: true) }
    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try record(type, forKey: key, isRequired: true)
    }
    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try record(type, forKey: key, isRequired: true)
    }
    func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try record(type, forKey: key, isRequired: true) }
    func decodeIfPresent(_ type: Bool.Type, forKey key: Key) throws -> Bool? {
        _ = try record(type, forKey: key, isRequired: false)
        return nil
    }
    func decodeIfPresent(_ type: String.Type, forKey key: Key) throws -> String? {
        _ = try record(type, forKey: key, isRequired: false)
        return nil
    }
    func decodeIfPresent(_ type: Double.Type, forKey key: Key) throws -> Double? {
        _ = try record(type, forKey: key, isRequired: false)
        return nil
    }
    func decodeIfPresent(_ type: Int.Type, forKey key: Key) throws -> Int? {
        _ = try record(type, forKey: key, isRequired: false)
        return nil
    }

    func nestedContainer<NestedKey: CodingKey>(
        keyedBy type: NestedKey.Type, forKey key: Key
    ) throws -> KeyedDecodingContainer<NestedKey> {
        throw ArgumentSchemaError(description: "\(path).\(key.stringValue): nested containers are not supported.")
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        throw ArgumentSchemaError(description: "\(path).\(key.stringValue): nested containers are not supported.")
    }

    func superDecoder() throws -> any Decoder { SchemaProbingDecoder(path: path) }
    func superDecoder(forKey key: Key) throws -> any Decoder { SchemaProbingDecoder(path: path) }
}

private struct SingleValueProbe: SingleValueDecodingContainer {
    let path: String
    let recorder: SchemaRecorder
    var codingPath: [any CodingKey] = []

    func decodeNil() -> Bool { false }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let (schema, value) = try placeholder(type, path: path)
        recorder.single = schema
        return value
    }
}
