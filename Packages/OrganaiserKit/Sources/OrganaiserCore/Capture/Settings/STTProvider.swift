/// The speech-to-text service behind the STT adapter (ADR 0003).
public enum STTProvider: String, CaseIterable, Identifiable, Sendable {
    case elevenLabsScribeRealtime = "elevenlabs-scribe-realtime"

    public static let `default`: STTProvider = .elevenLabsScribeRealtime

    public var id: String { rawValue }

    /// The name shown in the STT provider picker.
    public var title: String {
        switch self {
        case .elevenLabsScribeRealtime: "ElevenLabs Scribe realtime"
        }
    }

    /// The API key this provider needs.
    public var secret: CaptureSecret {
        switch self {
        case .elevenLabsScribeRealtime: .elevenLabs
        }
    }
}
