/**
 * File: PDFReplacementsTogether.swift
 * -----------------------------------
 * Layer: Apple
 * Description: Objects of a PDF page replaced one after another, put at their places in the page's stacking order in one pass.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */

import Foundation
import PDFKit

/// Keeps the places of objects replaced together. PDFKit only adds annotations at the end, so an object that is moved or
/// changed takes everything over it off the page and back (`PDFPageManager.replaceKeepingItsPlace`), which can be a page of
/// strokes. Replaced together, as the lasso's objects or those of a step of Undo, they stay at the end until
/// `putInOrder()`, which does that once for all of them.
final class PDFReplacementsTogether {
    private struct ReplacementsOnPage {
        let page: PDFPage
        /// As the page had them before the first replacement. Kept, as `replacements` knows each by its address.
        let annotationsBefore: [PDFAnnotation]
        /// What took the place of an annotation: a text box brings its links.
        var replacements: [ObjectIdentifier: [PDFAnnotation]] = [:]

        /// The annotations as they belong, each replacement where the former was and what was added since at the end.
        func annotationsInOrder() -> [PDFAnnotation] {
            let annotationsNow = page.annotations
            let identifiersNow = Set(annotationsNow.map(ObjectIdentifier.init))
            let inOrder = annotationsBefore.flatMap(replacement(of:)).filter { annotation in identifiersNow.contains(ObjectIdentifier(annotation)) }
            let identifiersInOrder = Set(inOrder.map(ObjectIdentifier.init))
            return inOrder + annotationsNow.filter { annotation in !identifiersInOrder.contains(ObjectIdentifier(annotation)) }
        }

        /// An object replaced twice has the last in its place.
        private func replacement(of annotation: PDFAnnotation) -> [PDFAnnotation] {
            replacements[ObjectIdentifier(annotation)].map { replacing in replacing.flatMap(replacement(of:)) } ?? [annotation]
        }
    }

    private var pages: [ReplacementsOnPage] = []
    /// Kept until the pages are in order, so no new annotation gets the address of one that is gone.
    private var formerAnnotations: [PDFAnnotation] = []

    /// Replaces an object, leaving its replacement at the end for now.
    func replace(_ former: PDFAnnotation, on page: PDFPage, removeFormer: () -> Void, addReplacement: () throws -> Void) rethrows {
        let pageIndex = pages.firstIndex { onPage in onPage.page === page } ?? pages.count
        if pageIndex == pages.count { pages.append(ReplacementsOnPage(page: page, annotationsBefore: page.annotations)) }
        removeFormer()
        let countWithoutFormer = page.annotations.count
        try addReplacement()
        pages[pageIndex].replacements[ObjectIdentifier(former)] = Array(page.annotations.dropFirst(countWithoutFormer))
        formerAnnotations.append(former)
    }

    /// An edit of another kind finds the pages in order.
    func prepare(for edit: PDFEdit) {
        if !edit.replacesObject { putInOrder() }
    }

    /// Puts what was replaced at its place, and gives the pictures of notes' sections their links again.
    func putInOrder() {
        for onPage in pages {
            let inOrder = onPage.annotationsInOrder()
            let firstMoved = zip(inOrder, onPage.page.annotations).enumerated().first { _, pair in pair.0 !== pair.1 }?.offset
            let addedBack = firstMoved.map { index in inOrder[index...].filter(PDFPageManager.isDrawnOnThePage) } ?? []
            for annotation in addedBack { onPage.page.removeAnnotation(annotation) }
            for annotation in addedBack { onPage.page.addBack(annotation) }
            PDFPageManager.synchronizeSectionLinks(on: onPage.page)
        }
        pages = []
        formerAnnotations = []
    }
}

extension PDFDocument {
    /// The objects being replaced together (`PDFPageManager.replacingObjectsTogether`).
    fileprivate(set) var replacementsTogether: PDFReplacementsTogether? {
        get { objc_getAssociatedObject(self, PDFPageManager.replacementsTogetherKey) as? PDFReplacementsTogether }
        set { objc_setAssociatedObject(self, PDFPageManager.replacementsTogetherKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }
}

extension PDFPageManager {
    /// The address of the class of what is kept, which stays the same and which nothing else uses.
    fileprivate static var replacementsTogetherKey: UnsafeRawPointer {
        UnsafeRawPointer(Unmanaged.passUnretained(PDFReplacementsTogether.self as AnyObject).toOpaque())
    }

    /// Applies several edits of a document. The objects they replace are put at their places in one pass, after the last of
    /// them or before the first edit that is no replacement, which finds the page in order.
    public static func replacingObjectsTogether(in document: PDFDocument, _ applyEdits: () throws -> Void) rethrows {
        guard document.replacementsTogether == nil else { return try applyEdits() }
        let replacementsTogether = PDFReplacementsTogether()
        document.replacementsTogether = replacementsTogether
        defer {
            document.replacementsTogether = nil
            replacementsTogether.putInOrder()
        }
        try applyEdits()
    }
}

extension PDFEdit {
    /// Puts an object in the place of another (`PDFPageManager.replaceKeepingItsPlace`).
    var replacesObject: Bool {
        if case .movePicture = self { return true }
        if case .replacePicture = self { return true }
        if case .replaceTextBox = self { return true }
        if case .replaceShape = self { return true }
        if case .replaceNote = self { return true }
        return false
    }
}
