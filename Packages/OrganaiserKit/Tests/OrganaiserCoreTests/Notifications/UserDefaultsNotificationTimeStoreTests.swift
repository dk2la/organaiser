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
}
