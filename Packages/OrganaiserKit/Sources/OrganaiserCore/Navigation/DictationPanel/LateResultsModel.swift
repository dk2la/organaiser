import Observation

/// The card in the corner of the screen, without any UI: Notes that were dictated over other apps and whose text or
/// Tasks and Events arrived only after the panel was closed. Several share one card. It never keeps anything itself:
/// when it goes away, everything is still under the Notes.
@MainActor
@Observable
public final class LateResultsModel {
    /// The Notes on the card, the latest first. There is no card without one.
    public private(set) var pages: [NotePageModel] = []
    /// Whether the user looks at this Note already, so that nothing has to tell about it; the app sets it.
    @ObservationIgnored public var isSeen: @MainActor (Note.ID) -> Bool = { _ in false }

    /// The Notes whose result is still to come.
    @ObservationIgnored private var awaited: [Note.ID] = []
    @ObservationIgnored private let commands: CommandLayer
    @ObservationIgnored private var following: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var changing: _Concurrency.Task<Void, Never>?

    init(commands: CommandLayer) { self.commands = commands }

    /// How many Tasks and Events are not added yet.
    public var countLeft: Int { pages.reduce(0) { $0 + $1.found.countLeft } }
    /// Whether there was something to add, and it all is.
    public var isAllAdded: Bool { countLeft == 0 && pages.contains { !$0.found.rows.isEmpty } }

    /// Shows this Note on the card as soon as AI is done with it.
    func wait(for note: Note.ID) {
        guard !awaited.contains(note) else { return }
        awaited.append(note)
        follow()
    }

    /// Takes the Note off the card, or never puts it there.
    func forget(_ note: Note.ID) {
        awaited.removeAll { $0 == note }
        pages.removeAll { $0.noteID == note }
        stopIfDone()
    }

    /// The user closed the card, or it was there long enough.
    public func close() {
        pages = []
        stopIfDone()
    }

    /// Creates the Task or the Event of this row.
    public func add(_ row: NoteFindingsModel.Row.ID, in page: NotePageModel) { enqueue { await page.found.add(row) } }

    /// Creates everything on the card.
    public func addAll() {
        enqueue { [self] in for page in pages { await page.found.addAll() } }
    }

    // MARK: Following what is stored

    private func follow() {
        guard following == nil else { return }
        following = _Concurrency.Task { [weak self, commands] in
            await commands.follow { await self?.look() }
        }
    }

    private func stopIfDone() {
        guard awaited.isEmpty, pages.isEmpty else { return }
        following?.cancel()
        following = nil
    }

    /// Looks whether something has arrived, and shows the Notes on the card as they are now.
    func look() async {
        for id in awaited {
            guard let stored = try? await commands.execute(GetDictation(note: id), as: .user) else { continue }
            switch stored.capture.status {
            case .queued, .transcribed: continue
            case .processed, .failed, .transcriptionFailed: break
            }
            let page = NotePageModel(commands: commands, noteID: id)
            await page.refresh()
            guard let place = awaited.firstIndex(of: id) else { continue }
            awaited.remove(at: place)
            if page.isLoaded, !page.isGone, !isSeen(id) { pages.insert(page, at: 0) }
        }
        for page in pages { await page.refresh() }
        pages.removeAll(where: \.isGone)
        stopIfDone()
    }

    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let last = changing
        changing = _Concurrency.Task {
            await last?.value
            await change()
        }
    }

    func settle() async { await changing?.value }
}
