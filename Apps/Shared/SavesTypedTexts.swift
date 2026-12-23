import OrganaiserCore
import SwiftUI

extension View {
    /// Saves what the user has typed on this page when it closes and when the app quits. On the iPhone the changed texts
    /// are saved as the user leaves the app: it may end there without another word. It belongs on the whole page: a part
    /// of a form can also disappear by being scrolled away.
    func savesTypedTexts(of model: some SavesTypedTexts) -> some View {
        modifier(TypedTextsSaver(model: model))
    }

    #if os(macOS)
    /// The app quits without closing its pages, so what was typed last on this one is saved here. Waiting does not
    /// block the command layer, which never needs the main thread; the limit is for a disk that does not answer.
    func savesBeforeQuitting(_ model: some SavesTypedTexts) -> some View {
        onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            guard let save = model.savingBeforeQuitting else { return }
            let saved = DispatchSemaphore(value: 0)
            _Concurrency.Task.detached {
                await save()
                saved.signal()
            }
            _ = saved.wait(timeout: .now() + 2)
        }
    }
    #endif

    /// For a field that wraps, where Return would start a new line: a typed or pasted line break becomes a space,
    /// and Return at the end ends the text.
    /// - Parameter stored: a text with line breaks that is stored, by an Agent, stays as it is until the user edits it.
    func endsOnReturn(
        _ text: Binding<String>, stored: String = "", perform onReturn: @escaping () -> Void
    ) -> some View {
        onChange(of: text.wrappedValue) { old, new in
            guard new != stored, new.contains(where: \.isNewline) else { return }
            let isReturn = new.filter { !$0.isNewline } == old
            text.wrappedValue = isReturn
                ? old : new.split(whereSeparator: \.isNewline).joined(separator: " ")
            if isReturn { onReturn() }
        }
    }
}

extension View {
    /// For a field with a text of several lines, where Return is a new line and not the end.
    func startsNewLineOnReturn() -> some View {
        onKeyPress(.return) {
            #if os(macOS)
            NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
            return .handled
            #else
            return .ignored
            #endif
        }
    }
}

extension ScenePhase {
    /// Whether a field that loses the focus now loses it because the user leaves the app, and not the field. Then
    /// `savesTypedTexts(of:)` saves what is complete. The Mac app keeps the focus.
    var isLeavingApp: Bool {
        #if os(macOS)
        false
        #else
        self != .active
        #endif
    }
}

private struct TypedTextsSaver<Model: SavesTypedTexts>: ViewModifier {
    let model: Model
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onDisappear { _Concurrency.Task { await model.saveTexts() } }
            #if os(macOS)
            .savesBeforeQuitting(model)
            #else
            .onChange(of: scenePhase) {
                if scenePhase != .active { _Concurrency.Task { await model.saveChangedTexts() } }
            }
            #endif
    }
}
