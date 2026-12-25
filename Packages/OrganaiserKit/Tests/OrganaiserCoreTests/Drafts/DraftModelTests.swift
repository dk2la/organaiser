import Foundation
import OrganaiserCore
import Testing

/// The list of drafts, and the text kept when the new-Task dialog is left by clicking away.
@MainActor
struct DraftModelTests {
    @Test func theListFollowsTheDraftsAndDeletesOne() async throws {
        let commands = makeCommandLayer()
        let model = DraftListModel(commands: commands)
        let draft = try #require(try await commands.execute(SaveDraft(NewTask(title: "Report")), as: .user))
        await model.refresh()
        #expect(model.drafts == [draft])

        await model.delete(draft.id)
        #expect(model.drafts.isEmpty)
        await model.delete(draft.id)
        #expect(model.errorMessage == "The draft was not found.")
    }

    @Test func theTextIsKeptOnThisDeviceOnly() async throws {
        let suite = "unfinished-task-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let task = NewTask(title: "Rep", fields: TaskFields(projectKey: "WORK", priority: .high))
        let unfinished = UnfinishedTask(task, draft: UUID())

        for store in [UserDefaultsUnfinishedTaskStore(defaults: defaults), InMemoryUnfinishedTaskStore()]
            as [any UnfinishedTaskStore] {
            #expect(store.load() == nil)
            store.save(unfinished)
            #expect(store.load() == unfinished)
            store.save(UnfinishedTask(NewTask(title: " ", fields: TaskFields(projectKey: "WORK"))))
            #expect(store.load() == nil)
            store.save(unfinished)
            store.save(nil)
            #expect(store.load() == nil)
        }
        UserDefaultsUnfinishedTaskStore(defaults: defaults).save(unfinished)
        #expect(UserDefaultsUnfinishedTaskStore(defaults: defaults).load() == unfinished)
    }
}
