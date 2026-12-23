import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// One device deletes a record while another one, offline, changes it: both end up with the same.
struct DeletionConflictTests {
    private let iCloud = ICloud()
    private let folders = [SyncFolder(), SyncFolder()]
    private let mac: (commands: CommandLayer, store: EnginelessStore)
    private let iPhone: (commands: CommandLayer, store: EnginelessStore)

    init() {
        mac = folders[0].appWithSync()
        iPhone = folders[1].appWithSync()
    }

    private func labels(_ app: CommandLayer) async throws -> [String] {
        try await app.execute(ListLabels(), as: .user).map(\.name)
    }

    private func labels(stored store: EnginelessStore) async throws -> [String] {
        try await store.load().compactMap { if case .label(let label) = $0 { label.name } else { nil } }
    }

    /// Both devices have the label Bug.
    private func syncedLabel() async throws -> TaskLabel {
        let label = try await mac.commands.execute(CreateLabel(name: "Bug"), as: .user)
        for store in [mac.store, iPhone.store] {
            _ = try await store.load()
            try await store.sync(with: iCloud)
        }
        #expect(try await labels(stored: iPhone.store) == ["Bug"])
        return label
    }

    @Test func aDeletionThatWaitsWinsOverAnEditFetchedMeanwhile() async throws {
        defer { folders.forEach { $0.remove() } }
        let label = try await syncedLabel()
        _ = try await mac.commands.execute(DeleteLabel(label: label.id.uuidString), as: .user)
        _ = try await iPhone.commands.execute(EditLabel(label: label.id.uuidString, name: "Defect"), as: .user)

        try await iPhone.store.sync(with: iCloud)
        try await mac.store.fetch(from: iCloud)
        #expect(try await labels(stored: mac.store).isEmpty)
        try await mac.store.send(to: iCloud)
        try await iPhone.store.sync(with: iCloud)
        try await mac.store.sync(with: iCloud)

        for device in [mac, iPhone] {
            #expect(try await labels(stored: device.store).isEmpty)
        }
        for folder in folders { #expect(try await labels(folder.appWithSync().commands).isEmpty) }
    }

    /// Without that the app would take a record that comes back for one iCloud has.
    @Test func aDeletionThatWasSentIsForgotten() throws {
        var file = SyncFile()
        let view = TrackerRecord.savedView(SavedView(
            id: UUID(), name: "Hot", settings: ViewSettings(), position: "V", createdAt: Date()))
        let id = CloudKitRecordMapper.recordID(for: view.id)
        _ = try file.receive(try CloudKitRecordMapper.makeCKRecord(for: view), queued: [])
        _ = file.store([.delete(view.id)])

        file.deletionUploaded(id)
        _ = file.store([.save(view)])

        #expect(file.changesToQueueAtLaunch == [.saveRecord(id)])
    }

    /// The deletion arrived before the edit was sent.
    @Test func aDeletionWinsOverAnEditThatWaits() async throws {
        defer { folders.forEach { $0.remove() } }
        let label = try await syncedLabel()
        _ = try await mac.commands.execute(DeleteLabel(label: label.id.uuidString), as: .user)
        _ = try await iPhone.commands.execute(EditLabel(label: label.id.uuidString, name: "Defect"), as: .user)

        try await mac.store.sync(with: iCloud)
        try await iPhone.store.sync(with: iCloud)
        try await mac.store.sync(with: iCloud)

        for device in [mac, iPhone] {
            #expect(try await labels(stored: device.store).isEmpty)
        }
    }

    /// The Mac's edit of the label waits, or iCloud refused it, when the iPhone deletes the label and brings it back.
    @Test(arguments: [false, true])
    func anEditThatWaitsDoesNotDeleteARecordThatComesBack(isRefused: Bool) async throws {
        defer { folders.forEach { $0.remove() } }
        let label = try await syncedLabel()
        _ = try await mac.commands.execute(EditLabel(label: label.id.uuidString, name: "Defect"), as: .user)
        if isRefused { try await mac.store.refuseUploads() }
        _ = try await iPhone.commands.execute(DeleteLabel(label: label.id.uuidString), as: .user)
        let deletion = try #require(try await iPhone.commands.execute(ListActivityLog(), as: .user).first)
        try await iPhone.store.sync(with: iCloud)
        // The test's iCloud also brings a device its own changes: the deletion must not arrive after the undo.
        try await iPhone.store.fetch(from: iCloud)
        try await mac.store.fetch(from: iCloud)
        #expect(try await labels(stored: mac.store).isEmpty)

        _ = try await iPhone.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        try await iPhone.store.sync(with: iCloud)
        try await mac.store.fetch(from: iCloud)
        #expect(try await labels(stored: mac.store) == ["Bug"])
        // The entry of the edit in the Activity log was refused too, and still has to be sent.
        let labelID = CloudKitRecordMapper.recordID(for: TrackerRecord.label(label).id)
        #expect(try await !mac.store.file().refused.contains(labelID.recordName))
        try await mac.store.send(to: iCloud)
        try await iPhone.store.sync(with: iCloud)

        #expect(try await labels(stored: iPhone.store) == ["Bug"])
    }

    @Test func aRecordThatAnotherDeviceBringsBackAfterTheDeletionArrives() async throws {
        defer { folders.forEach { $0.remove() } }
        let label = try await syncedLabel()
        _ = try await mac.commands.execute(DeleteLabel(label: label.id.uuidString), as: .user)
        let deletion = try #require(try await mac.commands.execute(ListActivityLog(), as: .user).first)
        try await mac.store.sync(with: iCloud)
        try await iPhone.store.sync(with: iCloud)

        _ = try await iPhone.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        try await iPhone.store.sync(with: iCloud)
        try await mac.store.sync(with: iCloud)

        #expect(try await labels(stored: mac.store) == ["Bug"])
    }
}
