import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the user said, word for word, under the text of a dictated Note ("Show Transcript"). It stays as it was said.
struct NoteTranscriptView: View {
    let transcript: String
    let hide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(spacing: Spacing.small) {
                Text("What you said")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button("Copy") { Clipboard.copy(transcript) }
                Button("Hide", action: hide)
            }
            .buttonStyle(AppButtonStyle(isQuiet: true))
            .font(ControlFont.small)
            Text(transcript)
                .font(TextRole.body.font)
                .lineSpacing(Spacing.xSmall)
                .textSelection(.enabled)
        }
        .foregroundStyle(ColorRole.textSecondary.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A click here is not one below the text of the Note, which starts writing.
        .contentShape(Rectangle())
        .onTapGesture {}
        .padding(.top, 13)
        .edgeLine(.top)
        .padding(.top, 28)
    }
}
