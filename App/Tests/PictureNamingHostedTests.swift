/**
 * File: PictureNamingHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A picture's name in the viewer of the iPhone and the iPad, over a note of photos without a size: the title's menu, and
 *              a rename that keeps the zoom, the page and the picture's place in the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
import GraphiteCore
@testable import GraphiteUI

/// Docs/Inline-images-todo.md section 5, in the hosted workspace with made-up photos.
@MainActor
final class PictureNamingHostedTests: XCTestCase {
    /// Five photos as the + button adds them: one line, no size.
    private static let names = (1...5).map { number in "IMG_000\(number).jpg" }
    private static let filler = (1...30).map { number in "Filler line \(number) of made-up text." }.joined(separator: "\n\n")
    private static let note = "Trip.\n\n" + names.map { name in "![[\(name)]]" }.joined(separator: " ") + "\n\n\(filler)\n"

    override func setUp() async throws {
        try PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(true)
    }

    override func tearDown() async throws {
        try PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(false)
    }

    /// The viewer of `GraphiteRootView`, over the note.
    private struct Viewer: View {
        let workspace: WorkspaceModel

        var body: some View {
            if let path = workspace.viewedImage, let root = workspace.folderAccess?.root, let location = try? path.url(in: root) {
                ImageZoomOverlay(location: location, title: path.name, drawOnImage: {}, gallery: workspace.viewedImageGallery,
                                 removal: workspace.removalOfViewedPicture(), naming: workspace.namingOfViewedPicture()) { workspace.viewedImage = nil }
            }
        }
    }

    @MainActor
    private struct Stage {
        let note: HostedNoteEditor
        let viewer: UIView

        var workspace: WorkspaceModel { note.workspace }
        var gallery: PictureGalleryView? { views(PictureGalleryView.self).first }
        var nameField: PictureNameTextField? { views(PictureNameTextField.self).first }
        /// Whether the picture has travelled out of the note, so its page is shown and fitted: only then can a finger zoom it.
        var isPageOnScreen: Bool {
            guard let page, page.image != nil, page.superview?.isHidden == false else { return false }
            return page.isFitted && page.minimumZoomScale < 1
        }
        /// The picture on the page in front.
        var page: ZoomingImageScrollView? {
            views(ZoomingImageScrollView.self).first { page in abs(page.convert(page.bounds, to: viewer).minX) < 1 && !page.isHidden }
        }

        func views<Shown: UIView>(_ type: Shown.Type, in view: UIView? = nil) -> [Shown] {
            (view ?? viewer).subviews.flatMap { subview in (subview as? Shown).map { [$0] } ?? views(type, in: subview) }
        }

        func element(labeled label: String) -> NSObject? {
            PencilBarPlacementHostedTests.accessibilityElements(in: viewer).first { element in element.accessibilityLabel?.contains(label) == true }
        }
    }

    private func openViewer(on name: String) async throws -> Stage {
        let photos = Dictionary(uniqueKeysWithValues: Self.names.enumerated().map { index, name in (name, Self.photo(hue: CGFloat(index) / 5)) })
        let note = try await HostedNoteEditor.open(Self.note, pictures: photos, for: self)
        note.workspace.indexScan.hasFinished = true
        note.workspace.vaultSettings.updatesLinksAutomatically = true
        let controller = UIHostingController(rootView: Viewer(workspace: note.workspace))
        controller.view.backgroundColor = .clear
        let root = try XCTUnwrap(note.window.rootViewController)
        root.addChild(controller)
        controller.view.frame = root.view.bounds
        root.view.addSubview(controller.view)
        controller.didMove(toParent: root)
        let stage = Stage(note: note, viewer: controller.view)
        note.workspace.pictureActions(for: note.session).viewImage(try VaultPath(name))
        try await waitUntil("the viewer is open on its photo", timeoutSeconds: 10) {
            stage.workspace.viewedImageGallery?.pictures.count == 5 && stage.isPageOnScreen
        }
        return stage
    }

    private static func photo(hue: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1_200, height: 900), format: format).jpegData(withCompressionQuality: 0.8) { context in
            UIColor(hue: hue, saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 900))
        }
    }

    /// Rename… chosen, until the field has the keyboard.
    private func beginRenaming(on stage: Stage) async throws -> PictureNameTextField {
        try XCTUnwrap(stage.workspace.namingOfViewedPicture()).perform(.rename)
        try await waitUntil("the name's field has the keyboard", timeoutSeconds: 5) { stage.nameField?.isFirstResponder == true }
        return try XCTUnwrap(stage.nameField)
    }

    func testARenameKeepsTheZoomThePageAndThePlaceInTheNote() async throws {
        let stage = try await openViewer(on: "IMG_0003.jpg")
        XCTAssertNotNil(stage.element(labeled: "IMG_0003.jpg"))
        let gallery = try XCTUnwrap(stage.gallery), page = try XCTUnwrap(stage.page)
        page.setZoomScale(page.minimumZoomScale * 2, animated: false)
        let scale = page.zoomScale, picture = page.image

        let field = try await beginRenaming(on: stage)
        XCTAssertEqual(field.text, "IMG_0003")
        XCTAssertLessThan(field.bounds.height, 60, "One line, in the title's place.")
        XCTAssertLessThan(field.convert(field.bounds, to: stage.viewer).maxY, page.shownImageFrame(in: stage.viewer).midY)
        try await waitUntil("the whole name is selected") { field.selectedTextRange.map { range in field.text(in: range) } == "IMG_0003" }
        field.insertText("The harbour at dusk")
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false, "Return leaves the keyboard until the name is taken.")
        try await waitUntil("the photo is renamed", timeoutSeconds: 10) { stage.workspace.viewedPicture?.naming.isUnderWay == false }

        XCTAssertNil(stage.workspace.errorMessage)
        let expectedNote = Self.note.replacingOccurrences(of: "IMG_0003", with: "The harbour at dusk")
        XCTAssertEqual(stage.note.session.text, expectedNote)
        try await expectThroughout(seconds: 0.5, "the viewer and its page stay") { stage.gallery === gallery && stage.page === page }
        XCTAssertEqual(page.zoomScale, scale, accuracy: 0.001)
        XCTAssertTrue(page.image === picture, "The picture is not read again.")
        try await waitUntil("the title says the new name") { stage.nameField == nil && stage.element(labeled: "The harbour at dusk.jpg") != nil }
        XCTAssertNotNil(stage.element(labeled: "Renamed “IMG_0003.jpg” to “The harbour at dusk.jpg”"), "Undo is offered over the picture.")
        gallery.turnPage(by: 1)
        XCTAssertEqual(stage.workspace.viewedImage?.name, "IMG_0004.jpg", "The photo beside it is still beside it.")
        gallery.turnPage(by: -1)

        // The note behind draws the photo under its new name, which the viewer closes into.
        try await waitUntil("the note's photo has the new name", timeoutSeconds: 10) {
            PictureAnchorView.shownAnchors(under: stage.note.window, excluding: stage.viewer).contains { anchor in anchor.path?.name == "The harbour at dusk.jpg" }
        }
        let noteReturn = PictureNoteReturn(gallery: try XCTUnwrap(stage.workspace.viewedImageGallery), viewer: gallery)
        let place = await noteReturn.returnFrame(for: 2, in: gallery)
        XCTAssertNotNil(place)
        gallery.closeToNote()
        try await waitUntil("the viewer closes", timeoutSeconds: 5) { stage.workspace.viewedImage == nil }

        await stage.workspace.undoLastFileAction()
        try await waitUntil("undone from the note") { stage.note.session.text == Self.note }
    }

    func testATakenNameLeavesTheKeyboardAndTheNameAndCloseCancelsTheRenameFirst() async throws {
        let stage = try await openViewer(on: "IMG_0001.jpg")
        let field = try await beginRenaming(on: stage)
        field.selectAll(nil)
        field.insertText("IMG_0002")
        _ = field.delegate?.textFieldShouldReturn?(field)
        try await waitUntil("the problem is said under the field", timeoutSeconds: 5) { stage.element(labeled: "already in this folder") != nil }
        XCTAssertTrue(stage.nameField === field && field.isFirstResponder)
        XCTAssertEqual(field.text, "IMG_0002")
        XCTAssertNil(stage.element(labeled: "More"), "The name has the room of the other buttons.")

        try XCTUnwrap(stage.element(labeled: "Cancel Rename")).accessibilityActivateOrFail()
        try await waitUntil("the name is back") { stage.nameField == nil && stage.element(labeled: "IMG_0001.jpg") != nil }
        XCTAssertNotNil(stage.workspace.viewedImage, "The viewer is still open.")
        XCTAssertNotNil(stage.element(labeled: "More"))
    }

    func testTheNamesCommandsCopyTheNameAndALinkAProperyTakes() async throws {
        let stage = try await openViewer(on: "IMG_0002.jpg")
        let naming = try XCTUnwrap(stage.workspace.namingOfViewedPicture())
        naming.perform(.copyName)
        XCTAssertEqual(UIPasteboard.general.string, "IMG_0002.jpg")
        naming.perform(.copyLink)
        try await waitUntil("the link is copied") { UIPasteboard.general.string == "[[IMG_0002.jpg]]" }
        UIPasteboard.general.items = []
    }

    /// The menu of a held photo of the row.
    func testTheHeldPhotosMenuNamesTheSameCommands() async throws {
        let photos = Dictionary(uniqueKeysWithValues: Self.names.enumerated().map { index, name in (name, Self.photo(hue: CGFloat(index) / 5)) })
        let note = try await HostedNoteEditor.open(Self.note, pictures: photos, for: self)
        var context: RenderedBlockMenuContext?
        try await waitUntil("the row's five photos", timeoutSeconds: 10) {
            note.editor.layoutIfNeeded()
            context = note.editor.subviews.lazy.compactMap { view in RenderedBlockEditSourceMenu.installed(on: view)?.context }
                .first { context in context.drawnPictures?.frames.count == 5 }
            return context != nil
        }
        let frame = try XCTUnwrap(context?.drawnPictures?.frames[1].frame)
        let items = try XCTUnwrap(context?.pictureItemsAtPoint?(CGPoint(x: frame.midX, y: frame.midY)))
        let copy = try XCTUnwrap(items.first { item in item.title == "Copy" })
        XCTAssertEqual(copy.children.map(\.title).suffix(2), ["Link", "Name"])
        XCTAssertEqual(items.map(\.title).suffix(2), ["Rename…", "Use as Banner"])
        let photo = try XCTUnwrap(PencilBarPlacementHostedTests.accessibilityElements(in: note.window)
            .first { element in element.accessibilityLabel == "IMG_0002" })
        let spoken = Set((photo.accessibilityCustomActions ?? []).map(\.name))
        XCTAssertTrue(spoken.isSuperset(of: ["Copy Link", "Copy Name", "Rename…", "Use as Banner"]), "VoiceOver's actions: \(spoken)")
        items[items.count - 2].action?()
        XCTAssertEqual(note.workspace.viewedImage?.name, "IMG_0002.jpg")
        XCTAssertEqual(note.workspace.viewedPicture?.naming.typedName, "IMG_0002")
        note.workspace.viewedImage = nil
    }
}

private extension NSObject {
    @MainActor func accessibilityActivateOrFail() { XCTAssertTrue(accessibilityActivate()) }
}
#endif
