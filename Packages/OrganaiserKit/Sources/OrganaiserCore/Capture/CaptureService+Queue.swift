import Foundation

/// The offline queue (ADR 0003): audio recorded without a network waits on the device, is transcribed
/// when the speech recognition service can be reached, and is deleted right after the transcript is kept.
extension CaptureService {
    /// Keeps audio recorded without a network as a queued Capture. The audio is saved before the
    /// Capture, so a queued Capture always has its audio.
    public func queue(audio recorded: Data) async throws(CaptureError) -> Capture {
        let capture = Capture(id: UUID(), transcript: "", createdAt: clock.now, status: .queued)
        do {
            try await audio.save(recorded, for: capture.id)
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
        try await save(capture)
        return capture
    }

    /// Transcribes the queued Captures, oldest first, and makes their Proposals. Stops at the first
    /// one the speech recognition service cannot be reached for (still offline). Failures are kept
    /// on each Capture's status. Returns the Captures that got their transcript.
    @discardableResult
    public func processQueue() async -> [Capture] {
        guard let queued = try? await captures().filter({ $0.status == .queued }).reversed() else { return [] }
        var transcribed: [Capture] = []
        for capture in queued {
            do {
                transcribed.append(try await transcribeAndPropose(capture))
            } catch .offline {
                break
            } catch .proposalsFailed {
                if let kept = try? await self.capture(capture.id) { transcribed.append(kept) }
            } catch {
                continue
            }
        }
        return transcribed
    }

    /// Transcribes the Capture's audio, keeps the transcript, deletes the audio, then makes Proposals.
    func transcribeAndPropose(_ queued: Capture) async throws(CaptureError) -> Capture {
        guard let transcriber else { throw .offline }
        guard transcribing.insert(queued.id).inserted else { throw .alreadyTranscribing }
        defer { transcribing.remove(queued.id) }

        let recorded: Data
        do {
            guard let found = try await audio.audio(for: queued.id) else {
                return try await failTranscription(queued, reason: "The Capture's audio is missing.")
            }
            recorded = found
        } catch {
            throw .storageFailed(error.localizedDescription)
        }

        var heard = LiveTranscript()
        do {
            for try await update in transcriber.transcribe(Self.chunks(of: recorded)) {
                heard.apply(update)
            }
        } catch SpeechTranscriberError.connectionFailed {
            var stillQueued = try await capture(queued.id)
            stillQueued.status = .queued
            try await save(stillQueued)
            throw .offline
        } catch {
            return try await failTranscription(queued, reason: error.localizedDescription)
        }
        guard !heard.isEmpty else {
            return try await failTranscription(queued, reason: "Nothing was heard in the Capture's audio.")
        }

        var transcribed = try await capture(queued.id)
        transcribed.transcript = heard.text
        transcribed.status = .transcribed
        // The transcript is kept before the audio goes, so nothing is lost in between.
        try await save(transcribed)
        do {
            try await audio.deleteAudio(for: transcribed.id)
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
        return try await makeProposals(for: transcribed)
    }

    /// Keeps the audio and records why transcription failed; throws `.transcriptionFailed`.
    private func failTranscription(_ queued: Capture, reason: String) async throws(CaptureError) -> Capture {
        var failed = try await capture(queued.id)
        failed.status = .transcriptionFailed(reason: reason)
        try await save(failed)
        throw .transcriptionFailed(reason)
    }

    /// The recording as the chunked audio stream a `SpeechTranscriber` takes.
    static func chunks(of recorded: Data) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            var start = recorded.startIndex
            while start < recorded.endIndex {
                let end = min(start + AudioFormat.chunkBytes, recorded.endIndex)
                continuation.yield(recorded[start..<end])
                start = end
            }
            continuation.finish()
        }
    }
}
