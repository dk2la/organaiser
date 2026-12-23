import OrganaiserCore

/// What the filter menu shows at one time. A menu that closes keeps its last one while it fades out.
struct FilterMenuContent: Equatable {
    let title: String
    let prompt: String
    let text: String
    let entries: [FilterMenuModel.Entry]
    let highlightedID: FilterMenuModel.Entry.ID?
    let offersSearch: Bool
    let asksForDay: Bool
    let canGoBack: Bool
    let emptyText: String

    @MainActor
    init(_ model: FilterMenuModel) {
        title = model.title
        prompt = model.prompt
        text = model.text
        entries = model.entries
        highlightedID = model.highlightedID
        offersSearch = model.offersSearch
        asksForDay = model.asksForDay
        canGoBack = model.canGoBack
        emptyText = model.emptyText
    }
}
