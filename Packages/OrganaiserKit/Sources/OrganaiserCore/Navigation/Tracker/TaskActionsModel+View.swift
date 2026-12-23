/// The menus that narrow down and arrange the open view.
extension TaskActionsModel {
    /// The menu that adds a filter or edits a part of one; nil while it is closed.
    public var filterMenu: FilterMenuModel? { openedFilterMenu?.step == nil ? nil : openedFilterMenu }

    /// Opens the filter menu, to add a filter or at the part of the filter bar that was clicked.
    public func openFilterMenu(at step: FilterMenuModel.Step = .add) {
        update()
        guard !search.isSearching else {
            notice = "Search looks through all Tasks. Close it to filter the view."
            return
        }
        closeMenu()
        closeViewMenus()
        isOpeningMenu = true
        let options = tracker.options
        enqueue { [self] in
            defer { isOpeningMenu = false }
            await options.load()  // The names and values to choose from as they are now.
            if let message = options.errorMessage { tracker.errorMessage = message }
            guard isOpeningMenu, options.properties != nil, tracker.options === options else { return }
            let menu = FilterMenuModel(options: options)
            menu.open(step)
            openedFilterMenu = menu
        }
    }

    public func closeFilterMenu() {
        openedFilterMenu?.close()
        openedFilterMenu = nil
    }

    /// Shows or hides the display options.
    public func toggleDisplayOptions() {
        let isShown = isShowingDisplayOptions
        closeMenu()
        closeViewMenus()
        isShowingDisplayOptions = !isShown && !search.isSearching
    }

    func closeViewMenus() {
        closeFilterMenu()
        isShowingDisplayOptions = false
    }

    /// Whether the user looks at a list or board, not at a Task or another Area.
    public var isInOverview: Bool { navigator.selectedArea == .tracker && navigator.path.isEmpty }
}
