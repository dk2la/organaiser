import Foundation
@testable import OrganaiserCore
import Testing

/// A command may await (the calendar) while it runs; sync can merge remote changes meanwhile.
struct CommandDuringSyncTests {
    @Test func remoteChangesMergedWhileACommandAwaitsAreKept() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await iPhone.board()
        _ = try await mac.commands.execute(CreateTask(title: "From the Mac"), as: .user)

        let pause = await Pause.register {
            try? await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        }
        _ = try await iPhone.commands.execute(CreateTaskAfterPause(pauseID: pause, title: "On the iPhone"), as: .user)

        #expect(Set(try await iPhone.taskTitles()) == ["From the Mac", "On the iPhone"])
    }
}

/// Creates a Task like `CreateTask`, after running a registered action in the middle of the command.
private struct CreateTaskAfterPause: Command {
    static let name = "test_create_task_after_pause"
    var pauseID: UUID
    var title: String

    func execute(in context: inout CommandContext) async throws(CommandError) -> Task {
        await Pause.run(pauseID)
        return try await CreateTask(title: title).execute(in: &context)
    }
}

/// Actions for `CreateTaskAfterPause`, by ID so parallel tests do not share one.
private actor Pause {
    static let shared = Pause()
    private var actions: [UUID: @Sendable () async -> Void] = [:]

    static func register(_ action: @escaping @Sendable () async -> Void) async -> UUID {
        let id = UUID()
        await shared.set(action, for: id)
        return id
    }

    static func run(_ id: UUID) async {
        await shared.take(id)?()
    }

    private func set(_ action: @escaping @Sendable () async -> Void, for id: UUID) { actions[id] = action }
    private func take(_ id: UUID) -> (@Sendable () async -> Void)? { actions.removeValue(forKey: id) }
}
