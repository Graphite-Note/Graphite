/**
 * File: PDFSessionMarkup.swift
 * ----------------------------
 * Layer: UI
 * Description: Highlights, underlines and strikethroughs on PDF pages: marking selected text (changing or joining
 *              a mark of the same kind already on it, never stacking another), recolouring and removing a mark,
 *              and removing the marks an eraser stroke passed over, each one step of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.41
 * Date: 30/12/2026
 */

import Foundation
import PDFKit
import GraphiteCore
import GraphiteApple

/// One page's part of a markup step, which undo reverses and redo makes again. The page is
/// named through its history box, not its index: pages inserted, deleted or moved in
/// between would otherwise put the markup on another page.
enum PDFMarkupChange {
    /// A mark taken off its page, and what lay over it then; no place when nothing covered it.
    struct RemovedMark {
        let markup: PDFMarkup
        let place: PDFObjectPlace?
    }

    /// Marks taken off the page, in this order, then marks put on it.
    case replace(removed: [RemovedMark], added: [PDFMarkup], page: PDFHistoryPage)
    /// A mark given `color`. `previous` keeps its exact colour before, which may be none of
    /// Graphite's colours; `reference` finds it, by name or, unnamed, by its rectangle.
    case recolor(previous: PDFMarkup, reference: PDFAnnotationReference, color: PDFMarkupColor, page: PDFHistoryPage)

    /// The edit not saved yet that `edit` takes back: a mark put back after its removal, or removed after it was put on
    /// the page. A mark made again from what Graphite reads of it lacks what PDFKit does not write: its comment's window.
    /// Only edits of marks may stand between the two. A mark the file gives no name is not matched, as nothing tells it from
    /// another at its place: it is made again, with its colour, opacity, comment, author, dates and subject.
    static func indexOfEdit(undoneBy edit: PDFEdit, in edits: ArraySlice<PDFEdit>) -> Int? {
        for index in edits.indices.reversed() {
            switch (edits[index], edit) {
            case (.removeAnnotation(let reference), .addMarkup(let pageIndex, let markup)),
                 (.addMarkup(let pageIndex, let markup), .removeAnnotation(let reference)):
                if reference.pageIndex == pageIndex, reference.name == markup.name, reference.annotationType == markup.kind.annotationTypeName { return index }
            case (.removeAnnotation, .removeAnnotation), (.addMarkup, .addMarkup): continue
            default: return nil
            }
        }
        return nil
    }

    /// Whether `edit` puts back under what covered it a mark whose removal was taken back (`indexOfEdit(undoneBy:in:)`), and
    /// not one the edits not saved yet add: the file has the mark at its place still.
    static func putsBackMarkStillInFile(_ edit: PDFEdit, after edits: [PDFEdit]) -> Bool {
        guard case .putBack(let reference, _) = edit, PDFMarkupKind(annotationType: reference.annotationType) != nil else { return false }
        return !edits.contains { earlierEdit in
            if case .addMarkup(_, let markup) = earlierEdit { markup.name == reference.name } else { false }
        }
    }
}

extension PDFSession {
    /// Marks the selected text with a mark of `kind`, page by page, as one step named after
    /// the kind. Where a mark of the kind is already on the text, it changes that mark or
    /// joins the marks into one (`PDFMarkupOverlap`); text marked again in the same colour
    /// is left as it is, and no step is made.
    func addMarkup(_ kind: PDFMarkupKind, color: PDFMarkupColor, for selection: PDFSelection) throws {
        let linesByPage = selection.markupLinesByPage(in: document)
        guard !linesByPage.isEmpty else { throw GraphiteError.unavailable("Select some PDF text first.") }
        var changes: [PDFMarkupChange] = []
        for (pageIndex, lineBounds) in linesByPage {
            guard let page = document.page(at: pageIndex) else { throw GraphiteError.invalidFile("Page no longer exists.") }
            if let change = try mark(lineBounds, on: page, at: pageIndex, kind: kind, color: color) { changes.append(change) }
        }
        registerMarkupStep(named: kind.title, changes)
    }

