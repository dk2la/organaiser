import Foundation
import MCP
import OrganaiserCore

/// One command as an MCP tool: its definition and how a call runs it on the command layer.
struct CommandTool: Sendable {
    let definition: Tool
    private let schema: ArgumentSchema
    private let run: @Sendable (Data, Actor, CommandLayer) async throws -> CallTool.Result

    init(_ command: any Command.Type) throws {
        try self.init(opening: command)
    }

    private init<C: Command>(opening command: C.Type) throws {
        let schema = try ArgumentSchema.arguments(of: command)
        self.schema = schema
        definition = Tool(
            name: C.name,
            description: C.summary,
            inputSchema: schema.jsonSchema,
            annotations: Tool.Annotations(readOnlyHint: command is any Query.Type))
        run = { json, actor, commands in
            let decoded: C
            do {
                decoded = try JSONCoding.decoder.decode(C.self, from: json)
            } catch let error as DecodingError {
                return .error("Invalid arguments for \(C.name): \(schema.explain(error)).")
            }
            // A CommandError is a LocalizedError: the SDK returns its message as a tool error.
            let output = try await commands.execute(decoded, as: actor)
            return .text(try JSONCoding.text(of: output))
        }
    }

    func call(
        _ arguments: [String: Value], as actor: Actor, on commands: CommandLayer
    ) async throws -> CallTool.Result {
        // Decoding ignores what it does not know, because saved data may come from a later version. An Agent has to
        // hear of it: a misspelled argument would otherwise look as if it had been followed.
        if let problem = schema.unknownArgument(in: .object(arguments)) {
            return .error("Invalid arguments for \(definition.name): \(problem).")
        }
        let json = try JSONEncoder().encode(Value.object(arguments))
        return try await run(json, actor, commands)
    }
}

/// How tool arguments and results are written as JSON.
enum JSONCoding {
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parseDate(text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Expected an ISO 8601 date and time.")
            }
            return date
        }
        return decoder
    }()

    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text)
    }

    /// A command's output as JSON text, or "Done." for commands without output.
    static func text(of output: Any) throws -> String {
        guard let encodable = output as? any Encodable else { return "Done." }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(bytes: try encoder.encode(encodable), encoding: .utf8) ?? ""
    }
}

extension ArgumentSchema {
    /// The schema as JSON Schema, for a tool's `inputSchema`, with the definitions it refers to.
    var jsonSchema: Value {
        var schema = inlineJSONSchema.objectValue ?? [:]
        let definitions = definitions
        if !definitions.isEmpty { schema["$defs"] = .object(definitions.mapValues(\.inlineJSONSchema)) }
        return .object(schema)
    }

    private var inlineJSONSchema: Value {
        switch self {
        case .string(let format):
            var schema: [String: Value] = ["type": "string"]
            if let format { schema["format"] = .string(format) }
            return .object(schema)
        case .integer: return ["type": "integer"]
        case .number: return ["type": "number"]
        case .boolean: return ["type": "boolean"]
        case .oneOf(let values): return ["type": "string", "enum": .array(values.map(Value.string))]
        case .array(let element): return ["type": "array", "items": element.inlineJSONSchema]
        case .object(let properties):
            var byName: [String: Value] = [:]
            for property in properties {
                var schema = property.schema.inlineJSONSchema.objectValue ?? [:]
                if let description = property.description { schema["description"] = .string(description) }
                byName[property.name] = .object(schema)
            }
            var schema: [String: Value] = [
                "type": "object", "properties": .object(byName), "additionalProperties": false
            ]
            let required = properties.filter(\.isRequired).map(\.name)
            if !required.isEmpty { schema["required"] = .array(required.map(Value.string)) }
            return .object(schema)
        case .definition(let name, _), .reference(let name):
            return ["$ref": .string("#/$defs/\(name)")]
        }
    }

    /// A one-line explanation of the first key in `arguments` that the schema does not have, at any depth, naming where
    /// it is and what can stand there; nil when it has them all.
    func unknownArgument(in arguments: Value) -> String? {
        unknownArgument(in: arguments, at: [], definitions: definitions)
    }

    private func unknownArgument(
        in value: Value, at path: [String], definitions: [String: ArgumentSchema]
    ) -> String? {
        switch self {
        case .definition(let name, _), .reference(let name):
            return definitions[name]?.unknownArgument(in: value, at: path, definitions: definitions)
        case .array(let element):
            return (value.arrayValue ?? []).enumerated().lazy.compactMap { index, item in
                element.unknownArgument(in: item, at: path + ["[\(index)]"], definitions: definitions)
            }.first
        case .object(let properties):
            guard let object = value.objectValue else { return nil }
            let names = properties.map(\.name)
            if let unknown = object.keys.filter({ !names.contains($0) }).min() {
                let known = names.isEmpty ? "there are none here" : "use only: " + names.joined(separator: ", ")
                return "“\(Self.path(path + [unknown]))” is not an argument; \(known)"
            }
            return properties.lazy.compactMap { property in
                object[property.name].flatMap {
                    property.schema.unknownArgument(in: $0, at: path + [property.name], definitions: definitions)
                }
            }.first
        case .string, .integer, .number, .boolean, .oneOf:
            return nil
        }
    }

    /// A one-line explanation of a decoding error, naming the argument and what it must be.
    func explain(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, let context):
            return "“\(Self.path(context.codingPath + [key]))” is missing"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            let path = Self.path(context.codingPath)
            guard !path.isEmpty else { return "the arguments must be a JSON object" }
            let expected = schema(at: context.codingPath, in: definitions)
                .map { " must be \($0.expectation)" } ?? " is invalid"
            return "“\(path)”" + expected
        @unknown default:
            return "the arguments are invalid"
        }
    }

    private static func path(_ keys: [any CodingKey]) -> String {
        path(keys.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue })
    }

    /// `parts` are keys and, for the items of a list, indexes such as "[0]".
    private static func path(_ parts: [String]) -> String {
        parts.joined(separator: ".").replacingOccurrences(of: ".[", with: "[")
    }

    private func schema(at keys: [any CodingKey], in definitions: [String: ArgumentSchema]) -> ArgumentSchema? {
        guard let key = keys.first else { return self }
        switch self {
        case .definition(let name, _), .reference(let name):
            return definitions[name]?.schema(at: keys, in: definitions)
        case .object(let properties):
            return properties.first { $0.name == key.stringValue }?.schema
                .schema(at: Array(keys.dropFirst()), in: definitions)
        case .array(let element) where key.intValue != nil:
            return element.schema(at: Array(keys.dropFirst()), in: definitions)
        default:
            return nil
        }
    }

    private var expectation: String {
        switch self {
        case .string(format: "uuid"): "an id (UUID)"
        case .string(format: "date-time"): "a date and time in ISO 8601, e.g. 2026-12-17T09:30:00+03:00"
        case .string: "a string"
        case .integer: "an integer"
        case .number: "a number"
        case .boolean: "true or false"
        case .oneOf(let values): "one of: " + values.joined(separator: ", ")
        case .array: "a list"
        case .object, .definition, .reference: "an object"
        }
    }
}
