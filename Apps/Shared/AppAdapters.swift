import Foundation
import OrganaiserCloudKit
import OrganaiserCore

/// Everything outside the app that it reads and writes: files, iCloud, the calendar, the Keychain, preferences
/// and notifications. A demo (`Demo`) replaces all of it at once, so it cannot reach the user's data.
struct AppAdapters: Sendable {
    var trackerStore: any TrackerStore
    var calendarStore: any CalendarStore
    var ownChanges: any OwnChangeStore
    var secrets: any SecretStore
    /// Turns what is said or written into Proposals.
    var captureLLM: any CaptureLLM
    var capturePreferences: any CapturePreferencesStore
    var captureAudio: any CaptureAudioStore
    /// Listens and writes down in place of the microphone and the STT provider; nil outside a demo.
    var voice: (recorder: any AudioRecorder, transcriber: any SpeechTranscriber)?
    var notifications: any NotificationScheduler
    var notificationTime: any NotificationTimeStore
    /// The text left in the dialog for a new Task.
    var unfinishedTask: any UnfinishedTaskStore
    /// The text left in quick entry.
    var unfinishedText: any UnfinishedTextStore
    /// Comments that are written but not sent.
    var commentDrafts: any CommentDraftStore
    /// The changes to Saved views that are not saved.
    var unsavedViews: any UnsavedViewStore
    /// Reads the connected repositories, with the user's token from the Keychain. Only on the Mac: what it finds
    /// reaches the iPhone through iCloud.
    var gitHub: GitHubReader?

    /// The adapters this app runs on.
    static let current: AppAdapters = {
        #if DEBUG
        if let demo = Demo.current { return demo.adapters }
        #endif
        return live
    }()

    /// Whether the app runs on the user's data, not on a demo's.
    static var isLive: Bool {
        #if DEBUG
        Demo.current == nil
        #else
        true
        #endif
    }

    private static var live: AppAdapters {
        let localTrackerFile = dataDirectory.appending(path: "Tracker.json")
        return AppAdapters(
            // The first start of a build that syncs imports the file of the builds that do not.
            trackerStore: AppDependencies.syncsWithICloud
                ? CloudKitTrackerStore(
                    containerIdentifier: AppDependencies.cloudKitContainer,
                    file: dataDirectory.appending(path: AppDependencies.cloudKitEnvironment.syncFileName),
                    importing: localTrackerFile)
                : FileTrackerStore(file: localTrackerFile),
            calendarStore: EventKitCalendarStore(),
            ownChanges: UserDefaultsOwnChangeStore(),
            secrets: KeychainSecretStore(),
            captureLLM: OpenRouterCaptureLLM(secrets: KeychainSecretStore()),
            capturePreferences: UserDefaultsCapturePreferencesStore(),
            captureAudio: FileCaptureAudioStore(directory: dataDirectory.appending(path: "CaptureAudio")),
            notifications: UserNotificationScheduler(),
            notificationTime: UserDefaultsNotificationTimeStore(enabledByDefault: showsMorningNotificationByDefault),
            unfinishedTask: UserDefaultsUnfinishedTaskStore(),
            unfinishedText: UserDefaultsUnfinishedTextStore(),
            commentDrafts: UserDefaultsCommentDraftStore(),
            unsavedViews: UserDefaultsUnsavedViewStore(),
            gitHub: liveGitHub)
    }

    private static var liveGitHub: GitHubReader? {
        #if os(macOS)
        let tokens = KeychainGitHubTokenStore()
        return GitHubReader(
            client: GitHubRESTClient { try tokens.token() }, tokens: tokens,
            progress: UserDefaultsGitHubProgressStore())
        #else
        return nil
        #endif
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

    private static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "com.dk2la.organaiser", directoryHint: .isDirectory)
    }
}
