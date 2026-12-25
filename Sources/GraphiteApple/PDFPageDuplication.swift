/**
 * File: PDFPageDuplication.swift
 * ------------------------------
 * Layer: Apple
 * Description: Duplicates a page of a PDF with its annotations and their Graphite keys, which PDFKit's copy of a page
 *              read from a file leaves out, a shown page's combined ink groups, and the pages its links lead to. A
 *              text box typed in meanwhile is not hidden in the duplicate.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */
import Foundation
import PDFKit
import GraphiteCore

extension PDFPageManager {
    /// Puts a copy of the page after it, with its annotations and their Graphite keys.
    static func duplicate(_ source: PDFPage, at pageIndex: Int, in document: PDFDocument) throws {
        guard let duplicate = source.copy() as? PDFPage else { throw GraphiteError.invalidFile("Cannot duplicate page.") }
        document.insert(duplicate, at: pageIndex + 1)
        removeAddedPopups(from: duplicate, copiedFrom: source)
        if holdsLinks(source) { carryLinkTargets(from: source, to: duplicate) }
        carryGraphiteKeys(from: source, to: duplicate)
        carryCombinedInk(from: source, to: duplicate)
        showBoxTypedIn(on: source, in: duplicate)
    }

    /// Takes off the popup PDFKit gives the copy of a note that has none, when the page's annotations were read before. With
    /// one annotation more than its page a duplicate was taken for another page: its ink, pictures and text boxes lost their
    /// Graphite keys with the next save, and could no longer be changed as such.
    private static func removeAddedPopups(from duplicate: PDFPage, copiedFrom source: PDFPage) {
        let sourceTypes = source.annotations.map(\.type)
        guard duplicate.annotations.count > sourceTypes.count else { return }
        var position = 0
        for annotation in duplicate.annotations {
            if position < sourceTypes.count, annotation.type == sourceTypes[position] {
                position += 1
            } else if annotation.type == popupTypeName {
                duplicate.removeAnnotation(annotation)
            }
        }
    }

    private static let popupTypeName = "Popup"

    /// Makes the links of a duplicate lead where the page's own do: those of a copy of a copy led nowhere until the PDF was
    /// opened again.
    private static func carryLinkTargets(from source: PDFPage, to duplicate: PDFPage) {
        let sourceLinks = links(on: source), duplicateLinks = links(on: duplicate)
        guard sourceLinks.count == duplicateLinks.count else { return }
        for (sourceLink, duplicateLink) in zip(sourceLinks, duplicateLinks) { point(duplicateLink, where: sourceLink) }
    }

    /// Shows the copy of a text box that is hidden on its own page only while it is typed in there.
    private static func showBoxTypedIn(on source: PDFPage, in duplicate: PDFPage) {
        let sourceAnnotations = source.annotations
        guard sourceAnnotations.contains(where: \.isHiddenWhileTypedIn) else { return }
        let duplicateAnnotations = duplicate.annotations
        guard duplicateAnnotations.count == sourceAnnotations.count else { return }
        for (sourceAnnotation, duplicateAnnotation) in zip(sourceAnnotations, duplicateAnnotations) where sourceAnnotation.isHiddenWhileTypedIn {
            duplicateAnnotation.setHiddenWhileTypedIn(false)
        }
    }

    /// Gives a duplicate's annotations the Graphite keys of those they copy: a page whose annotations PDFKit read from
    /// the file copies them without keys it does not know, so every save lost a duplicated page's ink groups (HUNT-370).
    static func carryGraphiteKeys(from source: PDFPage, to duplicate: PDFPage) {
        let sourceAnnotations = source.annotations
        let duplicateAnnotations = duplicate.annotations
        guard sourceAnnotations.count == duplicateAnnotations.count else { return }
        for (sourceAnnotation, duplicateAnnotation) in zip(sourceAnnotations, duplicateAnnotations) where sourceAnnotation.type == duplicateAnnotation.type {
            for key in graphiteAnnotationKeys {
                guard let value = sourceAnnotation.value(forAnnotationKey: key), duplicateAnnotation.value(forAnnotationKey: key) == nil else { continue }
                duplicateAnnotation.setValue(value, forAnnotationKey: key)
            }
        }
    }

    /// A duplicate of a shown page draws its combined ink groups as the page does (`PDFCombinedInkGroup`): the copy of
    /// each group's one annotation draws a copy of the group.
    static func carryCombinedInk(from source: PDFPage, to duplicate: PDFPage) {
        let sourceAnnotations = source.annotations
        guard sourceAnnotations.contains(where: { annotation in annotation.combinedInkGroup != nil }) else { return }
        let duplicateAnnotations = duplicate.annotations
        guard duplicateAnnotations.count == sourceAnnotations.count else { return }
        for (sourceAnnotation, duplicateAnnotation) in zip(sourceAnnotations, duplicateAnnotations) {
            guard let combinedGroup = sourceAnnotation.combinedInkGroup else { continue }
            duplicateAnnotation.becomeCombinedInk(combinedGroup.copy())
        }
    }
}
