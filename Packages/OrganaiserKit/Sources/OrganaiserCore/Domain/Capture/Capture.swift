import Foundation

/// One Capture: the user's transcript and the Proposals made from it.
/// It also records which items its confirmed Proposals created.
///
/// Finding Tasks and Events in a Note uses the same record and Proposal flow: then `noteID` names the Note
/// (the source of the Proposals) and `transcript` holds the Note's text as it was sent.
///
/// A dictated Note has one too, with the id of the Note (`isDictation`): then `transcript` holds what was said, word
/// for word, also when the Note reads differently. Captures from before that, and those an Agent makes, name no Note:
/// theirs has their id (see `TrackerState+CaptureNotes`).
public struct Capture: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var transcript: String
    public var createdAt: Date
    public var status: CaptureStatus
    /// The Proposals the LLM made from the transcript, in the order it made them.
    public var proposals: [Proposal]
    /// The tool calls of the LLM that Capture refused (not an allowed create command, unreadable,
    /// or against a guard rail), so the user can see what was left out.
    public var rejectedCalls: [RejectedToolCall]
    /// The Note the Proposals were generated from, or that was dictated; nil for a Capture of the user's words that
    /// names none.
    public var noteID: Note.ID?

    public init(
        id: UUID,
        transcript: String,
        createdAt: Date,
        status: CaptureStatus = .transcribed,
        proposals: [Proposal] = [],
        rejectedCalls: [RejectedToolCall] = [],
        noteID: Note.ID? = nil
    ) {
        self.id = id
        self.transcript = transcript
        self.createdAt = createdAt
        self.status = status
        self.proposals = proposals
        self.rejectedCalls = rejectedCalls
        self.noteID = noteID
    }

    /// Captures saved before `rejectedCalls` or `noteID` existed have none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        transcript = try container.decode(String.self, forKey: .transcript)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        status = try container.decode(CaptureStatus.self, forKey: .status)
        proposals = try container.decode([Proposal].self, forKey: .proposals)
        rejectedCalls = try container.decodeIfPresent([RejectedToolCall].self, forKey: .rejectedCalls) ?? []
        noteID = try container.decodeIfPresent(Note.ID.self, forKey: .noteID)
    }

    /// The items created from this Capture, in the order their Proposals were made.
    public var createdItems: [CreatedItem] {
        proposals.compactMap(\.createdItem)
    }

    /// Whether these are the words its Note was made of, and not what was found in one.
    public var isDictation: Bool { noteID == nil || noteID == id }

    /// Whether a dictation that waits for AI was left alone, as when the app quit: at work it would be done by now.
    func isLeft(at now: Date) -> Bool { now.timeIntervalSince(createdAt) > 120 }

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
    /// The command as the LLM proposed it, kept once the user edits the Proposal; nil while unedited.
    public var proposedCommand: ProposedCommand?

    public init(
        id: UUID,
        command: ProposedCommand,
        state: ProposalState = .pending,
        createdItem: CreatedItem? = nil,
        proposedCommand: ProposedCommand? = nil
    ) {
        self.id = id
        self.command = command
        self.state = state
        self.createdItem = createdItem
        self.proposedCommand = proposedCommand
    }

    /// True when the user changed the Proposal (its fields or its type) from what the LLM proposed.
    public var isEdited: Bool {
        proposedCommand.map { $0 != command } ?? false
    }

    /// The type shown on the card, e.g. "Task".
    public var typeName: String { command.typeName }
    /// The main text shown on the card.
    public var title: String { command.title }
}

/// Where a Proposal is in the user's review.
public enum ProposalState: String, Hashable, Codable, Sendable {
    case pending
    /// Applied as the LLM proposed it.
    case confirmed
    /// Applied after the user edited it or changed its type.
    case editedAndConfirmed
    case discarded

    /// How the state reads in a sentence, e.g. "edited and confirmed".
    public var readableName: String {
        switch self {
        case .pending: "pending"
        case .confirmed: "confirmed"
        case .editedAndConfirmed: "edited and confirmed"
        case .discarded: "discarded"
        }
    }
}

