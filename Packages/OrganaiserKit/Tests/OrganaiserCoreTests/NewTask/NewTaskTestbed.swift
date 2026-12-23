import Foundation
import OrganaiserCore
import Testing

/// The new-Task dialog over a real command layer with in-memory data. "Now" is Friday, 15 January 2027.
@MainActor
final class NewTaskTestbed {
    let commands: CommandLayer
    let store = InMemoryUnfinishedTaskStore()
    let friday = Day(year: 2027, month: 1, day: 15)

    init(tracker: InMemoryTrackerStore = InMemoryTrackerStore()) {
        commands = makeCommandLayer(store: tracker)
    }

    /// Opens the dialog and waits until it is loaded.
    func open(_ start: NewTaskModel.Start = .new()) async -> NewTaskModel {
        let model = NewTaskModel(start, commands: commands, unfinished: store)
        await load(model)
        return model
    }

    /// Runs `follow()` until it waits for the next change.
    func load(_ model: NewTaskModel) async {
        let following = _Concurrency.Task { await model.follow() }
        for _ in 0..<2000 where model.form == nil && model.errorMessage == nil {
            try? await _Concurrency.Task.sleep(for: .milliseconds(1))
        }
        following.cancel()
        await following.value
    }

    func project(_ name: String, _ key: String) async throws -> Project {
        try await commands.execute(CreateProject(name: name, key: key), as: .user)
    }

    func tasks() async throws -> [String] {
        try await commands.execute(ListTasks(ViewQuery()), as: .user).groups
            .flatMap(\.allTasks).map(\.title).sorted()
    }

    func drafts() async throws -> [SavedDraft] { try await commands.execute(ListDrafts(), as: .user) }

    func details(_ key: String) async throws -> TaskDetails {
        try await commands.execute(GetTask(task: key), as: .user)
    }
}

extension NewTaskModel {
    /// Opens the menu of a property, types into it and presses Return.
    func set(_ property: EditableProperty, typing text: String) async throws {
        openMenu = property
        let menu = try #require(menuContent)
        menu.text = text
        await choose(try #require(await menu.chooseHighlighted()))
    }
}
