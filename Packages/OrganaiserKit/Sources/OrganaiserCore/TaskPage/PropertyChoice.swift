/// What an entry of a property menu stands for. nil removes the value.
public enum PropertyChoice: Hashable, Sendable {
    case status(Status)
    /// For Tasks of several Projects, whose Statuses differ: each gets the first of its own in the category.
    case category(StatusCategory)
    case priority(Priority?)
    case estimate(EstimateValue?)
    /// Puts the label on the Task or takes it off. The menu stays open for more.
    case label(TaskLabel, isOn: Bool)
    /// Makes the label and puts it on the Task. The menu stays open here too.
    case newLabel(NewLabel)
    case agent(String?)
    case project(Project?)
    /// In the epic but in none of its milestones.
    case epic(EpicSummary?)
    /// Also brings its epic.
    case milestone(MilestoneSummary)
    case sprint(Sprint?)
    case day(Day?)
    /// Goes on to the values of this property ("Add").
    case property(EditableProperty)
    /// Goes on to scheduling the Task ("Add").
    case schedule
    /// Goes on to writing a subtask ("Add").
    case subtask
    /// Goes on to the kinds of Relations ("Add"), and from there or directly to the Tasks to link to.
    case relations
    case connection(TaskConnection)
    /// The Task to link to; nil takes the Task out of its parent.
    case task(TaskSummary?)
}

/// A label to make from what was typed in the menu of labels.
public struct NewLabel: Hashable, Sendable {
    public var name: String
    public var color: LabelColor
    /// The Project the label is for; nil for a shared one.
    public var project: Project?

    public init(name: String, color: LabelColor, project: Project?) {
        self.name = name
        self.color = color
        self.project = project
    }

    var command: CreateLabel { CreateLabel(name: name, color: color, projectKey: project?.key) }
}
