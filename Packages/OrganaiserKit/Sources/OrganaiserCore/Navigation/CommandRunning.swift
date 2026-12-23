/// A screen model that changes data with commands of the user, says why one failed, and shows the result.
@MainActor
protocol CommandRunning: AnyObject {
    var commands: CommandLayer { get }
    /// Why the last change was not made, in user-facing English; nil after one that was.
    var errorMessage: String? { get set }
    func refresh() async
}

extension CommandRunning {
    /// Runs `command` as the user, keeps its error for the screen and loads again, also after a failure: what the
    /// screen shows may be the reason for it. Returns nil when it failed.
    /// - Parameter failed: runs before loading, so that a refused text counts as a change again.
    @discardableResult
    func output<C: Command>(of command: C, failed: () -> Void = {}) async -> C.Output? {
        var output: C.Output?
        do {
            output = try await commands.execute(command, as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.message(forOne: true)
            failed()
        }
        await refresh()
        return output
    }

    /// Like `output(of:failed:)`, and returns whether it succeeded.
    @discardableResult
    func run(_ command: some Command, failed: () -> Void = {}) async -> Bool {
        await output(of: command, failed: failed) != nil
    }
}

extension CommandLayer {
    /// Runs `refresh` now and whenever the Tracker data changes, also by sync, until the calling task is canceled.
    func follow(
        isolation: isolated (any _Concurrency.Actor)? = #isolation, _ refresh: () async -> Void
    ) async {
        let updates = await updates()
        await refresh()  // Whatever changed before the subscription.
        for await _ in updates { await refresh() }
    }
}

extension CommandError {
    /// The message without the place of the Task in a bulk command, which the user did not write.
    /// - Parameter isOne: whether the command was for one Task, which then needs no name.
    func message(forOne isOne: Bool) -> String {
        guard case .item(_, let name, let error) = self else { return localizedDescription }
        return isOne || name.isEmpty ? error.localizedDescription : "\(name): \(error.localizedDescription)"
    }
}
