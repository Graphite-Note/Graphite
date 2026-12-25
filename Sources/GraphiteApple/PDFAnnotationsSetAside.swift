/**
 * File: PDFAnnotationsSetAside.swift
 * ----------------------------------
 * Layer: Apple
 * Description: Another application's marks for redaction, wavy underlines and insertion marks kept through a write that makes
 *              PDFKit write every page anew: it carries the redactions out, and draws the others as nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import PDFKit

/// Annotations of the kinds PDFKit does harm to as it writes a page anew, which it does with every page when only one of
/// them was moved, added or deleted.
///
/// A mark for redaction (`/Redact`) names words that are still in the file, and are to stay there until the application
/// that marked them takes them out. PDFKit carries the redaction out: the words under the mark leave the page, and so do
/// the annotations that touch it, whoever made them.
///
/// For such a write each is an annotation of a kind PDFKit does not know, and the bytes written get the standard kind back
/// (`TextBoxRichTextPromotion.find`), in an encrypted file too. What PDFKit leaves out of them, such as where the marked lines
/// are, `PDFCarriedAnnotationEntries` puts back.
enum PDFAnnotationsSetAside {
    private static let kinds = ["Redact", "Squiggly", "Caret"]
    private static let kindPrefix = "GraphiteSetAside"

    /// Call it on a document that is written, never on one that is shown, once its edits are made.
    static func setAside(_ annotation: PDFAnnotation) {
        guard let kind = annotation.type, kinds.contains(kind) else { return }
        annotation.type = kindPrefix + kind
    }

    /// The standard kind of an annotation of the written file that was set aside; nil for any other dictionary.
    static func standardKind(of dictionary: PDFSyntaxDictionary) -> String? {
        guard case .name(let writtenKind)? = dictionary.entries["Subtype"], writtenKind.hasPrefix(kindPrefix) else { return nil }
        return kinds.first { kind in writtenKind == kindPrefix + kind }
    }

    /// What makes the annotation one of the standard kind again: the range of the file replaced, and what by.
    static func restoration(of dictionary: PDFSyntaxDictionary) -> (range: Range<Int>, insertion: Data)? {
        guard let kind = standardKind(of: dictionary), let kindRange = dictionary.sourceRanges["Subtype"] else { return nil }
        return (range: kindRange, insertion: Data(("/" + kind).utf8))
    }
}