    func removeMarkup(_ annotation: PDFAnnotation, on page: PDFPage) throws {
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound, let markup = PDFMarkup.withOpacity(of: annotation) else { return }
        let place = PDFPageManager.place(ofMark: annotation, on: page)
        try apply(.removeAnnotation(PDFAnnotationReference(annotation: annotation, pageIndex: pageIndex)))
        registerMarkupStep(named: "Remove \(markup.kind.title)",
                           [.replace(removed: [.init(markup: markup, place: place)], added: [], page: historyPage(for: page))])
    }

    /// Removes the marks, on any pages, as one step: one undo puts every one back on its page where it was. A mark no
    /// longer on its page is skipped; none left, no step. The step is named for the one mark's kind, or "Remove Marks".
    func removeMarkups(_ marks: [(annotation: PDFAnnotation, page: PDFPage)]) throws {
        var removedByPage: [(page: PDFPage, removed: [PDFMarkupChange.RemovedMark])] = []
        for (annotation, page) in marks {
            let pageIndex = document.index(for: page)
            guard pageIndex != NSNotFound, annotation.page === page, let markup = PDFMarkup.withOpacity(of: annotation) else { continue }
            let removedMark = PDFMarkupChange.RemovedMark(markup: markup, place: PDFPageManager.place(ofMark: annotation, on: page))
            try apply(.removeAnnotation(PDFAnnotationReference(annotation: annotation, pageIndex: pageIndex)))
            if let pagePosition = removedByPage.firstIndex(where: { entry in entry.page === page }) {
                removedByPage[pagePosition].removed.append(removedMark)
            } else {
                removedByPage.append((page, [removedMark]))
            }
        }
        let removed = removedByPage.flatMap(\.removed)
        guard let onlyMark = removed.first?.markup else { return }
        let actionName = removed.count == 1 ? "Remove \(onlyMark.kind.title)" : "Remove Marks"
        registerMarkupStep(named: actionName, removedByPage.map { entry in .replace(removed: entry.removed, added: [], page: historyPage(for: entry.page)) })
    }

