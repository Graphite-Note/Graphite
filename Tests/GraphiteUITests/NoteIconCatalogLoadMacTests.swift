/**
 * File: NoteIconCatalogLoadMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A window's note icons are read once the vault's index arrives, also for a vault unchanged since its
 *              last scan, which changes none of the index's properties; the file tree draws a picture icon as its file is.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import ImageIO
import SwiftUI
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
@testable import GraphiteUI

@MainActor
final class NoteIconCatalogLoadMacTests: XCTestCase {
    /// Holds the catalog the window's page-look layer gives its views.
    @MainActor private final class CatalogProbe {
        var catalog: NoteIconCatalog?
    }

    private struct CatalogReader: View {
        @Environment(\.noteIcons) private var noteIcons
        let probe: CatalogProbe
        var body: some View {
            Color.clear.onChange(of: noteIcons.map(ObjectIdentifier.init), initial: true) { probe.catalog = noteIcons }
        }
    }

    private func showPageLookLayer(of workspace: WorkspaceModel, probe: CatalogProbe) {
        let view = CatalogReader(probe: probe).modifier(PageLookLayer(isEnabled: true) { [workspace] in workspace.noteIconSource })
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 200, height: 200))
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.contentViewController = nil; window.close() }
    }

    func testAVaultUnchangedSinceItsLastScanStillShowsItsIcons() async throws {
        let vault = try TemporaryVault.make(prefix: "IconLoad", files: [
            "Lab.md": "---\nicon: 🧪\n---\n",
            "Home.md": "[[Lab]]\n",
        ], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let first = device.makeWorkspace()
        try await first.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 60) { first.indexScan.hasFinished && !first.indexScan.isRunning }
        // Opened again, nothing changed: the window is up before the vault, as when the app restores its last vault.
        let second = device.makeWorkspace()
        let probe = CatalogProbe()
        showPageLookLayer(of: second, probe: probe)
        try await second.openFolderAsVault(vault)
        try await waitUntil("the vault is scanned", timeoutSeconds: 60) { second.indexScan.hasFinished && !second.indexScan.isRunning }
        let lab = try VaultPath("Lab.md")
        try await waitUntil("the icons are read", timeoutSeconds: 20) { probe.catalog?.icon(of: lab) == .emoji("🧪") }
    }

    private func writePicture(width: Int, height: Int, to location: URL) throws {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let image = try XCTUnwrap(context?.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(location as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// The row kept the first picture until the next launch, and drew a wide one squashed into a square.
    func testAPictureIconInTheFileTreeFollowsItsFileAndKeepsItsProportions() async throws {
        let vault = try TemporaryVault.make(prefix: "TreeIcon", for: self).root
        let iconFile = vault.appendingPathComponent("Icon.png")
        try writePicture(width: 32, height: 32, to: iconFile)
        let catalog = NoteIconCatalog()
        await catalog.reload(from: nil, root: vault)
        let images = NoteIconImages()
        images.catalog = catalog
        let icon = NoteIcon.picture(.vaultFile(linkTarget: "Icon.png"))
        let cell = FileTreeCellView()
        func showRow() { cell.configure(title: "Lab", extensionSuffix: nil, icon: (icon, images), hasConflictVersions: false, font: .systemFont(ofSize: 13)) }
        showRow()
        try await waitUntil("the picture shows") { cell.shownIconImage?.size == NSSize(width: 14, height: 14) }

        try writePicture(width: 64, height: 32, to: iconFile)
        // A file system may keep whole seconds only.
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: iconFile.path)
        showRow()
        XCTAssertNotNil(cell.shownIconImage, "The picture shown before stays until the new one is read.")

        try await waitUntil("the new picture shows, twice as wide as high") { cell.shownIconImage?.size == NSSize(width: 14, height: 7) }
    }
}
#endif
