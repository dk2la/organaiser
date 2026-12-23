import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the dialog for the name and the icon of a Saved view while there is one.
    func editsSavedView(_ model: Binding<SavedViewEditorModel?>) -> some View {
        sheet(item: model) { SavedViewEditor(model: $0) }
    }
}

/// The dialog for the name and the icon of a Saved view.
struct SavedViewEditor: View {
    @Bindable var model: SavedViewEditorModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isNameFocused: Bool
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = max(TrackerMetrics.current.minimumTarget, 32)

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            Text("Saved View")
                .font(TextRole.title3.font.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Spacing.small) {
                TextField("Name", text: $model.name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onSubmit(save)
                if let message = model.errorMessage {
                    Text(message).font(TextRole.callout.font).foregroundStyle(ColorRole.danger.color)
                }
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: iconSize), spacing: Spacing.xSmall)], spacing: Spacing.xSmall
            ) {
                ForEach(SavedViewIcon.allCases, id: \.self, content: button)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Icon")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
            }
            #if os(iOS)
            .buttonStyle(.bordered)
            #endif
        }
        .padding(Spacing.xxLarge)
        #if os(macOS)
        .frame(width: 430)  // Two rows of ten icons.
        .background(ColorRole.sheet.color)
        #else
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.medium, .large])
        // Set apart from a black screen, like the sheets of the properties.
        .presentationBackground(ColorRole.card.color)
        #endif
        .defaultFocus($isNameFocused, true)
    }

    private func button(_ icon: SavedViewIcon) -> some View {
        let isChosen = model.icon == icon
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        return Button { model.icon = icon } label: {
            Image(systemName: icon.systemImage)
                .font(TextRole.body.font)
                .foregroundStyle((isChosen ? ColorRole.text : .trackerTextSecondary).color)
                .frame(maxWidth: .infinity, minHeight: iconSize)
                .background { if isChosen { shape.fill(ColorRole.trackerHighlight.color) } }
                .overlay { if isChosen { shape.strokeBorder(.tint, lineWidth: 2) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(icon.name)
        .accessibilityLabel(icon.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func save() {
        _Concurrency.Task { if await model.save() { dismiss() } }
    }
}
