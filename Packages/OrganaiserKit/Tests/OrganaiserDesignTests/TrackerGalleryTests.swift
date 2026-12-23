import Foundation
import ImageIO
import OrganaiserDesign
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// Draws the Tracker's building blocks to PNG files for looking at them. It runs only when `GALLERY_DIR`
/// names a folder:
///
///     GALLERY_DIR=/path swift test --package-path Packages/OrganaiserKit --filter TrackerGalleryTests
///
/// For the iPhone: `TEST_RUNNER_GALLERY_DIR=/path xcodebuild test …` on a simulator.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GALLERY_DIR"] != nil))
struct TrackerGalleryTests {
    #if os(macOS)
    @Test(arguments: [ColorScheme.light, .dark])
    func mac(scheme: ColorScheme) throws {
        try draw(IconGallery(), "icons", width: 240, scheme)
        try draw(ListGallery(), "list", width: 820, scheme)
        try draw(ListGallery(), "list-narrow", width: 480, scheme)
        try draw(BoardGallery(), "board", width: 820, scheme)
        try draw(SidebarGallery(), "sidebar", width: 220, scheme)
    }
    #else
    @Test(arguments: [ColorScheme.light, .dark])
    func iPhone(scheme: ColorScheme) throws {
        try draw(IconGallery(), "icons", width: 393, scheme)
        try draw(ListGallery(), "list", width: 393, scheme)
        try draw(BoardGallery(columns: 1), "board", width: 393, scheme)
        try draw(SidebarGallery(), "sidebar", width: 393, scheme)
        try draw(ListGallery().dynamicTypeSize(.accessibility2), "list-large-text", width: 393, scheme)
        try draw(BoardGallery(columns: 1).dynamicTypeSize(.accessibility2), "board-large-text", width: 393, scheme)
    }
    #endif

    private func draw(_ view: some View, _ name: String, width: CGFloat, _ scheme: ColorScheme) throws {
        let directory = try #require(ProcessInfo.processInfo.environment["GALLERY_DIR"])
        let renderer = ImageRenderer(content: view
            .frame(width: width)
            .background(ColorRole.background.color)
            .environment(\.colorScheme, scheme)
            .environment(\.locale, Fixtures.locale))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let platform = DesignPlatform.current == .mac ? "mac" : "iphone"
        let file = URL(filePath: directory)
            .appending(path: "\(platform)-\(name)-\(scheme == .dark ? "dark" : "light").png")
        let destination = try #require(
            CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}
