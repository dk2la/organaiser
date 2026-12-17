import Foundation

/// One Capture: the user's transcript and the Proposals made from it.
/// It also records which items its confirmed Proposals created.
public struct Capture: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var transcript: String
    public var createdAt: Date
    public var status: CaptureStatus
    /// The Proposals the LLM made from the transcript, in the order it made them.
    public var proposals: [Proposal]

    public init(
        id: UUID,
        transcript: String,
        createdAt: Date,
        status: CaptureStatus = .transcribed,
        proposals: [Proposal] = []
    ) {
        self.id = id
        self.transcript = transcript
        self.createdAt = createdAt
        self.status = status
        self.proposals = proposals
    }

    /// The items created from this Capture, in the order their Proposals were made.
    public var createdItems: [CreatedItem] {
        proposals.compactMap(\.createdItem)
    }

    /// The Proposal with this id.
    public func proposal(_ id: Proposal.ID) -> Proposal? {
        proposals.first { $0.id == id }
    }
}

/// Where a Capture is in the pipeline: queued (offline) -> transcribed -> processed.
/// A failed step keeps everything needed to retry it.
public enum CaptureStatus: Hashable, Codable, Sendable {
    /// Recorded without a network: the audio waits on the device to be transcribed.
    case queued
    /// Transcribing the queued audio failed; the audio is kept and the Capture can be retried.
    case transcriptionFailed(reason: String)
    /// The transcript is there; Proposals have not been made yet.
    case transcribed
    /// The LLM made the Proposals (possibly none).
    case processed
    /// Making Proposals failed; the reason is user-facing English. The Capture can be retried.
    case failed(reason: String)

    /// The user-facing reason of a failed step; nil when nothing failed.
    public var failureReason: String? {
        switch self {
        case .transcriptionFailed(let reason), .failed(let reason): reason
        case .queued, .transcribed, .processed: nil
        }
    }

    /// True while the audio still has to be transcribed.
    public var needsTranscription: Bool {
        switch self {
        case .queued, .transcriptionFailed: true
        case .transcribed, .processed, .failed: false
        }
    }
}

/// A single change suggested from a Capture, shown as a card the user confirms or discards.
public struct Proposal: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// What confirming the Proposal runs on the command layer.
    public var command: ProposedCommand
    public var state: ProposalState
    /// What confirming created; nil until the Proposal is confirmed.
    public var createdItem: CreatedItem?

    public init(id: UUID, command: ProposedCommand, state: ProposalState = .pending, createdItem: CreatedItem? = nil) {
        self.id = id
        self.command = command
        self.state = state
        self.createdItem = createdItem
    }

    /// The type shown on the card, e.g. "Task".
    public var typeName: String { command.typeName }
    /// The main text shown on the card.
    public var title: String { command.title }
}

/// Where a Proposal is in the user's review. (#29 adds edited-and-confirmed.)
public enum ProposalState: String, Hashable, Codable, Sendable {
    case pending
    case confirmed
    case discarded
}

/// The command a Proposal holds. Capture may only propose create commands; #28 adds the
/// other types (Event, Note, Deadline, Planned date, Project with starter Tasks).
public enum ProposedCommand: Hashable, Codable, Sendable {
    case createTask(CreateTask)

    /// The type shown on the card.
    public var typeName: String {
        switch self {
        case .createTask: "Task"
        }
    }

    /// The main text shown on the card.
    public var title: String {
        switch self {
        case .createTask(let command): command.title
        }
    }
}

/// An item a confirmed Proposal created.
public enum CreatedItem: Hashable, Codable, Sendable {
    case task(id: Task.ID, key: TaskKey)

    /// The id of the created item (a Task's id, ...).
    public var itemID: UUID {
        switch self {
        case .task(let id, _): id
        }
    }

    /// How the item is named on the card, e.g. "Task T-3".
    public var label: String {
        switch self {
        case .task(_, let key): "Task \(key)"
        }
    }
}
