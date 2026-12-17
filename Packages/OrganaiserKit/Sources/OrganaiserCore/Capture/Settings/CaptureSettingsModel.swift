import Foundation
import Observation

/// Why a Capture settings change was refused.
public enum CaptureSettingsError: Error, Equatable {
    case emptyKey
}

/// Capture settings as the settings screen sees them: API keys (only ever shown masked),
/// the LLM model and the STT provider.
@MainActor
@Observable
public final class CaptureSettingsModel {
    private let secrets: any SecretStore
    private let preferencesStore: any CapturePreferencesStore
    private var masks: [CaptureSecret: String] = [:]

    /// The OpenRouter model used for Capture.
    public var llmModelID: String {
        didSet { savePreferences() }
    }

    /// The STT provider behind the adapter.
    public var sttProvider: STTProvider {
        didSet { savePreferences() }
    }

    /// The models offered in the picker; starts with a built-in list until OpenRouter's list loads.
    public var availableModels: [LLMModel] = LLMModel.builtIn

    public init(secrets: any SecretStore, preferences: any CapturePreferencesStore) {
        self.secrets = secrets
        self.preferencesStore = preferences
        let saved = preferences.load()
        llmModelID = saved.llmModelID
        sttProvider = saved.sttProvider
        reloadKeys()
    }

    /// Shown under the model picker when the chosen model is free.
    public var freeModelWarning: String? {
        let chosen = availableModels.first { $0.id == llmModelID }
        guard chosen?.isFree ?? LLMModel.looksFree(id: llmModelID) else { return nil }
        return "This is a free model. Its provider may log or train on your prompts, "
            + "which include your Capture transcripts and Project names."
    }

    /// Stores a key; surrounding whitespace from pasting is dropped.
    public func saveKey(_ value: String, for key: CaptureSecret) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CaptureSettingsError.emptyKey }
        try secrets.setSecret(trimmed, for: key)
        masks[key] = Self.mask(trimmed)
    }

    /// Deletes a key from the store (and, through iCloud Keychain, from the other device).
    public func removeKey(for key: CaptureSecret) throws {
        try secrets.deleteSecret(for: key)
        masks[key] = nil
    }

    /// The saved key with all but its last four characters hidden, or nil when none is saved.
    public func maskedKey(for key: CaptureSecret) -> String? {
        masks[key]
    }

    /// Replaces the model list with the catalog's; keeps the built-in list if it cannot load.
    /// The chosen model stays in the list even if the catalog no longer offers it.
    public func loadModels(from catalog: any LLMModelCatalog) async {
        guard var models = try? await catalog.models(), !models.isEmpty else { return }
        if !models.contains(where: { $0.id == llmModelID }) {
            let current = availableModels.first { $0.id == llmModelID }
                ?? LLMModel(id: llmModelID, name: llmModelID, isFree: LLMModel.looksFree(id: llmModelID))
            models.insert(current, at: 0)
        }
        availableModels = models
    }

    private func savePreferences() {
        preferencesStore.save(CapturePreferences(llmModelID: llmModelID, sttProvider: sttProvider))
    }

    private func reloadKeys() {
        for key in CaptureSecret.allCases {
            masks[key] = (try? secrets.secret(for: key)).flatMap { $0 }.map(Self.mask)
        }
    }

    private static func mask(_ value: String) -> String {
        // Short keys would be mostly revealed by their last four characters.
        value.count < 12 ? "••••" : "••••" + value.suffix(4)
    }
}
