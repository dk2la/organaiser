import Foundation
import OrganaiserCore
import SwiftUI

/// What a row of the list of Notes shows (redesign prototype `.n`), as text.
public struct NoteRowContent: Hashable, Sendable {
    public var title: String
    /// When the Note changed: "Now", the time today, or the day.
    public var time: String
    /// The Project key and the start of the text, on one line.
    public var details: String

    public init(_ note: Note, projectKey: String?, now: Date, days: RelativeDays) {
        title = note.title.isEmpty ? "New note" : note.title
        time = now.timeIntervalSince(note.updatedAt) < 60 ? "Now" : days.moment(note.updatedAt)
        let snippet = NoteSnippet.text(of: note.body)
        details = [projectKey, snippet.isEmpty ? "No text yet" : snippet].compactMap(\.self).joined(separator: " · ")
    }
}

/// One Note in the list (`.n`): 57 points on the Mac, with the lines as high as in the prototype. The open Note is on
/// the soft surface of a highlighted row, and a marked one has a frame.
public struct NoteRow: View {
    private let content: NoteRowContent
    private let isOpen: Bool
    private let isMarked: Bool
    @State private var isHovered = false

    public init(_ content: NoteRowContent, isOpen: Bool = false, isMarked: Bool = false) {
        self.content = content
        self.isOpen = isOpen
        self.isMarked = isMarked
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Self.lineSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(content.title)
                    .font(TextRole.body.font.weight(.medium))
                    .foregroundStyle(ColorRole.text.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(content.time)
                    .font(Self.detailsFont)
            }
            .frame(height: Self.titleHeight)
            Text(content.details)
                .font(Self.detailsFont)
                .frame(height: Self.detailsHeight)
        }
        .foregroundStyle(ColorRole.textSecondary.color)
        .lineLimit(1)
        .padding(.vertical, Self.verticalPadding)
        #if os(macOS)
        .padding(.horizontal, 10)
        .rowSurface(isOn: isOpen, isHovered: isHovered)
        .overlay {
            if isMarked {
                RoundedRectangle(cornerRadius: Radius.control).strokeBorder(ColorRole.accent.color, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen || isMarked ? .isSelected : [])
    }

    private static let detailsFont = NoteStyle.for(.current).snippetFont.font
    #if os(macOS)
    private static let titleHeight: CGFloat? = 21
    private static let detailsHeight: CGFloat? = 18.75
    private static let lineSpacing: CGFloat = 1
    private static let verticalPadding: CGFloat = 8
    #else
    // The type grows with the user's text size.
    private static let titleHeight: CGFloat? = nil
    private static let detailsHeight: CGFloat? = nil
    private static let lineSpacing: CGFloat = Spacing.tiny
    private static let verticalPadding: CGFloat = Spacing.xSmall
    #endif
}
