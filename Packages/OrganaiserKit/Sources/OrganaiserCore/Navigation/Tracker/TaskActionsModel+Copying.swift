/// What can be copied from the Tasks.
extension TaskActionsModel {
    /// Copies the branch names of the Tasks, one per line.
    func copyBranchName(on row: Row?) {
        let tasks = if row == nil, navigator.openTask != nil || activePage != nil {
            [activePage?.details?.task].compactMap(\.self)
        } else {
            target(on: row).compactMap(task)
        }
        guard !tasks.isEmpty else { return }
        copy(tasks.map(\.branchName).joined(separator: "\n"))
        notice = tasks.count == 1 ? "Copied “\(tasks[0].branchName)”" : "Copied \(tasks.count) branch names"
    }
}
