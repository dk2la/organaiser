import Foundation

extension TaskPropertyDefinition {
    static var sprint: TaskPropertyDefinition {
        TaskPropertyDefinition(
            name: "Sprint", nameOfNone: "No sprint", isUsed: { !$0.sprints(ofAll: false).isEmpty },
            lookUp: LookUp(hint: "Give current, next or previous, or a sprint such as Sprint 4.") { _, _ in nil },
            relative: { context in
                RelativeSprint.allCases.map { relative in
                    var option = PropertyOption(
                        value: relative.rawValue, name: relative.name, icon: .sprint(relative.phase))
                    option.standsFor = context.projects.compactMap {
                        context.sprints.timelines[$0.id].flatMap { $0.isOn ? $0.entry(relative) : nil }?
                            .sprint.id.uuidString
                    }
                    return option
                }
            },
            projects: { ids, context in
                let sprints = context.sprints(ofAll: true)
                return context.ids(ofProjects: ids.map { id in
                    sprints.first { $0.id.uuidString == id }?.projectID
                })
            },
            values: .options(
                own: { task, context in context.sprints.sprint(of: task).map { [$0.id.uuidString] } ?? [] },
                all: { context in
                    context.sprints(ofAll: context.isForNames).map { sprint in
                        var option = PropertyOption(
                            id: sprint.id.uuidString, name: sprint.name, key: String(sprint.number),
                            detail: context.projects.count > 1 ? context.nameOfSet(sprint.projectID) : nil,
                            icon: .sprint(sprint.phase),
                            implied: [.project: [sprint.projectID.uuidString]])
                        option.isShownEmpty = sprint.phase != .past
                        return option
                    }
                }))
    }
}

extension ViewContext {
    /// The sprints that Tasks of the view can be in, by Project and number; with `ofAll` also those of Projects that do
    /// not use sprints now.
    func sprints(ofAll: Bool) -> [Sprint] {
        projects.flatMap { project -> [Sprint] in
            guard let timeline = sprints.timelines[project.id], ofAll || timeline.isOn else { return [] }
            return timeline.shown(with: usedSprints)
        }
    }

    /// The sprints to look up for `tasks`: past ones only when one of the Tasks is in them; nil without sprints.
    func sprints(for tasks: [Task]) -> [Sprint]? {
        let used = Set(tasks.compactMap(\.sprintID))
        let all = sprints(ofAll: false)
        return all.isEmpty ? nil : all.filter { $0.phase != .past || used.contains($0.id) }
    }
}
