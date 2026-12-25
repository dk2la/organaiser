import Foundation
import OrganaiserCore
import Testing

struct ArgumentSchemaTests {
    @Test func requiredAndOptionalStringArgumentsAreDescribed() throws {
        let schema = try ArgumentSchema.arguments(of: CreateNote.self)

        #expect(schema == .object([
            ArgumentProperty(name: "title", schema: .string(), isRequired: true,
                             description: "The Note's title."),
            ArgumentProperty(name: "body", schema: .string(), isRequired: false,
                             description: "The Note's text in Markdown; omit for an empty Note."),
            ArgumentProperty(
                name: "projectKey", schema: .string(), isRequired: false,
                description: "The Project key of the Project to put the Note in (any case); omit for no Project."
            )
        ]))
    }

    @Test func aCommandWithoutArgumentsIsAnEmptyObject() throws {
        #expect(try ArgumentSchema.arguments(of: ListProjects.self) == .object([]))
    }

    @Test func anOptionalEnumArgumentListsItsValues() throws {
        let schema = try ArgumentSchema.arguments(of: ListActivityLog.self)

        #expect(schema == .object([
            ArgumentProperty(name: "actor", schema: .oneOf(["user", "agent", "automatic"]), isRequired: false,
                             description: "Only the changes of this kind of Actor; omit to list every change.")
        ]))
    }

    @Test func identifiersDatesNumbersAndListsAreDescribed() throws {
        let schema = try ArgumentSchema.arguments(of: SampleArguments.self)

        #expect(schema == .object([
            ArgumentProperty(name: "id", schema: .string(format: "uuid"), isRequired: true, description: nil),
            ArgumentProperty(name: "day", schema: .string(format: "date-time"), isRequired: true, description: nil),
            ArgumentProperty(name: "count", schema: .integer, isRequired: true, description: nil),
            ArgumentProperty(name: "flag", schema: .boolean, isRequired: false, description: nil),
            ArgumentProperty(name: "names", schema: .array(items: .string()), isRequired: true, description: nil),
            ArgumentProperty(name: "nested", schema: .object([
                ArgumentProperty(name: "weight", schema: .number, isRequired: true, description: nil)
            ]), isRequired: false, description: nil)
        ]))
    }

    @Test func aTypeThatContainsItselfIsDefinedOnceAndReferredToInside() throws {
        let schema = try ArgumentSchema.arguments(of: RecursiveArguments.self)

        let group = ArgumentSchema.definition(name: "Group", .object([
            ArgumentProperty(name: "name", schema: .string(), isRequired: true, description: "What it is called."),
            ArgumentProperty(
                name: "groups", schema: .array(items: .reference("Group")), isRequired: false,
                description: "Groups inside this one.")
        ]))
        #expect(schema == .object([
            ArgumentProperty(name: "first", schema: group, isRequired: true, description: nil),
            ArgumentProperty(name: "others", schema: .array(items: group), isRequired: false, description: nil)
        ]))
        #expect(Array(schema.definitions.keys) == ["Group"])
    }

    @Test func aTypeThatNeedsItselfThroughAnotherTypeIsAlsoFinite() throws {
        let schema = try ArgumentSchema.arguments(of: MutualArguments.self)

        #expect(schema == .object([
            ArgumentProperty(name: "folder", schema: .definition(name: "Folder", .object([
                ArgumentProperty(name: "files", schema: .array(items: .object([
                    ArgumentProperty(
                        name: "folders", schema: .array(items: .reference("Folder")), isRequired: true,
                        description: nil)
                ])), isRequired: true, description: nil)
            ])), isRequired: true, description: nil)
        ]))
    }

    @Test func anEnumWithoutDeclaredValuesIsRejectedWithAClearMessage() {
        let error = #expect(throws: ArgumentSchemaError.self) {
            try ArgumentSchema.arguments(of: UndeclaredEnumArguments.self)
        }
        #expect(error?.description.contains("ArgumentSchemaProviding") == true)
    }

    @Test func everyCatalogCommandHasASchemaAndASummary() throws {
        for command in CommandCatalog.all {
            #expect(throws: Never.self, "\(command.name)") { try ArgumentSchema.arguments(of: command) }
            #expect(!command.summary.isEmpty, "\(command.name) needs a summary")
        }
    }
}

private struct SampleArguments: Decodable {
    struct Nested: Decodable { var weight: Double }
    var id: UUID
    var day: Date
    var count: Int
    var flag: Bool?
    var names: [String]
    var nested: Nested?
}

private struct UndeclaredEnumArguments: Decodable {
    enum Color: String, Decodable { case red, green }
    var color: Color
}

private struct RecursiveArguments: Decodable {
    struct Group: Decodable, ArgumentsDescribing {
        static let argumentDescriptions = ["name": "What it is called.", "groups": "Groups inside this one."]
        var name: String
        var groups: [Group]?
    }
    var first: Group
    var others: [Group]?
}

private struct MutualArguments: Decodable {
    struct Folder: Decodable { var files: [File] }
    struct File: Decodable { var folders: [Folder] }
    var folder: Folder
}
