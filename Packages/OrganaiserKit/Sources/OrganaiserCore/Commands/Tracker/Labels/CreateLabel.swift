/// Adds a label, shared or of one Project.
public struct CreateLabel: Command {
    public static let name = "create_label"
    public static let summary = """
        Create a label to mark Tasks with. It is shared by all Tasks, or belongs to one Project and is only for its \
        Tasks; that cannot be changed later. Names are unique among the shared labels and within each Project \
        (case-insensitive).
        """
    public static let argumentDescriptions = [
        "name": "The label's name, e.g. “Bug”.",
        "color": "The label's color; omit for gray.",
        "projectKey": "The Project key (any case) of the Project the label is for; omit for a shared label."
    ]

    public var name: String
    /// nil for gray.
    public var color: LabelColor?
    /// The Project the label is for; nil for a shared one.
    public var projectKey: String?

    public init(name: String, color: LabelColor? = nil, projectKey: String? = nil) {
        self.name = name
        self.color = color
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TaskLabel {
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }
        let label = TaskLabel(
            id: context.newID(), name: try context.state.validLabelName(name, in: project?.id),
            color: color ?? .gray, projectID: project?.id, createdAt: context.now)
        context.state.labels[label.id] = label
        return label
    }
}
