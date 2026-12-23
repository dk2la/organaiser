import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The dialog for a new Task, the same on Mac and iPhone: Project, title, description and subtasks, one row of
/// properties without captions, and "Create". All it does is decided in `NewTaskModel`.
///
/// Show it with `newTaskDialog(_:)`, or in a window of its own and close that when `isClosed` becomes true.
struct NewTaskDialog: View {
    @Bindable var model: NewTaskModel
    /// Called when the dialog closed itself.
    var didClose: () -> Void = {}
    @FocusState private var focus: NewTaskFocus?
    /// Counts how often the dialog put the user into the title.
    @State private var titleVisits = 0

    static let width: CGFloat = 680
    /// How high title, description and subtasks grow on the Mac before they scroll.
    private static let mostTextHeight: CGFloat = 420
    static let inset: CGFloat = Spacing.xLarge

    /// On the iPhone that of the other sheets, which stands out from the black screen in dark mode.
    private static var background: ColorRole {
        #if os(macOS)
        .background
        #else
        .card
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NewTaskHeader(model: model)
            texts
            NewTaskProperties(model: model, showsKeys: focus == .properties)
                .focusable(interactions: .edit)
                .focusEffectDisabled()
                .focused($focus, equals: .properties)
                .padding(.horizontal, Self.inset)
                .padding(.bottom, Spacing.large)
            NewTaskMessages(model: model)
            Divider()
            NewTaskFooter(model: model, addSubtask: addSubtask)
        }
        .disabled(model.isCreating)
        .background(Self.background.color)
        .onChange(of: model.isClosed) { if model.isClosed { didClose() } }
        .defaultFocus($focus, .title)
        .task {
            writeTitle()  // As the dialog appears its window may not take the focus yet.
            await model.follow()
        }
        .onChange(of: model.createdTask) { writeTitle() }
        .onChange(of: model.isAskingToSaveDraft) { _, isAsking in
            if isAsking { focus = nil } else { writeTitle() }
        }
        #if os(macOS)
        .newTaskKeys(model: model, titleVisits: titleVisits) { moveFocus(back: $0) }
        #endif
    }

    @ViewBuilder private var texts: some View {
        let scroll = ScrollView {
            NewTaskTexts(model: model, focus: $focus)
                .padding(.horizontal, Self.inset)
                .padding(.top, Spacing.largePlus)
                .padding(.bottom, Spacing.xLarge)
        }
        .scrollBounceBehavior(.basedOnSize)
        #if os(macOS)
        scroll
            .frame(maxHeight: Self.mostTextHeight)
            .fixedSize(horizontal: false, vertical: true)
        #else
        scroll
        #endif
    }

    private func writeTitle() {
        focus = .title
        titleVisits += 1
    }

    private func addSubtask() { focus = .subtask(model.addSubtask()) }

    /// Tab: through the texts to the row of properties, where the property keys work without Control, and round.
    private func moveFocus(back: Bool) {
        let fields = [NewTaskFocus.title, .description] + model.subtasks.map { .subtask($0.id) } + [.properties]
        let place = focus.flatMap(fields.firstIndex) ?? (back ? 0 : fields.count - 1)
        focus = fields[(place + (back ? fields.count - 1 : 1)) % fields.count]
    }
}

/// What can have the keyboard focus in the dialog.
enum NewTaskFocus: Hashable {
    case title
    case description
    case subtask(NewTaskModel.Subtask.ID)
    /// The row of properties as a whole.
    case properties
}

#if os(macOS)
extension View {
    /// The width, the edge and the shadow of the dialog over other content.
    func floats() -> some View {
        clipShape(RoundedRectangle(cornerRadius: Radius.sheet))
            .overlay { RoundedRectangle(cornerRadius: Radius.sheet).strokeBorder(ColorRole.sheetEdge.color) }
            .shadow(color: ColorRole.shadowSheet.color, radius: Spacing.xxLarge, y: Spacing.medium)
            .frame(maxWidth: NewTaskDialog.width)
    }
}
#endif

extension View {
    /// Shows the new-Task dialog while there is a model for it: on the Mac over this view, on the iPhone as a sheet
    /// over the whole app. The model is set to nil when the dialog closes.
    func newTaskDialog(_ model: Binding<NewTaskModel?>) -> some View {
        #if os(macOS)
        modifier(NewTaskPresentation(model: model))
        #else
        background { NewTaskSheet(model: model).accessibilityHidden(true) }
        #endif
    }
}

#if os(macOS)
private struct NewTaskPresentation: ViewModifier {
    @Binding var model: NewTaskModel?

    private static let top: CGFloat = 96

    func body(content: Content) -> some View {
        // Without an animation: it is opened from the keyboard many times a day.
        content.overlay {
            if let model {
                ZStack(alignment: .top) {
                    ColorRole.overlay.color
                        .ignoresSafeArea()  // Also behind the toolbar.
                        .contentShape(Rectangle())
                        .onTapGesture { model.leave() }
                        .accessibilityHidden(true)
                    NewTaskDialog(model: model) { if self.model === model { self.model = nil } }
                        .id(ObjectIdentifier(model))
                        .floats()
                        .padding(.horizontal, Spacing.xxLarge)
                        .padding(.top, Self.top)
                        .accessibilityAddTraits(.isModal)
                }
            }
        }
    }
}
#endif
