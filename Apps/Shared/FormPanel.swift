import OrganaiserDesign
import SwiftUI

/// A form in a sheet. On the Mac it is a panel of the redesign prototype (`.pop`): the title on top, the rows and the
/// buttons at the foot. The iPhone shows them in its navigation bar.
struct FormPanel<Content: View>: View {
    private let title: String
    private let confirm: String
    private let isReady: Bool
    private let cancel: (() -> Void)?
    private let action: () -> Void
    private let content: Content

    /// - Parameters:
    ///   - confirm: what the main button says.
    ///   - isReady: whether the main button can be pressed.
    ///   - cancel: leaves without a change; nil when every change is saved at once.
    init(
        _ title: String, confirm: String = "Done", isReady: Bool = true, cancel: (() -> Void)? = nil,
        action: @escaping () -> Void, @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.confirm = confirm
        self.isReady = isReady
        self.cancel = cancel
        self.action = action
        self.content = content()
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(TextRole.headline.font)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 20)
                .padding(.top, 15)
            Form { content }.pageForm(isPanel: true)
            HStack(spacing: Spacing.medium) {
                Spacer()
                if let cancel {
                    Button("Cancel", action: cancel)
                        .buttonStyle(AppButtonStyle(isQuiet: true))
                        .keyboardShortcut(.cancelAction)
                }
                Button(confirm, action: action)
                    .buttonStyle(AppButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isReady)
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, 9)
            .edgeLine(.top)
        }
        .foregroundStyle(ColorRole.text.color)
        .background(ColorRole.sheet.color)
        #else
        NavigationStack {
            Form { content }
                .pageForm(isPanel: true)
                .navigationTitle(title)
                .toolbar {
                    if let cancel {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(confirm, action: action).disabled(!isReady)
                    }
                }
        }
        #endif
    }
}
