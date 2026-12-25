/**
 * File: PDFInkSides.swift
 * -----------------------
 * Layer: UI
 * Description: The views of one PDF whose Pencil canvases show its ink, as on both sides of a split: which of them
 *              to tell when a page's ink changes, and whether any of them shows a page's ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 25/12/2026
 */

#if canImport(UIKit)
import Foundation
import PDFKit
import GraphiteApple

/// The views of one `PDFSession` whose Pencil canvases show its ink, each an annotation coordinator.
///
/// A PDF shown on both sides of a split has a view per side, each with canvases of its own over the same pages. A
/// canvas holds its page's ink as a drawing it read once, and the page's ink annotations are shared. So after one view
/// changes a page's ink the others are told, to read it again (`PDFAnnotationCoordinator.inkChangedElsewhere`), and a
/// page's ink annotations stay hidden while any view's canvas shows that ink, so translucent strokes are not drawn
/// twice and one side letting go of a page does not show them under the other side's canvas.
@MainActor
final class PDFInkSides {
    /// Told after a change of a page's ink, by view.
    private var inkChangeObservers: [ObjectIdentifier: (PDFPage) -> Void] = [:]
    /// The view applying its own canvas's ink now, which is not told of it (`PDFSession.applyInk(_:from:)`).
    private var inkEditOrigin: ObjectIdentifier?
    /// The views whose canvas shows each page's ink, by page.
    private var viewsShowingInkByPage: [ObjectIdentifier: Set<ObjectIdentifier>] = [:]

    /// Registers a view whose canvases show the PDF's ink, told after another view changes a page's ink.
    func register(_ owner: AnyObject, inkChanged: @escaping (PDFPage) -> Void) {
        inkChangeObservers[ObjectIdentifier(owner)] = inkChanged
    }

    /// Removes the view, and its canvases from those that show a page's ink.
    func unregister(_ owner: AnyObject) {
        let ownerIdentifier = ObjectIdentifier(owner)
        inkChangeObservers[ownerIdentifier] = nil
        for (pageIdentifier, views) in viewsShowingInkByPage where views.contains(ownerIdentifier) {
            let viewsLeft = views.subtracting([ownerIdentifier])
            viewsShowingInkByPage[pageIdentifier] = viewsLeft.isEmpty ? nil : viewsLeft
        }
    }

    /// Runs `apply` as `owner`'s change of ink, of which every view but `owner` is told.
    func whileApplying(from owner: AnyObject, _ apply: () throws -> Void) rethrows {
        let previousOrigin = inkEditOrigin
        inkEditOrigin = ObjectIdentifier(owner)
        defer { inkEditOrigin = previousOrigin }
        try apply()
    }

    /// Tells every view but the one applying its own ink that the page's ink changed. An undo or a redo comes from no
    /// view, so every view is told.
    func tellOtherViews(of page: PDFPage) {
        for (ownerIdentifier, inkChanged) in inkChangeObservers where ownerIdentifier != inkEditOrigin { inkChanged(page) }
    }

    /// Records whether `owner`'s canvas shows the page's ink, and returns whether any view's canvas does: the page's
    /// ink annotations are hidden while one does.
    func canvas(of owner: AnyObject, showsInkOf page: PDFPage, _ showsInk: Bool) -> Bool {
        let pageIdentifier = ObjectIdentifier(page)
        var views = viewsShowingInkByPage[pageIdentifier, default: []]
        if showsInk { views.insert(ObjectIdentifier(owner)) } else { views.remove(ObjectIdentifier(owner)) }
        viewsShowingInkByPage[pageIdentifier] = views.isEmpty ? nil : views
        return !views.isEmpty
    }
}

extension PDFSession {
    /// Applies an edit of ink that `owner`'s canvas made: the other views of the PDF are told of it, not `owner`.
    func applyInk(_ edit: PDFEdit, from owner: AnyObject) throws {
        try inkSides.whileApplying(from: owner) { try apply(edit) }
    }
}

extension PDFEdit {
    /// Whether the edit changes a page's ink strokes or their order, which a Pencil canvas showing the page's ink in
    /// another view of the PDF reads again. A deferred record written on its own changes no stroke: announced, the other
    /// side read the page again after each pause in writing, for nothing it shows (HUNT-427).
    var changesInk: Bool {
        switch self {
        case .updateInk(let update): !update.changesOnlyEditableRecord
        case .arrangeInk: true
        case .insert, .duplicate, .delete, .move, .replacePages, .rotate, .addMarkup, .recolorMarkup, .restoreMarkupColor, .removeAnnotation, .addPicture,
             .movePicture, .replacePicture, .arrange, .putBack, .arrangeTogether, .placeObjects, .addTextBox, .replaceTextBox, .nameTextBox, .removeTextBox,
             .addShape, .replaceShape, .bookmark, .removeOutlineItem, .restoreDestinations, .addNote, .replaceNote, .addInkRecording,
             .relinkInkRecordings: false
        }
    }
}
#endif
