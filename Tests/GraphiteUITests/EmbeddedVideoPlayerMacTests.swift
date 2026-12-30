/**
 * File: EmbeddedVideoPlayerMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A video embed that starts playing shows the system player on the Mac (HUNT-398): SwiftUI's VideoPlayer
 *              subclasses AVKit's AVPlayerView, and without AVKit linked the Swift runtime aborts as it builds it.
 *              A video Graphite cannot play is opened in the app the Mac has for it (HUNT-1608).
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import ObjectiveC
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// This file imports neither AVKit nor AVFoundation and names none of their types, so the test bundle links AVKit only
/// through GraphiteUI's own linker settings, as the app does: a GraphiteUI that stops linking AVKit aborts this test.
@MainActor
final class EmbeddedVideoPlayerMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    /// The crash of TestFlight's build 20261128.1856: "failed to demangle superclass of VideoPlayerView from mangled name
    /// 'So12AVPlayerViewC'" as soon as a video embed swapped its poster for the system player.
    func testAVideoEmbedThatIsPlayingShowsTheSystemsPlayerView() async throws {
        // No file is there, so nothing can be heard; the player is built whether the file plays or not.
        let location = try TemporaryVault.make(prefix: "EmbeddedVideo", for: self).root.appendingPathComponent("Clip.mp4")
        let mediaPlayers = ReadingMediaPlayers()
        // A video that started playing earlier: the embed shows the system player in place of its poster.
        _ = mediaPlayers.playback(for: location)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        // Swift owns the window; closing it in tearDown must not release it a second time.
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EmbeddedMediaPlayer(location: location)
            .environment(\.readingMediaPlayers, mediaPlayers)
            .frame(width: 480, height: 270))
        window.showInvisibly()
        windows.append(window)

        let playerViewClass: AnyClass = try XCTUnwrap(NSClassFromString("AVPlayerView"), "AVKit is loaded, so AVPlayerView is found.")
        try await waitUntil("the embed shows AVKit's player view") {
            Self.firstView(in: window.contentView) { view in view.isKind(of: playerViewClass) } != nil
        }
    }

    /// Notes the files this process asks the Mac to open in their app, until the test has ended, and opens none.
    private func noteOpenedFiles() throws -> OpenedFiles {
        let openedFiles = OpenedFiles()
        let openFile = try XCTUnwrap(class_getInstanceMethod(NSWorkspace.self, #selector(NSWorkspace.open(_:) as (NSWorkspace) -> (URL) -> Bool)))
        let noteFile: @convention(block) (NSWorkspace, NSURL) -> Bool = { _, location in
            MainActor.assumeIsolated { openedFiles.locations.append(location as URL) }
            return true
        }
        let systemsOpening = method_setImplementation(openFile, imp_implementationWithBlock(noteFile))
        addTeardownBlock { @MainActor in method_setImplementation(openFile, systemsOpening) }
        return openedFiles
    }

    @MainActor
    private final class OpenedFiles {
        var locations: [URL] = []
    }

    /// Open In… was a share link, which on the Mac opens no app.
    func testAVideoGraphiteCannotPlayIsOpenedInTheAppTheMacHasForIt() async throws {
        HostedAccessibility.turnOn(for: self)
        let openedFiles = try noteOpenedFiles()
        let location = try TemporaryVault.make(prefix: "UnplayableVideo", for: self).root.appendingPathComponent("Lecture.webm")
        try Data((0..<4_000).map { index in UInt8(truncatingIfNeeded: index &* 37) }).write(to: location)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: EmbeddedMediaPlayer(location: location).frame(width: 640, height: 200))
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)

        var openButton: HostedAccessibilityElement?
        try await waitUntil("the button is shown once the file was read") {
            openButton = HostedAccessibility.elements(in: hosting).first { element in element.isButton && element.label == "Open in Default App" }
            return openButton != nil
        }
        XCTAssertEqual(openedFiles.locations, [], "Nothing opens by itself.")
        XCTAssertTrue(try XCTUnwrap(openButton).press())
        try await waitUntil("the press has reached the button") { !openedFiles.locations.isEmpty }
        XCTAssertEqual(openedFiles.locations.map(\.standardizedFileURL), [location.standardizedFileURL], "The file itself, once.")
        // The Mac says which app that is; one without an app for WebM has none to name.
        if let application = NSWorkspace.shared.urlForApplication(toOpen: location) {
            XCTAssertNotEqual(Bundle(url: application)?.bundleIdentifier, "com.graphite.study", "Graphite would show the same notice again.")
        }
    }

    private static func firstView(in view: NSView?, where matches: (NSView) -> Bool) -> NSView? {
        guard let view else { return nil }
        if matches(view) { return view }
        for subview in view.subviews {
            if let match = firstView(in: subview, where: matches) { return match }
        }
        return nil
    }
}
#endif
