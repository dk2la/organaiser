import OrganaiserDesign
import SwiftUI

/// A row of a form that sets one of several values: a chip with the value, which opens a menu. The iPhone shows the
/// system's picker.
struct ChoiceRow<Value: Hashable, Options: View>: View {
    private let title: String
    private let explanation: String?
    private let valueName: String
    @Binding private var selection: Value
    private let options: Options

    /// - Parameters:
    ///   - valueName: the name of the value that is set.
    ///   - options: texts with their `tag`, as for a `Picker`.
    init(
        _ title: String, explanation: String? = nil, valueName: String, selection: Binding<Value>,
        @ViewBuilder options: () -> Options
    ) {
        self.title = title
        self.explanation = explanation
        self.valueName = valueName
        _selection = selection
        self.options = options()
    }

    var body: some View {
        #if os(macOS)
        LabeledContent {
            Menu {
                Picker(title, selection: $selection) { options }
                    .pickerStyle(.inline)
                    .labelsHidden()
            } label: {
                Text(valueName)
                AppIcon("chevron.down").scaleEffect(0.7)
            }
            .menuStyle(.button)
            .buttonStyle(ChipButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(title)
            .accessibilityValue(valueName)
        } label: {
            label
        }
        #else
        Picker(selection: $selection) { options } label: { label }
        #endif
    }

    @ViewBuilder private var label: some View {
        Text(title)
        if let explanation { Text(explanation) }
    }
}

/// The "…" at the end of a row or a bar, with everything else that can be done.
struct ActionsMenu<Actions: View>: View {
    let title: String
    let actions: Actions

    init(_ title: String, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.actions = actions()
    }

    var body: some View {
        Menu { actions } label: { AppIcon("ellipsis") }.rowMenu(title)
    }
}

extension View {
    /// A `Menu` at the end of a row whose label is an `AppIcon`.
    func rowMenu(_ title: String) -> some View {
        menuIndicator(.hidden)
            #if os(macOS)
            .menuStyle(.button)
            .buttonStyle(IconButtonStyle())
            #else
            .buttonStyle(.borderless)
            #endif
            .fixedSize()
            .accessibilityLabel(title)
            .help(title)
    }

    /// The main button of a panel, or one beside it. The iPhone keeps the system's, which is as high as a finger needs.
    @ViewBuilder
    func panelButton(isMain: Bool = false) -> some View {
        #if os(macOS)
        buttonStyle(AppButtonStyle(isQuiet: !isMain))
        #else
        if isMain { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        #endif
    }

    /// Buttons of one row of a form. On the iPhone a tap must reach only the button it is on.
    func rowButtons() -> some View {
        #if os(macOS)
        buttonStyle(AppButtonStyle(isQuiet: true))
        #else
        buttonStyle(.borderless)
        #endif
    }
}
