/// Changes how a Project works. Each setting that is given is set; the others stay as they are.
public struct SetProjectSettings: Command {
    public static let name = "set_project_settings"
    public static let summary = """
        Change the settings of a Project; those left out stay as they are. list_projects returns them. Two are about \
        Tasks with subtasks, both off in a new Project: what closes by itself is part of the change that caused it, \
        and undone with it; reopening a Task reopens nothing else. startsWithBranchName is about GitHub. The others \
        are about estimates, which are off in a new Project. The estimates of Tasks are points and stay as they are, \
        whatever changes here: a value the scale does not offer still counts.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "closesParents": """
            Whether a Task of the Project closes with its last open subtask: it is completed when at least one subtask \
            was completed, otherwise canceled.
            """,
        "closesSubtasks": """
            Whether an open subtask of the Project closes with its parent, completed or canceled like it.
            """,
        "usesEstimates": """
            Whether Tasks of the Project can have an estimate. Switching it off hides the estimates and keeps them for \
            when it is switched on again.
            """,
        "estimateScale": """
            The values to choose from: exponential (default; 1, 2, 4, 8, 16, extended by 32, 64), fibonacci (1, 2, 3, \
            5, 8, extended by 13, 21), linear (1 to 5, extended by 6, 7) or tShirt (XS, S, M, L, XL, extended by XXL, \
            XXXL; they count as the points of fibonacci).
            """,
        "extendsEstimates": "Whether the scale has its two larger values too; off by default.",
        "allowsZeroEstimates": "Whether an estimate can be 0, which is not the same as none; off by default.",
        "countsUnestimated": """
            Whether a Task without an estimate counts as 1 in sums and progress (default); otherwise it does not count.
            """,
        "startsWithBranchName": """
            Whether a Task that is not started moves to Started when the user copies its branch name; off by default.
            """
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var closesParents: Bool?
    public var closesSubtasks: Bool?
    public var usesEstimates: Bool?
    public var estimateScale: EstimateScale?
    public var extendsEstimates: Bool?
    public var allowsZeroEstimates: Bool?
    public var countsUnestimated: Bool?
    public var startsWithBranchName: Bool?

    public init(
        projectKey: String, closesParents: Bool? = nil, closesSubtasks: Bool? = nil, usesEstimates: Bool? = nil,
        estimateScale: EstimateScale? = nil, extendsEstimates: Bool? = nil, allowsZeroEstimates: Bool? = nil,
        countsUnestimated: Bool? = nil, startsWithBranchName: Bool? = nil
    ) {
        self.projectKey = projectKey
        self.closesParents = closesParents
        self.closesSubtasks = closesSubtasks
        self.usesEstimates = usesEstimates
        self.estimateScale = estimateScale
        self.extendsEstimates = extendsEstimates
        self.allowsZeroEstimates = allowsZeroEstimates
        self.countsUnestimated = countsUnestimated
        self.startsWithBranchName = startsWithBranchName
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        var project = try context.state.requireProject(withKey: projectKey)
        project.closesParents = closesParents ?? project.closesParents
        project.closesSubtasks = closesSubtasks ?? project.closesSubtasks
        project.usesEstimates = usesEstimates ?? project.usesEstimates
        project.estimateScale = estimateScale.map { Choice($0) } ?? project.estimateScale
        project.extendsEstimates = extendsEstimates ?? project.extendsEstimates
        project.allowsZeroEstimates = allowsZeroEstimates ?? project.allowsZeroEstimates
        project.countsUnestimated = countsUnestimated ?? project.countsUnestimated
        project.startsWithBranchName = startsWithBranchName ?? project.startsWithBranchName
        context.state.projects[project.id] = project
        return project
    }
}
