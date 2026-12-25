import OrganaiserDesign
import SwiftUI
import WidgetKit

struct LaunchWidgetEntry: TimelineEntry {
    let date: Date
}

/// A widget never changes: one entry, no updates.
struct LaunchWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchWidgetEntry {
        LaunchWidgetEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (LaunchWidgetEntry) -> Void) {
        completion(LaunchWidgetEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchWidgetEntry>) -> Void) {
        completion(Timeline(entries: [LaunchWidgetEntry(date: .now)], policy: .never))
    }
}

/// A widget that is one big button.
struct LaunchWidgetView: View {
    let title: LocalizedStringKey
    /// In a circle on the Lock Screen.
    let symbol: String
    /// On the Home Screen.
    let largeSymbol: String
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: symbol)
                    .font(.title2)
            }
            .accessibilityLabel(title)
            .containerBackground(.clear, for: .widget)
        default:
            VStack(spacing: 8) {
                Image(systemName: largeSymbol)
                    .font(SymbolRole.widgetGlyph.font)
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.headline)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}
