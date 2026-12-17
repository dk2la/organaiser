import Foundation


/// What the user said so far: the settled segments plus the service's current partial guess.
public struct LiveTranscript: Equatable, Sendable {
    public private(set) var committed: [String] = []
    public private(set) var partial = ""

    public init() {}

    public mutating func apply(_ update: TranscriptUpdate) {
        switch update {
        case .partial(let text):
            partial = text
        case .committed(let text):
            committed.append(text)
            partial = ""
        }
    }

    /// The whole transcript, segments separated by single spaces. The partial is included, so
    /// words not settled when recording ends are not lost.
    public var text: String {
        (committed + [partial])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public var isEmpty: Bool { text.isEmpty }
}
