import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Capture settings: API keys, the LLM model and the STT provider. Used by the Mac Settings
/// window and the iPhone Settings tab.
struct CaptureSettingsView: View {
    @Bindable var settings: CaptureSettingsModel

    var body: some View {
        Form {
            Section {
                ForEach(CaptureSecret.allCases) { secret in
                    APIKeyRow(settings: settings, secret: secret)
                }
            } header: {
                SectionHeader("API keys")
            } footer: {
                Text("Stored in your Keychain and synced to your other devices through iCloud Keychain.")
            }

            Section {
                ChoiceRow("Model", valueName: modelName, selection: $settings.llmModelID) {
                    ForEach(settings.availableModels) { Text($0.name).tag($0.id) }
                }
                if let warning = settings.freeModelWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(ColorRole.pillDueSoonText.color)
                }
            } header: {
                SectionHeader("Language model")
            }

            Section {
                ChoiceRow("Provider", valueName: settings.sttProvider.title, selection: $settings.sttProvider) {
                    ForEach(STTProvider.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                SectionHeader("Speech to text")
            }
        }
        .pageForm()
        .navigationTitle("Settings")
        .task { await settings.loadModels(from: OpenRouterModelCatalog()) }
    }

    private var modelName: String {
        settings.availableModels.first { $0.id == settings.llmModelID }?.name ?? settings.llmModelID
    }
}

/// One API key: a secure field until a key is saved, then only its masked form.
private struct APIKeyRow: View {
    let settings: CaptureSettingsModel
    let secret: CaptureSecret

    @State private var enteredKey = ""
    @State private var isEditing = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if let masked = settings.maskedKey(for: secret), !isEditing {
                LabeledContent(secret.title) {
                    HStack(spacing: Spacing.medium) {
                        Text(masked).font(TextRole.code.font)
                        Button("Replace") { isEditing = true }
                        Button("Remove", role: .destructive) { perform { try settings.removeKey(for: secret) } }
                    }
                    .rowButtons()
                }
            } else {
                HStack(spacing: Spacing.medium) {
                    SecureField(secret.title, text: $enteredKey, prompt: .prompt(secret.title))
                        .textContentType(.password)
                        .onSubmit(save)
                    Button("Save", action: save)
                        .disabled(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isEditing {
                        Button("Cancel") {
                            enteredKey = ""
                            isEditing = false
                        }
                    }
                }
                .rowButtons()
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(TextRole.footnote.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
        }
    }

    private func save() {
        perform {
            try settings.saveKey(enteredKey, for: secret)
            enteredKey = ""
            isEditing = false
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = "Could not update the key. \(error)"
        }
    }
}
