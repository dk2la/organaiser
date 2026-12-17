import Foundation
import OrganaiserCore
import Testing

struct OpenRouterModelListTests {
    @Test func decodesModelsAndMarksFreeOnes() throws {
        let json = Data("""
        {"data": [
          {"id": "anthropic/claude-haiku-5.5", "name": "Anthropic: Claude Haiku 5.5",
           "pricing": {"prompt": "0.000001", "completion": "0.000005"}},
          {"id": "meta-llama/llama-4-scout:free", "name": "Meta: Llama 4 Scout (free)",
           "pricing": {"prompt": "0", "completion": "0"}},
          {"id": "some/zero-priced", "name": "Zero priced", "pricing": {"prompt": "0", "completion": "0"}}
        ]}
        """.utf8)

        let models = try OpenRouterModelCatalog.decodeModels(from: json)

        #expect(models == [
            LLMModel(id: "anthropic/claude-haiku-5.5", name: "Anthropic: Claude Haiku 5.5", isFree: false),
            LLMModel(id: "meta-llama/llama-4-scout:free", name: "Meta: Llama 4 Scout (free)", isFree: true),
            LLMModel(id: "some/zero-priced", name: "Zero priced", isFree: true)
        ])
    }
}

private struct FakeModelCatalog: LLMModelCatalog {
    let result: Result<[LLMModel], Error>
    func models() async throws -> [LLMModel] { try result.get() }
}

private struct CatalogUnavailable: Error {}

@MainActor
struct CaptureModelListTests {
    private func makeSettings(model: String = LLMModel.defaultID) -> CaptureSettingsModel {
        CaptureSettingsModel(
            secrets: InMemorySecretStore(),
            preferences: InMemoryCapturePreferencesStore(CapturePreferences(llmModelID: model))
        )
    }

    @Test func theLoadedListReplacesTheBuiltInOne() async {
        let settings = makeSettings()
        let haiku = LLMModel(id: LLMModel.defaultID, name: "Haiku", isFree: false)
        let free = LLMModel(id: "x/y:free", name: "Free", isFree: true)

        await settings.loadModels(from: FakeModelCatalog(result: .success([free, haiku])))

        #expect(settings.availableModels == [free, haiku])
    }

    @Test func aChosenModelMissingFromTheListStaysSelectable() async {
        let settings = makeSettings(model: "custom/model")
        let haiku = LLMModel(id: LLMModel.defaultID, name: "Haiku", isFree: false)

        await settings.loadModels(from: FakeModelCatalog(result: .success([haiku])))

        #expect(settings.availableModels.map(\.id) == ["custom/model", LLMModel.defaultID])
        #expect(settings.llmModelID == "custom/model")
    }

    @Test func whenTheListCannotLoadTheBuiltInListStays() async {
        let settings = makeSettings()

        await settings.loadModels(from: FakeModelCatalog(result: .failure(CatalogUnavailable())))

        #expect(settings.availableModels == LLMModel.builtIn)
    }
}
