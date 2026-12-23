import Foundation

extension TaskPropertyDefinition {
    static var epic: TaskPropertyDefinition {
        TaskPropertyDefinition(name: "Epic", nameOfNone: "No epic", projects: { ids, context in
            context.ids(ofProjects: ids.compactMap(UUID.init(uuidString:)).map { context.state.epics[$0]?.projectID })
        }, values: .options(
            own: { task, context in context.state.epic(of: task).map { [$0.id.uuidString] } ?? [] },
            all: { context in
                context.epics.map { epic in
                    var option = PropertyOption(
                        id: epic.id.uuidString, name: epic.name,
                        detail: context.projects.count > 1 ? context.nameOfSet(epic.projectID) : nil,
                        implied: [.project: [epic.projectID.uuidString]])
                    option.isShownEmpty = !epic.state.isClosed
                    return option
                }
            }))
    }

    static var milestone: TaskPropertyDefinition {
        TaskPropertyDefinition(name: "Milestone", nameOfNone: "No milestone", projects: { ids, context in
            context.ids(ofProjects: ids.compactMap(UUID.init(uuidString:)).map {
                context.state.milestones[$0].flatMap { context.state.epics[$0.epicID] }?.projectID
            })
        }, values: .options(
            own: { task, context in context.state.milestone(of: task).map { [$0.id.uuidString] } ?? [] },
            all: { context in
                context.epics.flatMap { epic in
                    context.state.milestones(of: epic.id).map { milestone in
                        var option = PropertyOption(
                            id: milestone.id.uuidString, name: milestone.name, detail: epic.name,
                            implied: [.epic: [epic.id.uuidString], .project: [epic.projectID.uuidString]])
                        option.isShownEmpty = !epic.state.isClosed
                        return option
                    }
                }
            }))
    }
}

extension ViewContext {
    /// The ids of the Projects that records belong to, for `TaskPropertyDefinition.projects`. nil stands for a record
    /// that is gone; without any that is left nothing is known, so the answer is nil.
    func ids(ofProjects projects: [Project.ID?]) -> Set<String>? {
        let known = Set(projects.compactMap { $0?.uuidString })
        return known.isEmpty ? nil : known
    }
}
