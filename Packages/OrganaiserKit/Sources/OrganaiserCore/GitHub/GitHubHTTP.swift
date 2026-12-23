import Foundation

/// What a request reads: an address below a repository, and the item it is about, if one.
struct GitHubResource {
    var repository: GitHubRepository
    /// The path below the repository with its query; empty for the repository itself.
    var path: String
    /// The number of the pull request or issue; a `404` is then about it.
    var item: Int?

    init(_ repository: GitHubRepository, _ path: String, item: Int? = nil) {
        self.repository = repository
        self.path = path
        self.item = item
    }

    var url: URL? {
        let start = "/repos/\(Self.encoded(repository.owner))/\(Self.encoded(repository.name))"
        return URL(string: GitHubRESTClient.baseURL + start + (path.isEmpty ? "" : "/" + path))
    }

    /// `text` as one path segment or query value.
    static func encoded(_ text: String) -> String {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}

/// One successful answer.
struct GitHubPage {
    var body: Data
    var validator: GitHubValidator?
    /// The address of the next page.
    var next: URL?

    func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(type, from: body)
        } catch {
            throw GitHubError.invalidResponse
        }
    }
}

/// `GET` requests to GitHub: headers, redirects and errors. There is no way to send anything else.
struct GitHubHTTP: Sendable {
    private static let mostRedirects = 5
    /// GitHub's advice when a rate limit does not say how long it lasts.
    private static let unknownLimitWait: TimeInterval = 60

    let transport: any GitHubTransport
    let clock: any WallClock
    let token: @Sendable () throws -> GitHubToken?

    /// One page of `resource`, at `address` if it is a later one; nil when it has not changed since `validator`.
    func get(
        _ resource: GitHubResource, at address: URL? = nil, validator: GitHubValidator? = nil
    ) async throws -> GitHubPage? {
        guard let token = try token(), !token.secret.isEmpty else { throw GitHubError.missingToken }
        guard var url = address ?? resource.url else { throw GitHubError.invalidResponse }
        for _ in 0...Self.mostRedirects {
            guard Self.isGitHub(url) else { throw GitHubError.invalidResponse }
            let (body, response) = try await send(Self.request(url, token: token, validator: validator))
            switch response.statusCode {
            case 200..<300:
                return GitHubPage(
                    body: body, validator: response.header("ETag").map(GitHubValidator.init(rawValue:)),
                    next: response.header("Link").flatMap(Self.nextPage))
            case 304 where validator != nil:
                return nil
            case 301, 302, 307, 308:
                guard let location = response.header("Location"),
                      let target = URL(string: location, relativeTo: url)?.absoluteURL
                else { throw GitHubError.invalidResponse }
                url = target
            default:
                throw error(for: response, body: body, resource: resource, token: token)
            }
        }
        throw GitHubError.invalidResponse
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.send(request)
        } catch let error as URLError {
            // The original error is dropped: its details are not for the user.
            if error.code == .cancelled { throw CancellationError() }
            throw GitHubError.unreachable
        }
    }

    private static func request(_ url: URL, token: GitHubToken, validator: GitHubValidator?) -> URLRequest {
        // Without the local cache, which would hide a 304 and keep private data on disk.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token.secret)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(GitHubRESTClient.apiVersion, forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Organaiser", forHTTPHeaderField: "User-Agent")
        if let validator { request.setValue(validator.rawValue, forHTTPHeaderField: "If-None-Match") }
        return request
    }

    /// The token goes nowhere else, whatever a redirect or a link to the next page says.
    private static func isGitHub(_ url: URL) -> Bool {
        url.scheme == "https" && url.host() == "api.github.com" && url.port == nil
    }

    /// The `rel="next"` address of a `Link` header.
    private static func nextPage(in header: String) -> URL? {
        for link in header.split(separator: "<").map({ $0.split(separator: ">", maxSplits: 1) })
        where link.count == 2 && link[1].contains(#"rel="next""#) {
            return URL(string: String(link[0]))
        }
        return nil
    }

    // MARK: Errors

    private func error(
        for response: HTTPURLResponse, body: Data, resource: GitHubResource, token: GitHubToken
    ) -> GitHubError {
        func hidingToken(_ text: String?) -> String? {
            text?.replacingOccurrences(of: token.secret, with: "[token]")
        }
        let status = response.statusCode
        let message = hidingToken((try? JSONDecoder().decode(ErrorAnswer.self, from: body))?.message)
        switch status {
        case 401:
            return .tokenRejected
        case 403, 429:
            return rateLimit(for: response, message: message) ?? .insufficientAccess(
                permissions: hidingToken(response.header("X-Accepted-GitHub-Permissions")), message: message)
        case 404, 410:
            if let item = resource.item { return .itemNotFound(resource.repository, number: item) }
            // For a list, 410 means that issues are switched off, not that the repository is gone.
            return status == 404 ? .repositoryNotFound(resource.repository) : .http(status: status, message: message)
        default:
            return .http(status: status, message: message)
        }
    }

    /// The rate limit a `403` or `429` reports, or nil when the `403` is about access. The wait follows
    /// GitHub's rules: `Retry-After`, else the reset time if nothing remains, else a minute.
    private func rateLimit(for response: HTTPURLResponse, message: String?) -> GitHubError? {
        let retryAfter = response.header("Retry-After").flatMap(TimeInterval.init)
        let isSpent = response.header("X-RateLimit-Remaining") == "0"
        let saysSecondary = message?.localizedCaseInsensitiveContains("secondary rate limit") ?? false
        guard response.statusCode == 429 || retryAfter != nil || isSpent || saysSecondary else { return nil }

        let reset = response.header("X-RateLimit-Reset").flatMap(TimeInterval.init)
        let retryAt = if let retryAfter {
            clock.now + retryAfter
        } else if isSpent, let reset {
            Date(timeIntervalSince1970: reset)
        } else {
            clock.now + Self.unknownLimitWait
        }
        let isPrimary = isSpent && retryAfter == nil && !saysSecondary
        return .rateLimited(isPrimary ? .primary : .secondary, retryAt: retryAt)
    }

    private struct ErrorAnswer: Decodable {
        let message: String?
    }
}

private extension HTTPURLResponse {
    func header(_ name: String) -> String? { value(forHTTPHeaderField: name) }
}
