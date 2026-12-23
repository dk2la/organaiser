import Foundation
import Observation

/// The GitHub settings of a Project: the repositories it is connected to and how reading them goes, and the token,
/// which is one for all Projects and only ever shown masked.
@MainActor
@Observable
public final class GitHubSettingsModel {
    /// A connected repository.
    public struct Row: Hashable, Identifiable, Sendable {
        public let repository: ConnectedRepository
        /// How reading it goes; nil where GitHub is not read, on the iPhone.
        public let status: GitHubRepositoryStatus?

        public var id: ConnectedRepository.ID { repository.id }
    }

    public private(set) var rows: [Row] = []
    /// The saved token with all but its last four characters hidden; nil when none is saved.
    public private(set) var maskedToken: String?
    /// What the user types to connect another repository.
    public var newRepository = ""
    public private(set) var isReading = false
    /// Why the last change was not made, in user-facing English.
    public var errorMessage: String?

    let commands: CommandLayer
    private let project: Project.ID

    public init(commands: CommandLayer, project: Project.ID) {
        self.commands = commands
        self.project = project
        do {
            maskedToken = try commands.gitHub?.tokens.token()?.secret.maskedSecret
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Whether this app reads GitHub and so needs the token: the Mac app does.
    public var readsGitHub: Bool { commands.gitHub != nil }

    /// Whether the token is missing although something is connected, or GitHub refuses it.
    public var needsToken: Bool {
        readsGitHub && !rows.isEmpty && (maskedToken == nil || rows.contains { $0.status?.needsToken == true })
    }

    // MARK: Showing

    /// Shows what is connected and how reading goes, and keeps it up to date until the calling task is canceled.
    public func follow() async {
        await refresh()
        let changes = await commands.updates()
        let readings = await commands.gitHub?.updates()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in changes { await self.refresh() } }
            if let readings { group.addTask { for await _ in readings { await self.refresh() } } }
        }
    }

    public func refresh() async {
        guard let repositories = try? await commands.execute(ListRepositories(), as: .user) else { return }
        let own = repositories.filter { $0.projectID == project }
        let status = await commands.gitHub?.status(of: own.compactMap(\.gitHubRepository)) ?? []
        let byName = Dictionary(status.map { ($0.repository, $0) }) { first, _ in first }
        rows = own.map { Row(repository: $0, status: byName[$0.repository]) }
    }

    // MARK: Changing

    /// Switches linking the commits of the repository on or off, and reads them.
    public func linkCommits(of row: Row, _ isOn: Bool) async {
        let isChanged = await change { key in
            _ = try await self.commands.execute(
                SetCommitLinking(projectKey: key, repository: row.repository.repository, isOn: isOn), as: .user)
        }
        if isChanged, isOn { await read() }
    }

    /// Connects the repository the user typed, and reads it.
    public func connect() async {
        let name = newRepository
        let isConnected = await change { key in
            _ = try await self.commands.execute(ConnectRepository(projectKey: key, repository: name), as: .user)
        }
        guard isConnected else { return }
        newRepository = ""
        await read()
    }

    /// Disconnects it. The links made so far stay.
    public func disconnect(_ row: Row) async {
        await change { key in
            _ = try await self.commands.execute(
                DisconnectRepository(projectKey: key, repository: row.repository.repository), as: .user)
        }
    }

    /// Keeps the token in the Keychain; whitespace from pasting is dropped. What was refused before is read again.
    public func saveToken(_ text: String) async {
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else { return }
        await changeToken { tokens in
            try tokens.setToken(GitHubToken(secret))
            maskedToken = secret.maskedSecret
        }
    }

    /// Deletes the token, through iCloud Keychain also from the user's other Macs.
    public func removeToken() async {
        await changeToken { tokens in
            try tokens.deleteToken()
            maskedToken = nil
        }
    }

    private func changeToken(_ change: (any GitHubTokenStore) throws -> Void) async {
        guard let gitHub = commands.gitHub else { return }
        do {
            try change(gitHub.tokens)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        await gitHub.tokenChanged()
        await read()
    }

    /// Reads GitHub now, whatever the schedule says.
    public func read() async {
        guard readsGitHub, !isReading else { return }
        isReading = true
        defer { isReading = false }
        do {
            while try await commands.execute(RefreshGitHub(), as: .user).hasMore {}
            try await commands.applyStatusRules()
            await commands.followGitHubIssues(as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Runs `change` with the current Project key. Returns whether it worked.
    @discardableResult
    func change(_ change: (_ projectKey: String) async throws -> Void) async -> Bool {
        do {
            let projects = try await commands.execute(ListProjects(), as: .user)
            guard let key = projects.first(where: { $0.id == project })?.key else { return false }
            try await change(key)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        await refresh()
        return true
    }
}
