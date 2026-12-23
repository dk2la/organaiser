#if os(iOS)
import SwiftUI

/// The frame of a sheet that works like a menu: a title between a way back and "Done", and content as high as it is.
struct MenuSheet<Content: View>: View {
    private let title: String
    private let keepsHeight: Bool
    private let back: (() -> Void)?
    private let done: (() -> Void)?
    private let content: Content
    @State private var height: CGFloat

    /// - Parameters:
    ///   - height: close to what will be measured, so that the sheet hardly changes while it comes up.
    ///   - keepsHeight: the sheet stays as it is, such as while the user types.
    ///   - back: nil when there is no way back.
    ///   - done: nil when a choice closes the sheet.
    init(
        _ title: String, height: CGFloat, keepsHeight: Bool = false, back: (() -> Void)? = nil,
        done: (() -> Void)?, @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.keepsHeight = keepsHeight
        self.back = back
        self.done = done
        self.content = content()
        _height = State(initialValue: height)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                content
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if !keepsHeight { self.height = height }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(ColorRole.card.color)
    }

    private var header: some View {
        Text(title)
            .foregroundStyle(ColorRole.text.color)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .overlay(alignment: .leading) {
                if let back {
                    Button("Back", systemImage: "chevron.backward", action: back)
                        .labelStyle(.iconOnly)
                        .modifier(HeaderButton())
                }
            }
            .overlay(alignment: .trailing) {
                if let done { Button("Done", action: done).modifier(HeaderButton()) }
            }
            .font(TextRole.headline.font)
            .padding(.top, Spacing.xxLarge)
            .padding(.bottom, Spacing.large)
    }
}

private struct HeaderButton: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Spacing.xLarge)
            .frame(minHeight: TrackerMetrics.current.minimumTarget)
            .contentShape(Rectangle())
    }
}
#endif
