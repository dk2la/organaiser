import AppIntents
import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import WidgetKit

/// The iPhone widget extension: ways to start a Capture or write a new Task without first finding the app.
@main
struct OrganaiserWidgets: WidgetBundle {
    var body: some Widget {
        CaptureWidget()
        CaptureControl()
        NewTaskWidget()
        NewTaskControl()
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

/// A Control Center (and Lock Screen, Action Button) control that opens the dialog for a new Task.
struct NewTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dk2la.organaiser.new-task-control") {
            ControlWidgetButton(action: NewTaskIntent()) {
                Label("New Task", systemImage: "plus")
            }
        }
        .displayName("New Task")
        .description("Write a new Task in Organaiser.")
    }
}

/// A Home Screen (and Lock Screen) widget: tapping it opens the Capture link, which starts a Capture.
struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.dk2la.organaiser.capture-widget", provider: LaunchWidgetProvider()) { _ in
            LaunchWidgetView(title: "Capture", symbol: "mic.fill", largeSymbol: "mic.circle.fill")
                .widgetURL(LaunchLink.capture.url)
        }
        .configurationDisplayName("Capture")
        .description("Tap to start a Capture.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

/// A Home Screen (and Lock Screen) widget: tapping it opens the link to the dialog for a new Task.
struct NewTaskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.dk2la.organaiser.new-task-widget", provider: LaunchWidgetProvider()) { _ in
            LaunchWidgetView(title: "New Task", symbol: "plus", largeSymbol: "plus.circle.fill")
                .widgetURL(LaunchLink.newTask.url)
        }
        .configurationDisplayName("New Task")
        .description("Tap to write a new Task.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}
