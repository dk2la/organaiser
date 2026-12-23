import Foundation


/// A Project that a view asks for and whose Tasks it cannot show.
public struct MissingProject: Hashable, Codable, Sendable, Identifiable {
    public let id: Project.ID
    /// The Project key and name while the Project is in Trash; nil when it no longer exists.
    public var key: String?
    public var name: String?

    public init(id: Project.ID, key: String? = nil, name: String? = nil) {
        self.id = id
        self.key = key
        self.name = name
    }

    /// The sentence shown to the user.
    public var text: String {
        guard let key, let name else { return "A Project of this view no longer exists." }
        return "Project \(key) “\(name)” is in Trash."
    }
}

extension TrackerState {
    /// The Projects that `filter` asks for and that are in Trash or not here, in the order it names them. It does not
    /// matter when the filter leaves such a Project out.
    func missingProjects(of filter: TaskFilter?) -> [MissingProject] {
        guard let filter else { return [] }
        var missing: [MissingProject] = []
        for condition in filter.conditions ?? [] {
            guard condition.property.known == .project, condition.operator.known == .isOneOf else { continue }
            for id in (condition.values ?? []).compactMap({ UUID(uuidString: $0) }) {
                if let project = projects[id], !project.isInTrash { continue }
                missing.append(MissingProject(id: id, key: projects[id]?.key, name: projects[id]?.name))
            }
        }
        for project in (filter.groups ?? []).flatMap(missingProjects(of:)) { missing.append(project) }
        return missing.enumerated().filter { index, project in
            !missing[..<index].contains { $0.id == project.id }
        }.map(\.element)
    }
}
