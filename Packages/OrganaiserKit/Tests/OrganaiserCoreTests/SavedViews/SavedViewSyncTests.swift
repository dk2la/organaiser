import Foundation
import OrganaiserCore
import Testing

/// Saved views made and changed on two devices.
struct SavedViewSyncTests {
    private let mac = Device()
    private let iPhone = Device(now: Date(timeIntervalSince1970: 1_800_000_060))

    @Test func aViewArrivesOnTheOtherDevice() async throws {
        _ = try await iPhone.board()
        let view = try await mac.commands.view("Hot", isPinned: true)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        #expect(try await iPhone.commands.views() == [view])
    }

    /// Both views stay, because they can show different Tasks; the later one gets a number.
    @Test func viewsWithTheSameNameMadeOfflineBothStay() async throws {
        let first = try await mac.commands.view("Work", ViewSettings(layout: .board))
        let second = try await iPhone.commands.view("work")
        try await iPhone.commands.view("Work 2")

        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        for commands in [mac.commands, iPhone.commands, makeCommandLayer(store: mac.store)] {
            let views = try await commands.views()
            #expect(views.first { $0.id == first.id } == first)
            #expect(views.first { $0.id == second.id }?.name == "work 3")
            #expect(views.count == 3)
        }
        let settled = Set(try await mac.store.load())
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        #expect(Set(try await mac.store.load()) == settled)
    }
}
