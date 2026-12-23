/// Issues that become Tasks.
extension GitHubSettingsModel {
    /// Switches on or off that new issues of the repository become Tasks, and reads them.
    public func setIssueSync(of row: Row, to isOn: Bool) async {
        await set(row, isOn: isOn, includesOlder: nil)
    }

    /// Switches on or off that issues from before become Tasks too while they are open. Tasks made so far stay.
    public func setIncludesOlderIssues(of row: Row, to includesOlder: Bool) async {
        await set(row, isOn: true, includesOlder: includesOlder)
    }

    private func set(_ row: Row, isOn: Bool, includesOlder: Bool?) async {
        let isChanged = await change { key in
            _ = try await self.commands.execute(
                SetIssueSync(
                    projectKey: key, repository: row.repository.repository, isOn: isOn, includesOlder: includesOlder),
                as: .user)
        }
        if isChanged, isOn { await read() }
    }
}
