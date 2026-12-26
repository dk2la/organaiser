import Testing

/// Waits until `condition` holds (other tasks get to run), failing after about a second.
@MainActor
func eventually(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<200 {
        if condition() { return }
        try await _Concurrency.Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Condition never held", sourceLocation: sourceLocation)
}
