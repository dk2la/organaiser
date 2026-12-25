/// The message of the error `body` throws; nil when it throws none.
func message(of body: () async throws -> some Any) async -> String? {
    do {
        _ = try await body()
        return nil
    } catch {
        return error.localizedDescription
    }
}
