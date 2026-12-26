import Foundation
import OrganaiserCore
import Testing

/// Captures sync like Tracker data: transcripts, statuses, Proposals and links to created items reach the
/// other device. Queued audio stays on the device that recorded it.
struct CaptureSyncTests {
    private let audio = Data(repeating: 7, count: 3 * 3_200)

    @Test func aCaptureAndTheTaskItCreatedReachTheOtherDevice() async throws {
        let iPhone = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]))
        let mac = CaptureTestbed(llm: FakeCaptureLLM())
        _ = try await mac.service.captures()
        let made = try await iPhone.service.capture(transcript: "Buy milk")
        let confirmed = try await iPhone.service.confirm(made.proposals[0].id, in: made.id)
        let taskID = try #require(confirmed.createdItems.first?.itemID)

        await deliver(from: iPhone, to: mac)

        let captures = try await mac.service.captures()
        #expect(captures.map(\.transcript) == ["Buy milk"])
        #expect(captures.first?.proposals.map(\.state) == [.confirmed])
        let task = try await mac.commands.execute(GetTask(task: taskID.uuidString), as: .user)
        #expect(task.note?.id == made.id)
    }

    @Test func taskProposalsFromANoteReachTheOtherDevice() async throws {
        let mac = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy seeds")]]))
        let iPhone = CaptureTestbed(llm: FakeCaptureLLM())
        let note = try await mac.commands.execute(CreateNote(title: "Garden", body: "Seeds"), as: .user)
        _ = try await mac.service.findTasksAndEvents(inNote: note.id)

        await deliver(from: mac, to: iPhone)

        let batches = try await iPhone.service.proposals(inNote: note.id)
        #expect(batches.first?.proposals.map(\.title) == ["Buy seeds"])
        #expect(try await iPhone.service.captures().isEmpty)
    }

    @Test func queuedAudioIsTranscribedOnlyOnTheDeviceThatRecordedIt() async throws {
        let iPhone = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]), transcriber: .offline)
        let mac = CaptureTestbed(llm: FakeCaptureLLM(), transcriber: .hearing("Something else"))
        let queued = try await iPhone.queue(audio: audio)
        await deliver(from: iPhone, to: mac)

        // The Mac sees the queued Capture but has no audio to transcribe: it leaves it to the iPhone.
        #expect(await mac.service.processQueue().isEmpty)
        #expect(try await mac.service.captures().map(\.status) == [.queued])
        let error = await #expect(throws: CaptureError.self) { try await mac.service.retry(queued.id) }
        #expect(error == .audioOnAnotherDevice)
        #expect(try await mac.service.captures().map(\.status) == [.queued])

        iPhone.transcriber.use(.hearing("Buy milk"))
        await iPhone.llm.clean(with: .success([.writeDown("Buy milk")]))
        _ = await iPhone.service.processQueue()
        await deliver(from: iPhone, to: mac)

        let processed = try #require(try await mac.service.captures().first)
        #expect(processed.transcript == "Buy milk")
        #expect(processed.status == .processed)
        for device in [iPhone, mac] {
            #expect(try await device.commands.execute(ListNotes(), as: .user).map(\.title) == ["Buy milk"])
        }
    }
}

/// Hands one device's records to the other as remote changes and waits until they are merged.
private func deliver(from source: CaptureTestbed, to target: CaptureTestbed) async {
    _ = try? await target.commands.execute(ListCaptures(), as: .user)  // The other device's app is open.
    let updates = await target.commands.updates()
    let records = (try? await source.store.load()) ?? []
    await target.store.receiveRemote(records.map { .save($0) })
    for await _ in updates { break }
}
