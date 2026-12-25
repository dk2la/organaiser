import Foundation
@testable import OrganaiserCore
import Testing

/// Starting a Capture from outside its screen (iPhone App Intent, widget, Control Center, Siri, Action Button): the
/// request waits until the screen takes it.
@MainActor
struct CaptureLauncherTests {
    @Test func theCaptureLinkIsOrganaiserColonCapture() {
        #expect(LaunchLink.capture.url.absoluteString == "organaiser://capture")
        #expect(LaunchLink.capture.matches(URL(string: "organaiser://capture")!))
        #expect(LaunchLink.capture.matches(URL(string: "ORGANAISER://Capture")!))
        #expect(!LaunchLink.capture.matches(URL(string: "organaiser://task/\(UUID().uuidString)")!))
        #expect(!LaunchLink.capture.matches(URL(string: "https://capture")!))
    }

    @Test func openingTheCaptureLinkRequestsAStartAndOtherLinksDoNot() {
        let launcher = Launcher(for: .capture)
        #expect(!launcher.open(URL(string: "organaiser://task/\(UUID().uuidString)")!))
        #expect(!launcher.hasPendingStart)

        #expect(launcher.open(LaunchLink.capture.url))
        #expect(launcher.hasPendingStart)
    }

    @Test func aRequestIsTakenOnce() {
        let launcher = Launcher(for: .capture)
        #expect(!launcher.takePendingStart())
        launcher.requestStart()
        #expect(launcher.takePendingStart())
        #expect(!launcher.takePendingStart())
    }
}
