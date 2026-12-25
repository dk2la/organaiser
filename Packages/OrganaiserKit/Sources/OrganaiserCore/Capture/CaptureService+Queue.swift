import Foundation

/// The offline queue: audio recorded without a network waits on the device that recorded it,
/// is transcribed when the speech recognition service can be reached, and is deleted right after the
/// transcript is kept. The queued Capture itself syncs, so other devices show it as queued.
extension CaptureService {
    /// Keeps audio recorded without a network as a queued Capture. The audio is saved before the
    /// Capture, so a queued Capture always has its audio on this device.
    public func queue(audio recorded: Data) async throws(CaptureError) -> Capture {
        let id = UUID()
        try await save(recorded, for: id)
        return try await run(QueueCapture(capture: id))
    }

    /// Keeps a dictation recorded without a network as a Note that gets its text later.
    func queue(audio recorded: Data, of dictation: QueueDictation) async throws(CaptureError) -> Capture {
        try await save(recorded, for: dictation.note)
        return try await run(dictation)
    }

    private func save(_ recorded: Data, for id: Capture.ID) async throws(CaptureError) {
        do {
            try await pipeline.audio.save(recorded, for: id)
        } catch let error as CaptureError {
            throw error
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
    }

    /// Transcribes the queued Captures and dictated Notes whose audio is on this device, oldest first, and makes
    /// their Proposals. Stops at the first one the speech recognition service cannot be reached for (still
    /// offline). Failures are kept on each Capture's status. Returns the Captures that got their transcript.
    /// Dictations whose text was left without AI, as when the app quit, are finished too.
    @discardableResult
    public func processQueue() async -> [Capture] {
        guard let all = try? await run(ListCaptureQueue()), let pipeline = try? pipeline else { return [] }
        // Audio whose transcript was kept by a retry elsewhere (e.g. by the Agent) is no longer needed.
        for capture in all where !capture.status.needsTranscription {
            try? await pipeline.audio.deleteAudio(for: capture.id)
        }
        for capture in all.reversed() where capture.isDictation && capture.status == .transcribed
            && capture.isLeft(at: commands.clock.now) {
            _ = try? await retry(capture.id)
        }
        var transcribed: [Capture] = []
        for capture in all.reversed() where capture.status == .queued {
            guard await pipeline.hasAudio(for: capture.id) else { continue }  // Recorded on another device.
            do {
                transcribed.append(try await retry(capture.id))
            } catch .offline {
                break
            } catch .proposalsFailed {
                let latest = try? await run(ListCaptureQueue())
                if let kept = latest?.first(where: { $0.id == capture.id }) { transcribed.append(kept) }
            } catch {
                continue
            }
        }
        return transcribed
    }
}

/// Every Capture, newest first, also those that belong to a Note.
///
/// Not in `CommandCatalog`: an Agent has `list_captures`.
private struct ListCaptureQueue: Query {
    static let name = "list_capture_queue"

    func execute(in context: inout CommandContext) -> [Capture] {
        context.state.captures.values.sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }
}
