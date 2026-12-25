/// What changes Notes, or finds something in them. Each change is one entry in the Activity log.
extension NoteListModel {
    /// Moves Notes to Trash as one change, the open one with everything written so far, and opens the next one that
    /// stays. Returns how many went there.
    @discardableResult
    public func moveToTrash(_ ids: [Note.ID]) async -> Int {
        guard await savesOpenNote(ifIn: ids) else { return 0 }
        let open = page.flatMap { ids.contains($0.noteID) ? $0 : nil }
        let stored = ids.filter { id in id == open?.noteID ? open?.isStored == true : true }
        let listed = shownNotes
        if !stored.isEmpty {
            guard await run(DeleteNotes(stored)) else { return 0 }
            trashed.formUnion(stored)
        }
        marks.subtract(ids)
        // The change may have been seen already, and the next Note opened.
        if let open, page === open { show(neighbor(of: open.noteID, in: listed, without: Set(ids))) }
        await refresh()
        return stored.count
    }

    /// Puts Notes into a Project as one change, or takes them out of theirs. The open Note stays open, also when the
    /// filter hides it now. Returns whether it succeeded.
    @discardableResult
    public func setProject(_ ids: [Note.ID], key: String?) async -> Bool {
        guard await savesOpenNote(ifIn: ids) else { return false }
        if let page, ids == [page.noteID], !page.isStored {
            await page.setProject(key: key)
            return true
        }
        guard await run(SetNotesProject(ids, projectKey: key)) else { return false }
        await refresh()
        return true
    }

    /// Looks for Tasks and Events in the Notes, one after the other. Returns a message when what is under the open Note
    /// does not tell what came of it.
    public func find(in ids: [Note.ID]) async -> String? {
        if let page, ids == [page.noteID] {
            guard await page.find() == .nothing else { return nil }
            return page.found.rows.isEmpty ? "Nothing to turn into Tasks yet" : "Nothing new to add"
        }
        var count = 0
        for id in ids {
            let page = page.flatMap { $0.noteID == id ? $0 : nil }
            let findings = page?.found ?? NoteFindingsModel(commands: commands, noteID: id)
            let outcome = if let page { await page.find() } else { await findings.find() }
            switch outcome {
            case .found(let found): count += found
            // It will fail for the others too.
            case .failed: return findings.problem?.message
            case .nothing, nil: break
            }
        }
        return count == 0 ? "Nothing to turn into Tasks yet" : "\(count) found in \(ids.count) notes"
    }

    /// Saves what is written in the open Note before it changes with others. False when that failed; the page says why.
    private func savesOpenNote(ifIn ids: [Note.ID]) async -> Bool {
        guard let page, ids.contains(page.noteID) else { return true }
        await page.saveTexts()
        return page.isEmpty || !page.hasChanges
    }

    private func run(_ command: some Command) async -> Bool {
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
