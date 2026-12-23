/**
 * File: CommandWMacTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Command-W in the Mac windows that have no tabs: the Guide, What's New, Settings and a film in full screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import ObjectiveC
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// The menu bar's Command-W is Close Tab, for the windows of notes. A window finds its own shortcut before the menu bar's.
@MainActor
final class CommandWMacTests: XCTestCase {
    private func letterW(with modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13))
    }

    /// The process of a test is never in front, so it has no key window of its own.
    private func makeKeyWindow(_ window: NSWindow) throws {
        let getter = try XCTUnwrap(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.keyWindow)))
        let answersWindow: @convention(block) (NSApplication) -> NSWindow? = { [weak window] _ in window }
        let systemsAnswer = method_setImplementation(getter, imp_implementationWithBlock(answersWindow))
        addTeardownBlock { @MainActor in method_setImplementation(getter, systemsAnswer) }
    }

    func testCommandWClosesAWindowWithoutTabs() async throws {
        // Closable: a window without a close button answers `performClose` with the Mac's alert sound.
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: Text("The Guide").frame(width: 300, height: 200).closesWindowWithCommandW("Close Guide"))
        window.showInvisibly()
        _ = NSApplication.shared
        try makeKeyWindow(window)

        try await waitUntil("⌘W closes the window", timeoutSeconds: 10) {
            window.contentView?.layoutSubtreeIfNeeded()
            return window.performKeyEquivalent(with: try letterW(with: .command))
        }
        XCTAssertFalse(window.isVisible)
    }

    func testTheGuidesAndWhatsNewsWindowsCloseWithCommandW() throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let scenes = GraphiteMacScenes(processServices: device.makeServices(), launchMode: .hostedTests)
        let sceneType = String(describing: type(of: scenes.body))
        XCTAssertEqual(sceneType.components(separatedBy: "ClosingWithCommandW").count - 1, 2, "The Guide's window and What's New's")
    }

    /// Close Tab leaves the tab behind the film alone, so ⌘W did nothing at all over a film. No file is there: nothing can be heard.
    func testCommandWClosesAFilmInFullScreen() throws {
        let folder = try TemporaryVault.make(prefix: "CommandWMacTests", for: self).root
        let playback = EmbeddedMediaPlayback(location: folder.appendingPathComponent("Clip.mp4"))
        let window = VideoFullScreenWindow(playback: playback)
        playback.fullScreenWindow = window
        window.showInvisibly()

        XCTAssertFalse(window.performKeyEquivalent(with: try letterW(with: [.command, .option])), "⌥⌘W is the menu bar's.")
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.performKeyEquivalent(with: try letterW(with: .command)))
        XCTAssertFalse(window.isVisible)
        XCTAssertNil(playback.fullScreenWindow)
        XCTAssertNotNil(playback.player.currentItem, "The embed's player is still there")
    }
}
#endif
