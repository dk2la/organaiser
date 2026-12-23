/// Linking the open Task to another one from the menus of the page.
extension TaskPageModel {
    func menu(_ connection: TaskConnection) -> PropertyMenuModel {
        let linked = connection == .parent
            ? parent.map { [$0.id] } : relations.first { $0.kind == connection.relation }?.relations.map(\.taskID)
        return .tasks(
            connection, of: [taskID], excluding: Set(linked ?? []), hasParent: parent != nil, commands: commands)
    }

    /// Links the Task to `other`; without one it leaves its parent.
    public func connect(_ connection: TaskConnection, to other: Task.ID?) async {
        guard let command = connection.command(for: [taskID], with: other) else { return }
        await run(command)
    }
}
