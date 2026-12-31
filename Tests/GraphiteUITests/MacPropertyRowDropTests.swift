/**
 * File: MacPropertyRowDropTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: On the Mac a file of the Finder or of the file list let go on a property is linked in its value, a list
 *              takes it as its next item, a number takes none, and a property dragged by its name still moves.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class MacPropertyRowDropTests: XCTestCase {
    private let bed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        bed.tearDown()
        try await super.tearDown()
    }

    private struct NotePanel: View {
        let session: MarkdownSession
        let suggestions: PropertySuggestionLookup

        var body: some View {
            let yaml = BasePropertyEditing.frontmatterYAML(in: session.text) ?? ""
            PropertiesPanel(properties: NoteProperties.parse(yaml, declaredTypes: [:]) ?? [], update: { written in session.replaceProperties(written) },
                            suggestions: suggestions)
                .padding(16).frame(width: 560, height: 400, alignment: .topLeading)
        }
    }

    private struct ShownPanel {
        /// Kept for the drop: the panel holds its workspace weakly.
        let workspace: WorkspaceModel
        let session: MarkdownSession
        let vault: URL
        let window: NSWindow
        let hosting: NSView
        /// The pasteboard the rows read a drag from.
        let pasteboard: NSPasteboard
    }

    private func showPanel(properties: String, alongside files: [String: String] = [:]) async throws -> ShownPanel {
        let vault = try bed.makeVault(files: files.merging(["Trip.md": "---\n" + properties + "\n---\nText\n"]) { _, note in note })
        let workspace = try bed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        let tab = try await bed.open("Trip.md", in: workspace)
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        let pasteboard = NSPasteboard.withUniqueName()
        let panel = NotePanel(session: session, suggestions: workspace.propertySuggestionLookup(linkingFrom: session.path, picturesInto: session))
        let hosting = NSHostingView(rootView: panel.environment(\.dragPasteboard, pasteboard.name))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        addTeardownBlock { @MainActor in
            window.close()
            pasteboard.releaseGlobally()
        }
        hosting.layoutSubtreeIfNeeded()
        let rowCount = properties.split(separator: "\n").filter { line in line.first != " " }.count
        try await waitUntil("each row takes drops") { self.rowDestinations(in: hosting).count == rowCount }
        return ShownPanel(workspace: workspace, session: session, vault: vault, window: window, hosting: hosting, pasteboard: pasteboard)
    }

    /// The rows' own views for drops, from the first row down.
    private func rowDestinations(in view: NSView) -> [NSView] {
        descendants(of: view).filter { descendant in !descendant.registeredDraggedTypes.isEmpty && descendant.frame.height > 10 }
            .sorted { left, right in left.convert(left.bounds, to: nil).midY > right.convert(right.bounds, to: nil).midY }
    }

    private func descendants(of view: NSView) -> [NSView] { view.subviews.flatMap { child in [child] + descendants(of: child) } }

    /// Holds what the pasteboard carries over a row and lets go.
    private func drop(onRow row: Int, of shown: ShownPanel) throws -> PasteboardDrag.Outcome {
        let destination = rowDestinations(in: shown.hosting)[row]
        let frame = destination.convert(destination.bounds, to: nil)
        let place = NSPoint(x: frame.midX, y: frame.midY)
        return PasteboardDrag(pasteboard: shown.pasteboard, window: shown.window, destination: destination)
            .move(through: [NSPoint(x: place.x - 20, y: place.y), place])
    }

    private func write(_ item: some Encodable, as type: UTType, on pasteboard: NSPasteboard) throws {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(try JSONEncoder().encode(item), forType: NSPasteboard.PasteboardType(type.identifier))
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([pasteboardItem]))
    }

    func testAPictureOfTheFinderIsCopiedInAndLinked() async throws {
        let shown = try await showPanel(properties: "cover:\ncount: 3")
        let outside = try TemporaryVault.make(prefix: "OutsidePicture", files: ["Beach.png": "beach"], for: self).root.appendingPathComponent("Beach.png")
        shown.pasteboard.clearContents()
        XCTAssertTrue(shown.pasteboard.writeObjects([outside as NSURL]))
        XCTAssertTrue(try drop(onRow: 0, of: shown).wasTaken)
        try await waitUntil("the picture is linked", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") == .text("[[Beach.png]]") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: shown.vault.appendingPathComponent("Beach.png").path))
        XCTAssertFalse(shown.session.text.contains("![["), "Linked in the property, not embedded in the note.")
        XCTAssertFalse(try drop(onRow: 1, of: shown).wasTaken, "A number takes no picture.")
    }

    /// A picture of a web page has its address beside it on the pasteboard, and SwiftUI's item provider for it loaded nothing:
    /// the property stayed as it was, with a banner.
    func testAPictureOfAWebPageIsSavedAndLinked() async throws {
        let shown = try await showPanel(properties: "cover:")
        let pageBitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
                                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let picture = try XCTUnwrap(pageBitmap.representation(using: .png, properties: [:]))
        let pictureOfPage = NSPasteboardItem()
        pictureOfPage.setData(picture, forType: .png)
        pictureOfPage.setString("https://example.com/pictures/Lighthouse.png", forType: .URL)
        pictureOfPage.setString("<img src=\"https://example.com/pictures/Lighthouse.png\">", forType: .html)
        shown.pasteboard.clearContents()
        XCTAssertTrue(shown.pasteboard.writeObjects([pictureOfPage]))
        XCTAssertTrue(try drop(onRow: 0, of: shown).wasTaken)
        try await waitUntil("the picture is linked", timeoutSeconds: 10) { shown.session.propertyValue(of: "cover") == .text("[[Trip cover.png]]") }
        XCTAssertEqual(try Data(contentsOf: shown.vault.appendingPathComponent("Trip cover.png")), picture)
    }

    func testFilesOfTheVaultAreLinkedWhereTheyAre() async throws {
        let shown = try await showPanel(properties: "photos:\n  - \"[[a.png]]\"", alongside: ["a.png": "", "Trips/b.png": "", "Trips/c.png": ""])
        try write(VaultItemTransfer(path: "Trips/b.png", fileLocation: shown.vault.appendingPathComponent("Trips/b.png")), as: .graphiteVaultItem,
                  on: shown.pasteboard)
        XCTAssertTrue(try drop(onRow: 0, of: shown).wasTaken, "From the file list.")
        try await waitUntil("the next item", timeoutSeconds: 10) { shown.session.propertyValue(of: "photos") == .list(["[[a.png]]", "[[b.png]]"]) }

        shown.pasteboard.clearContents()
        XCTAssertTrue(shown.pasteboard.writeObjects([shown.vault.appendingPathComponent("Trips/c.png") as NSURL]))
        XCTAssertTrue(try drop(onRow: 0, of: shown).wasTaken, "From the Finder.")
        try await waitUntil("and another", timeoutSeconds: 10) {
            shown.session.propertyValue(of: "photos") == .list(["[[a.png]]", "[[b.png]]", "[[c.png]]"])
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: shown.vault.appendingPathComponent("c.png").path), "No copy is made.")
    }

    func testAPropertyDraggedByItsNameStillMoves() async throws {
        let shown = try await showPanel(properties: "cover:\ncount: 3\nsource: Notebook")
        try write(PropertyRowDragItem(key: "source"), as: .graphitePropertyRow, on: shown.pasteboard)
        XCTAssertTrue(try drop(onRow: 0, of: shown).wasTaken)
        try await waitUntil("source is the first", timeoutSeconds: 10) { shown.session.text.hasPrefix("---\nsource: Notebook\ncover:") }
    }
}
#endif
