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

    static let trackerStore: any TrackerStore = syncsWithICloud
        ? CloudKitTrackerStore(
            containerIdentifier: cloudKitContainer,
            file: dataDirectory.appending(path: cloudKitEnvironment.syncFileName),
            importing: localTrackerFile)
        : FileTrackerStore(file: localTrackerFile)

    /// Where builds without sync keep the Tracker data. The first start of a build that syncs imports it.
    private static var localTrackerFile: URL { dataDirectory.appending(path: "Tracker.json") }

    /// The user's calendars through EventKit. One per app: the command layer reads Events through it,
    /// and the Calendar screen uses it to ask for access and to hear about changes.
    static let calendarStore: any CalendarStore = EventKitCalendarStore()

    /// The command layer the app runs on, with the Capture pipeline its Capture commands use: the user's
    /// OpenRouter key from the Keychain, the chosen model from the device's preferences, the chosen STT
    /// provider for queued audio, and queued audio kept in files on this device (Captures themselves are
    /// Tracker data and sync).
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(
            store: trackerStore, calendar: calendarStore, clock: SystemWallClock(), capture: capturePipeline,
            ownChanges: UserDefaultsOwnChangeStore())
    }

    private static let capturePipeline = CapturePipeline(
        llm: OpenRouterCaptureLLM(secrets: KeychainSecretStore()),
        preferences: UserDefaultsCapturePreferencesStore(),
        transcriber: makeSpeechTranscriber(),
        audio: FileCaptureAudioStore(directory: dataDirectory.appending(path: "CaptureAudio")))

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
            recorder: MicrophoneRecorder(),
            transcriber: makeSpeechTranscriber())
    }

    /// The STT adapter for the chosen provider; the key is read from the Keychain when recording starts.
    static func makeSpeechTranscriber() -> any SpeechTranscriber {
        switch UserDefaultsCapturePreferencesStore().load().sttProvider {
        case .elevenLabsScribeRealtime: ElevenLabsSpeechTranscriber(secrets: KeychainSecretStore())
        }
    }

    /// Whether this device shows the morning notification until the user chooses: the iPhone does, the Mac
    /// does not, so it does not come twice.
    private static var showsMorningNotificationByDefault: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    /// Keeps the morning Planned-date notifications in step with the Tracker data. Call `run()` once at launch.
    static func makePlannedDateNotifier(commands: CommandLayer) -> PlannedDateNotifier {
        PlannedDateNotifier(
            commands: commands,
            scheduler: UserNotificationScheduler(),
            clock: SystemWallClock(),
            timeStore: UserDefaultsNotificationTimeStore(enabledByDefault: showsMorningNotificationByDefault))
    }

    /// Fetches and sends Tracker changes now, e.g. when the app becomes active.
    static func syncNow() async {
        await (trackerStore as? CloudKitTrackerStore)?.syncNow()
    }

    /// The sync problem to show the user, now and whenever it changes; nil when there is none.
    /// Ends at once in a build that does not sync.
    static func syncProblems() async -> AsyncStream<SyncProblem?> {
        guard let store = trackerStore as? CloudKitTrackerStore else { return AsyncStream { $0.finish() } }
        return await store.syncProblems()
    }

    private static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "com.dk2la.organaiser", directoryHint: .isDirectory)
    }
}
