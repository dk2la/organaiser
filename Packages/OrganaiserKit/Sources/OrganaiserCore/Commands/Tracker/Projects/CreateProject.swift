import Foundation

/// Creates a Project with a name and a unique Project key.
public struct CreateProject: Command {
    public static let name = "create_project"
    public static let summary = """
        Create a Project. Its Project key (2 to 10 letters A–Z, stored uppercase, unique among Projects) \
        becomes the prefix of its Tasks' keys, e.g. ORG-1 (change it later with change_project_key).
        """
    public static let argumentDescriptions = [
        "name": "The Project's name.",
        "key": "The Project key: 2 to 10 letters A–Z, e.g. ORG. Must not be used by another Project."
    ]

    public var name: String
    /// The Project key: 2 to 10 letters A–Z, stored uppercase (`org` becomes `ORG`).
    public var key: String

    public init(name: String, key: String) {
        self.name = name
        self.key = key
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        let name = try Project.validName(name)
        let key = try Project.validKey(key)
        if let existing = context.state.project(withKey: key) { throw .projectKeyInUse(existing.key) }

        let project = Project(id: context.newID(), name: name, key: key, createdAt: context.now)
        context.state.projects[project.id] = project
        return project
    }
}

extension Project {
    /// The allowed length of a Project key.
    static let keyLength = 2...10

    /// `name` trimmed, or a validation error when it is empty.
    static func validName(_ name: String) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A Project needs a name.") }
        return name
    }

    /// `key` trimmed and uppercased, or a validation error when it is not 2 to 10 letters A–Z.
    static func validKey(_ key: String) throws(CommandError) -> String {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let lettersOnly = key.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }
        guard lettersOnly, keyLength.contains(key.count), key != TaskKey.noProjectPrefix else {
            throw .validation(
                field: "key",
                message: "A Project key is \(keyLength.lowerBound) to \(keyLength.upperBound) letters A–Z, e.g. ORG."
            )
        }
        return key
    }
}
