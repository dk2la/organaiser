import Foundation
import OrganaiserCore
import Testing

/// The rhythm of sprints: their numbers and days, and what changing the settings does.
struct SprintSetupTests {
    private func set(
        _ bed: SprintBed, isOn: Bool? = nil, weeks: Int? = nil, startDay: Weekday? = nil, cooldown: Int? = nil,
        upcoming: Int? = nil
    ) async throws {
        try await bed.run(SetUpSprints(
            projectKey: "ORG", isOn: isOn, weeks: weeks, startDay: startDay, cooldownWeeks: cooldown,
            upcomingSprints: upcoming))
    }

    @Test func sprintsAreOffUntilTheProjectSwitchesThemOn() async throws {
        let bed = SprintBed()
        try await bed.run(CreateProject(name: "Organaiser", key: "ORG"))

        #expect(try await bed.outline().isEmpty)
        #expect(await bed.message { try await set(bed, weeks: 3) }?.contains("does not use sprints") == true)

        try await set(bed, isOn: true)
        #expect(try await bed.outline() == [
            "1 current 2026-12-14 – 2026-12-27", "2 upcoming 2026-12-28 – 2027-01-10",
            "3 upcoming 2027-01-11 – 2027-01-24"
        ])
        let settings = try await bed.commands.execute(ListSprints(projectKey: "org"), as: .user).settings
        #expect(settings == SprintSettings(
            isOn: true, weeks: 2, startDay: .monday, cooldownWeeks: 0, upcomingSprints: 2, addsStarted: false,
            addsCompleted: false, timeZone: "Europe/Moscow"))
    }

    @Test func theFirstSprintWaitsForItsStartDay() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .wednesday, upcomingSprints: 1))
        #expect(try await bed.outline() == ["1 upcoming 2026-12-16 – 2026-12-22"])

        bed.clock.now = day(2)
        #expect(try await bed.outline() == ["1 current 2026-12-16 – 2026-12-22", "2 upcoming 2026-12-23 – 2026-12-29"])
    }

    @Test func aCooldownLiesBetweenSprintsAndTheUpcomingOnesFollowTheSetting() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday, cooldownWeeks: 1, upcomingSprints: 1))
        bed.clock.now = day(8)
        #expect(try await bed.outline() == ["1 past 2026-12-14 – 2026-12-20", "2 upcoming 2026-12-28 – 2027-01-03"])

        try await set(bed, upcoming: 15)
        #expect(try await bed.outline().count == 16)
    }

    @Test func changingTheSettingsChangesOnlySprintsThatHaveNotStarted() async throws {
        let bed = try await SprintBed.weekly()
        bed.clock.now = day(8)

        try await set(bed, weeks: 2, startDay: .wednesday)

        #expect(try await bed.outline() == [
            "1 past 2026-12-14 – 2026-12-20", "2 current 2026-12-21 – 2026-12-27",
            "3 upcoming 2026-12-30 – 2027-01-12", "4 upcoming 2027-01-13 – 2027-01-26"
        ])
        // Again before the next one starts, and much later.
        try await set(bed, weeks: 1, startDay: .monday)
        bed.clock.now = day(22)
        try await set(bed, cooldown: 1, upcoming: 1)
        #expect(try await bed.outline() == [
            "1 past 2026-12-14 – 2026-12-20", "2 past 2026-12-21 – 2026-12-27", "3 past 2026-12-28 – 2027-01-03",
            "4 current 2027-01-04 – 2027-01-10", "5 upcoming 2027-01-18 – 2027-01-24"
        ])
    }

    @Test func aShorterCooldownStartsTheNextSprintTodayAtTheEarliest() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday, cooldownWeeks: 3, upcomingSprints: 1))
        bed.clock.now = day(15)

        try await set(bed, cooldown: 0)

        #expect(try await bed.outline().last == "2 upcoming 2027-01-04 – 2027-01-10")
    }

    @Test func valuesOutOfRangeAreRefused() async throws {
        let bed = try await SprintBed.weekly()
        for (weeks, cooldown, upcoming) in [(0, 0, 2), (9, 0, 2), (1, -1, 2), (1, 9, 2), (1, 0, 0), (1, 0, 16)] {
            #expect(await bed.message {
                try await set(bed, weeks: weeks, cooldown: cooldown, upcoming: upcoming)
            } != nil)
        }
    }

    @Test func sprintsRunOnOverTheEndOfTheYearAndChangesOfTheClock() async throws {
        // In Berlin the clock goes forward on 28 March 2027 and back on 31 October.
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let bed = SprintBed(Day(year: 2026, month: 12, day: 28).start(in: berlin), in: berlin)
        try await bed.run(CreateProject(name: "Organaiser", key: "ORG"))
        try await set(bed, isOn: true, weeks: 1, startDay: .monday, upcoming: 1)

        #expect(try await bed.outline().first == "1 current 2026-12-28 – 2027-01-03")
        for monday in ["2027-01-04", "2027-03-29", "2027-04-05", "2027-11-01"] {
            let start = try #require(Day(monday)).start(in: berlin)
            bed.clock.now = start.addingTimeInterval(-1)
            let before = try #require(try await bed.sprints().first { $0.sprint.phase == .current }).sprint
            bed.clock.now = start
            let after = try #require(try await bed.sprints().first { $0.sprint.phase == .current }).sprint
            #expect(after.number == before.number + 1)
            #expect(after.startDay.description == monday)
        }
    }

    @Test func everyDeviceChangesSprintsAtTheSameMomentWhateverItsTimeZone() async throws {
        let bed = try await SprintBed.weekly()
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        bed.clock.timeZone = tokyo
        // Monday in Tokyo, still Sunday in Moscow, where the sprints were set up.
        bed.clock.now = day(6, hour: 20)
        #expect(try await bed.outline().first == "1 current 2026-12-14 – 2026-12-20")

        // Giving the rhythm again takes the time zone of now for the sprints to come.
        try await set(bed, weeks: 1)
        let settings = try await bed.commands.execute(ListSprints(projectKey: "ORG"), as: .user).settings
        #expect(settings?.timeZone == "Asia/Tokyo")
        bed.clock.now = day(13, hour: 18)
        #expect(try await bed.outline()[2].hasPrefix("3 current"))
    }

    // MARK: Off and on again

    @Test func switchingOffEndsTheSprintAndOnAgainGoesOnWithTheNextNumber() async throws {
        let bed = try await SprintBed.weekly()
        bed.clock.now = day(9, hour: 12)

        try await set(bed, isOn: false)
        #expect(try await bed.outline() == ["1 past 2026-12-14 – 2026-12-20", "2 past 2026-12-21 – 2026-12-23"])
        #expect(try await bed.commands.execute(ListSprints(projectKey: "ORG"), as: .user).settings?.isOn == false)

        bed.clock.now = day(30)
        try await set(bed, isOn: true)
        #expect(try await bed.outline() == [
            "1 past 2026-12-14 – 2026-12-20", "2 past 2026-12-21 – 2026-12-23",
            "3 upcoming 2027-01-18 – 2027-01-24", "4 upcoming 2027-01-25 – 2027-01-31"
        ])
    }

    @Test func switchingOffOnTheFirstDayOfASprintUsesUpNoNumber() async throws {
        let bed = try await SprintBed.weekly()
        try await set(bed, isOn: false)
        #expect(try await bed.outline().isEmpty)
        try await set(bed, isOn: true)
        #expect(try await bed.outline().first == "1 current 2026-12-14 – 2026-12-20")
    }

    // MARK: Undo

    @Test func settingsAreUndoneWhileNoSprintHasStartedWithThem() async throws {
        let bed = try await SprintBed.weekly()
        try await set(bed, weeks: 3)
        try await bed.undo()
        #expect(try await bed.outline()[1] == "2 upcoming 2026-12-21 – 2026-12-27")

        try await set(bed, weeks: 3)
        let change = try await bed.commands.lastEntry()
        #expect(change.summary == "Changed the sprint settings of Project ORG")
        bed.clock.now = day(8)
        #expect(await bed.message { try await bed.run(UndoChange(entryID: change.id)) }
            == "This change can no longer be undone: Sprint 2 has started since.")
        #expect(try await bed.outline()[1] == "2 current 2026-12-21 – 2027-01-10")
    }

    @Test func aProjectIsNotTakenAwayFromItsSprints() async throws {
        let bed = try await SprintBed.weekly()
        let entry = try #require(try await bed.commands.execute(ListActivityLog(), as: .user).last)
        #expect(await bed.message { try await bed.run(UndoChange(entryID: entry.id)) }?.contains("has sprints") == true)
        // Deleting it for good takes them along, and creates no trace.
        let project = try await bed.run(DeleteProject(projectKey: "ORG"))
        try await bed.run(DeleteFromTrash(item: project.id))
        #expect(try await bed.store.load().allSatisfy { ![.sprintPlan, .sprintResult].contains($0.id.kind) })
    }
}
