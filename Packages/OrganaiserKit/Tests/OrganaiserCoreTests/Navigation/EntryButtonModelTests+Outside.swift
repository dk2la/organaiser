import Foundation
@testable import OrganaiserCore
import Testing

/// Dictating without holding the button, leaving the panel and the app, and requests from outside the app.
extension EntryButtonModelTests {
    // MARK: Without holding

    @Test func dictatingWithoutHoldingGoesOnUntilTheUserEndsIt() async throws {
        navigator.show(.calendar)
        bed.transcriber.use(.hearing("Buy milk"))
        button.dictate()
        await entry.settle()
        #expect(entry.isListening && !entry.isHeld && entry.purpose == .note)
        await recorder.send(Self.chunk)
        entry.save()
        await settle()
        #expect(navigator.takeNoteToFindIn() == (try await notes().first?.id))
    }

    @Test func leavingThePanelSavesWhatWasSaidAndTheUserStays() async throws {
        navigator.show(.calendar)
        bed.transcriber.use(.hearing("Buy milk"))
        button.tap()
        entry.startDictation()
        await entry.settle()
        await recorder.send(Self.chunk)
        actions.closeOverlay()
        #expect(!entry.isOpen)
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(navigator.selectedArea == .calendar && navigator.request == nil)
    }

    @Test func aTypedNoteIsSavedAndTheUserStays() async throws {
        navigator.show(.calendar)
        navigator.selectedArea = nil
        button.tap()
        entry.text = "Garden"
        entry.save()
        await settle()
        #expect(try await notes().map(\.title) == ["Garden"])
        #expect(navigator.selectedArea == nil && navigator.request == nil)
        #expect(actions.notice == "Note saved")
    }

    @Test func leavingTheAppSavesWhatWasSaid() async throws {
        await hold()
        await entry.leaveApp()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        button.cancel()
        await settle()
        #expect(try await notes().count == 1)
    }

    @Test func leavingTheAppKeepsATypedText() async throws {
        navigator.show(.notes)
        button.tap()
        entry.text = "Half a thought"
        await entry.leaveApp()
        #expect(entry.isOpen && entry.text == "Half a thought")
        #expect(try await notes().isEmpty)
    }

    @Test func fromTheListOfViewsANoteGetsNoProject() async throws {
        let project = try await bed.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        navigator.show(.tracker)
        actions.tracker.open(.project(project.id))
        await hold()
        button.release()
        await settle()
        #expect(try await notes().first?.projectID == project.id)

        navigator.show(.tracker)
        actions.tracker.showsViewList = true
        await hold(.hearing("Call Anna"))
        button.release()
        await settle()
        #expect(try await notes().first { $0.title == "Call Anna" }?.projectID == nil)
    }

    // MARK: From outside the app

    @Test func aRequestFromOutsideDictatesANoteOnce() async throws {
        navigator.show(.calendar)
        launcher.requestStart()
        actions.startDictation(ifRequestedBy: launcher)
        #expect(!launcher.hasPendingStart)
        await entry.settle()
        #expect(entry.isListening && entry.purpose == .note && !entry.isHeld)
        entry.close()
        await settle()
        actions.startDictation(ifRequestedBy: launcher)
        #expect(!entry.isOpen)
    }

    @Test func aRequestDuringARecordingLeavesItAlone() async throws {
        await hold(FakeSpeechTranscriber(perChunk: [.partial("Buy")], final: [.committed("Buy milk")]))
        try await eventually { entry.text == "Buy" }
        launcher.requestStart()
        actions.startDictation(ifRequestedBy: launcher)
        await entry.settle()
        #expect(!launcher.hasPendingStart)  // It does not start another one later.
        #expect(entry.isListening && entry.isHeld && entry.text == "Buy")
        button.release()
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(await recorder.startCount == 1)
    }

    @Test func aRequestGoesOnAfterWhatIsWrittenInThePanel() async throws {
        navigator.show(.calendar)
        button.tap()
        entry.text = "Shopping"
        bed.transcriber.use(.hearing("Buy milk"))
        launcher.requestStart()
        actions.startDictation(ifRequestedBy: launcher)
        await entry.settle()
        #expect(entry.isListening && entry.text == "Shopping" && entry.purpose == .note)
    }

    @Test func aRequestClosesTheDialogForANewTaskAndKeepsItsText() async throws {
        actions.startNewTask()
        actions.newTask?.title = "Rep"
        launcher.requestStart()
        actions.startDictation(ifRequestedBy: launcher)
        #expect(actions.newTask == nil)
        await entry.settle()
        #expect(entry.isListening)
        entry.close()
        await settle()
        actions.startNewTask()
        #expect(actions.newTask?.title == "Rep")
    }
}
