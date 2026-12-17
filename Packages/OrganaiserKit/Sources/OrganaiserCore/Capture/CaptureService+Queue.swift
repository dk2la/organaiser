import Foundation

/// The offline queue (ADR 0003): audio recorded without a network waits on the device that recorded it,
/// is transcribed when the speech recognition service can be reached, and is deleted right after the
/// transcript is kept. The queued Capture itself syncs, so other devices show it as queued.
extension CaptureService {
    /// Keeps audio recorded without a network as a queued Capture. The audio is saved before the
    /// Capture, so a queued Capture always has its audio on this device.
    public func queue(audio recorded: Data) async throws(CaptureError) -> Capture {
        let id = UUID()
        do {
            try await pipeline.audio.save(recorded, for: id)
        } catch let error as CaptureError {
            throw error
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
        return try await run(QueueCapture(capture: id))
    }

    /// Transcribes the queued Captures whose audio is on this device, oldest first, and makes their
    /// Proposals. Stops at the first one the speech recognition service cannot be reached for (still
    /// offline). Failures are kept on each Capture's status. Returns the Captures that got their transcript.
    @discardableResult
    public func processQueue() async -> [Capture] {
        guard let all = try? await captures(), let pipeline = try? pipeline else { return [] }
        // Audio whose transcript was kept by a retry elsewhere (e.g. by the Agent) is no longer needed.
        for capture in all where !capture.status.needsTranscription {
            try? await pipeline.audio.deleteAudio(for: capture.id)
        }
        var transcribed: [Capture] = []
        for capture in all.reversed() where capture.status == .queued {
            guard await pipeline.hasAudio(for: capture.id) else { continue }  // Recorded on another device.
            do {
                transcribed.append(try await retry(capture.id))
            } catch .offline {
                break
            } catch .proposalsFailed {
                if let kept = try? await captures().first(where: { $0.id == capture.id }) { transcribed.append(kept) }
            } catch {
                continue
            }
        }
        return transcribed
    }
}
