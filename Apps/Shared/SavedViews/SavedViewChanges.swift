import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Save and Reset while the open Saved view has changes that are not saved. Stands at the end of the filter bar.
struct SavedViewChanges: View {
    let actions: TaskActionsModel
    private var tracker: TrackerModel { actions.tracker }

    /// On the iPhone the note stands over the buttons, to leave the filter some room.
    private var layout: AnyLayout {
        #if os(macOS)
        AnyLayout(HStackLayout(spacing: Spacing.medium))
        #else
        AnyLayout(VStackLayout(alignment: .trailing, spacing: Spacing.xSmall))
        #endif
    }

    var body: some View {
        if tracker.hasUnsavedViewChanges {
            layout {
                if tracker.savedViewChangedMeanwhile {
                    Text("Also changed elsewhere")
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                        .help("Save replaces the other version of this view, Reset shows it.")
                }
                HStack(spacing: Spacing.medium) {
                    Button("Reset") { actions.perform(.resetView) }
                        .help("Show the view as it is saved")
                    Button("Save") { actions.perform(.saveViewChanges) }
                        .help("Save the changes to this view on all your devices")
                }
            }
            .font(TextRole.callout.font)
            #if os(macOS)
            .controlSize(.small)
            #else
            .buttonStyle(.bordered)
            #endif
            .lineLimit(1)
            .fixedSize()
        }
    }
}

/// Says which Projects the open view asks for are in Trash or gone. Stands over the Tasks.
struct MissingProjectsNotice: View {
    let tracker: TrackerModel

    var body: some View {
        if !tracker.missingProjects.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    ForEach(tracker.missingProjects, id: \.self) { Text($0.text) }
                }
                .foregroundStyle(ColorRole.text.color)
            }
            .font(TextRole.callout.font)
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
