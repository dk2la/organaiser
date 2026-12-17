import Foundation

/// Where the audio of queued Captures waits on this device until it is transcribed
/// (ADR 0003: deleted right after transcription). Production: `FileCaptureAudioStore`;
/// tests: `InMemoryCaptureAudioStore`. Audio is 16 kHz mono 16-bit PCM (`AudioFormat`).
public protocol CaptureAudioStore: Sendable {
    func save(_ audio: Data, for captureID: Capture.ID) async throws
    /// The audio of the Capture; nil when there is none.
    func audio(for captureID: Capture.ID) async throws -> Data?
    /// Deletes the Capture's audio; nothing happens when there is none.
    func deleteAudio(for captureID: Capture.ID) async throws
}

/// A `CaptureAudioStore` kept in memory, for tests and previews.
public actor InMemoryCaptureAudioStore: CaptureAudioStore {
    private var audio: [Capture.ID: Data] = [:]

    public init() {}

    public func save(_ audio: Data, for captureID: Capture.ID) {
        self.audio[captureID] = audio
    }

    public func audio(for captureID: Capture.ID) -> Data? {
        audio[captureID]
    }

    public func deleteAudio(for captureID: Capture.ID) {
        audio[captureID] = nil
    }
}

/// Keeps each queued Capture's audio in its own file (`<id>.pcm`) in one directory on this device.
public struct FileCaptureAudioStore: CaptureAudioStore {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func save(_ audio: Data, for captureID: Capture.ID) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try audio.write(to: file(for: captureID), options: .atomic)
    }

    public func audio(for captureID: Capture.ID) async throws -> Data? {
        let file = file(for: captureID)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return try Data(contentsOf: file)
    }

    public func deleteAudio(for captureID: Capture.ID) async throws {
        let file = file(for: captureID)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: file)
    }

    private func file(for captureID: Capture.ID) -> URL {
        directory.appending(path: "\(captureID.uuidString).pcm")
    }
}
