import Foundation
import OrganaiserCore
import Testing

/// The sprints in the settings of a Project.
@MainActor
struct ProjectSprintsModelTests {
    private let bed = ViewTestbed()

    private func open() async throws -> (ProjectSettingsModel, ProjectSprintsModel) {
        let project = try await bed.project("Work", "WORK")
        let screen = ProjectSettingsModel(commands: bed.commands, projectID: project.id)
        await screen.refresh()
        let model = ProjectSprintsModel(screen)
        await model.refresh()
        return (screen, model)
    }

    @Test func sprintsAreSwitchedOnWithDefaultsAndOff() async throws {
        let (_, model) = try await open()
        #expect(model.isLoaded)
        #expect(model.settings == nil)

        await model.change { $0.isOn = true }
        #expect(model.settings?.weeks == 2)
        #expect(model.settings?.startDay == .monday)
        #expect(model.current?.dates(in: Locale(identifier: "en_US")) == "Dec 14 – 27")
        #expect(model.next?.dates(in: Locale(identifier: "en_US")) == "Dec 28 – Jan 10")

        await model.change { $0.isOn = false }
        #expect(model.settings == nil)
        #expect(model.current == nil && model.next == nil)
    }

    @Test func eachSettingChangesOnlyWhatHasNotStarted() async throws {
        let (screen, model) = try await open()
        await model.change { $0.isOn = true }
        await model.change { $0.weeks = 1 }
        await model.change { $0.cooldownWeeks = 1 }
        await model.change { $0.upcomingSprints = 5 }
        await model.change { $0.addsStarted = true }
        await model.change { $0.addsCompleted = true }
        #expect(model.current?.dates(in: Locale(identifier: "en_US")) == "Dec 14 – 27")
        #expect(model.next?.dates(in: Locale(identifier: "en_US")) == "Jan 4 – 10")
        let settings = try #require(model.settings)
        #expect(settings.upcomingSprints == 5 && settings.addsStarted && settings.addsCompleted)
        #expect(screen.errorMessage == nil)
    }

    @Test func aRefusedChangeShowsOnTheScreenAndNothingChanges() async throws {
        let (screen, model) = try await open()
        await model.change { $0.isOn = true }
        await model.change { $0.weeks = 9 }
        #expect(screen.errorMessage?.contains("1 to 8") == true)
        #expect(model.settings?.weeks == 2)
    }

    @Test func aUserWhoMovedCanTakeTheNewTimeZoneOver() async throws {
        let (_, model) = try await open()
        #expect(!model.followsOtherTime(than: .gmt))
        await model.change { $0.isOn = true }
        let zone = try #require(model.settings.flatMap { TimeZone(identifier: $0.timeZone) })
        #expect(!model.followsOtherTime(than: zone))
        #expect(model.followsOtherTime(than: try #require(TimeZone(identifier: "Asia/Tokyo"))))
        await model.useTimeZoneOfUser()
        #expect(model.settings?.timeZone == zone.identifier)
        #expect(model.next?.dates(in: Locale(identifier: "en_US")) == "Dec 28 – Jan 10")
    }
}
