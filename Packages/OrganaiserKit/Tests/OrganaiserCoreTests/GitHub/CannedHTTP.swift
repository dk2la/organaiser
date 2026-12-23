import Foundation
import OrganaiserCore

/// A transport that answers with prepared responses in order and remembers the requests.
actor CannedHTTP: GitHubTransport {
    private struct Reply {
        var status: Int
        var headers: [String: String]
        var body: String
    }

    private var replies: [Result<Reply, URLError>] = []
    private var standing: Reply?
    private(set) var requests: [URLRequest] = []

    func reply(status: Int = 200, headers: [String: String] = [:], json: String = "") {
        replies.append(.success(Reply(status: status, headers: headers, body: json)))
    }

    /// Answers every request that has no prepared response of its own.
    func replyToAll(status: Int = 200, headers: [String: String] = [:], json: String = "") {
        standing = Reply(status: status, headers: headers, body: json)
    }

    func fail(with error: URLError) {
        replies.append(.failure(error))
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let reply = replies.isEmpty ? standing : try replies.removeFirst().get()
        guard let reply, let url = request.url,
              let response = HTTPURLResponse(
                url: url, statusCode: reply.status, httpVersion: "HTTP/2", headerFields: reply.headers)
        else { throw URLError(.badServerResponse) }
        return (Data(reply.body.utf8), response)
    }
}

/// GitHub's JSON, shortened to the fields Organaiser reads and a few it must ignore.
/// A field in `extra` replaces the default one.
enum Canned {
    static let nextLink = "<https://api.github.com/repositories/42/next?page=2>; rel=\"next\""

    static func pullRequest(number: Int, state: String = "open", extra: String = "{}") -> String {
        object([
            "id": 1000 + number, "number": number, "title": "Pull request \(number)", "body": "Fixes ORG-\(number)",
            "state": state, "draft": false, "locked": false, "merged_at": NSNull(),
            "html_url": "https://github.com/dk2la/organaiser/pull/\(number)",
            "head": ["ref": "feature/org-\(number)", "sha": "abc"], "base": ["ref": "develop", "sha": "def"],
            "created_at": "2027-01-01T10:00:00Z", "updated_at": "2027-01-10T10:00:00Z"
        ], extra)
    }

    static func issue(
        number: Int, state: String = "open", updated: String = "2027-01-10T10:00:00Z", extra: String = "{}"
    ) -> String {
        object([
            "id": 2000 + number, "number": number, "title": "Issue \(number)", "body": "Text",
            "state": state, "labels": [], "comments": 0,
            "html_url": "https://github.com/dk2la/organaiser/issues/\(number)",
            "created_at": "2027-01-01T10:00:00Z", "updated_at": updated
        ], extra)
    }

    static func commit(_ sha: String, at date: String) -> String {
        object([
            "sha": sha, "html_url": "https://github.com/dk2la/organaiser/commit/\(sha)",
            "commit": ["message": "Fixes ORG-1", "committer": ["name": "Danila", "date": date]]
        ], "{}")
    }

    private static func object(_ fields: [String: Any], _ extra: String) -> String {
        let extra = extra.hasPrefix("{") ? extra : "{\(extra)}"
        guard let more = try? JSONSerialization.jsonObject(with: Data(extra.utf8)) as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: fields.merging(more) { $1 })
        else { preconditionFailure("Invalid canned JSON: \(extra)") }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

extension GitHubAnswer {
    /// The value of a changed answer.
    var value: Value? {
        if case .changed(let value, _) = self { value } else { nil }
    }
}
