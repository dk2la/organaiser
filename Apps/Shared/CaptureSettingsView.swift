import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Capture settings: API keys, the LLM model and the STT provider. Used by the Mac Settings
/// window and the iPhone Settings tab. `platformSection` adds what only one platform has
/// (the Mac's global Capture hotkey).
struct CaptureSettingsView<PlatformSection: View>: View {
    @Bindable var settings: CaptureSettingsModel
    @ViewBuilder var platformSection: PlatformSection

    var body: some View {
        Form {
            platformSection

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
                FieldRow("Model") {
                    Picker("Model", selection: $settings.llmModelID) {
                        ForEach(settings.availableModels) { model in
                            Text(model.name).tag(model.id)
                        }
                    }
                    .labelsHidden()
                }
                if let warning = settings.freeModelWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(ColorRole.pillDueSoonText.color)
                }
            } header: {
                SectionHeader("Language model")
            }

            Section {
                FieldRow("Provider") {
                    Picker("Provider", selection: $settings.sttProvider) {
                        ForEach(STTProvider.allCases) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    .labelsHidden()
                }
            } header: {
                SectionHeader("Speech to text")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .task { await settings.loadModels(from: OpenRouterModelCatalog()) }
    }
}

extension CaptureSettingsView where PlatformSection == EmptyView {
    init(settings: CaptureSettingsModel) {
        self.init(settings: settings) { EmptyView() }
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
                FieldRow(secret.title) {
                    Text(masked).font(TextRole.code.font)
                }
                HStack {
                    Button("Replace") { isEditing = true }
                    Button("Remove", role: .destructive) { perform { try settings.removeKey(for: secret) } }
                }
                .buttonStyle(.borderless)
            } else {
                SecureField(secret.title, text: $enteredKey)
                    .textContentType(.password)
                    .onSubmit(save)
                HStack {
                    Button("Save", action: save)
                        .disabled(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isEditing {
                        Button("Cancel") {
                            enteredKey = ""
                            isEditing = false
                        }
                    }
                }
                .buttonStyle(.borderless)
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

extension CaptureSettingsModel {
    /// The settings backed by the Keychain and this device's preferences.
    static func live() -> CaptureSettingsModel {
        CaptureSettingsModel(secrets: KeychainSecretStore(), preferences: UserDefaultsCapturePreferencesStore())
    }
}
