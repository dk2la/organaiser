import OrganaiserDesign
import SwiftUI
import Testing

/// The red Capture button: in the Mac sidebar (prototype `.capbtn`) and floating above the iPhone tab bar
/// (prototype `.pcap`). Same red and label on both.
struct CaptureButtonStyleTests {
    @Test(arguments: [CaptureButtonPlacement.sidebar(hint: "⌥⇧Space"), .floating])
    func bothPlacementsAreTheRedCaptureButton(placement: CaptureButtonPlacement) {
        let style = CaptureButtonStyle.style(for: placement)
        #expect(style.fill == .capture)
        #expect(style.label == .onCapture)
        #expect(style.title == "Capture")
        #expect(style.symbol == "mic.fill")
        #expect(style.font.weight == .semibold)
    }

    @Test func sidebarButtonShowsTheHotkeyHint() {
        let style = CaptureButtonStyle.style(for: .sidebar(hint: "⌥⇧Space"))
        #expect(style.hint == "⌥⇧Space")
        #expect(style.shape == .rounded(cornerRadius: 9))
        #expect(style.shadow == nil)
        #expect(style.fillsWidth)
    }

    @Test func sidebarButtonWithoutAHotkeyShowsNoHint() {
        #expect(CaptureButtonStyle.style(for: .sidebar(hint: nil)).hint == nil)
        #expect(CaptureButtonStyle.style(for: .sidebar(hint: "")).hint == nil)
    }

    @Test func floatingButtonIsACapsuleWithAGlow() {
        let style = CaptureButtonStyle.style(for: .floating)
        #expect(style.shape == .capsule)
        #expect(style.height == 50)
        #expect(style.shadow == .captureShadow)
        #expect(style.hint == nil)
        #expect(!style.fillsWidth)
    }
}
