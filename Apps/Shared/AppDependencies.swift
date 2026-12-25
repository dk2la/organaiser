import Foundation
import OrganaiserCloudKit
import OrganaiserCore

/// The composition root shared by both apps: picks the adapters behind the command layer.
enum AppDependencies {
    /// The iCloud container holding the Tracker data (not a secret).
    static let cloudKitContainer = "iCloud.com.dk2la.organaiser"

    /// Whether Tracker data syncs through CloudKit. Only signed builds carry the iCloud
    /// entitlement CloudKit needs (CLOUDKIT_SYNC, see Config/Base.xcconfig); unsigned builds
    /// from run.sh and CI keep the data in a local file.
    static var syncsWithICloud: Bool {
        #if CLOUDKIT_SYNC
        true
        #else
        false
        #endif
    }

    /// The CloudKit environment this build syncs with: builds run from Xcode are Debug and use Development,
    /// released builds use Production (docs/releasing.md).
    static var cloudKitEnvironment: CloudKitEnvironment {
        #if DEBUG
        .development
        #else
        .production
        #endif
    }

    private static let adapters = AppAdapters.current

    /// The user's calendars through EventKit. One per app: the command layer reads Events through it,
    /// and the Calendar screen uses it to ask for access and to hear about changes.
    static let calendarStore = adapters.calendarStore

    /// The command layer the app runs on, with the Capture pipeline its Capture commands use: the user's
    /// OpenRouter key from the Keychain, the chosen model from the device's preferences, the chosen STT
    /// provider for queued audio, and queued audio kept in files on this device (Captures themselves are
    /// Tracker data and sync).
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(
            store: adapters.trackerStore, calendar: adapters.calendarStore, clock: SystemWallClock(),
            capture: capturePipeline, gitHub: adapters.gitHub, ownChanges: adapters.ownChanges)
    }

    private static let capturePipeline = CapturePipeline(
        llm: adapters.captureLLM,
        preferences: adapters.capturePreferences,
        transcriber: makeSpeechTranscriber(),
        audio: adapters.captureAudio)

    /// The Capture screens' service over this app's command layer.
    static func makeCaptureService(commands: CommandLayer) -> CaptureService {
        CaptureService(commands: commands)
    }

    /// Transcribes queued Captures each time the network returns. Call once at launch.
    static func startCaptureQueue(commands: CommandLayer) {
        let processor = CaptureQueueProcessor(
            service: makeCaptureService(commands: commands), network: NWPathNetworkMonitor())
        _Concurrency.Task { await processor.run() }
    }

    /// Transcribes queued Captures now, e.g. when the app becomes active.
    static func processCaptureQueue(commands: CommandLayer) async {
        await makeCaptureService(commands: commands).processQueue()
    }

    /// The Capture screen's model: the Capture pipeline plus voice input from the microphone,
    /// transcribed by the STT provider chosen in settings.
    @MainActor
    static func makeCaptureModel(commands: CommandLayer) -> CaptureModel {
        CaptureModel(
            service: makeCaptureService(commands: commands),
            recorder: makeRecorder(),
            transcriber: makeSpeechTranscriber())
    }

    /// What quick entry needs of this device. It listens as the Capture screen does.
    static func makeQuickEntryTools() -> QuickEntryTools {
        #if os(macOS)
        // Not the user's own Mac in a picture of a demo.
        let name = AppAdapters.isLive ? Host.current().localizedName ?? "a Mac" : "MacBook"
        let showsDictations = false
        #else
        let name = "an iPhone"
        let showsDictations = true
        #endif
        return QuickEntryTools(
            unfinished: adapters.unfinishedText, recorder: makeRecorder(), transcriber: makeSpeechTranscriber(),
            deviceName: name, showsDictations: showsDictations)
    }

    private static func makeRecorder() -> any AudioRecorder { adapters.voice?.recorder ?? MicrophoneRecorder() }

    /// The STT adapter for the chosen provider; the key is read from the Keychain when recording starts.
    static func makeSpeechTranscriber() -> any SpeechTranscriber {
        if let transcriber = adapters.voice?.transcriber { return transcriber }
        return switch adapters.capturePreferences.load().sttProvider {
        case .elevenLabsScribeRealtime: ElevenLabsSpeechTranscriber(secrets: adapters.secrets)
        }
    }

    /// The Capture settings of this device.
    @MainActor
    static func makeCaptureSettings() -> CaptureSettingsModel {
        CaptureSettingsModel(secrets: adapters.secrets, preferences: adapters.capturePreferences)
    }

    /// Keeps the morning Planned-date notifications in step with the Tracker data. Call `run()` once at launch.
    static func makePlannedDateNotifier(commands: CommandLayer) -> PlannedDateNotifier {
        PlannedDateNotifier(
            commands: commands,
            scheduler: adapters.notifications,
            clock: SystemWallClock(),
            timeStore: adapters.notificationTime)
    }

    /// Links the pull requests of the connected repositories to Tasks while the app runs. Call once at launch. It does
    /// nothing on the iPhone and in a demo.
    static func startReadingGitHub(commands: CommandLayer) {
        guard AppAdapters.isLive, adapters.gitHub != nil else { return }
        let poller = GitHubPoller(commands: commands) { await syncNow() }
        _Concurrency.Task { await poller.run() }
    }

    /// Records the end of sprints while the app runs. Call once at launch.
    static func startSprintRollover(commands: CommandLayer) {
        let schedule = SprintRolloverSchedule(commands: commands, clock: SystemWallClock())
        _Concurrency.Task { await schedule.run() }
    }

    /// Fetches and sends Tracker changes now, e.g. when the app becomes active.
    static func syncNow() async {
        await (adapters.trackerStore as? CloudKitTrackerStore)?.syncNow()
    }

    /// The sync problem to show the user, now and whenever it changes; nil when there is none.
    /// Ends at once in a build that does not sync.
    static func syncProblems() async -> AsyncStream<SyncProblem?> {
        guard let store = adapters.trackerStore as? CloudKitTrackerStore else { return AsyncStream { $0.finish() } }
        return await store.syncProblems()
    }
}
