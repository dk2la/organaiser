import Foundation
import OrganaiserCloudKit
import OrganaiserCore
import Synchronization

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

    static let trackerStore: any TrackerStore = syncsWithICloud
        ? CloudKitTrackerStore(
            containerIdentifier: cloudKitContainer,
            file: dataDirectory.appending(path: "Tracker-CloudKit.json"))
        : FileTrackerStore(file: dataDirectory.appending(path: "Tracker.json"))

    /// The user's calendars through EventKit. One per app: the command layer reads Events through it,
    /// and the Calendar screen uses it to ask for access and to hear about changes.
    static let calendarStore: any CalendarStore = EventKitCalendarStore()

    /// The command layer the app runs on.
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(store: trackerStore, calendar: calendarStore, clock: SystemWallClock())
    }

    /// The Capture pipeline over this app's command layer: the user's OpenRouter key from the Keychain,
    /// the chosen model from the device's preferences, the chosen STT provider for queued audio, and
    /// Captures and queued audio kept in files on this device. One per command layer, so every Capture
    /// screen hears about Captures the queue processed in the background.
    static func makeCaptureService(commands: CommandLayer) -> CaptureService {
        captureService.withLock { cached in
            if let cached, cached.commands === commands { return cached.service }
            let service = CaptureService(
                commands: commands,
                llm: OpenRouterCaptureLLM(secrets: KeychainSecretStore()),
                store: captureStore,
                preferences: UserDefaultsCapturePreferencesStore(),
                clock: SystemWallClock(),
                transcriber: makeSpeechTranscriber(),
                audio: FileCaptureAudioStore(directory: dataDirectory.appending(path: "CaptureAudio")))
            cached = (commands, service)
            return service
        }
    }

    private static let captureService = Mutex<(commands: CommandLayer, service: CaptureService)?>(nil)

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
    /// transcribed by the STT provider chosen in settings (ADR 0003).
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

    /// One file of Captures per app, shared by every Capture screen.
    private static let captureStore: any CaptureStore = FileCaptureStore(
        file: dataDirectory.appending(path: "Captures.json"))

    /// Keeps the morning Planned-date notifications in step with the Tracker data. Call `run()` once at launch.
    static func makePlannedDateNotifier(commands: CommandLayer) -> PlannedDateNotifier {
        PlannedDateNotifier(
            commands: commands,
            scheduler: UserNotificationScheduler(),
            clock: SystemWallClock(),
            timeStore: UserDefaultsNotificationTimeStore())
    }

    /// Fetches and sends Tracker changes now, e.g. when the app becomes active.
    static func syncNow() async {
        await (trackerStore as? CloudKitTrackerStore)?.syncNow()
    }

    private static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "com.dk2la.organaiser", directoryHint: .isDirectory)
    }
}
