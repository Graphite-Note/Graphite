/**
 * File: PropertyRowDropHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Pictures let go on a property's row in a real note on the iPhone and the iPad: one from another app is saved
 *              and linked in the value, one lifted in the note is linked and stays where it is, a number refuses one, and
 *              a row still takes a property dragged by its name.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import UniformTypeIdentifiers
import GraphiteCore
@testable import GraphiteUI

/// Asked for 2026-12-28: "if you drag something from outside, like a photo from outside the app, you can just drop it into
/// the property and it won't be just embedded there". The drag is told to the drop interaction UIKit would choose, as the
/// system's own drag follows only the screen's touches.
@MainActor
final class PropertyRowDropHostedTests: SettingsHostedTestCase {
    private var controller: UIViewController!

    override func tearDown() async throws {
        controller = nil
        try await super.tearDown()
    }

    func testAPhotoFromAnotherAppIsSavedAndLinkedAndOneUndoTakesItOut() async throws {
        let (editor, session) = try await openNote(properties: "cover:")
        let text = session.text
        let photo = NSItemProvider()
        photo.suggestedName = "Beach"
        photo.registerDataRepresentation(for: .png, visibility: .all) { completion in completion(Self.picture(.systemTeal), nil); return nil }
        try await drop(photo, onRow: "cover")
        try await waitUntil("the photo is linked", timeoutSeconds: 10) { session.propertyValue(of: "cover") == .text("[[Beach.png]]") }
        XCTAssertFalse(session.text.contains("![[Beach"), "Linked in the property, not embedded in the note.")
        try await waitUntil("the row shows it", timeoutSeconds: 10) { self.find(in: self.controller) { object in object.accessibilityLabel == "Beach.png" } != nil }
        attachWhatIsOnScreen(in: controller, named: "The photo dropped on cover")
        editor.undoManager?.undo()
        try await waitUntil("one Undo takes it out", timeoutSeconds: 5) { session.text == text }
    }

    func testAPictureOfTheNoteIsLinkedAndStaysInItsPlace() async throws {
        let (editor, session) = try await openNote(properties: "photos:\n  - \"[[IMG_0001.png]]\"")
        let moving = try XCTUnwrap(editor.delegate as? NativeMarkdownEditor.Coordinator).embedMoving
        var lifted: UIDragItem?
        let dragSession = LiftedPictureSession()
        try await waitUntil("a picture of the note to lift", timeoutSeconds: 20) {
            for view in editor.subviews {
                guard let interaction = view.interactions.compactMap({ interaction in interaction as? EmbedDragInteraction }).first else { continue }
                dragSession.windowPoint = view.convert(CGPoint(x: 30, y: view.bounds.midY), to: nil)
                lifted = moving.dragInteraction(interaction, itemsForBeginning: dragSession).first
                if lifted?.itemProvider.hasItemConformingToTypeIdentifier(UTType.graphiteNotePicture.identifier) == true { return true }
                moving.endMove()
            }
            return false
        }
        let provider = try XCTUnwrap(lifted).itemProvider
        try await drop(provider, onRow: "photos")
        moving.endMove()
        try await waitUntil("the next item", timeoutSeconds: 10) {
            session.propertyValue(of: "photos") == .list(["[[IMG_0001.png]]", "[[IMG_0002.png]]"])
        }
        XCTAssertTrue(session.text.hasSuffix("# Trip\n\n![[IMG_0002.png]]\n\nText.\n"), "The picture stays where it is in the note.")
    }

    func testAPropertyLetGoOnANumbersRowStillMoves() async throws {
        let (_, session) = try await openNote(properties: "count: 3\nsource: Notebook")
        let row = NSItemProvider()
        let encoded = try JSONEncoder().encode(PropertyRowDragItem(key: "source"))
        row.registerDataRepresentation(for: .graphitePropertyRow, visibility: .all) { completion in completion(encoded, nil); return nil }
        try await drop(row, onRow: "count")
        try await waitUntil("source is the first", timeoutSeconds: 10) { session.text.hasPrefix("---\nsource: Notebook\ncount: 3") }
    }

    func testANumbersRowRefusesAPhoto() async throws {
        let (_, session) = try await openNote(properties: "count: 3")
        let text = session.text
        let photo = NSItemProvider()
        photo.registerDataRepresentation(for: .png, visibility: .all) { completion in completion(Self.picture(.systemTeal), nil); return nil }
        let (interaction, dropSession) = try await taker(of: photo, onRow: "count")
        let delegate = try XCTUnwrap(interaction.delegate)
        delegate.dropInteraction?(interaction, sessionDidEnter: dropSession)
        let operation = delegate.dropInteraction?(interaction, sessionDidUpdate: dropSession).operation ?? .cancel
        XCTAssertTrue(operation == .forbidden || operation == .cancel, "\(operation.rawValue)")
        delegate.dropInteraction?(interaction, sessionDidEnd: dropSession)
        XCTAssertEqual(session.text, text)
    }

    /// Seen in the iPad simulator on 2026-12-29: a picture taken over a row, out at the panel's side and let go there left the
    /// row tinted for good. UIKit tells the exit with the last place over the row, which SwiftUI takes for a stay.
    func testARowThePictureLeftIsNotTintedOnceItIsLetGo() async throws {
        _ = try await openNote(properties: "photos: []\ncover:")
        let photo = NSItemProvider()
        photo.registerDataRepresentation(for: .png, visibility: .all) { completion in completion(Self.picture(.systemTeal), nil); return nil }
        let (interaction, dropSession) = try await taker(of: photo, onRow: "cover")
        let delegate = try XCTUnwrap(interaction.delegate), window = try XCTUnwrap(window)
        let calm = try Self.color(at: dropSession.windowPoint, in: window)
        delegate.dropInteraction?(interaction, sessionDidEnter: dropSession)
        _ = delegate.dropInteraction?(interaction, sessionDidUpdate: dropSession)
        try await waitUntil("the row is tinted", timeoutSeconds: 5) { try Self.color(at: dropSession.windowPoint, in: window) != calm }
        delegate.dropInteraction?(interaction, sessionDidExit: dropSession)
        delegate.dropInteraction?(interaction, sessionDidEnd: dropSession)
        try await waitUntil("the tint goes", timeoutSeconds: 5) { try Self.color(at: dropSession.windowPoint, in: window) == calm }
    }

    // MARK: Helpers

    /// Holds `provider` over the row and lets go.
    private func drop(_ provider: NSItemProvider, onRow key: String) async throws {
        let (interaction, dropSession) = try await taker(of: provider, onRow: key)
        let delegate = try XCTUnwrap(interaction.delegate)
        delegate.dropInteraction?(interaction, sessionDidEnter: dropSession)
        let operation = delegate.dropInteraction?(interaction, sessionDidUpdate: dropSession).operation ?? .cancel
        XCTAssertTrue(operation == .copy || operation == .move, "\(operation.rawValue)")
        delegate.dropInteraction?(interaction, performDrop: dropSession)
        delegate.dropInteraction?(interaction, sessionDidEnd: dropSession)
    }

    /// The interaction a drag of `provider` over the row is told to, the one the touch's view or the nearest view around it
    /// has: the panel's own once the row is in its place, the note's while the panel unfolds.
    private func taker(of provider: NSItemProvider, onRow key: String) async throws -> (UIDropInteraction, TellingDropSession) {
        var taker: UIDropInteraction?
        var dropSession = TellingDropSession(providers: [provider], windowPoint: .zero)
        var seen = ""
        // The row moves as the panel unfolds.
        do {
            try await waitUntil("the row takes the drop on \(key)", timeoutSeconds: 10) {
                guard let name = self.find(in: self.controller, matching: { object in object.accessibilityLabel == key }), let window = self.window else { return false }
                let place = CGPoint(x: window.bounds.midX, y: name.accessibilityFrame.midY)
                dropSession = TellingDropSession(providers: [provider], windowPoint: place)
                taker = self.interaction(at: place, in: window, taking: dropSession)
                seen = "\(place) \(taker?.view.map { view in "\(type(of: view))" } ?? "none")"
                return taker.map { interaction in !(interaction.view is MarkdownTextView) } ?? false
            }
        } catch { XCTFail("Taken by " + seen); throw error }
        return (try XCTUnwrap(taker), dropSession)
    }

    /// The four components of the pixel at `place`, as the window shows it.
    private static func color(at place: CGPoint, in window: UIWindow) throws -> [UInt8] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            window.drawHierarchy(in: window.bounds.offsetBy(dx: -place.x, dy: -place.y), afterScreenUpdates: true)
        }
        return [UInt8](try XCTUnwrap(image.cgImage?.dataProvider?.data) as Data)
    }

    private func interaction(at place: CGPoint, in window: UIWindow, taking dropSession: TellingDropSession) -> UIDropInteraction? {
        var view = window.hitTest(place, with: nil)
        while let candidate = view {
            let found = candidate.interactions.compactMap { interaction in interaction as? UIDropInteraction }
                .first { interaction in interaction.delegate?.dropInteraction?(interaction, canHandle: dropSession) != false }
            if let found { return found }
            view = candidate.superview
        }
        return nil
    }

    nonisolated private static func picture(_ color: UIColor) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 120, height: 90)).pngData { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 90))
        }
    }

    private func openNote(properties: String) async throws -> (MarkdownTextView, MarkdownSession) {
        let text = "---\n" + properties + "\n---\n# Trip\n\n![[IMG_0002.png]]\n\nText.\n"
        let vault = try TemporaryVault.make(prefix: "PropertyRowDrop", files: ["Trip.md": text], for: self).root
        for name in ["IMG_0001.png", "IMG_0002.png"] { try Self.picture(.systemOrange).write(to: vault.appendingPathComponent(name)) }
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 30) { workspace.indexScan.hasFinished }
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        controller = try host(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        var found: MarkdownTextView?
        try await waitUntil("the note's editor", timeoutSeconds: 20) {
            found = self.editor(in: self.controller.view)
            return found?.text == text
        }
        try await openPropertiesPanel(in: controller, showing: String(properties.prefix { character in character != ":" }))
        return (try XCTUnwrap(found), session)
    }

    private func editor(in view: UIView) -> MarkdownTextView? {
        if let editor = view as? MarkdownTextView, editor.window != nil { return editor }
        return view.subviews.lazy.compactMap { subview in self.editor(in: subview) }.first
    }
}

/// A finger's lift as UIKit's drag session describes it to the picture's drag interaction.
@MainActor
private final class LiftedPictureSession: NSObject, UIDragSession {
    var localContext: Any?
    var windowPoint = CGPoint.zero
    let items: [UIDragItem] = []

    func location(in view: UIView) -> CGPoint { view.convert(windowPoint, from: nil) }
    var allowsMoveOperation: Bool { true }
    var isRestrictedToDraggingApplication: Bool { false }
    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool { false }
    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool { false }
}
#endif
