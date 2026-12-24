/**
 * File: PDFSessionTextBoxes.swift
 * -------------------------------
 * Layer: UI
 * Description: Text boxes on PDF pages: adding, typing in, arranging and removing them as steps of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 24/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

/// A text box of a PDF page, known by its name and the page it is on. A box of another application may have no name
/// (Preview writes such), and is known by its rectangle.
struct PDFTextBoxSelection: Equatable {
    let boxName: String
    let page: PDFHistoryPage
    private let reference: PDFAnnotationReference

    init(boxName: String, page: PDFHistoryPage) {
        self.init(boxName: boxName, bounds: .null, page: page)
    }

    init(box: PDFTextBox, page: PDFHistoryPage) {
        self.init(boxName: box.name, bounds: box.name.isEmpty ? box.annotationBounds : .null, page: page)
    }

    private init(boxName: String, bounds: CGRect, page: PDFHistoryPage) {
        self.boxName = boxName
        self.page = page
        reference = PDFAnnotationReference(pageIndex: 0, name: boxName.isEmpty ? nil : boxName, annotationType: PDFTextBox.annotationTypeName, bounds: bounds)
    }

    /// The box among the annotations of a page.
    func annotation(on page: PDFPage) -> PDFAnnotation? { reference.annotation(among: page.annotations) }

    static func == (leftSelection: PDFTextBoxSelection, rightSelection: PDFTextBoxSelection) -> Bool {
        leftSelection.reference == rightSelection.reference && leftSelection.page === rightSelection.page
    }
}

/// What the PDF's text boxes are doing: nothing, one selected to be moved, resized, turned or
/// formatted, or one being typed in.
enum PDFTextBoxActivity: Equatable {
    case idle
    case selected(PDFTextBoxSelection)
    case editing(PDFTextBoxSelection)

    var selection: PDFTextBoxSelection? {
        switch self {
        case .idle: nil
        case .selected(let selection), .editing(let selection): selection
        }
    }

    var isEditing: Bool {
        switch self {
        case .editing: true
        case .idle, .selected: false
        }
    }
}

/// One step of the history for a box being typed in. Typing changes the box many times; the
/// document takes the text when typing pauses for a save and when it ends (`commitTextBox`),
/// and every one of those changes is this one step, so Undo takes the box back to how it was
/// before typing began.
@MainActor
final class PDFTextBoxEditStep {
    /// The box before typing began; nil for a box made by the text tool.
    let before: PDFTextBox?
    /// The box as the document has it now; nil while a new box has not been committed, or
    /// after its text was all removed.
    fileprivate(set) var after: PDFTextBox?
    let page: PDFHistoryPage
    fileprivate var isRegistered = false
    /// Where the box was among its page's layers when typing began, for Undo to put a box
    /// emptied, and so deleted, back there.
    fileprivate var formerStackingPosition: Int?

    init(before: PDFTextBox?, page: PDFHistoryPage) {
        self.before = before
        self.after = before
        self.page = page
    }
}

/// Text boxes on PDF pages. Each change is an ordinary `PDFEdit` that saving replays on the
/// file, and one step of the PDF's undo history.
extension PDFSession {
    /// A duplicate is placed this far right of and below its box, in points of the page as shown.
    static let duplicateOffsetPoints: CGFloat = 16

    /// Shows why a change of a text box or of the lasso's selection was not made, in the
    /// PDF's banner.
    func reportFailedChange(_ error: Error) {
        errorMessage.report(error)
    }

    func textBoxes(on page: PDFPage) -> [PDFTextBox] {
        PDFPageManager.textBoxes(on: page)
    }

    /// The topmost box at a point of the page, in the page's coordinates.
    func textBox(at pagePoint: CGPoint, on page: PDFPage) -> PDFTextBox? {
        textBoxes(on: page).last { box in box.contains(pagePoint) }
    }

    func textBox(_ selection: PDFTextBoxSelection) -> PDFTextBox? {
        guard let page = selection.page.page, page.document === document else { return nil }
        return selection.annotation(on: page).flatMap(PDFTextBox.init(annotation:))
    }

    // MARK: Changes

    /// Puts `to` in the place of `from` on the page, as one step named `actionName`; either
    /// may be nil, for a box added or removed.
    /// - Parameter run: Changes made in a row that are one step.
    func changeTextBox(from previous: PDFTextBox?, to next: PDFTextBox?, on page: PDFHistoryPage, actionName: String,
                       joining run: PDFHistoryStepRun? = nil) throws {
        guard previous != next else { return }
        let formerPosition = next == nil ? previous.flatMap { box in stackingPosition(of: box, on: page) } : nil
        try transitionTextBox(from: previous, to: next, on: page)
        let moveCount = followedNoteMoves.count
        registerStep(named: actionName, joining: run) { session in
            try session.transitionTextBox(from: session.linkingNow(next, asOf: moveCount), to: session.linkingNow(previous, asOf: moveCount), on: page,
                                          putBackAt: formerPosition)
        } redo: { session in
            try session.transitionTextBox(from: session.linkingNow(previous, asOf: moveCount), to: session.linkingNow(next, asOf: moveCount), on: page)
        }
    }

    /// A box as a step of the history has it, its links following the notes that moved since: the step was made after the first
    /// `moveCount` of the moves the PDF followed.
    private func linkingNow(_ box: PDFTextBox?, asOf moveCount: Int) -> PDFTextBox? {
        followedNoteMoves.dropFirst(moveCount).reduce(box) { box, moves in
            box?.relinked { address in SectionLink.address(address, following: moves) }
        }
    }

    /// Gives the document the box as typed so far, as the one step of `step`.
    /// - Parameter typingContinues: The commit is for a save while typing pauses, not its end. A box
    ///   emptied at that moment keeps the text the document last took: the next key may fill it, and
    ///   taking the box away would close its editor under the person typing.
    func commitTextBox(_ typed: PDFTextBox, in step: PDFTextBoxEditStep, typingContinues: Bool = false) throws {
        if typed.isEmpty, typingContinues { return }
        // A box whose text was removed is deleted, whatever entries another application kept in it:
        // they go with it. One that had no text when typing began, as another application can write
        // a box with empty `/Contents`, was emptied by no one: it stays as it was.
        let next: PDFTextBox? = typed.isEmpty ? (step.before?.isEmpty == true ? step.before : nil) : typed
        guard next != step.after else { return }
        // The name a box without one is given for typing is no change of it.
        if let after = step.after, after.name.isEmpty, next?.renamed("") == after { return }
        if !step.isRegistered, let before = step.before { step.formerStackingPosition = stackingPosition(of: before, on: step.page) }
        try transitionTextBox(from: step.after, to: next, on: step.page)
        step.after = next
        guard !step.isRegistered else { return }
        step.isRegistered = true
        let moveCount = followedNoteMoves.count
        let actionName = step.before == nil ? "Add Text Box" : next == nil ? "Delete Text Box" : "Edit Text"
        registerStep(named: actionName) { session in
            try session.transitionTextBox(from: session.linkingNow(step.after, asOf: moveCount),
                                          to: session.linkingNow(step.before, asOf: moveCount), on: step.page,
                                          putBackAt: step.after == nil ? step.formerStackingPosition : nil)
        } redo: { session in
            try session.transitionTextBox(from: session.linkingNow(step.before, asOf: moveCount),
                                          to: session.linkingNow(step.after, asOf: moveCount), on: step.page)
        }
    }

    /// The box to go on typing in once another device's version of its page has the page's place (`takePagesChanged`): as
    /// that version has it, with the text typed here unless the other device changed the text too. Nil when the other
    /// device deleted the box. The history was emptied, so what is typed next is a step again.
    func textBoxOnReplacedPage(_ typed: PDFTextBox, in step: PDFTextBoxEditStep) -> PDFTextBox? {
        guard let former = step.after else { return typed } // The document has no text of it yet.
        step.isRegistered = false
        // Another application's box may have no name, and is found by its rectangle.
        let reference = former.reference(onPageAt: 0)
        guard let current = step.page.page.flatMap({ page in reference.annotation(among: page.annotations) }).flatMap(PDFTextBox.init(annotation:)) else {
            step.after = nil
            return nil
        }
        step.after = current
        var followed = current.renamed(typed.name)
        if typed != former, current.plainText == former.plainText { followed.runs = typed.runs }
        return followed
    }

    /// - Parameter position: For a box added back by Undo, where it was among its page's layers.
    private func transitionTextBox(from previous: PDFTextBox?, to next: PDFTextBox?, on historyPage: PDFHistoryPage, putBackAt position: Int? = nil) throws {
        let pageIndex = try currentIndex(of: historyPage)
        switch (previous, next) {
        case (nil, nil): return
        case (nil, let added?):
            try apply(.addTextBox(page: pageIndex, textBox: added))
            try putBack(added.reference(onPageAt: pageIndex), at: position)
        case (let removed?, nil): try apply(.removeTextBox(removed.reference(onPageAt: pageIndex)))
        case (let replaced?, let replacement?): try apply(.replaceTextBox(replaced.reference(onPageAt: pageIndex), with: replacement))
        }
        textBoxesDidChange()
        if let selection = textBoxActivity.selection, textBox(selection) == nil, selection.page === historyPage,
           selection.boxName == previous?.name, next?.name != selection.boxName {
            textBoxActivity = .idle
        }
    }

    /// Changes the selected box, as its frame, its handle or its format popover does.
    func changeSelectedTextBox(actionName: String, joining run: PDFHistoryStepRun? = nil, _ change: (inout PDFTextBox) -> Void) throws {
        guard let selection = textBoxActivity.selection, let box = textBox(selection) else { throw PDFTextBoxError.boxMissing }
        var changed = box
        change(&changed)
        changed = PDFTextBoxLayout.fitted(changed)
        guard changed != box else { return }
        guard box.name.isEmpty else {
            return try changeTextBox(from: box, to: changed, on: selection.page, actionName: actionName, joining: run)
        }
        // A box without a name gets one with its first change, by which it stays selected where it now is.
        changed = changed.renamed(UUID().uuidString)
        try changeTextBox(from: box, to: changed, on: selection.page, actionName: actionName, joining: run)
        textBoxActivity = .selected(PDFTextBoxSelection(box: changed, page: selection.page))
    }

    private func stackingPosition(of box: PDFTextBox, on historyPage: PDFHistoryPage) -> Int? {
        guard let page = historyPage.page, let annotation = box.reference(onPageAt: 0).annotation(among: page.annotations) else { return nil }
        return PDFPageManager.stackingPosition(of: annotation, on: page)
    }

    /// Brings the selected box forward or sends it back among its page's objects (`PDFSessionStacking`).
    func arrangeSelectedTextBox(_ arrangement: PDFArrangement) throws {
        guard let selection = textBoxActivity.selection, let (annotation, page) = annotation(of: selection) else { throw PDFTextBoxError.boxMissing }
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: document.index(for: page))
        // Boxes without names in one place are told apart by lying topmost, which arranging changes: the box gets a name first,
        // by which it stays selected and Undo finds it.
        if reference.name == nil, possibleArrangements(of: annotation, on: page).contains(arrangement),
           page.annotations.contains(where: { other in other !== annotation && other.persistentName == nil && reference.matches(other) }) {
            let name = UUID().uuidString
            try apply(.nameTextBox(reference, name))
            textBoxActivity = .selected(PDFTextBoxSelection(boxName: name, page: selection.page))
        }
        try arrange(annotation, on: page, arrangement)
    }

    /// The arrangements that would move the selected box.
    var possibleArrangementsOfSelectedTextBox: Set<PDFArrangement> {
        guard let selection = textBoxActivity.selection, let (annotation, page) = annotation(of: selection) else { return [] }
        return possibleArrangements(of: annotation, on: page)
    }

    func deleteSelectedTextBox() throws {
        guard let selection = textBoxActivity.selection, let box = textBox(selection) else { return }
        textBoxActivity = .idle
        try changeTextBox(from: box, to: nil, on: selection.page, actionName: "Delete Text Box")
    }

    /// A copy of the selected box beside it, selected in its place.
    func duplicateSelectedTextBox() throws {
        guard let selection = textBoxActivity.selection, let box = textBox(selection), let page = selection.page.page else { return }
        let quarterTurns = ((page.rotation / 90) % 4 + 4) % 4
        // Right and down as the page is shown: on the unturned page that direction turns back.
        let shownOffset = CGPoint(x: Self.duplicateOffsetPoints, y: -Self.duplicateOffsetPoints)
        let offset = PictureRotation.vector(shownOffset, turnedBy: Double(quarterTurns) * .pi / 2)
        var copy = box.renamed(UUID().uuidString)
        copy.origin = CGPoint(x: box.origin.x + offset.x, y: box.origin.y + offset.y)
        try changeTextBox(from: nil, to: copy, on: selection.page, actionName: "Duplicate Text Box")
        textBoxActivity = .selected(PDFTextBoxSelection(boxName: copy.name, page: selection.page))
    }

    // MARK: New boxes

    /// A new box with its top-left corner at a point of the page, upright as the page is
    /// shown, as wide as `PDFTextBoxDefaults` says or as fits before the page's edge, in the
    /// look the last box was given.
    func newTextBox(at pagePoint: CGPoint, on page: PDFPage, style: PDFTextBoxDefaults) -> PDFTextBox {
        let quarterTurns = ((page.rotation / 90) % 4 + 4) % 4
        let rotation = PDFTextBox.uprightRotation(forPageQuarterTurns: quarterTurns)
        var box = PDFTextBox(runs: [], origin: pagePoint, width: PDFTextBoxDefaults.newBoxWidthPoints, height: 1, rotationRadians: rotation,
                             style: style.boxStyle)
        box.width = min(PDFTextBoxDefaults.newBoxWidthPoints, max(PDFTextBoxDefaults.narrowestNewBoxWidthPoints, roomBeforeEdge(of: box, on: page)))
        var fitted = PDFTextBoxLayout.fitted(PDFTextBox(name: box.name, runs: [PDFTextRun(text: " ", attributes: style.attributes)], origin: box.origin,
                                                        width: box.width, height: 1, rotationRadians: rotation, style: style.boxStyle))
        fitted.runs = []
        return fitted
    }

    /// How far the text can run from the box's corner before the page's edge, as shown.
    private func roomBeforeEdge(of box: PDFTextBox, on page: PDFPage) -> Double {
        let cropBox = page.bounds(for: .cropBox)
        let direction = box.textDirection
        let distances = [
            direction.dx > 0.5 ? Double(cropBox.maxX - box.origin.x) : nil, direction.dx < -0.5 ? Double(box.origin.x - cropBox.minX) : nil,
            direction.dy > 0.5 ? Double(cropBox.maxY - box.origin.y) : nil, direction.dy < -0.5 ? Double(box.origin.y - cropBox.minY) : nil,
        ].compactMap { distance in distance }
        return (distances.min() ?? PDFTextBoxDefaults.newBoxWidthPoints) - PDFTextBoxDefaults.pageMarginPoints
    }
}
