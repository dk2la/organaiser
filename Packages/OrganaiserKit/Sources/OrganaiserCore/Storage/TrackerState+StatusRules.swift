/// The Status rules of Projects. A Project without any follows the defaults, and so do the Tasks without a Project: a
/// Task goes to the first Started Status when its pull request opens and to the first Completed one when it merges.
extension TrackerState {
    /// The rules of a Project that this version knows, for every branch (nil) and for each pattern.
    func statusRules(of project: Project.ID) -> [StatusRule] {
        statusRules.values.filter { $0.projectID == project && $0.event.known != nil }
    }

    /// The patterns that the Project has rules for, the most specific one first.
    func branchPatterns(of project: Project.ID) -> [BranchPattern] {
        Set(statusRules(of: project).compactMap(\.branch)).map(BranchPattern.init).sorted()
    }

    /// The Status that the event leads to for Tasks of a Project (nil: without one); nil when nothing happens to them.
    ///
    /// The most specific pattern that fits `branch` and has a rule for the event decides, then the rule for every
    /// branch, then the default. Without a branch only the last two count.
    func status(after event: StatusRuleEvent, on branch: String?, in project: Project.ID?) -> Status? {
        guard let project, let rule = rule(for: event, on: branch, in: project) else {
            return defaultStatus(after: event, in: project)
        }
        return status(of: rule)
    }

    private func rule(for event: StatusRuleEvent, on branch: String?, in project: Project.ID) -> StatusRule? {
        let own = statusRules(of: project).filter { $0.event.known == event }
        let fitting = own.compactMap { rule -> (pattern: BranchPattern, rule: StatusRule)? in
            guard let branch, let pattern = rule.branch.map(BranchPattern.init), pattern.matches(branch)
            else { return nil }
            return (pattern, rule)
        }
        return fitting.min { $0.pattern < $1.pattern }?.rule ?? own.first { $0.branch == nil }
    }

    /// The Status a rule names, or the first one of its category when that one is gone.
    func status(of rule: StatusRule) -> Status? {
        guard let id = rule.statusID else { return nil }
        let own = statuses(of: rule.projectID)
        return own.first { $0.id == id } ?? own.first { $0.category == rule.category?.known }
    }

    private func defaultStatus(after event: StatusRuleEvent, in project: Project.ID?) -> Status? {
        switch event {
        case .opened: statuses(in: .started, of: project).first
        case .merged: statuses(in: .completed, of: project).first
        case .drafted, .reviewRequested, .readyForMerge: nil
        }
    }
}
