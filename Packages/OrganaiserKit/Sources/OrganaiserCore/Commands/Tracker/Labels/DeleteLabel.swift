/// Deletes a label and takes it off its Tasks. The Tasks themselves do not change (see `TrackerState+Labels`), so
/// undoing it gives them the label back whatever happened to them since.
public struct DeleteLabel: Command {
    public static let name = "delete_label"
    public static let summary = """
        Delete a label. Its Tasks stay and lose the label. The deletion can be undone from the Activity log, which \
        also gives the label back to its Tasks.
        """
    public static let argumentDescriptions = [
        "label": LabelArguments.label,
        "projectKey": LabelArguments.projectKey
    ]

    public var label: String
    /// Whose label the name in `label` means; nil for a shared one.
    public var projectKey: String?

    public init(label: String, projectKey: String? = nil) {
        self.label = label
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        let label = try context.state.labelToChange(label, projectKey: projectKey)
        context.state.labels[label.id] = nil
    }
}