    /// Gives a mark another colour, as one step; a mark that has the colour already is left alone.
    func recolorMarkup(_ annotation: PDFAnnotation, on page: PDFPage, to color: PDFMarkupColor) throws {
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound, let previousMarkup = PDFMarkup.withOpacity(of: annotation), !previousMarkup.hasColor(color) else { return }
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: pageIndex)
        try apply(.recolorMarkup(reference, color: color))
        registerMarkupStep(named: "Change Color", [.recolor(previous: previousMarkup, reference: reference, color: color, page: historyPage(for: page))])
    }

    // MARK: Marking text on one page

    /// Marks the lines on one page, applying the edits, and returns what undo reverses; nil
    /// when the text already has this mark.
    private func mark(_ lineBounds: [CGRect], on page: PDFPage, at pageIndex: Int, kind: PDFMarkupKind,
                      color: PDFMarkupColor) throws -> PDFMarkupChange? {
        let existingMarks: [(annotation: PDFAnnotation, markup: PDFMarkup)] = page.annotations.compactMap { annotation in
            guard PDFMarkupKind(annotationType: annotation.type) == kind, let markup = PDFMarkup(annotation: annotation) else { return nil }
            return (annotation, markup)
        }
        let runsVertically = lineBounds.first.map { line in page.markupLineDirection(of: line) != .leftToRight } ?? false
        let outcome = PDFMarkupOverlap.outcome(ofMarking: lineBounds, over: existingMarks.map { mark in
            PDFMarkupOverlap.ExistingMark(lineBounds: mark.markup.lineBounds, hasMarkingColor: mark.markup.hasColor(color))
        }, runsVertically: runsVertically)
        switch outcome {
        case .unchanged:
            return nil
        case .add(let addedLines):
            let markup = PDFMarkup(kind: kind, color: color, lineBounds: addedLines)
            try apply(.addMarkup(page: pageIndex, markup: markup))
            return .replace(removed: [], added: [markup], page: historyPage(for: page))
        case .recolor(let markIndex):
            let recolored = existingMarks[markIndex]
            let previousMarkup = PDFMarkup.withOpacity(of: recolored.annotation) ?? recolored.markup
            let reference = PDFAnnotationReference(annotation: recolored.annotation, pageIndex: pageIndex)
            try apply(.recolorMarkup(reference, color: color))
            return .recolor(previous: previousMarkup, reference: reference, color: color, page: historyPage(for: page))
        case .join(let markIndices, let joinedLines):
            let absorbed = markIndices.map { markIndex in
                let mark = existingMarks[markIndex]
                return (annotation: mark.annotation, markup: PDFMarkup.withOpacity(of: mark.annotation) ?? mark.markup)
            }
            let removed = try absorbed.map { mark in
                let place = PDFPageManager.place(ofMark: mark.annotation, on: page)
                try apply(.removeAnnotation(PDFAnnotationReference(annotation: mark.annotation, pageIndex: pageIndex)))
                return PDFMarkupChange.RemovedMark(markup: mark.markup, place: place)
            }
            let joined = PDFMarkup(kind: kind, color: color, lineBounds: joinedLines,
                                   originalDetails: PDFMarkupDetails.joiningNotes(of: absorbed.map(\.markup), in: color))
            try apply(.addMarkup(page: pageIndex, markup: joined))
            return .replace(removed: removed, added: [joined], page: historyPage(for: page))
        }
    }

    // MARK: Undo and redo

    /// Registers the changes as one step; no changes make no step.
    private func registerMarkupStep(named actionName: String, _ changes: [PDFMarkupChange]) {
        guard !changes.isEmpty else { return }
        registerStep(named: actionName) { session in
            for change in changes.reversed() { try session.reverse(change) }
        } redo: { session in
            for change in changes { try session.makeAgain(change) }
        }
    }

    private func reverse(_ change: PDFMarkupChange) throws {
        switch change {
        case .replace(let removed, let added, let page):
            for markup in added.reversed() { try removeMarkup(markup, on: page) }
            for mark in removed { try apply(.addMarkup(page: currentIndex(of: page), markup: mark.markup)) }
            // The last removed first: what lay over a mark may be one removed after it.
            for mark in removed.reversed() { try putBack(reference(to: mark.markup, on: page), at: mark.place) }
        case .recolor(let previous, let reference, _, let page):
            // The exact former colour: `previous.color` is only the nearest of Graphite's.
            try apply(.restoreMarkupColor(currentReference(reference, on: page), from: previous))
        }
    }

    private func makeAgain(_ change: PDFMarkupChange) throws {
        switch change {
        case .replace(let removed, let added, let page):
            for mark in removed { try removeMarkup(mark.markup, on: page) }
            for markup in added { try apply(.addMarkup(page: currentIndex(of: page), markup: markup)) }
        case .recolor(_, let reference, let color, let page):
            try apply(.recolorMarkup(currentReference(reference, on: page), color: color))
        }
    }

    private func currentReference(_ reference: PDFAnnotationReference, on page: PDFHistoryPage) throws -> PDFAnnotationReference {
        PDFAnnotationReference(pageIndex: try currentIndex(of: page), name: reference.name, annotationType: reference.annotationType, bounds: reference.bounds)
    }

    /// The reference carries the bounds, so the markup is still found after an older
    /// build's page change dropped its name from the file.
    private func removeMarkup(_ markup: PDFMarkup, on page: PDFHistoryPage) throws {
        try apply(.removeAnnotation(reference(to: markup, on: page)))
    }

    private func reference(to markup: PDFMarkup, on page: PDFHistoryPage) throws -> PDFAnnotationReference {
        PDFAnnotationReference(pageIndex: try currentIndex(of: page), name: markup.name, annotationType: markup.kind.annotationTypeName, bounds: markup.bounds)
    }
}
