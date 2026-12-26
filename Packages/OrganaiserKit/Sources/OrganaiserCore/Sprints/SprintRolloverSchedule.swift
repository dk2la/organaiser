import Foundation

/// Records the end of sprints while an app is active: at launch, after every change of the Tracker data, which includes
/// the end of a fetch, and when a sprint ends. The apps call `run()` once at launch.
public actor SprintRolloverSchedule {
    /// The longest wait: the clock can change, and the Mac can sleep.
    private static let longestWait: TimeInterval = 3600

    private let commands: CommandLayer
    private let clock: any WallClock

    public init(commands: CommandLayer, clock: any WallClock) {
        self.commands = commands
        self.clock = clock
    }

    public func run() async {
        let updates = await commands.updates(ignoring: .besideTasks)  // Subscribe first so no change is missed.
        async let waiting: Void = rollOverWhenSprintsEnd()
        for await _ in updates { await rollOver() }
        await waiting
    }

    private func rollOverWhenSprintsEnd() async {
        while !_Concurrency.Task.isCancelled {
            let next = await rollOver()
            let wait = min(max(next.map { $0.timeIntervalSince(clock.now) } ?? .infinity, 1), Self.longestWait)
            try? await _Concurrency.Task.sleep(for: .seconds(wait))
        }
    }

    /// Returns when the next sprint ends. One that could not be saved is tried again the next time.
    @discardableResult
    private func rollOver() async -> Date? {
        (try? await commands.rollOverSprints()) ?? nil
    }
}
