import OrganaiserCore
import SwiftUI

extension View {
    /// Saves what the user has typed on this page, or this part of one, when it closes and when the app quits. On the
    /// iPhone the changed texts are saved as the user leaves the app: it may end there without another word.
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
    func endsOnReturn(_ text: Binding<String>, perform onReturn: @escaping () -> Void) -> some View {
        onChange(of: text.wrappedValue) { old, new in
            guard new.contains(where: \.isNewline) else { return }
            let isReturn = new.filter { !$0.isNewline } == old
            text.wrappedValue = isReturn
                ? old : new.split(whereSeparator: \.isNewline).joined(separator: " ")
            if isReturn { onReturn() }
        }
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
