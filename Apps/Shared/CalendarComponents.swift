import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Calendar's header (prototype `.toolbar`): the shown dates, the legend (Mac), the previous,
/// today and next buttons and New Event. Shared by the week and month views.
struct CalendarHeader: View {
    let title: String
    let unit: String
    let calendars: [CalendarInfo]
    let canCreateEvents: Bool
    let showPrevious: () -> Void
    let showToday: () -> Void
    let showNext: () -> Void
    let newEvent: () -> Void

    var body: some View {
        #if os(macOS)
        HStack(spacing: Spacing.medium) {
            Text(title)
                .font(TextRole.headline.font)
                .foregroundStyle(ColorRole.textSecondary.color)
            Spacer(minLength: Spacing.large)
            CalendarLegend(calendars: calendars)
            navigationButtons
                .buttonStyle(.bordered)
            NewEventButton(isEnabled: canCreateEvents, action: newEvent)
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
        #else
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(spacing: Spacing.xLarge) {
                navigationButtons
                Spacer()
                NewEventButton(isEnabled: canCreateEvents, action: newEvent)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            Text(title)
                .font(TextRole.largeTitle.font.weight(.bold))
                .foregroundStyle(ColorRole.text.color)
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
        #endif
    }

    @ViewBuilder private var navigationButtons: some View {
        Button(action: showPrevious) {
            Label("Previous \(unit)", systemImage: "chevron.left")
        }
        .screenShortcutOutsideTheMac(.showPrevious)
        Button(AppAction.showToday.title, action: showToday)
            .labelStyle(.titleOnly)
            .screenShortcutOutsideTheMac(.showToday)
        Button(action: showNext) {
            Label("Next \(unit)", systemImage: "chevron.right")
        }
        .screenShortcutOutsideTheMac(.showNext)
    }
}

/// Why the Calendar is empty and how to grant access (prototype `.denied`). Shared by the week and
/// month views.
struct CalendarAccessView: View {
    let authorization: CalendarAuthorization
    /// Shows the system prompt (only offered while access is not determined).
    let requestAccess: () async -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: Spacing.large) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(TextRole.largeTitle.font)
                .foregroundStyle(ColorRole.textSecondary.color)
                .accessibilityHidden(true)
            Text("Organaiser can’t see your calendars")
                .font(TextRole.title3.font.weight(.semibold))
                .foregroundStyle(ColorRole.text.color)
            Text(message)
                .font(TextRole.body.font)
                .foregroundStyle(ColorRole.textSecondary.color)
            switch authorization {
            case .notDetermined:
                Button("Allow Access") { _Concurrency.Task { await requestAccess() } }
                    .buttonStyle(.borderedProminent)
            case .denied:
                Button(Self.openSettingsTitle) {
                    if let url = Self.privacySettingsURL { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            case .restricted, .granted:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .lineSpacing(Spacing.tiny)
        .frame(maxWidth: 420)
        .padding(Spacing.xxLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var message: String {
        switch authorization {
        case .denied:
            "Calendar access was denied, so no Events can be shown. Your Events stay in your external "
                + "calendars (iCloud, Google); Organaiser only reads and writes them with your permission."
        case .notDetermined, .restricted, .granted:
            CommandError.calendarAccess(authorization).localizedDescription
        }
    }

    private static var openSettingsTitle: String {
        #if os(macOS)
        "Open System Settings and allow access"
        #else
        "Open Settings and allow access"
        #endif
    }

    private static var privacySettingsURL: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}

extension Event {
    /// The title, or "New Event" while it has none.
    var shownTitle: String { title.isEmpty ? "New Event" : title }

    /// The Event's time span, such as "9:00–10:00", for its block.
    var shownTimeSpan: String {
        "\(start.formatted(date: .omitted, time: .shortened))–\(end.formatted(date: .omitted, time: .shortened))"
    }
}
