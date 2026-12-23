import Foundation
import OrganaiserCore
import Testing

/// The URL session of the GitHub adapter, with a stand-in for the network.
struct GitHubTransportTests {
    @Test func aRedirectIsReturnedInsteadOfFollowed() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectingNetwork.self]
        let transport = URLSessionGitHubTransport(configuration: configuration)
        let url = try #require(URL(string: "https://api.github.com/old"))

        let (_, response) = try await transport.send(URLRequest(url: url))

        #expect(response.statusCode == 301)
        #expect(response.value(forHTTPHeaderField: "Location") == "https://example.com/new")
    }
}

/// Redirects `/old` to `/new` on another host, and answers anything else with 200.
private final class RedirectingNetwork: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let target = URL(string: "https://example.com/new") else { return }
        let isOld = url.path == "/old"
        guard let response = HTTPURLResponse(
            url: url, statusCode: isOld ? 301 : 200, httpVersion: "HTTP/1.1",
            headerFields: isOld ? ["Location": target.absoluteString] : [:]) else { return }
        if isOld {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
}
