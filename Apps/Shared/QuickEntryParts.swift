import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What quick entry says on the Mac and on the iPhone alike.
extension QuickEntryModel {
    /// What the empty field asks for.
    var prompt: String {
        purpose == .event ? "Call with Anna tomorrow 15:00" : "Write a thought, or a few things at once"
    }

    var listeningText: String { isOffline ? "Listening. No network, the text follows" : "Listening" }
}

/// Why nothing was saved or recorded, with the way to the setting when the microphone is not allowed.
struct QuickEntryProblem: View {
    let entry: QuickEntryModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let problem = entry.problem {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(problem).foregroundStyle(ColorRole.capture.color)
                Spacer(minLength: 0)
                if entry.isMicrophoneDenied, let url = Self.microphoneSettingsURL {
                    Button(Self.settingsTitle) { openURL(url) }
                        .buttonStyle(ChipButtonStyle(height: Self.buttonHeight))
                }
            }
            .font(ControlFont.small)
            .padding(.horizontal, 18)
            .padding(.bottom, Spacing.large)
        }
    }

    /// Where the user turns microphone access back on.
    #if os(macOS)
    private static let microphoneSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    private static let settingsTitle = "Open System Settings…"
    private static let buttonHeight: CGFloat = 26
    #else
    private static let microphoneSettingsURL = URL(string: UIApplication.openSettingsURLString)
    private static let settingsTitle = "Open Settings"
    private static let buttonHeight = ChipButtonStyle.touchHeight
    #endif
}
