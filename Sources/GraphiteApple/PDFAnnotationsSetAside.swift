/**
 * File: PDFAnnotationsSetAside.swift
 * ----------------------------------
 * Layer: Apple
 * Description: Another application's marks for redaction, wavy underlines and insertion marks kept as they are through a
 *              write that makes PDFKit write every page anew: it carries the redactions out, and leaves the others without
 *              what readers draw them from.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import Foundation
import PDFKit

/// Annotations of the kinds PDFKit does harm to as it writes a page anew, which it does with every page when only one of
/// them was moved, added or deleted.
///
/// - A mark for redaction (`/Redact`) names words that are still in the file, and are to stay there until the application
///   that marked them takes them out. PDFKit carries the redaction out: the words under the mark leave the page, and so do
///   the annotations that touch it, whoever made them.
/// - Of these marks, wavy underlines (`/Squiggly`) and insertion marks (`/Caret`) PDFKit leaves out where the marked lines
///   are, and writes an empty appearance for one that has none, in place of what readers would draw.
///
/// For such a write each is an annotation of a kind PDFKit does not know, and the bytes written get the standard kind back
/// (`TextBoxRichTextPromotion.find`).
enum PDFAnnotationsSetAside {
    private static let kinds = ["Redact", "Squiggly", "Caret"]
    private static let kindPrefix = "GraphiteSetAside"
    /// For an annotation without an appearance: the empty one PDFKit writes is left out again.
    private static let kindPrefixWithoutAppearance = "GraphiteSetAsideWithoutAppearance"
    /// The standard keys PDFKit leaves out or writes otherwise (the font of `/DA` by its full name, which is not the one the
    /// form's resources have), each with the one its value is kept under for the write.
    private static let keysSetAside = [("QuadPoints", "GraphiteSetAsideCorners"), ("DA", "GraphiteSetAsideDefaultAppearance")]
    /// PDFKit writes these once they are set again: a redaction's words and whether they repeat, and an insertion mark's sign
    /// and the room around it.
    private static let keysSetAgain = ["/OverlayText", "/Repeat", "/Sy", "/RD"].map(PDFAnnotationKey.init(rawValue:))
    /// Eight numbers for each marked line; an annotation with more than this is taken for damaged, and marks its rectangle.
    private static let maximumCornerNumberCount = 8 * 10_000

    /// Call it on a document that is written, never on one that is shown, once its edits are made.
    static func setAside(_ annotation: PDFAnnotation) {
        guard let kind = annotation.type, kinds.contains(kind) else { return }
        // The dictionary is found by the annotation's kind too, so it is asked before the kind changes.
        let fileValues = PDFAnnotationFileEntries.withFileDictionary(of: annotation) { dictionary in
            (hasAppearance: hasAppearance(dictionary), kept: [corners(in: dictionary), defaultAppearance(in: dictionary)] as [Any?])
        }
        let storedValues = keysSetAgain.map { key in (key, annotation.value(forAnnotationKey: key)) }
        annotation.type = (fileValues?.hasAppearance == false ? kindPrefixWithoutAppearance : kindPrefix) + kind
        for case (let key, let storedValue?) in storedValues { annotation.setValue(storedValue, forAnnotationKey: key) }
        for case ((_, let keptKey), let keptValue?) in zip(keysSetAside, fileValues?.kept ?? []) {
            annotation.setValue(keptValue, forAnnotationKey: PDFAnnotationKey(rawValue: "/" + keptKey))
        }
    }

    private static func hasAppearance(_ dictionary: CGPDFDictionaryRef) -> Bool {
        var appearances: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(dictionary, "AP", &appearances)
    }

    /// Where the marked lines are, as the file has them; nil without them.
    private static func corners(in dictionary: CGPDFDictionaryRef) -> [NSNumber]? {
        var corners: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "QuadPoints", &corners), let corners,
              CGPDFArrayGetCount(corners) <= maximumCornerNumberCount else { return nil }
        return (0..<CGPDFArrayGetCount(corners)).map { index in
            var number: CGPDFReal = 0
            return NSNumber(value: CGPDFArrayGetNumber(corners, index, &number) ? Double(number) : 0)
        }
    }

    /// After a space, which means nothing in it: PDFKit writes text that starts with a slash as a name.
    private static func defaultAppearance(in dictionary: CGPDFDictionaryRef) -> String? {
        PDFAnnotationFileEntries.text("DA", in: dictionary).map { text in " " + text }
    }

    /// The standard kind of an annotation of the written file that was set aside; nil for any other dictionary.
    static func standardKind(of dictionary: PDFSyntaxDictionary) -> String? {
        guard case .name(let writtenKind)? = dictionary.entries["Subtype"], writtenKind.hasPrefix(kindPrefix) else { return nil }
        return kinds.first { kind in writtenKind == kindPrefix + kind || writtenKind == kindPrefixWithoutAppearance + kind }
    }

    /// What makes the annotation a standard one again: the ranges of the file replaced, and what by.
    static func restorations(of dictionary: PDFSyntaxDictionary) -> [(range: Range<Int>, insertion: Data)] {
        guard let kind = standardKind(of: dictionary), let kindRange = dictionary.sourceRanges["Subtype"] else { return [] }
        var restorations = [(range: kindRange, insertion: Data(("/" + kind).utf8))]
        for (key, keptKey) in keysSetAside {
            guard let keptRange = dictionary.entryRanges[keptKey] else { continue }
            if let writtenRange = dictionary.entryRanges[key] { restorations.append((range: writtenRange, insertion: Data())) }
            restorations.append((range: keptRange.lowerBound..<(keptRange.lowerBound + keptKey.utf8.count + 1), insertion: Data(("/" + key).utf8)))
        }
        if dictionary.entries["Subtype"] == .name(kindPrefixWithoutAppearance + kind), let appearanceRange = dictionary.entryRanges["AP"] {
            restorations.append((range: appearanceRange, insertion: Data()))
        }
        return restorations
    }
}
