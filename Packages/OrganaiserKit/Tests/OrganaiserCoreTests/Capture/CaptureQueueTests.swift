import Foundation
import OrganaiserCore
import Testing

/// Captures recorded without a network: the audio waits on the device, is transcribed later
/// (fake STT), deleted right after, and the transcript goes through the usual Proposal flow (fake LLM).
struct CaptureQueueTests {
    private let audio = Data(repeating: 7, count: 3 * 3_200 + 100)

    @Test func queuedAudioIsTranscribedDeletedAndProcessedWhenTheNetworkReturns() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]),
            transcriber: .offline)

        let queued = try await testbed.queue(audio: audio)

        #expect(queued.status == .queued)
        #expect(queued.transcript.isEmpty)
        #expect(await testbed.audio.audio(for: queued.id) == audio)

        // Still offline: the Capture stays queued with its audio.
        #expect(await testbed.service.processQueue().isEmpty)
        #expect(try await testbed.service.captures().map(\.status) == [.queued])
        #expect(await testbed.audio.audio(for: queued.id) == audio)

        testbed.transcriber.use(.hearing("Buy milk"))
        await testbed.llm.clean(with: .success([.writeDown("Buy milk")]))
        let processed = await testbed.service.processQueue()

        #expect(processed.map(\.id) == [queued.id])
        let capture = try #require(try await testbed.service.captures().first)
        #expect(capture.transcript == "Buy milk")
        #expect(capture.status == .processed)
        #expect(capture.proposals.map(\.title) == ["Buy milk"])
        #expect(await testbed.audio.audio(for: queued.id) == nil)
        #expect(await testbed.llm.requests.map(\.transcript) == ["Buy milk"])
    }
}

extension CaptureQueueTests {
    @Test func aTranscriptionFailureKeepsTheAudioShowsWhyAndCanBeRetried() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]),
            transcriber: FakeSpeechTranscriber(failure: .service(kind: "auth_error", message: nil)))
        let queued = try await testbed.queue(audio: audio)

        #expect(await testbed.service.processQueue().isEmpty)

        let failed = try #require(try await testbed.service.captures().first)
        #expect(failed.status == .transcriptionFailed(
            reason: "ElevenLabs did not accept the API key. Check it in Settings."))
        #expect(await testbed.audio.audio(for: queued.id) == audio)
        // A failed Capture is not retried by itself: it waits for the user.
        #expect(await testbed.service.processQueue().isEmpty)

        testbed.transcriber.use(.hearing("Buy milk"))
        await testbed.llm.clean(with: .success([.writeDown("Buy milk")]))
        let retried = try await testbed.service.retry(queued.id)

        #expect(retried.status == .processed)
        #expect(retried.transcript == "Buy milk")
        #expect(retried.proposals.map(\.title) == ["Buy milk"])
        #expect(await testbed.audio.audio(for: queued.id) == nil)
    }

    @Test func anLLMFailureAfterTranscriptionKeepsTheTranscriptAndCanBeRetried() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])
        await llm.failNextCall(with: .missingAPIKey)
        await llm.clean(with: .failure(.missingAPIKey))
        await llm.clean(with: .success([.writeDown("Buy milk")]))
        let testbed = CaptureTestbed(llm: llm, transcriber: .hearing("Buy milk"))
        let queued = try await testbed.queue(audio: audio)

        await testbed.service.processQueue()

        let failed = try #require(try await testbed.service.captures().first)
        #expect(failed.transcript == "Buy milk")
        #expect(failed.status.failureReason == "There is no OpenRouter API key. Add yours in Settings.")
        #expect(await testbed.audio.audio(for: queued.id) == nil)

        let retried = try await testbed.service.retry(queued.id)

        #expect(retried.status == .processed)
        #expect(retried.proposals.map(\.title) == ["Buy milk"])
        #expect(await llm.requests.map(\.transcript) == ["Buy milk", "Buy milk"])
    }

    @Test func retryingWhileStillOfflineKeepsTheCaptureQueued() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: []), transcriber: .offline)
        let queued = try await testbed.queue(audio: audio)

        let error = await #expect(throws: CaptureError.self) {
            try await testbed.service.retry(queued.id)
        }

        #expect(error == .offline)
        #expect(try await testbed.service.captures().map(\.status) == [.queued])
        #expect(await testbed.audio.audio(for: queued.id) == audio)
    }

    @Test func silentAudioIsAFailureNotADroppedCapture() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: []), transcriber: FakeSpeechTranscriber())
        let queued = try await testbed.queue(audio: audio)

        await testbed.service.processQueue()

        #expect(try await testbed.service.captures().map(\.status)
            == [.transcriptionFailed(reason: "Nothing was heard in the audio.")])
        #expect(await testbed.audio.audio(for: queued.id) == audio)
    }

    @Test func theTranscriberGetsTheWholeRecordingInChunks() async throws {
        let transcriber = FakeSpeechTranscriber(final: [.committed("Buy milk")])
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[]]), transcriber: transcriber)
        _ = try await testbed.queue(audio: audio)

        await testbed.service.processQueue()

        #expect(transcriber.receivedBytes == audio.count)
    }

    @Test func aFileAudioStoreKeepsAndDeletesTheRecording() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileCaptureAudioStore(directory: directory)
        let id = UUID()

        try await store.save(audio, for: id)
        #expect(try await FileCaptureAudioStore(directory: directory).audio(for: id) == audio)

        try await store.deleteAudio(for: id)
        #expect(try await store.audio(for: id) == nil)
        try await store.deleteAudio(for: id)
    }
}

/// Where a Task came from: the Note with the words of the Capture that created it.
struct CaptureLinkTests {
    @Test func aCreatedTaskLeadsBackToTheNoteOfItsCapture() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call mum")
        ]]))
        let made = try await testbed.service.capture(transcript: "Buy milk and call mum")
        let confirmed = try await testbed.service.confirm(made.proposals[0].id, in: made.id)
        let taskID = try #require(confirmed.createdItems.first?.itemID)

        let task = try await testbed.commands.execute(GetTask(task: taskID.uuidString), as: .user)

        #expect(task.note?.id == made.id)
        #expect(task.note?.title == "Buy milk and call mum")
        #expect(try await testbed.commands.execute(GetNote(note: made.id), as: .user).tasks == [task.task])
        let own = try await testbed.commands.execute(CreateTask(title: "Own"), as: .user)
        #expect(try await testbed.commands.execute(GetTask(task: own.id.uuidString), as: .user).note == nil)
    }
}

/// Queued Captures are processed by themselves when the network returns.
struct CaptureQueueProcessorTests {
    @Test func theQueueIsProcessedWhenTheNetworkComesBack() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]), transcriber: .offline)
        let queued = try await testbed.queue(audio: Data(repeating: 1, count: 6_400))
        let network = FakeNetworkMonitor()
        let processor = CaptureQueueProcessor(service: testbed.service, network: network)
        let running = _Concurrency.Task { await processor.run() }
        defer { running.cancel() }

        await network.set(online: false)
        testbed.transcriber.use(.hearing("Buy milk"))
        await testbed.llm.clean(with: .success([.writeDown("Buy milk")]))
        try await Self.wait(for: 0.05)
        #expect(try await testbed.service.captures().map(\.status) == [.queued])

        await network.set(online: true)
        try await Self.eventually { try await testbed.service.captures().first?.status == .processed }

        #expect(await testbed.audio.audio(for: queued.id) == nil)
    }

    private static func wait(for seconds: Double) async throws {
        try await _Concurrency.Task.sleep(for: .seconds(seconds))
    }

    private static func eventually(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await _Concurrency.Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Condition never held")
    }
}
