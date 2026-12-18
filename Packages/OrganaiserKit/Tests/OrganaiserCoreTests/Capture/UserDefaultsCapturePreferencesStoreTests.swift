import Foundation
import OrganaiserCore
import Testing

struct UserDefaultsCapturePreferencesStoreTests {
    @Test func savedPreferencesComeBack() throws {
        let suite = "CapturePreferencesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsCapturePreferencesStore(defaults: defaults)

        #expect(store.load() == CapturePreferences())

        store.save(CapturePreferences(llmModelID: "x/y:free", sttProvider: .elevenLabsScribeRealtime))

        #expect(UserDefaultsCapturePreferencesStore(defaults: defaults).load().llmModelID == "x/y:free")
    }
}
