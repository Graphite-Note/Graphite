/**
 * File: NotePageHeaderHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The cover and the icon above a note's title in Live Preview, in the app's own window on the iPad and
 *              iPhone simulators, upright and sideways: the text view hosts the header, makes room for it above the text,
 *              and draws the cover's picture. The iPad drew neither until 2026-12-11 (HUNT-411).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
#if canImport(GraphiteFixtures)
import GraphiteFixtures
#endif
@testable import GraphiteUI

@MainActor
final class NotePageHeaderHostedTests: XCTestCase {
    private static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// A made-up course page with an emoji icon and a cover, from the release test vault.
    private func makeDemoVault() throws -> URL {
        let release = FixtureFolders.releaseVault
        let vault = try TemporaryVault.make(prefix: "NotePageHeader", files: [
            "Page look.md": try String(contentsOf: release.appendingPathComponent("Page look.md"), encoding: .utf8),
        ], for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Attachments"), withIntermediateDirectories: true)
        let sunset = try Data(contentsOf: release.appendingPathComponent("Attachments/Sunset over hills.png"))
        try sunset.write(to: vault.appendingPathComponent("Attachments/Sunset over hills.png"))
        return vault
    }

    func testLivePreviewDrawsTheCoverAndTheIconAboveTheTitleUprightAndSideways() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(try makeDemoVault())
        try await waitUntil("the demo vault is indexed", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath("Page look.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: 200)

        for isSideways in [false, true] {
            try layOut(window, sideways: isSideways)
            _ = try await quietWatch.measure({})
            let orientation = isSideways ? "sideways" : "upright"
            try await waitUntil("the note's editor is on screen \(orientation)") { self.shownEditor(in: window) != nil }
            let editor = try XCTUnwrap(shownEditor(in: window))
            // The cover is 30% of the view's height, at least 140 points, with the icon over its lower edge.
            try await waitUntil("the header reports its height \(orientation)") { editor.pageHeaderHeight >= 140 }
            let headerView = try XCTUnwrap(editor.pageHeader?.view, "Live Preview hosts the cover and the icon \(orientation)")
            XCTAssertTrue(headerView.superview === editor)
            XCTAssertEqual(headerView.frame.minY, 0, accuracy: 0.5, "The header starts at the top of the note \(orientation).")
            XCTAssertGreaterThan(editor.textContainerInset.top, editor.pageHeaderHeight,
                                 "The title and the text start below the cover and the icon \(orientation).")
            if Self.isPhone {
                XCTAssertNotNil(editor.titleAccessory, "The phone keeps its Add Property under the title.")
            } else {
                XCTAssertNil(editor.titleAccessory, "The iPad's Properties panel has its own Add Property.")
            }
            try await waitUntil("the cover's picture is drawn \(orientation)", timeoutSeconds: 20) {
                (try? self.colourfulFraction(of: headerView)) ?? 0 > 0.3
            }
            attach(try picture(of: window), named: "live-preview-\(orientation)")
        }
    }

    // MARK: Helpers

    /// Gives the window the screen's size sideways or upright. A hosted test's window does not turn with the device, so
    /// the sideways layout is the window's size, not a turned screen.
    private func layOut(_ window: UIWindow, sideways isSideways: Bool) throws {
        let screen = try XCTUnwrap(window.windowScene).effectiveGeometry.coordinateSpace.bounds
        let longSide = max(screen.width, screen.height), shortSide = min(screen.width, screen.height)
        window.frame = CGRect(x: 0, y: 0, width: isSideways ? longSide : shortSide, height: isSideways ? shortSide : longSide)
    }

    private func shownEditor(in view: UIView) -> MarkdownTextView? {
        if let editor = view as? MarkdownTextView, editor.window != nil, editor.bounds.width > 0 { return editor }
        for child in view.subviews {
            if let editor = shownEditor(in: child) { return editor }
        }
        return nil
    }

    /// The fraction of the cover's sampled pixels that are coloured: the sunset's oranges and blues, where a cover whose
    /// picture did not load is a grey rectangle.
    private func colourfulFraction(of headerView: UIView) throws -> Double {
        let coverBand = CGRect(x: 0, y: 0, width: headerView.bounds.width, height: min(headerView.bounds.height, 120))
        guard coverBand.width > 0, coverBand.height > 0 else { return 0 }
        let image = UIGraphicsImageRenderer(bounds: coverBand).image { _ in
            headerView.drawHierarchy(in: headerView.bounds, afterScreenUpdates: true)
        }
        let cgImage = try XCTUnwrap(image.cgImage)
        let sampleWidth = 60, sampleHeight = 20
        var bytes = [UInt8](repeating: 0, count: sampleWidth * sampleHeight * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: sampleWidth, height: sampleHeight, bitsPerComponent: 8,
                                              bytesPerRow: sampleWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        let colourful = stride(from: 0, to: bytes.count, by: 4).filter { offset in
            let channels = [Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2])]
            return (channels.max() ?? 0) - (channels.min() ?? 0) > 30
        }
        return Double(colourful.count) / Double(sampleWidth * sampleHeight)
    }

    private func picture(of window: UIWindow) throws -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
    }

    private func attach(_ image: UIImage, named name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = (Self.isPhone ? "iphone-" : "ipad-") + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
