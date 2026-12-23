import Foundation
import OrganaiserCore

/// What the mapper knows about each kind of record. The compiler asks for a new kind in every list here.
extension TrackerRecordID.Kind {
    /// The CloudKit record type and its fields.
    var schema: CloudKitRecordMapper.Schema {
        switch self {
        case .status:
            CloudKitRecordMapper.Schema(recordType: "Status", fields: [
                .string("id"), .string("name"), .int("position"), .string("category"), .string("projectID"),
                // Written by earlier versions; a Status without a category gets it from this.
                .string("role").readOnly
            ])
        case .task:
            CloudKitRecordMapper.Schema(recordType: "Task", fields: [
                .string("id"), .json("key"), .string("title"), .string("statusID"), .date("createdAt"),
                .date("doneAt"), .date("canceledAt"), .string("projectID"), .string("description"),
                .string("priority"), .string("deadline"), .string("plannedDate"), .json("aliases"), .json("checklist"),
                .json("eventLinks"), .date("deletedAt"), .bool("deletedWithProject"), .string("noteID"),
                .string("manualOrder"), .json("labelIDs"), .string("agent"), .string("parentID"),
                .string("deletedWithTask"), .string("epicID"), .string("milestoneID"), .int("estimate"),
                .string("sprintID")
            ])
        case .project:
            CloudKitRecordMapper.Schema(recordType: "Project", fields: [
                .string("id"), .string("name"), .string("key"), .date("createdAt"), .date("deletedAt"),
                .bool("closesParents"), .bool("closesSubtasks"), .bool("usesEstimates"), .string("estimateScale"),
                .bool("extendsEstimates"), .bool("allowsZeroEstimates"), .bool("countsUnestimated"),
                .bool("startsWithBranchName")
            ])
        case .note:
            CloudKitRecordMapper.Schema(recordType: "Note", fields: [
                .string("id"), .string("title"), .string("body"), .string("projectID"), .date("createdAt"),
                .date("updatedAt"), .date("deletedAt"), .bool("deletedWithProject")
            ])
        case .label:
            CloudKitRecordMapper.Schema(recordType: "Label", fields: [
                .string("id"), .string("name"), .string("color"), .string("projectID"), .date("createdAt"),
                .string("mergedInto")
            ])
        case .epic:
            CloudKitRecordMapper.Schema(recordType: "Epic", fields: [
                .string("id"), .string("name"), .string("projectID"), .string("description"), .string("priority"),
                .string("state"), .string("startDay"), .string("targetDay"), .string("manualOrder"),
                .date("createdAt")
            ])
        case .milestone:
            CloudKitRecordMapper.Schema(recordType: "Milestone", fields: [
                .string("id"), .string("name"), .string("epicID"), .string("description"), .string("day"),
                .string("manualOrder"), .date("createdAt")
            ])
        case .sprintPlan:
            CloudKitRecordMapper.Schema(recordType: "SprintPlan", fields: [
                .string("id"), .string("projectID"), .json("rhythms"), .int("upcomingSprints"), .bool("addsStarted"),
                .bool("addsCompleted")
            ])
        case .sprintResult:
            CloudKitRecordMapper.Schema(recordType: "SprintResult", fields: [
                .string("id"), .string("projectID"), .int("number"), .string("startDay"), .string("endDay"),
                .date("recordedAt"), .bool("isInPoints"), .json("tasks")
            ])
        case .comment:
            CloudKitRecordMapper.Schema(recordType: "Comment", fields: [
                .string("id"), .string("taskID"), .string("text"), .json("actor"), .date("createdAt"),
                .date("editedAt"), .string("gitHubAuthor")
            ])
        case .relation:
            CloudKitRecordMapper.Schema(recordType: "Relation", fields: [
                .string("id"), .string("kind"), .string("taskID"), .string("otherTaskID"), .string("previousStatusID")
            ])
        case .gitHubLink:
            CloudKitRecordMapper.Schema(recordType: "GitHubLink", fields: [
                .string("id"), .string("taskID"), .string("kind"), .string("itemID"), .string("repository"),
                .int("number"), .string("title"), .string("address"), .string("branch"), .string("targetBranch"),
                .string("mention"), .bool("isByCollaborator"), .string("state"), .date("updatedAt"),
                .date("draftedAt"),
                .date("openedAt"), .date("reviewRequestedAt"), .date("readyForMergeAt"), .date("mergedAt"),
                .date("closedAt"), .string("appliedState"), .date("appliedAt")
            ])
        case .gitHubLinkRemoval:
            CloudKitRecordMapper.Schema(recordType: "GitHubLinkRemoval", fields: [
                .string("id"), .string("taskID"), .date("removedAt")
            ])
        case .gitHubIssue:
            CloudKitRecordMapper.Schema(recordType: "GitHubIssue", fields: [
                .string("id"), .string("taskID"), .string("itemID"), .string("repository"), .int("number"),
                .string("address"), .string("title"), .string("descriptionDigest"), .string("state"), .json("labels"),
                .string("parent"), .bool("isParentSet"), .json("comments"), .string("statusBeforeClosing"),
                .date("updatedAt")
            ])
        case .repository:
            CloudKitRecordMapper.Schema(recordType: "ConnectedRepository", fields: [
                .string("id"), .string("projectID"), .string("repository"), .date("connectedAt"),
                .date("commitsSince"), .date("issuesSince"), .bool("includesOlderIssues"), .int("gitHubID")
            ])
        case .statusRule:
            CloudKitRecordMapper.Schema(recordType: "StatusRule", fields: [
                .string("id"), .string("projectID"), .string("event"), .string("branch"), .string("statusID"),
                .string("category")
            ])
        case .taskKeyCounter:
            CloudKitRecordMapper.Schema(recordType: "TaskKeyCounter", fields: [.string("prefix"), .int("lastNumber")])
        case .activityEntry:
            CloudKitRecordMapper.Schema(recordType: "ActivityEntry", fields: [
                .string("id"), .date("time"), .json("actor"), .string("commandName"),
                .string("arguments"), .json("changes"), .json("eventChanges"),
                .json("relatedTasks")
            ], largeValues: "content")
        case .capture:
            CloudKitRecordMapper.Schema(recordType: "Capture", fields: [
                .string("id"), .string("transcript"), .date("createdAt"), .json("status"), .json("proposals"),
                .json("rejectedCalls"), .string("noteID")
            ])
        case .connectedAgent:
            CloudKitRecordMapper.Schema(recordType: "ConnectedAgent", fields: [
                .string("id"), .string("name"), .date("connectedAt")
            ])
        case .savedView:
            CloudKitRecordMapper.Schema(recordType: "SavedView", fields: [
                .string("id"), .string("name"), .string("icon"), .bool("isPinned"), .string("position"),
                .json("settings"), .date("createdAt")
            ])
        case .taskDraft:
            CloudKitRecordMapper.Schema(recordType: "TaskDraft", fields: [
                .string("id"), .json("content"), .date("createdAt"), .date("updatedAt")
            ])
        }
    }

