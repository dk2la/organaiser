import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the current iCloud sync problem above the screen until it is solved; nothing while sync works.
    func showsSyncProblem() -> some View {
        modifier(SyncProblemBanner())
    }
}

private struct SyncProblemBanner: ViewModifier {
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if let message {
                    Label(message, systemImage: "exclamationmark.icloud")
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.pillDueSoonText.color)
                        .padding(.horizontal, Spacing.large)
                        .padding(.vertical, Spacing.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ColorRole.pillDueSoonBackground.color)
                }
            }
            .task {
                for await problem in await AppDependencies.syncProblems() { message = problem?.message }
            }
    }
}
