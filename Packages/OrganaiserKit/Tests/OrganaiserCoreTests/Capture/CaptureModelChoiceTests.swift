import OrganaiserCore
import Testing

@MainActor
struct CaptureModelChoiceTests {
    private func makeSettings(
        _ store: InMemoryCapturePreferencesStore = InMemoryCapturePreferencesStore()
    ) -> CaptureSettingsModel {
        CaptureSettingsModel(secrets: InMemorySecretStore(), preferences: store)
    }

    @Test func theModelDefaultsToClaudeHaiku() {
        let settings = makeSettings()

        #expect(settings.llmModelID == "anthropic/claude-haiku-5.5")
        #expect(settings.freeModelWarning == nil)
    }

    @Test func theSTTProviderDefaultsToElevenLabsScribeRealtime() {
        let settings = makeSettings()

        #expect(settings.sttProvider == .elevenLabsScribeRealtime)
        #expect(settings.sttProvider.title == "ElevenLabs Scribe realtime")
    }

    @Test func choosingAFreeModelWarnsThatItsProviderMayLogPrompts() {
        let settings = makeSettings()
        settings.availableModels = [
            LLMModel(id: "anthropic/claude-haiku-5.5", name: "Claude Haiku 5.5", isFree: false),
            LLMModel(id: "meta-llama/llama-4-scout:free", name: "Llama 4 Scout (free)", isFree: true)
        ]

        settings.llmModelID = "meta-llama/llama-4-scout:free"

        #expect(settings.freeModelWarning?.contains("may log") == true)
    }

    @Test func aModelIdEndingInFreeWarnsEvenBeforeTheModelListLoads() {
        let settings = makeSettings()

        settings.llmModelID = "some/model:free"

        #expect(settings.freeModelWarning != nil)
    }

    @Test func theChosenModelIsKeptForTheNextLaunch() {
        let store = InMemoryCapturePreferencesStore()
        makeSettings(store).llmModelID = "anthropic/claude-haiku-4.5"

        #expect(makeSettings(store).llmModelID == "anthropic/claude-haiku-4.5")
    }
}
