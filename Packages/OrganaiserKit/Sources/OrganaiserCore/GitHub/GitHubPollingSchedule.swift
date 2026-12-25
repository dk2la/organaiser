import Foundation

/// When to ask GitHub next: about once a minute, less often while it fails.
/// It only counts; whoever polls asks `isDue` and reports how the poll ended.
public struct GitHubPollingSchedule: Hashable, Sendable {
    /// The wait after a poll that worked.
    public static let interval: TimeInterval = 60
    /// The longest wait after an error, unless a rate limit asks for more.
    public static let longestInterval: TimeInterval = 30 * 60

    /// When the next poll is due; nil means at once.
    public private(set) var nextPoll: Date?
    private var failures = 0
    private var rateLimitedUntil: Date?

    public init() {}

    public func isDue(at now: Date) -> Bool {
        nextPoll.map { $0 <= now } ?? true
    }

    /// Call after any answer, also when nothing had changed.
    public mutating func pollSucceeded(at now: Date) {
        failures = 0
        rateLimitedUntil = nil
        nextPoll = now + Self.interval
    }

    /// Doubles the wait with every failure in a row. A rate limit is waited out in full. Errors only
    /// the user can fix go straight to the longest wait: GitHub asks not to repeat such requests.
    public mutating func pollFailed(with error: any Error, at now: Date) {
        failures += 1
        rateLimitedUntil = nil
        let wait = min(Self.interval * pow(2, Double(failures)), Self.longestInterval)
        switch error as? GitHubError {
        case .rateLimited(_, let retryAt):
            rateLimitedUntil = retryAt
            nextPoll = max(retryAt, now + wait)
        case .missingToken, .tokenRejected, .insufficientAccess, .repositoryNotFound, .repositoryReplaced:
            nextPoll = now + Self.longestInterval
        default:
            nextPoll = now + wait
        }
    }

    /// Makes the next poll due at once, e.g. after the user changed the token or asked for a refresh.
    /// A rate limit still has to pass.
    public mutating func pollSoon() {
        failures = 0
        nextPoll = rateLimitedUntil
    }
}