    /// Reads the JSON of a record of this kind.
    func decode(_ data: Data) throws -> TrackerRecord { try reading(data) }

    private var reading: (Data) throws -> TrackerRecord {
        func value<Value: Decodable>(_ data: Data) throws -> Value {
            try JSONDecoder().decode(Value.self, from: data)
        }
        return switch self {
        case .status: { .status(try value($0)) }
        case .task: { .task(try value($0)) }
        case .project: { .project(try value($0)) }
        case .note: { .note(try value($0)) }
        case .label: { .label(try value($0)) }
        case .epic: { .epic(try value($0)) }
        case .milestone: { .milestone(try value($0)) }
        case .sprintPlan: { .sprintPlan(try value($0)) }
        case .sprintResult: { .sprintResult(try value($0)) }
        case .comment: { .comment(try value($0)) }
        case .relation: { .relation(try value($0)) }
        case .gitHubLink: { .gitHubLink(try value($0)) }
        case .gitHubLinkRemoval: { .gitHubLinkRemoval(try value($0)) }
        case .gitHubIssue: { .gitHubIssue(try value($0)) }
        case .repository: { .repository(try value($0)) }
        case .statusRule: { .statusRule(try value($0)) }
        case .taskKeyCounter: { .taskKeyCounter(try value($0)) }
        case .activityEntry: { .activityEntry(try value($0)) }
        case .capture: { .capture(try value($0)) }
        case .connectedAgent: { .connectedAgent(try value($0)) }
        case .savedView: { .savedView(try value($0)) }
        case .taskDraft: { .taskDraft(try value($0)) }
        }
    }
}

extension TrackerRecord {
    /// The domain value it holds.
    var value: any Encodable {
        switch self {
        case .status(let value): value
        case .task(let value): value
        case .project(let value): value
        case .note(let value): value
        case .label(let value): value
        case .epic(let value): value
        case .milestone(let value): value
        case .sprintPlan(let value): value
        case .sprintResult(let value): value
        case .comment(let value): value
        case .relation(let value): value
        case .gitHubLink(let value): value
        case .gitHubLinkRemoval(let value): value
        case .gitHubIssue(let value): value
        case .repository(let value): value
        case .statusRule(let value): value
        case .taskKeyCounter(let value): value
        case .activityEntry(let value): value
        case .capture(let value): value
        case .connectedAgent(let value): value
        case .savedView(let value): value
        case .taskDraft(let value): value
        }
    }
}
