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
                    HStack(spacing: Spacing.medium) {
                        AppIcon("exclamationmark.icloud")
                        Text(message)
                    }
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.horizontal, Spacing.xLarge)
                    .padding(.vertical, Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ColorRole.sidebar.color)
                    .edgeLine(.bottom)
                }
            }
            .task {
                for await problem in await AppDependencies.syncProblems() { message = problem?.message }
            }
    }
}
