/**
 * File: ToolbarAcrossSplitHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Hosted test of an iPad window's toolbar as a split opens: a note's buttons stay in the bar while the new
 *              side reads its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(iOS)
import XCTest
import os
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Seen in the iPad simulator on 2026-12-24: Split Right took Draw, the view control and Inspector out of the bar for about
/// a fifth of a second, until the new side had its note (HUNT-1255). Nothing here plays sound.
///
/// The bar is looked at in pictures of the window. Its items are no measure of what is on the screen: as the new side's
/// note arrives they are empty for a turn of the run loop or two, while a film of the simulator showed every button in
/// every frame (10 splits, 2026-12-25). The note's file is held for a moment, as a small one is read before the first
/// picture of the new side.
@MainActor
final class ToolbarAcrossSplitHostedTests: SettingsHostedTestCase {
    func testANotesToolbarStaysWhileTheNewSideReadsItsFile() async throws {
        guard !isPhone else { return }
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        let vault = try TemporaryVault.make(prefix: "ToolbarAcrossSplit", files: ["Filters.md": "# Filters\n\nA filter lets some frequencies through.\n"], for: self)
        try await workspace.openFolderAsVault(vault.root)
        await workspace.open(try VaultPath("Filters.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1_194, height: 834), horizontalSizeClass: .regular)
        try await requireBarItem(titled: "Inspector", in: controller, "the note's Inspector button is in the bar")

        let window = try XCTUnwrap(window)
        try await waitUntil("the buttons are on the screen") { (BarButtonsPicture(of: window)?.darkPixels.count ?? 0) > 200 }
        let buttons = try XCTUnwrap(BarButtonsPicture(of: window))
        let heldFile = HeldFile(at: try VaultPath("Filters.md").url(in: vault.root))
        defer { heldFile.letGo() }
        try await waitUntil("the note's file is held") { heldFile.isHeld }

        workspace.splitRight()
        let newTab = workspace.layout.focusedGroup.activeTab
        XCTAssertEqual(newTab.path?.rawValue, "Filters.md", "Split Right shows the note on the new side")
        XCTAssertNil(workspace.document(for: newTab.id).loadedPath, "The new side has not read its file yet")

        let watch = BarWatch(for: buttons, in: window)
        defer { watch.stop() }
        try await waitUntil("the bar is looked at while the new side waits") { watch.looks.count >= 20 }
        XCTAssertNil(workspace.document(for: newTab.id).loadedPath, "The new side waits for the held file")
        heldFile.letGo()
        try await waitUntil("the new side has its note", timeoutSeconds: 15) { workspace.document(for: newTab.id).loadedPath != nil }
        let looksBeforeTheNote = watch.looks.count
        try await waitUntil("the bar is looked at with the note there") { watch.looks.count >= looksBeforeTheNote + 20 }
        XCTAssertGreaterThan(watch.looks.min() ?? 0, 0.8, "The buttons left the bar: \(watch.looks)")
    }
}

/// How much of the bar's buttons is in the picture (1 for all of it) after each turn of the run loop, when Core Animation has
/// taken what goes on the screen.
@MainActor
private final class BarWatch {
    private(set) var looks: [Double] = []
    private var observer: CFRunLoopObserver?

    init(for buttons: BarButtonsPicture, in window: UIWindow) {
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let picture = BarButtonsPicture(of: window) else { return }
                self?.looks.append(buttons.shareShown(in: picture))
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func stop() { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
}

/// A file another writer holds under file coordination, so nothing reads it until it is let go, after ten seconds at most.
private final class HeldFile: Sendable {
    private let release = DispatchSemaphore(value: 0)
    private let held = OSAllocatedUnfairLock(initialState: false)
    var isHeld: Bool { held.withLock { isHeld in isHeld } }

    init(at location: URL) {
        DispatchQueue.global().async { [release, held] in
            NSFileCoordinator().coordinate(writingItemAt: location, options: [], error: nil) { _ in
                held.withLock { isHeld in isHeld = true }
                _ = release.wait(timeout: .now() + 10)
            }
        }
    }

    func letGo() { release.signal() }
}

/// The dark pixels of the bar's trailing end, where the view control, Inspector and More stay as Undo and Redo leave the bar.
@MainActor
private struct BarButtonsPicture {
    let darkPixels: Set<Int>

    init?(of window: UIWindow) {
        let size = CGSize(width: 240, height: 80)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // What is on the screen now, not what the next update brings.
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(x: size.width - window.bounds.width, y: 0, width: window.bounds.width, height: window.bounds.height),
                                 afterScreenUpdates: false)
        }
        let width = Int(size.width), height = Int(size.height)
        var brightness = [UInt8](repeating: 0, count: width * height)
        guard let image = picture.cgImage,
              let context = CGContext(data: &brightness, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        darkPixels = Set(brightness.indices.filter { index in brightness[index] < 140 })
    }

    /// How much of these buttons `picture` shows in their places.
    func shareShown(in picture: BarButtonsPicture) -> Double {
        darkPixels.isEmpty ? 0 : Double(darkPixels.intersection(picture.darkPixels).count) / Double(darkPixels.count)
    }
}
#endif
