import OrganaiserCore
import Testing

@MainActor
struct CaptureSettingsTests {
    @Test func aSavedKeyIsStoredAndShownOnlyMasked() throws {
        let secrets = InMemorySecretStore()
        let settings = CaptureSettingsModel(secrets: secrets, preferences: InMemoryCapturePreferencesStore())

        try settings.saveKey("  sk-or-v1-0123456789abcdef  ", for: .openRouter)

        #expect(try secrets.secret(for: .openRouter) == "sk-or-v1-0123456789abcdef")
        #expect(settings.maskedKey(for: .openRouter) == "••••cdef")
        #expect(settings.maskedKey(for: .elevenLabs) == nil)
    }

    @Test func aShortKeyIsMaskedCompletely() throws {
        let settings = CaptureSettingsModel(
            secrets: InMemorySecretStore(),
            preferences: InMemoryCapturePreferencesStore()
        )

        try settings.saveKey("abc12", for: .elevenLabs)

        #expect(settings.maskedKey(for: .elevenLabs) == "••••")
    }

    @Test func anEmptyKeyIsRejected() throws {
        let secrets = InMemorySecretStore()
        let settings = CaptureSettingsModel(secrets: secrets, preferences: InMemoryCapturePreferencesStore())

        #expect(throws: CaptureSettingsError.emptyKey) {
            try settings.saveKey("   ", for: .openRouter)
        }
        #expect(try secrets.secret(for: .openRouter) == nil)
    }

    @Test func aRemovedKeyIsGoneFromTheStore() throws {
        let secrets = InMemorySecretStore([.openRouter: "sk-or-v1-0123456789abcdef"])
        let settings = CaptureSettingsModel(secrets: secrets, preferences: InMemoryCapturePreferencesStore())

        try settings.removeKey(for: .openRouter)

        #expect(try secrets.secret(for: .openRouter) == nil)
        #expect(settings.maskedKey(for: .openRouter) == nil)
    }

    @Test func keysSavedOnAnotherDeviceShowMaskedOnOpen() {
        let secrets = InMemorySecretStore([.elevenLabs: "xi-0123456789wxyz"])

        let settings = CaptureSettingsModel(secrets: secrets, preferences: InMemoryCapturePreferencesStore())

        #expect(settings.maskedKey(for: .elevenLabs) == "••••wxyz")
    }
}
