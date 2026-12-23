import SwiftUI

/// The field on top of a menu used with the keyboard: it filters while typing, the arrow keys move the highlight and
/// Return chooses. Whoever shows it gives it the focus.
struct MenuField: View {
    let prompt: String
    @Binding var text: String
    let rowHeight: CGFloat
    let moveHighlight: (Int) -> Void
    let choose: () -> Void

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain)
            .font(TrackerMetrics.current.titleFont.font)
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: rowHeight + Spacing.medium)
            .onKeyPress(.upArrow) { move(by: -1) }
            .onKeyPress(.downArrow) { move(by: 1) }
            .onSubmit(choose)
    }

    private func move(by step: Int) -> KeyPress.Result {
        moveHighlight(step)
        return .handled
    }
}

#if os(iOS)
/// The field on top of a sheet that works like a menu.
struct SheetField: View {
    let prompt: String
    @Binding var text: String
    let choose: () -> Void

    var body: some View {
        TextField(prompt, text: $text)
            .font(TextRole.body.font)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit(choose)
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: TrackerMetrics.current.minimumTarget)
            .background(ColorRole.trackerHighlight.color, in: RoundedRectangle(cornerRadius: Radius.large))
            .padding(.horizontal, Spacing.xLarge)
            .padding(.bottom, Spacing.medium)
    }
}
#endif
