import AppIntents
import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import WidgetKit

/// The iPhone widget extension: ways to start a Capture without first opening the app.
@main
struct OrganaiserWidgets: WidgetBundle {
    var body: some Widget {
        CaptureWidget()
        CaptureControl()
    }
}

/// A Control Center (and Lock Screen, Action Button) control that starts a Capture.
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dk2la.organaiser.capture-control") {
            ControlWidgetButton(action: StartCaptureIntent()) {
                Label("Capture", systemImage: "mic")
            }
        }
        .displayName("Capture")
        .description("Start a Capture in Organaiser.")
    }
}

/// A Home Screen (and Lock Screen) widget: tapping it opens the Capture link, which starts a Capture.
struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.dk2la.organaiser.capture-widget", provider: CaptureWidgetProvider()) { _ in
            CaptureWidgetView()
                .widgetURL(CaptureLink.url)
        }
        .configurationDisplayName("Capture")
        .description("Tap to start a Capture.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct CaptureWidgetEntry: TimelineEntry {
    let date: Date
}

/// The widget never changes: one entry, no updates.
struct CaptureWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureWidgetEntry {
        CaptureWidgetEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (CaptureWidgetEntry) -> Void) {
        completion(CaptureWidgetEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureWidgetEntry>) -> Void) {
        completion(Timeline(entries: [CaptureWidgetEntry(date: .now)], policy: .never))
    }
}

struct CaptureWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.title2)
            }
            .accessibilityLabel("Capture")
            .containerBackground(.clear, for: .widget)
        default:
            VStack(spacing: 8) {
                Image(systemName: "mic.circle.fill")
                    .font(SymbolRole.widgetGlyph.font)
                    .foregroundStyle(.tint)
                Text("Capture")
                    .font(.headline)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        }
    }
}
