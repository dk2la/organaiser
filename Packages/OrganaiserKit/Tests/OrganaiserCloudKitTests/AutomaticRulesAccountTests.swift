import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// Whether a device that has not fetched from iCloud yet may change data by a rule (GitHub, sprints): that depends on
/// the iCloud account, which can also change while the app runs.
struct AutomaticRulesAccountTests {
    private static let noICloud: [CKAccountStatus] = [.noAccount, .restricted]
    private static let mayHaveICloud: [CKAccountStatus] = [.available, .temporarilyUnavailable, .couldNotDetermine]

    private let folder = SyncFolder()
    private let account = Account()

    /// A new device: it added the default Statuses and asked iCloud for nothing yet.
    private let newDevice: SyncFile = {
        var file = SyncFile()
        _ = file.store(Status.defaults.map { .saveProvisional(.status($0)) })
        return file
    }()

    /// The adapter on a device with this file. Its engine, which needs a signed app, never starts here.
    private func store(with file: SyncFile) throws -> CloudKitTrackerStore {
        let url = folder.url.appending(path: "Tracker-CloudKit.json")
        try SyncFileOnDisk(url: url, localFile: nil).save(file)
        let disk = SyncFileOnDisk(url: url, localFile: nil)
        return CloudKitTrackerStore(containerIdentifier: "iCloud.test", disk: disk) { [account] in
            try await account.status()
        }
    }

    @Test(arguments: noICloud)
    func withoutICloudThereIsNothingToWaitFor(status: CKAccountStatus) async throws {
        defer { folder.remove() }
        await account.set(status)
        #expect(await (try store(with: newDevice)).canRunAutomaticRules())
    }

    @Test(arguments: mayHaveICloud)
    func aDeviceThatMayHaveAnAccountWaits(status: CKAccountStatus) async throws {
        defer { folder.remove() }
        await account.set(status)
        #expect(await !(try store(with: newDevice)).canRunAutomaticRules())
    }

    @Test func aFailureToAskForTheAccountIsNoAnswer() async throws {
        defer { folder.remove() }
        await account.set(nil)
        #expect(await !(try store(with: newDevice)).canRunAutomaticRules())
    }

    @Test func signingInAndOutCountsAtOnce() async throws {
        defer { folder.remove() }
        let store = try store(with: newDevice)
        await account.set(.couldNotDetermine)
        #expect(await !store.canRunAutomaticRules())
        await account.set(.noAccount)
        #expect(await store.canRunAutomaticRules())
        await account.set(.available)
        #expect(await !store.canRunAutomaticRules())
        await account.set(.noAccount)
        #expect(await store.canRunAutomaticRules())
    }

    @Test(arguments: noICloud + mayHaveICloud)
    func onceEverythingWasFetchedTheAccountDoesNotMatter(status: CKAccountStatus) async throws {
        defer { folder.remove() }
        var file = newDevice
        _ = file.finishFetch()
        await account.set(status)
        #expect(await (try store(with: file)).canRunAutomaticRules())
    }

    @Test func anUpdatedAppWaitsForItsRefetchOnlyWithAnAccount() async throws {
        defer { folder.remove() }
        var file = newDevice
        _ = file.finishFetch()
        file.knownFields = SyncFile.oldestFields
        let store = try store(with: file)
        await account.set(.available)
        #expect(await !store.canRunAutomaticRules())
        await account.set(.noAccount)
        #expect(await store.canRunAutomaticRules())
    }

    @Test func afterSigningOutTheAppIsToldThatNothingFollows() async throws {
        defer { folder.remove() }
        let store = try store(with: newDevice)
        var changes = await store.remoteChanges().makeAsyncIterator()

        await store.leave(CKRecord.ID(recordName: "A"), isSignOut: true)

        let reported = try #require(await changes.next())
        #expect(reported.changes.count == Status.defaults.count)
        #expect(reported.isComplete)
    }
}

/// What iCloud says about the account; nil makes asking fail.
private actor Account {
    private var current: CKAccountStatus?

    func set(_ status: CKAccountStatus?) { current = status }

    func status() throws -> CKAccountStatus {
        guard let current else { throw CKError(.internalError) }
        return current
    }
}
