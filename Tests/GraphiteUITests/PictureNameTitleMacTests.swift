/**
 * File: PictureNameTitleMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The picture's name in the Mac's zoom: a menu, and a field that has the arrow keys and Escape while it is typed in,
 *              over a picture that stays as it is while its file is renamed, and all of it readable on a white picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Docs/Inline-images-todo.md section 5, with the viewer as the window shows it over the note.
@MainActor
final class PictureNameTitleMacTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
    }

    /// The viewer of `GraphiteRootView`, without the window around it.
    private struct Viewer: View {
        let workspace: WorkspaceModel

        var body: some View {
            if let path = workspace.viewedImage, let root = workspace.folderAccess?.root, let location = try? path.url(in: root) {
                ImageZoomOverlay(location: location, title: path.name, gallery: workspace.viewedImageGallery, removal: workspace.removalOfViewedPicture(),
                                 naming: workspace.namingOfViewedPicture()) {
                    workspace.viewedImage = nil
                }
            }
        }
    }

    private func picture(_ color: CGColor, height: Int = 1_000) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1_600, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: 1_600, height: CGFloat(height)))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
    }

    /// The viewer open on the first of a note's two pictures, once that is read.
    private func openViewer(boat: CGColor = CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1), boatHeight: Int = 1_000) async throws -> (WorkspaceModel, NSWindow, NSView) {
        _ = NSApplication.shared
        let vault = try TemporaryVault.make(prefix: "PictureNameTitle", files: ["Note.md": "![[Boat.png]]\n\n![[Tent.png]]\n"], for: self).root
        try picture(boat, height: boatHeight).write(to: vault.appendingPathComponent("Boat.png"))
        try picture(CGColor(red: 0.2, green: 0.4, blue: 0.1, alpha: 1)).write(to: vault.appendingPathComponent("Tent.png"))
        let indexFolder = try TemporaryVault.make(prefix: "PictureNameTitleIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        workspace.vaultSettings.updatesLinksAutomatically = true
        let note = try VaultPath("Note.md")
        await workspace.open(note, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: note))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        workspace.pictureActions(for: session).viewImage(try VaultPath("Boat.png"))

        let hostingView = NSHostingView(rootView: Viewer(workspace: workspace).frame(width: 900, height: 600))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        self.window = window
        try await waitUntil("the note's pictures and the first of them") {
            workspace.viewedImageGallery?.pictures.count == 2 && Self.zoomedPicture(under: hostingView)?.image != nil
        }
        return (workspace, window, hostingView)
    }

    private static func zoomedPicture(under view: NSView) -> MagnifyingImageScrollView? {
        (view as? MagnifyingImageScrollView) ?? view.subviews.lazy.compactMap { subview in zoomedPicture(under: subview) }.first
    }

    /// The names VoiceOver has for what is shown, and the texts, whose words are their value.
    private static func wordsSaid(in view: NSView) -> [String] {
        HostedAccessibility.elements(in: view).flatMap { element in [element.label, element.value] }
    }

    private func press(_ characters: String, keyCode: UInt16, in window: NSWindow) throws {
        window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                        isARepeat: false, keyCode: keyCode)))
    }

    /// Rename… chosen, until the field has the keyboard with the whole name selected.
    private func beginRenaming(in workspace: WorkspaceModel, _ window: NSWindow) async throws -> NSTextView {
        try XCTUnwrap(workspace.namingOfViewedPicture()).perform(.rename)
        try await waitUntil("the name is selected in its field") {
            guard let editor = window.firstResponder as? NSTextView else { return false }
            return editor.string == workspace.viewedImage?.stem && editor.selectedRange().length == editor.string.utf16.count
        }
        return try XCTUnwrap(window.firstResponder as? NSTextView)
    }

    func testTheRenamedPictureStaysMagnifiedAndTheTitleSaysItsNewName() async throws {
        HostedAccessibility.turnOn(for: self)
        let (workspace, window, view) = try await openViewer()
        let zoomed = try XCTUnwrap(Self.zoomedPicture(under: view))
        zoomed.magnification = 1.5
        let shownImage = zoomed.image
        let editor = try await beginRenaming(in: workspace, window)
        editor.insertText("Ship", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)
        try await waitUntil("the file is renamed") { workspace.viewedImage?.name == "Ship.png" && workspace.viewedPicture?.naming.isUnderWay == false }
        try await expectThroughout(seconds: 0.5, "nothing is read again") {
            Self.zoomedPicture(under: view) === zoomed && zoomed.image === shownImage && zoomed.magnification == 1.5
        }
        let words = Self.wordsSaid(in: view)
        XCTAssertTrue(words.contains { said in said.contains("Ship.png") }, "\(words)")
        XCTAssertTrue(words.contains { said in said.contains("Renamed “Boat.png” to “Ship.png”") }, "Undo is offered over the picture: \(words)")
    }

    func testEscapeAndTheArrowKeysBelongToTheNameWhileItIsTyped() async throws {
        let (workspace, window, _) = try await openViewer()
        let editor = try await beginRenaming(in: workspace, window)
        try press("\u{F702}", keyCode: 123, in: window)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 0), "The arrow moved the cursor.")
        try press("\u{F703}", keyCode: 124, in: window)
        try press("\u{F703}", keyCode: 124, in: window)
        XCTAssertEqual(workspace.viewedImage?.name, "Boat.png", "No arrow key turned to another picture.")
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape gives the name back") { workspace.viewedPicture?.naming.isUnderWay == false }
        XCTAssertEqual(workspace.viewedImage?.name, "Boat.png", "The viewer is still open.")
        try await waitUntil("the picture has the keyboard again") { !(window.firstResponder is NSTextView) }
        try press("\u{F703}", keyCode: 124, in: window)
        try await waitUntil("the arrow turns pictures again") { workspace.viewedImage?.name == "Tent.png" }
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape closes the viewer") { workspace.viewedImage == nil }
    }

    func testATakenNameKeepsTheFieldAndSaysSo() async throws {
        HostedAccessibility.turnOn(for: self)
        let (workspace, window, view) = try await openViewer()
        let editor = try await beginRenaming(in: workspace, window)
        editor.insertText("Tent", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)
        try await waitUntil("the problem is said") { workspace.viewedPicture?.naming.problem != nil }
        try await waitUntil("under the field") {
            Self.wordsSaid(in: view).contains { said in said.contains("already in this folder") }
        }
        try await waitUntil("the field keeps the keyboard and the name") { (window.firstResponder as? NSTextView)?.string == "Tent" }
    }

    /// Seen in the running app on 2026-12-31: over a white picture the white name and the white buttons were gone.
    func testTheNameAndTheButtonsCanBeReadOnAWhitePicture() async throws {
        HostedAccessibility.turnOn(for: self)
        // As wide for its height as the window, so it is behind the name and every button.
        let (_, window, view) = try await openViewer(boat: CGColor(gray: 1, alpha: 1), boatHeight: 1_066)
        let elements = HostedAccessibility.elements(in: view)
        let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        // 4.5 to 1 for words, 3 to 1 for symbols (WCAG 2.2, 1.4.3 and 1.4.11).
        for (label, leastContrast) in [("Boat.png", 4.5), ("Close", 3), ("More", 3), ("Next", 3)] {
            let element = try XCTUnwrap(elements.first { element in element.label.hasPrefix(label) && element.role.contains("Button") }, label)
            let screenFrame = try XCTUnwrap(element.screenFrame, label)
            let frame = view.convert(window.convertFromScreen(screenFrame), from: nil)
            XCTAssertGreaterThanOrEqual(try Self.contrast(in: frame, of: picture, showing: view), leastContrast, label)
        }
    }

    /// The contrast between the lightest point of an area, its words, and what most of the area is, their background.
    private static func contrast(in frame: CGRect, of picture: NSBitmapImageRep, showing view: NSView) throws -> Double {
        let scale = CGFloat(picture.pixelsWide) / view.bounds.width
        // The middle, inside a circle's or a capsule's corners.
        let area = frame.insetBy(dx: frame.width * 0.2, dy: frame.height * 0.2)
        var luminances: [Double] = []
        for row in Int(area.minY * scale)..<Int(area.maxY * scale) {
            for column in Int(area.minX * scale)..<Int(area.maxX * scale) {
                let color = try XCTUnwrap(picture.colorAt(x: column, y: row)?.usingColorSpace(.sRGB))
                luminances.append(AccentLegibility.relativeLuminance(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent))
            }
        }
        luminances.sort()
        let words = try XCTUnwrap(luminances.last), background = luminances[luminances.count / 2]
        return AccentLegibility.contrast(betweenLuminance: words, and: background)
    }
}
#endif
