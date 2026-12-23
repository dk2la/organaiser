import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The mapping between Tracker records and CloudKit records. Pure: no container, no iCloud.
struct CloudKitRecordMapperTests {
    static let created = Date(timeIntervalSinceReferenceDate: 800_000_000.123_456)

    static let task = Task(
        id: UUID(), key: TaskKey(prefix: "T", number: 12), title: "Buy milk",
        statusID: Status.defaults[3].id, createdAt: created, doneAt: created.addingTimeInterval(60),
        description: "Oat milk", priority: .high, deadline: Day(year: 2026, month: 12, day: 31),
        plannedDate: Day(year: 2026, month: 12, day: 30), labelIDs: [UUID(), UUID()],
        checklist: [ChecklistItem(id: UUID(), title: "Find oat milk", isDone: true)],
        manualOrder: "SSm3kD1Q0T9wZ", agent: "Claude", epicID: UUID(), milestoneID: UUID(), estimate: 8,
        sprintID: UUID(), parentID: UUID())

    /// One fully filled record of every kind. A new kind of record must be added here.
    static let samples: [TrackerRecord] = [
        .status(Status(id: UUID(), name: "Review", position: 3, category: .started, projectID: UUID())),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 8), title: "Dropped", statusID: Status.defaults[4].id,
            createdAt: created, canceledAt: created.addingTimeInterval(60))),
        .task(task),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "ORG", number: 41), title: "Ship", statusID: Status.defaults[1].id,
            createdAt: created, projectID: UUID())),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 7), title: "From a Note", statusID: Status.defaults[0].id,
            createdAt: created, noteID: UUID())),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "OLD", number: 2), title: "In Trash", statusID: Status.defaults[0].id,
            createdAt: created, projectID: UUID(), deletedAt: created.addingTimeInterval(120),
            deletedWithProject: true)),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 9), title: "In Trash with its parent",
            statusID: Status.defaults[0].id, createdAt: created, deletedAt: created.addingTimeInterval(120),
            parentID: UUID(), deletedWithTask: UUID())),
        .task(Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 3), title: "Write the report",
            statusID: Status.defaults[0].id, createdAt: created,
            eventLinks: [EventLink(
                externalID: "8C1E-EXT", eventID: "local-1", title: "Write the report", start: created,
                end: created.addingTimeInterval(3600))])),
        .project(Project(
            id: UUID(), name: "Organaiser", key: "ORG", createdAt: created, closesParents: true, closesSubtasks: true,
            usesEstimates: true, estimateScale: .tShirt, extendsEstimates: true, allowsZeroEstimates: true,
            countsUnestimated: false, startsWithBranchName: true)),
        .project(Project(
            id: UUID(), name: "Old", key: "OLD", createdAt: created, deletedAt: created.addingTimeInterval(120))),
        .note(Note(
            id: UUID(), title: "Old plan", projectID: UUID(), createdAt: created,
            deletedAt: created.addingTimeInterval(120), deletedWithProject: false)),
        .note(Note(
            id: UUID(), title: "Roadmap", body: "# Q1\n- **Ship**", projectID: UUID(), createdAt: created,
            updatedAt: created.addingTimeInterval(60))),
        .note(Note(id: UUID(), title: "Loose idea", createdAt: created)),
        .label(TaskLabel(id: UUID(), name: "Idea", color: .gray, createdAt: created)),
        .label(TaskLabel(
            id: UUID(), name: "Bug", color: .red, projectID: UUID(), createdAt: created, mergedInto: UUID())),
        .epic(Epic(
            id: UUID(), name: "Launch", projectID: UUID(), description: "Ship **it**", priority: .urgent,
            state: .inProgress, startDay: Day(year: 2026, month: 12, day: 14),
            targetDay: Day(year: 2027, month: 1, day: 31), manualOrder: "SSm3kD1Q9wZa", createdAt: created)),
        .epic(Epic(id: UUID(), name: "Polish", projectID: UUID(), manualOrder: "SSm3kD1Rab12", createdAt: created)),
        .milestone(Milestone(
            id: UUID(), name: "Beta", epicID: UUID(), description: "For friends",
            day: Day(year: 2027, month: 1, day: 15), manualOrder: "SSm3kD1Q9wZa", createdAt: created)),
        .milestone(Milestone(
            id: UUID(), name: "Final", epicID: UUID(), manualOrder: "SSm3kD1Rab12", createdAt: created)),
        .sprintPlan(SprintPlan(
            projectID: UUID(), rhythms: [
                SprintRhythm(
                    firstNumber: 1, lastNumber: 3, firstDay: Day(year: 2026, month: 12, day: 14), weeks: 2,
                    cooldownWeeks: 1, timeZone: "Europe/Moscow", stoppedAt: created),
                SprintRhythm(
                    firstNumber: 4, firstDay: Day(year: 2027, month: 3, day: 1), weeks: 1, cooldownWeeks: 0,
                    timeZone: "Asia/Tokyo")
            ],
            upcomingSprints: 5, addsStarted: true, addsCompleted: true)),
        .sprintPlan(SprintPlan(projectID: UUID(), rhythms: [])),
        .sprintResult(SprintResult(
            number: 3, projectID: UUID(), startDay: Day(year: 2026, month: 12, day: 14),
            endDay: Day(year: 2026, month: 12, day: 27), recordedAt: created, isInPoints: true,
            tasks: [
                SprintTask(id: UUID(), amount: 5, outcome: .completed),
                SprintTask(id: UUID(), amount: 3, outcome: .rolledOver, wasStarted: true)
            ])),
        .comment(Comment(
            id: UUID(), taskID: UUID(), text: "**Done**\n- twice", actor: .agent(name: "Claude"), createdAt: created,
            editedAt: created.addingTimeInterval(60))),
        .comment(Comment(id: UUID(), taskID: UUID(), text: "Thanks", actor: .user, createdAt: created)),
        .relation(Relation(.duplicate, from: UUID(), to: UUID(), previousStatusID: UUID())),
        .relation(Relation(.blocks, from: UUID(), to: UUID())),
        .gitHubLink(gitHubLink),
        .gitHubLinkRemoval(GitHubLinkRemoval(id: UUID(), taskID: UUID(), removedAt: created)),
        .repository(ConnectedRepository(
            GitHubRepository(owner: "dk2la", name: "organaiser"), to: UUID(), at: created)),
        .repository(repository),
        .gitHubIssue(gitHubIssue),
        .comment(Comment(
            id: UUID(), taskID: UUID(), text: "Me too", actor: .automatic(rule: .gitHub), createdAt: created,
            editedAt: created, gitHubAuthor: "octocat")),
        .statusRule(statusRule),
        .taskKeyCounter(TaskKeyCounter(prefix: "ORG", lastNumber: 41)),
        .connectedAgent(ConnectedAgent(id: UUID(), name: "Claude", connectedAt: created)),
        .savedView(SavedView(
            id: UUID(), name: "Hot", icon: .flame, isPinned: true,
            settings: ViewSettings(
                query: ViewQuery(
                    filter: TaskFilter(conditions: [TaskCondition(.priority, .isOneOf, ["urgent"])]),
                    grouping: .project),
                layout: .board),
            position: "SSm3kD1Q0T9wZ", createdAt: created)),
        .savedView(SavedView(id: UUID(), name: "All", settings: ViewSettings(), position: "V", createdAt: created)),
        .taskDraft(draft(#"""
            {"agent":"Claude","description":"Q1","labels":["Bug"],"plannedDate":"2026-07-08","priority":"high",\#
            "projectKey":"7E0C4B0E-6C5B-4B0C-9A57-0B6B0E7A3D11","title":"Report"}
            """#)),
        .taskDraft(draft(#"{"title":""}"#)),
        .activityEntry(ActivityEntry(
            id: UUID(), time: created, actor: .agent(name: "Claude"), commandName: "create_task",
            arguments: #"{"title":"Buy milk"}"#,
            changes: [RecordChange(before: nil, after: .task(task))],
            relatedTasks: [RelatedTask(id: UUID(), key: TaskKey(prefix: "ORG", number: 41))])),
        .activityEntry(ActivityEntry(
            id: UUID(), time: created, actor: .automatic(rule: .gitHub), commandName: "move_task", arguments: "{}",
            changes: [])),
        .activityEntry(ActivityEntry(
            id: UUID(), time: created, actor: .user, commandName: "move_event",
            arguments: #"{"start":"2026-12-15T07:00:00Z"}"#, changes: [],
            eventChanges: [EventChange(
                before: Event(ref: EventRef(eventID: "run", occurrenceDate: created), calendarID: "home",
                              title: "Run", start: created, end: created.addingTimeInterval(3600), isRecurring: true),
                after: Event(ref: EventRef(eventID: "run", occurrenceDate: created), calendarID: "home",
                             title: "Run", start: created.addingTimeInterval(7200),
                             end: created.addingTimeInterval(10800), notes: "Park", isRecurring: true,
                             url: URL(string: "organaiser://task/\(UUID().uuidString)"), externalID: "run-ext"),
                span: .thisOccurrence
            )])),
        .capture(Capture(
            id: UUID(), transcript: "Buy milk, call mum", createdAt: created, status: .failed(reason: "Offline"),
            proposals: [
                Proposal(
                    id: UUID(), command: .createTask(CreateTask(title: "Buy milk", deadline: Day("2026-12-18"))),
                    state: .editedAndConfirmed, createdItem: .task(id: UUID(), key: TaskKey(prefix: "T", number: 4)),
                    proposedCommand: .createTask(CreateTask(title: "By milk"))),
                Proposal(id: UUID(), command: .createNote(CreateNote(title: "Call mum")))
            ],
            rejectedCalls: [RejectedToolCall(name: "delete_task", arguments: "{}", reason: "Not allowed")],
            noteID: UUID())),
        .capture(Capture(id: UUID(), transcript: "", createdAt: created, status: .queued))
    ]

    /// Every field is set.
    static let statusRule: StatusRule = {
        let json = """
            {"id":"\(UUID())","projectID":"\(UUID())","event":"merged","branch":"release/*","statusID":"\(UUID())",
            "category":"completed"}
            """
        // The JSON is complete.
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(StatusRule.self, from: Data(json.utf8))
    }()

    /// Every field is set.
    static let gitHubLink: GitHubLink = {
        let json = """
            {"id":"\(UUID())","taskID":"\(UUID())","kind":"pullRequest","itemID":"1012",
            "repository":"dk2la/organaiser","number":12,"title":"Login",
            "address":"https://github.com/dk2la/organaiser/pull/12","branch":"org-1","targetBranch":"develop",
            "mention":"closing","isByCollaborator":true,"state":"merged","updatedAt":7,"draftedAt":1,"openedAt":2,
            "reviewRequestedAt":3,"readyForMergeAt":4,"mergedAt":5,"closedAt":6,"appliedState":"open","appliedAt":8}
            """
        // The JSON is complete.
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(GitHubLink.self, from: Data(json.utf8))
    }()

    @Test func aGitHubLinkIsAReadableCloudKitRecordThatKeepsWhatALaterVersionStored() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .gitHubLink(Self.gitHubLink))
        #expect(ckRecord.allKeys().count == 22)
        #expect(ckRecord["address"] as? String == "https://github.com/dk2la/organaiser/pull/12")
        for (field, value) in ["kind": "commit", "state": "queued", "mention": "blocking", "appliedState": "queued"] {
            ckRecord[field] = value
        }

        let read = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        try CloudKitRecordMapper.write(read, into: ckRecord)

        #expect(ckRecord["kind"] as? String == "commit")
        #expect(ckRecord["state"] as? String == "queued")
        #expect(ckRecord["mention"] as? String == "blocking")
        #expect(ckRecord["appliedState"] as? String == "queued")
    }

    @Test func everyKindOfRecordSurvivesTheRoundTrip() throws {
        for record in Self.samples {
            let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: record)

            #expect(try CloudKitRecordMapper.trackerRecord(from: ckRecord) == record)
        }
    }

    @Test func aTaskIsAReadableCloudKitRecordInTheTrackerZone() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .task(Self.task))

        #expect(ckRecord.recordType == "Task")
        #expect(ckRecord.recordID.zoneID.zoneName == "Tracker")
        #expect(ckRecord["title"] as? String == "Buy milk")
        #expect(ckRecord["statusID"] as? String == Status.defaults[3].id.uuidString)
        #expect(ckRecord["createdAt"] as? Date == Self.created)
        #expect(ckRecord["doneAt"] as? Date == Self.created.addingTimeInterval(60))
        #expect(ckRecord["description"] as? String == "Oat milk")
        #expect(ckRecord["priority"] as? String == "high")
        #expect(ckRecord["deadline"] as? String == "2026-12-31")
        #expect(ckRecord["plannedDate"] as? String == "2026-12-30")
        #expect((ckRecord["checklist"] as? String)?.contains(#""title":"Find oat milk""#) == true)
    }

    @Test func aLabelIsAReadableCloudKitRecord() throws {
        let bug = TaskLabel(id: UUID(), name: "Bug", color: .red, createdAt: Self.created)

        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .label(bug))

        #expect(ckRecord.recordType == "Label")
        #expect(ckRecord["name"] as? String == "Bug")
        #expect(ckRecord["color"] as? String == "red")
    }

    @Test func recordIDsMapBothWays() {
        for record in Self.samples {
            let ckID = CloudKitRecordMapper.recordID(for: record.id)

            #expect(CloudKitRecordMapper.trackerRecordID(for: ckID) == record.id)
        }
        #expect(CloudKitRecordMapper.trackerRecordID(for: CKRecord.ID(recordName: "garbage")) == nil)
    }

    @Test func fieldsFromANewerVersionOfTheAppAreKept() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .task(Self.task))
        ckRecord["fieldFromTheFuture"] = "keep me"
        var renamed = Self.task
        renamed.title = "Buy oat milk"

        try CloudKitRecordMapper.write(.task(renamed), into: ckRecord)

        #expect(ckRecord["title"] as? String == "Buy oat milk")
        #expect(ckRecord["fieldFromTheFuture"] as? String == "keep me")
    }

    @Test func aLabelColorOfANewerVersionStaysOnTheServer() throws {
        let label = TaskLabel(id: UUID(), name: "Bug", color: .red, createdAt: Self.created)
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .label(label))
        ckRecord["color"] = "ultraviolet"

        let read = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        try CloudKitRecordMapper.write(read, into: ckRecord)

        #expect(ckRecord["color"] as? String == "ultraviolet")
    }

    @Test func whatANewerVersionStoredInASavedViewStaysOnTheServer() throws {
        let view = SavedView(id: UUID(), name: "Hot", settings: ViewSettings(), position: "V", createdAt: Self.created)
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .savedView(view))
        let settings = #"{"density":2,"layout":"timeline","query":{"grouping":"mood","snoozed":true}}"#
        ckRecord["settings"] = settings
        ckRecord["icon"] = "hologram"

        let read = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        try CloudKitRecordMapper.write(read, into: ckRecord)

        #expect(ckRecord["settings"] as? String == settings)
        #expect(ckRecord["icon"] as? String == "hologram")
    }

    @Test func whatANewerVersionStoredInADraftStaysOnTheServer() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .taskDraft(Self.draft(#"{"title":""}"#)))
        let content = #"{"estimate":{"hours":3},"priority":"cosmic","title":"Report"}"#
        ckRecord["content"] = content

        let read = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        try CloudKitRecordMapper.write(read, into: ckRecord)

        #expect(ckRecord["content"] as? String == content)
    }

    private static func draft(_ content: String) -> TaskDraft {
        // swiftlint:disable:next force_try
        let content = try! JSONDecoder().decode(TaskDraftContent.self, from: Data(content.utf8))
        return TaskDraft(id: UUID(), content: content, createdAt: created, updatedAt: created)
    }
}

/// The Status `role` of earlier versions: read to find the category, never written.
extension CloudKitRecordMapperTests {
    @Test(arguments: [
        (String?.some("backlog"), StatusCategory.backlog), ("done", .completed), (nil, .started)
    ])
    func aStatusWithoutACategoryGetsItFromItsRole(role: String?, category: StatusCategory) throws {
        let ckRecord = oldStatusRecord(role: role)

        let status = try #require(try CloudKitRecordMapper.trackerRecord(from: ckRecord).statusValue)

        #expect(status.category == category)
    }

    @Test func savingAStatusLeavesTheOldRoleOnTheServerAsItWas() throws {
        let ckRecord = oldStatusRecord(role: "done")
        var status = try #require(try CloudKitRecordMapper.trackerRecord(from: ckRecord).statusValue)
        status.name = "Shipped"
        status.category = .started

        try CloudKitRecordMapper.write(.status(status), into: ckRecord)

        #expect(ckRecord["role"] as? String == "done")
        #expect(ckRecord["category"] as? String == "started")
        // The category wins over the role from now on.
        #expect(try CloudKitRecordMapper.trackerRecord(from: ckRecord) == .status(status))
    }

    @Test func aSaveOnTopOfTheLastKnownServerRecordDoesNotTouchTheRole() throws {
        // The adapter sends a record made from the system fields only, so it does not hold the old role.
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .status(Status.defaults[3]))

        #expect(!ckRecord.changedKeys().contains("role"))
        #expect(ckRecord.changedKeys().contains("category"))
    }

    private func oldStatusRecord(role: String?) -> CKRecord {
        let id = UUID()
        let recordID = CKRecord.ID(recordName: "status.\(id.uuidString)", zoneID: CloudKitRecordMapper.zoneID)
        let ckRecord = CKRecord(recordType: "Status", recordID: recordID)
        ckRecord["id"] = id.uuidString
        ckRecord["name"] = "Old"
        ckRecord["position"] = 3
        ckRecord["role"] = role
        return ckRecord
    }
}

private extension TrackerRecord {
    var statusValue: Status? { if case .status(let status) = self { status } else { nil } }
}

extension CloudKitRecordMapperTests {
    @Test func aClearedOptionalFieldIsRemovedFromTheRecord() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .task(Self.task))
        var reopened = Self.task
        reopened.doneAt = nil

        try CloudKitRecordMapper.write(.task(reopened), into: ckRecord)

        #expect(ckRecord["doneAt"] == nil)
        #expect(try CloudKitRecordMapper.trackerRecord(from: ckRecord) == .task(reopened))
    }

    @Test func trashFieldsAreReadableCloudKitFields() throws {
        let deletedAt = Self.created.addingTimeInterval(120)
        let task = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Gone", statusID: Status.defaults[0].id,
            createdAt: Self.created, deletedAt: deletedAt, deletedWithProject: true)

        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .task(task))

        #expect(ckRecord["deletedAt"] as? Date == deletedAt)
        #expect(ckRecord["deletedWithProject"] as? Int64 == 1)
    }
}
