/// Renames, recolors or moves a label. Arguments left out stay as they are.
public struct EditLabel: Command {
    public static let name = "edit_label"
    public static let summary = """
        Change the name and/or the color of a label, on all Tasks that have it, or move it between the shared labels \
        and those of a Project. A shared label that becomes one of a Project no longer shows on the Tasks outside it. \
        Leave an argument out to keep it.
        """
    public static let argumentDescriptions = [
        "label": LabelArguments.label,
        "name": "The new name.",
        "color": "The new color.",
        "projectKey": LabelArguments.projectKey,
        "newProjectKey": "Moves the label to the Project with this Project key (any case): only its Tasks can have it.",
        "makesShared": "true moves a label of a Project to the shared ones, for all Tasks."
    ]

    public var label: String
    public var name: String?
    public var color: LabelColor?
    /// Whose label the name in `label` means; nil for a shared one.
    public var projectKey: String?
    /// The Project the label moves to.
    public var newProjectKey: String?
    /// true to move the label to the shared ones.
    public var makesShared: Bool?

    public init(
        label: String, name: String? = nil, color: LabelColor? = nil, projectKey: String? = nil,
        newProjectKey: String? = nil, makesShared: Bool? = nil
    ) {
        self.label = label
        self.name = name
        self.color = color
        self.projectKey = projectKey
        self.newProjectKey = newProjectKey
        self.makesShared = makesShared
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TaskLabel {
        var label = try context.state.labelToChange(label, projectKey: projectKey)
        let old = label
        if let newProjectKey {
            guard makesShared != true else {
                throw .validation(
                    field: "newProjectKey",
                    message: "Give the Project the label moves to or makesShared, not both.")
            }
            label.projectID = try context.state.requireProject(withKey: newProjectKey).id
        } else if makesShared == true {
            label.projectID = nil
        }
        if name != nil || label.projectID != old.projectID {
            label.name = try context.state.validLabelName(
                name ?? label.name, in: label.projectID, excluding: label.id)
        }
        if let color { label.color = color }
        context.state.labels[label.id] = label
        return label
    }
}
