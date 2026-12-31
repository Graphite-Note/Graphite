/**
 * File: FormerPostgreSQLMirrorRowMacTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Settings › Core Plugins on the Mac has one more row on a device that used the PostgreSQL Mirror.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class FormerPostgreSQLMirrorRowMacTests: XCTestCase {
    func testOnlyADeviceThatUsedTheMirrorHasTheRow() throws {
        let freshDevice = try IsolatedWorkspaceDevice.make(for: self)
        let usedDevice = try IsolatedWorkspaceDevice.make(for: self)
        usedDevice.defaults.set(["postgreSQLMirror"], forKey: "GraphiteEnabledCorePlugins")

        let heightWithoutTheRow = try pageHeight(on: freshDevice, pictureName: "Core Plugins")
        let heightWithTheRow = try pageHeight(on: usedDevice, pictureName: "Core Plugins with the PostgreSQL Mirror row")

        XCTAssertGreaterThan(heightWithTheRow, heightWithoutTheRow + 30, "A title and its explanation.")
        XCTAssertLessThan(heightWithTheRow, heightWithoutTheRow + 100, "One row.")
    }

    /// The height of everything the page scrolls through. The end of the page is attached as a picture.
    private func pageHeight(on device: IsolatedWorkspaceDevice, pictureName: String) throws -> CGFloat {
        let workspace = device.makeWorkspace()
        let hosting = NSHostingView(rootView: CorePluginsSettingsPage(workspace: workspace, preferences: workspace.preferences).formStyle(.grouped))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        defer { window.close() }
        hosting.layoutSubtreeIfNeeded()
        let scrollView = try XCTUnwrap(Self.scrollViews(in: hosting).first, "The page scrolls.")
        let page = try XCTUnwrap(scrollView.documentView)
        page.scroll(NSPoint(x: 0, y: page.isFlipped ? page.bounds.height : 0))
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        let picture = NSImage(size: hosting.bounds.size)
        picture.addRepresentation(bitmap)
        let attachment = XCTAttachment(image: picture)
        attachment.name = pictureName
        add(attachment)
        return page.bounds.height
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        ((view as? NSScrollView).map { scrollView in [scrollView] } ?? []) + view.subviews.flatMap(scrollViews(in:))
    }
}
#endif
