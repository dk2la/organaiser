#if DEBUG
import Foundation
import OrganaiserCore

/// Starts the app on made-up data in memory instead of the user's: for looking at screens and taking pictures.
/// Debug builds only. Nothing of the user's is opened, and nothing is kept after quitting.
///
/// Launch arguments, on the Mac and the iPhone:
/// - `--demo`: the made-up data of `DemoData`. Needed for all the others.
/// - `--demo-empty`: no data at all.
/// - `--demo-data=prototype`: the sample data of the redesign prototype (`DemoPrototype`) instead.
/// - `--demo-more=<number>`: as many more Tasks in the Project ORG, to try long lists.
/// - `--demo-area=<calendar|tracker|notes|capture|activityLog|trash>`: the Area to start in.
/// - `--demo-note=<title|new>`: the Note to open in Notes, or a new one.
/// - `--demo-filter=<none|Project key>`: which Notes are listed.
/// - `--demo-nokey`: there is no API key for the LLM. Without this `DemoCaptureLLM` answers.
/// - `--demo-calendar=<week|month|none>`: how the Calendar shows Events, or without access to the calendars.
///
/// On the Mac also:
/// - `--demo-view=<today|all|none|Project key|name of a Saved view>` and `--demo-layout=<list|board>`: the view of
///   the Tracker.
/// - `--demo-task=<Task key>`: the Task to open.
/// - `--demo-window=<width>x<height>` and `--demo-appearance=<light|dark>`.
/// - `--demo-shot=<file.png>` and `--demo-keys=<keys>`: a picture of the window (see `Demo.takePicture`).
///
/// `open -n Organaiser.app --args --demo --demo-view=ORG --demo-layout=board`
struct Demo {
    private let arguments: [String]

    /// nil when the app was started normally.
    static let current = Demo(arguments: ProcessInfo.processInfo.arguments)

    private init?(arguments: [String]) {
        guard arguments.contains("--demo") else { return nil }
        self.arguments = arguments
    }

    /// The value of `--demo-<name>=`. It is part of the same argument, because AppKit takes a word of its own for a
    /// file to open and then shows no window.
    func value(_ name: String) -> String? {
        let start = "--demo-\(name)="
        return arguments.first { $0.hasPrefix(start) }.map { String($0.dropFirst(start.count)) }
    }

    var area: Area? { value("area").flatMap(Area.init(rawValue:)) }

    @MainActor
    func openNote(in notes: NoteListModel) {
        if let key = value("filter") {
            notes.filter = notes.projects.first { $0.key == key }.map { .project(id: $0.id) } ?? .withoutProject
        }
        guard let title = value("note") else { return }
        if title == "new" { notes.startNote() } else {
            notes.shownNotes.first { $0.title == title }.map { notes.open($0.id) }
        }
    }

    /// Reads made-up pull requests, and only when the user asks.
    private var gitHub: GitHubReader? {
        #if os(macOS)
        GitHubReader(
            client: DemoData.gitHub, tokens: InMemoryGitHubTokenStore(GitHubToken("github_pat_made_up_demo")))
        #else
        nil
        #endif
    }

    var adapters: AppAdapters {
        let isPrototype = value("data") == "prototype"
        let calendar = InMemoryCalendarStore(
            calendars: DemoData.calendars, defaultCalendarID: "work", events: DemoData.events())
        let isEmpty = arguments.contains("--demo-empty")
        let more = value("more").flatMap(Int.init) ?? 0
        return AppAdapters(
            trackerStore: isEmpty
                ? InMemoryTrackerStore() : DemoTrackerStore {
                    isPrototype
                        ? try await DemoPrototype.records(calendar: calendar)
                        : try await DemoData.records(calendar: calendar, moreTasks: more)
                },
            calendarStore: value("calendar") == "none"
                ? InMemoryCalendarStore(authorization: .notDetermined) : calendar,
            ownChanges: InMemoryOwnChangeStore(),
            secrets: InMemorySecretStore(),
            captureLLM: arguments.contains("--demo-nokey")
                ? OpenRouterCaptureLLM(secrets: InMemorySecretStore()) : DemoCaptureLLM(),
            capturePreferences: InMemoryCapturePreferencesStore(),
            captureAudio: InMemoryCaptureAudioStore(),
            voice: (FakeAudioRecorder(), DemoTranscriber()),
            notifications: InMemoryNotificationScheduler(),
            notificationTime: InMemoryNotificationTimeStore(isEnabled: false),
            unfinishedTask: InMemoryUnfinishedTaskStore(),
            unfinishedText: InMemoryUnfinishedTextStore(),
            commentDrafts: InMemoryCommentDraftStore(),
            unsavedViews: InMemoryUnsavedViewStore(),
            gitHub: gitHub)
    }
}

/// Hears the same words every time, one after another, however quiet it is.
private struct DemoTranscriber: SpeechTranscriber {
    private static let words = "Call with Anna tomorrow at 15:00, buy coffee, think about how Notes look on the iPhone"
        .split(separator: " ").map(String.init)

    func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error> {
        AsyncThrowingStream { continuation in
            let speaking = _Concurrency.Task {
                for count in Self.words.indices {
                    try await _Concurrency.Task.sleep(for: .milliseconds(170))
                    continuation.yield(.partial(Self.words[...count].joined(separator: " ")))
                }
            }
            _Concurrency.Task {
                do { for try await _ in audio {} } catch {}  // Until the user ends it.
                speaking.cancel()
                continuation.finish()
            }
        }
    }
}

/// A store in memory that makes up its data when it is first read.
private actor DemoTrackerStore: TrackerStore {
    private let filled: _Concurrency.Task<InMemoryTrackerStore, any Error>

    init(records: @escaping @Sendable () async throws -> [TrackerRecord]) {
        filled = _Concurrency.Task { InMemoryTrackerStore(records: try await records()) }
    }

    func load() async throws -> [TrackerRecord] { try await filled.value.load() }

    func apply(_ changes: [TrackerChange]) async throws { try await filled.value.apply(changes) }

    /// Nothing arrives from elsewhere.
    func remoteChanges() async -> AsyncStream<RemoteChanges> { AsyncStream { _ in } }
}
#endif
