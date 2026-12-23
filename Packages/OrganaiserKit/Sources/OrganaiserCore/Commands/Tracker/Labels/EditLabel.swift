/// Renames or recolors a label. Arguments left out stay as they are.
public struct EditLabel: Command {
    public static let name = "edit_label"
    public static let summary = """
        Change the name and/or the color of a label, on all Tasks that have it. Leave an argument out to keep it.
        """
    public static let argumentDescriptions = [
        "label": LabelArguments.label,
        "name": "The new name.",
        "color": "The new color.",
        "projectKey": LabelArguments.projectKey
    ]

    public var label: String
    public var name: String?
    public var color: LabelColor?
    /// Whose label the name in `label` means; nil for a shared one.
    public var projectKey: String?

    public init(label: String, name: String? = nil, color: LabelColor? = nil, projectKey: String? = nil) {
        self.label = label
        self.name = name
        self.color = color
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TaskLabel {
        var label = try context.state.labelToChange(label, projectKey: projectKey)
        if let name {
            label.name = try context.state.validLabelName(name, in: label.projectID, excluding: label.id)
        }
        if let color { label.color = color }
        context.state.labels[label.id] = label
        return label
    }
}
