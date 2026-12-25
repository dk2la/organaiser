import Foundation

/// The slow part of Capture: the LLM call that turns a transcript into Proposals, and the
/// transcription of audio queued without a network. The Capture commands use it while they prepare
/// (`PreparedCommand`), so other commands are not held up. Queued audio stays on this device.
public actor CapturePipeline {
    private let llm: any CaptureLLM
    private let preferences: any CapturePreferencesStore
    private let transcriber: (any SpeechTranscriber)?
    /// Where queued audio waits on this device until it is transcribed.
    public nonisolated let audio: any CaptureAudioStore
    /// Captures whose audio is being transcribed, so queue processing and a retry cannot overlap.
    private var transcribing: Set<Capture.ID> = []

    /// - Parameters:
    ///   - preferences: the LLM model, read at each call.
    ///   - transcriber: transcribes queued audio; without it queued Captures stay queued.
    ///   - audio: where queued audio waits; keep it on the device.
    public init(
        llm: any CaptureLLM,
        preferences: any CapturePreferencesStore,
        transcriber: (any SpeechTranscriber)? = nil,
        audio: any CaptureAudioStore = InMemoryCaptureAudioStore()
    ) {
        self.llm = llm
        self.preferences = preferences
        self.transcriber = transcriber
        self.audio = audio
    }

    /// What the LLM made of a transcript.
    public enum ProposalOutcome: Hashable, Sendable {
        case made(CaptureTools.Reading)
        /// The LLM call failed; the reason is user-facing English.
        case failed(reason: String)
    }

    /// What the LLM made of the words of a dictation.
    enum CleaningOutcome: Hashable, Sendable {
        case made(DictationText.Cleaned)
        /// The LLM call failed; the reason is user-facing English.
        case failed(reason: String)
    }

    /// What became of queued audio.
    public enum TranscriptOutcome: Hashable, Sendable {
        case heard(String)
        /// The speech recognition service could not be reached: the Capture stays queued.
        case offline
        /// The reason is user-facing English; the audio is kept for a retry.
        case failed(reason: String)
    }

    /// Asks the LLM for the Capture's Proposals. A Capture of the user's words is offered the create
    /// commands; what is found in a Note is Tasks and Events only, with the Note's current Project.
    /// Throws when that Note is gone or in Trash.
    func proposals(
        for capture: Capture, in state: TrackerState, now: Date, timeZone: TimeZone
    ) async throws(CommandError) -> ProposalOutcome {
        let projects = state.orderedProjects
        let labels = state.labels(ofProjects: Set(projects.map(\.id)))
        let modelID = preferences.load().llmModelID
        if let noteID = capture.noteID {
            let note = try state.requireNote(noteID)
            let noteProject = note.projectID.flatMap { state.projects[$0] }.flatMap { $0.isInTrash ? nil : $0 }
            let request = ProposalRequest(
                modelID: modelID,
                instructions: CaptureTools.noteInstructions(
                    project: noteProject, projects: projects, labels: labels,
                    added: state.titlesAdded(fromNote: noteID), now: now, timeZone: timeZone),
                transcript: capture.transcript,
                tools: CaptureTools.noteTools(projects: projects, labels: labels))
            return await propose(request) { calls in
                CaptureTools.readNoteFindings(
                    calls, note: noteID, noteProjectKey: noteProject?.key, projects: projects, labels: labels,
                    timeZone: timeZone)
            }
        }
        let allowsNewProject = CaptureTools.asksForNewProject(capture.transcript)
        let request = ProposalRequest(
            modelID: modelID,
            instructions: CaptureTools.instructions(
                projects: projects, labels: labels, now: now, timeZone: timeZone, allowsNewProject: allowsNewProject),
            transcript: capture.transcript,
            tools: CaptureTools.tools(projects: projects, labels: labels, allowsNewProject: allowsNewProject))
        return await propose(request) { calls in
            CaptureTools.read(
                calls, projects: projects, labels: labels, allowsNewProject: allowsNewProject, timeZone: timeZone)
        }
    }

    /// Asks the LLM for the words of a dictation as they read well.
    func cleaned(_ words: String) async -> CleaningOutcome {
        let request = CaptureTools.cleaningRequest(for: words, modelID: preferences.load().llmModelID)
        do {
            guard let cleaned = CaptureTools.readCleaned(try await llm.propose(request)) else {
                throw CaptureLLMError.invalidResponse
            }
            return .made(cleaned)
        } catch {
            return .failed(reason: error.localizedDescription)
        }
    }

    private func propose(
        _ request: ProposalRequest, reading: ([LLMToolCall]) -> CaptureTools.Reading
    ) async -> ProposalOutcome {
        do {
            return .made(reading(try await llm.propose(request)))
        } catch {
            return .failed(reason: error.localizedDescription)
        }
    }

    /// Transcribes the Capture's queued audio. Throws when the audio is not on this device (it was
    /// recorded on another one), when it is already being transcribed, or when it cannot be read.
    func transcript(of captureID: Capture.ID) async throws(CaptureError) -> TranscriptOutcome {
        guard let transcriber else { return .offline }
        guard transcribing.insert(captureID).inserted else { throw .alreadyTranscribing }
        defer { transcribing.remove(captureID) }

        let recorded: Data
        do {
            guard let found = try await audio.audio(for: captureID) else { throw CaptureError.audioOnAnotherDevice }
            recorded = found
        } catch let error as CaptureError {
            throw error
        } catch {
            throw .storageFailed(error.localizedDescription)
        }

        var heard = LiveTranscript()
        do {
            for try await update in transcriber.transcribe(Self.chunks(of: recorded)) {
                heard.apply(update)
            }
        } catch SpeechTranscriberError.connectionFailed {
            return .offline
        } catch {
            return .failed(reason: error.localizedDescription)
        }
        guard !heard.isEmpty else { return .failed(reason: "Nothing was heard in the Capture’s audio.") }
        return .heard(heard.text)
    }

    /// True when the Capture's audio waits on this device.
    func hasAudio(for captureID: Capture.ID) async -> Bool {
        (try? await audio.audio(for: captureID)) != nil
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

private extension TrackerState {
    /// The titles of the Tasks and Events the user added from a Note, for the LLM not to propose them again.
    func titlesAdded(fromNote id: Note.ID) -> [String] {
        let tasks = tasks.values.filter { $0.noteID == id && !$0.isInTrash }.sorted { $0.createdAt < $1.createdAt }
        let events = captures(fromNote: id).reversed().flatMap(\.createdItems).compactMap { item in
            if case .event(_, let title) = item { title } else { nil }
        }
        return tasks.map(\.title) + events
    }
}