/// The command a Proposal holds. Capture only creates (spec #3, Out of Scope): Tasks (with their
/// Deadline and Planned date), Events, Notes, and a Project with starter Tasks when the user explicitly
/// asks for a new project. It never changes existing items.
public enum ProposedCommand: Hashable, Codable, Sendable {
    case createTask(CreateTask)
    /// An Event; without a calendar it goes into the user's default calendar for new Events.
    case createEvent(CreateEvent)
    case createNote(CreateNote)
    /// A new Project with its starter Tasks; only when the transcript explicitly asks for one.
    case createProject(CreateProject)

    /// The type shown on the card.
    public var typeName: String { type.name }

    /// The main text shown on the card.
    public var title: String { held.proposalTitle }

    /// The Proposal's type.
    public var type: ProposalType { Swift.type(of: held).proposalType }

    /// The create command the Proposal holds.
    var held: any ProposableCommand {
        switch self {
        case .createTask(let command): command
        case .createEvent(let command): command
        case .createNote(let command): command
        case .createProject(let command): command
        }
    }

    /// Runs the held command in `context` and returns what it created.
    func apply(in context: inout CommandContext) async throws(CommandError) -> CreatedItem {
        try await Self.run(held, in: &context)
    }

    private static func run<C: ProposableCommand>(
        _ command: C, in context: inout CommandContext
    ) async throws(CommandError) -> CreatedItem {
        command.createdItem(from: try await command.execute(in: &context))
    }
}

/// A create command a Proposal can hold: its type, the text shown on its card and the item it creates.
protocol ProposableCommand: Command {
    static var proposalType: ProposalType { get }
    /// The main text shown on the card.
    var proposalTitle: String { get }
    /// The item `output` (what the command returned) is.
    func createdItem(from output: Output) -> CreatedItem
}

extension CreateTask: ProposableCommand {
    static var proposalType: ProposalType { .task }
    var proposalTitle: String { title }
    func createdItem(from output: Task) -> CreatedItem { .task(id: output.id, key: output.key) }
}

extension CreateEvent: ProposableCommand {
    static var proposalType: ProposalType { .event }
    var proposalTitle: String { title }
    func createdItem(from output: Event) -> CreatedItem { .event(ref: output.ref, title: output.title) }
}

extension CreateNote: ProposableCommand {
    static var proposalType: ProposalType { .note }
    var proposalTitle: String { title }
    func createdItem(from output: Note) -> CreatedItem { .note(id: output.id, title: output.title) }
}

extension CreateProject: ProposableCommand {
    static var proposalType: ProposalType { .project }
    var proposalTitle: String { name }
    func createdItem(from output: Project) -> CreatedItem { .project(id: output.id, key: output.key) }
}

/// An item a confirmed Proposal created.
public enum CreatedItem: Hashable, Codable, Sendable {
    case task(id: Task.ID, key: TaskKey)
    case event(ref: EventRef, title: String)
    case note(id: Note.ID, title: String)
    /// The Project; its starter Tasks are in it.
    case project(id: Project.ID, key: String)

    /// The id of the Tracker record the item is (or belongs to), so the item can lead back to its
    /// Capture; nil for an Event, which lives in the system calendar.
    public var itemID: UUID? {
        switch self {
        case .task(let id, _): id
        case .note(let id, _): id
        case .project(let id, _): id
        case .event: nil
        }
    }

    /// How the item is named, e.g. "Task T-3".
    public var label: String {
        switch self {
        case .task(_, let key): "Task \(key)"
        case .event(_, let title): "Event “\(title)”"
        case .note(_, let title): "Note “\(title)”"
        case .project(_, let key): "Project \(key)"
        }
    }
}

/// A tool call of the LLM that Capture refused, with the reason (user-facing English).
public struct RejectedToolCall: Hashable, Codable, Sendable {
    /// The tool the LLM called.
    public var name: String
    /// Its arguments as the LLM sent them (JSON text).
    public var arguments: String
    public var reason: String

    public init(name: String, arguments: String, reason: String) {
        self.name = name
        self.arguments = arguments
        self.reason = reason
    }
}
