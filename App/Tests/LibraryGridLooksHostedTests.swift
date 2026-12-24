/**
 * File: LibraryGridLooksHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Pictures of the library's grid holding every kind of tile, in light and dark, at the default and at larger
 *              text sizes, in an iPad's and an iPhone's width and while tiles are chosen, with where each tile lies.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LibraryGridLooksHostedTests: SettingsHostedTestCase {
    private static let counts = LibraryMixedFolder.Counts(folders: 11, notes: 6, pictures: 4, documents: 3)

    /// The folder "Mixed" of a made-up vault, with two files without a preview, one favorite and one tile of each look.
    private func mixedLibrary() async throws -> (workspace: WorkspaceModel, library: LibraryModel) {
        let vault = try TemporaryVault.make(prefix: "LibraryLooks", for: self).root
        try LibraryMixedFolder.write(Self.counts, into: "Mixed", ofVaultAt: vault)
        let folder = vault.appendingPathComponent("Mixed")
        try Data("{}".utf8).write(to: folder.appendingPathComponent("Board.canvas"))
        try Data("Text.".utf8).write(to: folder.appendingPathComponent("Folder 0001/Inside.md"))
        try Data("made up".utf8).write(to: folder.appendingPathComponent("Archive with quite a long file name.zip"))
        for location in FileManager.default.subpaths(atPath: folder.path) ?? [] {
            // One date for every run, so two pictures of the grid compare.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_790_000_000)], ofItemAtPath: folder.appendingPathComponent(location).path)
        }
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .library
        try await workspace.openFolderAsVault(vault)
        try await LibraryMixedFolder.styleFolders(in: "Mixed", count: Self.counts.folders, store: try XCTUnwrap(workspace.store))
        await workspace.toggleBookmark(try VaultPath("Mixed/Lecture 0001.md"))
        return (workspace, LibraryModel())
    }

    private func show(_ library: LibraryModel, of workspace: WorkspaceModel, size: CGSize, sizeClass: UIUserInterfaceSizeClass,
                      style: UIUserInterfaceStyle, dynamicTypeSize: DynamicTypeSize, selection: LibrarySelection) async throws -> UIViewController {
        let libraryView = LibraryView(library: library, vault: workspace.libraryVault,
                                      actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                                      entries: workspace.libraryEntryPresentation { _, _ in }, selection: selection)
            .background(Color(uiColor: .systemBackground))
            .dynamicTypeSize(dynamicTypeSize)
        let controller = try host(libraryView, size: size, horizontalSizeClass: sizeClass)
        window?.overrideUserInterfaceStyle = style
        try await waitUntil("the vault is listed", timeoutSeconds: 30) { library.hasListedFolder }
        await library.show(try VaultPath("Mixed"))
        try await waitUntil("the folder is listed", timeoutSeconds: 30) { library.items.count == Self.counts.total + 2 }
        return controller
    }

    /// The tiles' frames in the window, by spoken name: what a grid laid out another way must match.
    private func printTileFrames(in controller: UIViewController, named name: String) {
        guard let window else { return }
        for object in accessibilityElements(in: controller.view) {
            guard let label = object.accessibilityLabel, object.accessibilityTraits.contains(.button),
                  ["Folder ", "Lecture ", "Picture ", "Script ", "Board", "Archive"].contains(where: label.hasPrefix) else { continue }
            let frame = window.convert(object.accessibilityFrame, from: window.screen.coordinateSpace)
            print("LibraryGridLooks|\(name)|\(label)|\(object.accessibilityValue ?? "")|\(object.accessibilityTraits.rawValue)|\(object.accessibilityHint ?? "")|"
                  + String(format: "%.1f %.1f %.1f %.1f", frame.minX, frame.minY, frame.width, frame.height))
        }
    }

    private func picture(_ name: String, size: CGSize, sizeClass: UIUserInterfaceSizeClass = .regular, style: UIUserInterfaceStyle = .light,
                         dynamicTypeSize: DynamicTypeSize = .large, selects: Bool = false) async throws {
        let (workspace, library) = try await mixedLibrary()
        var selection = LibrarySelection()
        if selects { selection.begin() }
        let controller = try await show(library, of: workspace, size: size, sizeClass: sizeClass, style: style, dynamicTypeSize: dynamicTypeSize, selection: selection)
        if selects {
            for prefix in ["Folder 0001", "Lecture 0001", "Picture 0000"] {
                let tile = try await element(in: controller, prefix) { object in (object.accessibilityLabel ?? "").hasPrefix(prefix) }
                XCTAssertTrue(tile.accessibilityActivate(), "\(prefix) answers a press.")
            }
        }
        var previewCount = -1
        var unchangedPolls = 0
        try await waitUntil("the previews are drawn", timeoutSeconds: 30) {
            let count = library.visiblePreviews.count + library.folderItemCounts.counts.count
            unchangedPolls = count == previewCount ? unchangedPolls + 1 : 0
            previewCount = count
            return unchangedPolls >= 20 && count > 0
        }
        printTileFrames(in: controller, named: name)
        let window = try XCTUnwrap(window)
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = "Library \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static let padSize = CGSize(width: 834, height: 1194)
    private static let phoneSize = CGSize(width: 402, height: 874)

    func testLight() async throws { try await picture("light", size: Self.padSize) }
    func testDark() async throws { try await picture("dark", size: Self.padSize, style: .dark) }
    func testLargeText() async throws { try await picture("large text", size: Self.padSize, dynamicTypeSize: .xxxLarge) }
    func testAccessibilityText() async throws { try await picture("accessibility text", size: Self.padSize, dynamicTypeSize: .accessibility3) }
    func testPhone() async throws { try await picture("phone", size: Self.phoneSize, sizeClass: .compact) }
    func testChoosing() async throws { try await picture("choosing", size: Self.padSize, selects: true) }
    func testChoosingInTheDark() async throws { try await picture("choosing dark", size: Self.padSize, style: .dark, selects: true) }
}
#endif
