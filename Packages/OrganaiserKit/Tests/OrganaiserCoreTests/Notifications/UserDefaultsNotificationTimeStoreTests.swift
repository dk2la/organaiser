import Foundation
import OrganaiserCore
import Testing

struct UserDefaultsNotificationTimeStoreTests {
    @Test func theTimeIsNineUntilAnotherIsSavedAndThenComesBack() throws {
        let suite = "NotificationTimeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(UserDefaultsNotificationTimeStore(defaults: defaults).load() == NotificationTime(hour: 9, minute: 0))

        UserDefaultsNotificationTimeStore(defaults: defaults).save(NotificationTime(hour: 0, minute: 5))

        #expect(UserDefaultsNotificationTimeStore(defaults: defaults).load() == NotificationTime(hour: 0, minute: 5))
    }

    @Test func whetherTheDeviceShowsTheNotificationFollowsItsDefaultUntilChanged() throws {
        let suite = "NotificationEnabledTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // On by default on the iPhone, off on the Mac: the apps pass their default.
        #expect(UserDefaultsNotificationTimeStore(defaults: defaults, enabledByDefault: true).isEnabled())
        #expect(!UserDefaultsNotificationTimeStore(defaults: defaults, enabledByDefault: false).isEnabled())

        UserDefaultsNotificationTimeStore(defaults: defaults, enabledByDefault: false).setEnabled(true)

        #expect(UserDefaultsNotificationTimeStore(defaults: defaults, enabledByDefault: false).isEnabled())
    }
}
