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

    static let trackerStore: any TrackerStore = syncsWithICloud
        ? CloudKitTrackerStore(
            containerIdentifier: cloudKitContainer,
            file: dataDirectory.appending(path: "Tracker-CloudKit.json"))
        : FileTrackerStore(file: dataDirectory.appending(path: "Tracker.json"))

    /// The command layer the app runs on.
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(store: trackerStore, clock: SystemWallClock())
    }

    /// Fetches and sends Tracker changes now, e.g. when the app becomes active.
    static func syncNow() async {
        await (trackerStore as? CloudKitTrackerStore)?.syncNow()
    }

    private static var dataDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "com.dk2la.organaiser", directoryHint: .isDirectory)
    }
}
