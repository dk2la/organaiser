import Foundation

/// Why reading GitHub failed. Messages are user-facing English and never contain the token.
public enum GitHubError: Error, Hashable, Sendable, LocalizedError {
    /// No token is stored.
    case missingToken
    /// GitHub did not accept the token: expired, revoked or mistyped.
    case tokenRejected
    /// The token is valid but may not read this. `permissions` is what GitHub says is needed,
    /// e.g. `pull_requests=read`; `message` is its explanation.
    case insufficientAccess(permissions: String?, message: String?)
    /// No such repository, or a private one the token cannot see: GitHub does not say which.
    case repositoryNotFound(GitHubRepository)
    /// Another repository has the name now than the one that was connected.
    case repositoryReplaced(GitHubRepository)
    /// No such pull request or issue, or it was deleted, or the token cannot see it.
    case itemNotFound(GitHubRepository, number: Int)
    /// Too many requests; GitHub must not be asked again before `retryAt`.
    case rateLimited(GitHubRateLimit, retryAt: Date)
    /// Any other HTTP error; `message` is GitHub's explanation if it gave one.
    case http(status: Int, message: String?)
    /// No answer: offline, a timeout or a broken connection.
    case unreachable
    /// The answer could not be read.
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingToken:
            "There is no GitHub token. Add yours in the Project's settings."
        case .tokenRejected:
            "GitHub did not accept the token. It may have expired: create a new one and add it "
                + "in the Project's settings."
        case .insufficientAccess(let permissions?, _):
            "The GitHub token does not have enough access. It needs: \(permissions)."
        case .insufficientAccess(nil, let message):
            "The GitHub token does not have enough access" + Self.explanation(message)
        case .repositoryNotFound(let repository):
            "GitHub has no repository \(repository), or the token has no access to it."
        case .repositoryReplaced(let repository):
            "The name \(repository) belongs to another repository on GitHub now, so it is no longer read. If you want "
                + "that one, disconnect it and connect it again. If yours has a new name, connect that instead."
        case .itemNotFound(let repository, let number):
            "GitHub has no #\(number) in \(repository), or the token has no access to it."
        case .rateLimited:
            "GitHub is rate limiting requests. Organaiser will try again later."
        case .http(let status, let message):
            "GitHub reported an error (\(status))" + Self.explanation(message)
        case .unreachable:
            "GitHub could not be reached."
        case .invalidResponse:
            "GitHub sent an answer Organaiser could not read."
        }
    }

    private static func explanation(_ message: String?) -> String {
        message.map { ": \($0)" } ?? "."
    }
}

/// Which of GitHub's limits was exceeded.
public enum GitHubRateLimit: Hashable, Sendable {
    /// The requests allowed per hour, shared by everything the user runs.
    case primary
    /// Too many requests in a short time.
    case secondary
}
