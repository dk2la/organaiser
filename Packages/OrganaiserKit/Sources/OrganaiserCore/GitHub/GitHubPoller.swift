import Foundation

/// Keeps the links up to date while the Mac app runs. Call `run()` once at launch, on the Mac only.
///
/// The schedule of each repository decides whether GitHub is asked, so waking up more often costs nothing.
public struct GitHubPoller: Sendable {
    /// How often it looks whether something is due.
    static let interval: Duration = .seconds(60)
    /// After a longer pause than this (the Mac slept) other devices may have news.
    static let longPause: TimeInterval = 5 * 60

    private let commands: CommandLayer
    private let clock: any WallClock
    private let sync: @Sendable () async -> Void

    /// `sync` fetches from iCloud. It runs first at launch and after the Mac slept, so that GitHub is compared with
    /// links that are up to date.
    public init(
        commands: CommandLayer, clock: any WallClock = SystemWallClock(), sync: @escaping @Sendable () async -> Void
    ) {
        self.commands = commands
        self.clock = clock
        self.sync = sync
    }

    /// Polls until it is cancelled.
    public func run() async {
        var last: Date?
        while !_Concurrency.Task.isCancelled {
            await poll(after: last)
            last = clock.now
            try? await _Concurrency.Task.sleep(for: Self.interval)
        }
    }

    /// Reads what is due. Problems are kept by the `GitHubReader` for the settings of the Projects; without complete
    /// data there is nothing to do yet.
    func poll(after last: Date?) async {
        guard let repositories = try? await commands.execute(ListRepositories(), as: .automatic(rule: .gitHub)),
              !repositories.isEmpty else { return }
        let isAfterPause = last.map { clock.now.timeIntervalSince($0) > Self.longPause } ?? true
        if isAfterPause { await sync() }
        while !_Concurrency.Task.isCancelled {
            let refresh = try? await commands.execute(RefreshGitHub.scheduled, as: .automatic(rule: .gitHub))
            guard let refresh else { return }
            if refresh.hasMore { continue }
            // Right after the first fetch another one would bring nothing new.
            try? await commands.applyStatusRules { if !isAfterPause { await sync() } }
            break
        }
        await commands.followGitHubIssues(as: .automatic(rule: .gitHub))
    }
}
