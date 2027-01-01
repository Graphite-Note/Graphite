/**
 * File: PDFPageObjectChanges.swift
 * --------------------------------
 * Layer: UI
 * Description: Tells the views of an open PDF that a page's pictures, text boxes or shapes changed, once for changes made together.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import Foundation
import GraphiteApple

/// Who draws or arranges a page's objects, told after each change of them. A view goes through all the annotations of the pages
/// it shows when it is told, every stroke among them, so changes made together, as the lasso's or a step of Undo, are told once,
/// when the last is made.
@MainActor
final class PDFPageObjectChanges {
    /// Told when a page's text boxes change, keyed by the view drawing them.
    private var textBoxObservers: [ObjectIdentifier: () -> Void] = [:]
    /// Told after an edit adds, changes, removes or reorders a page's pictures, text boxes or shapes
    /// (`PDFEdit.changesPageObjects`), keyed by the view that draws or arranges them.
    private var objectObservers: [ObjectIdentifier: () -> Void] = [:]
    private var holdCount = 0
    private var heldTextBoxChange = false
    private var heldObjectChange = false

    func followTextBoxes(for owner: AnyObject, _ changed: (() -> Void)?) { textBoxObservers[ObjectIdentifier(owner)] = changed }

    func followObjects(for owner: AnyObject, _ changed: (() -> Void)?) { objectObservers[ObjectIdentifier(owner)] = changed }

    func objectsDidChange() {
        guard holdCount == 0 else { heldObjectChange = true; return }
        for changed in objectObservers.values { changed() }
    }

    func textBoxesDidChange() {
        guard holdCount == 0 else { heldTextBoxChange = true; return }
        for changed in textBoxObservers.values { changed() }
    }

    /// Holds what is told until `release()`, for changes made one after another before anything is drawn.
    func hold() { holdCount += 1 }

    /// Tells what changed since `hold()`, unless an outer hold goes on.
    func release() {
        holdCount -= 1
        guard holdCount == 0 else { return }
        if heldObjectChange { heldObjectChange = false; objectsDidChange() }
        if heldTextBoxChange { heldTextBoxChange = false; textBoxesDidChange() }
    }
}

extension PDFSession {
    /// Registers a view that draws the PDF's text boxes, told after each change of one.
    func registerTextBoxChangeObserver(for owner: AnyObject, _ changed: @escaping () -> Void) {
        objectChanges.followTextBoxes(for: owner, changed)
    }

    func unregisterTextBoxChangeObserver(for owner: AnyObject) { objectChanges.followTextBoxes(for: owner, nil) }

    /// Registers a view that draws a page's objects over the ink or arranges them, told after each edit of them.
    func registerPageObjectsChangeObserver(for owner: AnyObject, _ changed: @escaping () -> Void) {
        objectChanges.followObjects(for: owner, changed)
    }

    func unregisterPageObjectsChangeObserver(for owner: AnyObject) { objectChanges.followObjects(for: owner, nil) }

    func textBoxesDidChange() { objectChanges.textBoxesDidChange() }

    /// Changes several objects of a page: they are put in the page's stacking order in one pass, and the views that draw
    /// them are told once, after the last.
    func changeObjectsTogether(_ changes: () throws -> Void) rethrows {
        objectChanges.hold()
        defer { objectChanges.release() }
        try PDFPageManager.replacingObjectsTogether(in: document, changes)
    }
}
