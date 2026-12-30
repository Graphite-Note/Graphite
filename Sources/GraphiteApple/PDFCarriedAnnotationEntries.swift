/**
 * File: PDFCarriedAnnotationEntries.swift
 * ---------------------------------------
 * Layer: Apple
 * Description: What PDFKit leaves out of the annotations of a file as it writes the pages anew (attached files and sounds,
 *              opacity, which comment a reply answers, keys it does not know), read from that file and put into the one written.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
 */

import CoreGraphics
import Foundation
import PDFKit
import GraphiteCore

/// The entries of a document's annotations that go from the file they were read from into the file PDFKit wrote.
///
/// When a page or an outline entry changes, PDFKit writes each annotation from what it knows of its kind, and leaves the
/// rest out: the file of a `/FileAttachment` and the sound of a `/Sound` with every other stream, `/CA`, `/IRT`, `/NM`, the
/// lines of a wavy underline, a link that opens a file, and all keys of other applications. For an annotation without an
/// appearance it writes one of its own, opaque or empty, which readers then show in place of drawing the annotation.
///
/// Before such a write each annotation read from a file is marked with a number (`mark(_:)`), which PDFKit writes. As the
/// written file is cleaned up (`PDFObjectCompaction`), a marked annotation gets the entries it lost, as the file it was read
/// from has them, and the mark is left out. What PDFKit wrote stays, as it holds what was changed since. An entry that leads
/// to another annotation leads to that one in the written file; one that leads to a page, or to an annotation that was
/// deleted, is left out.
///
/// A highlight, underline or strikethrough in a file PDFKit wrote is drawn again from its colour alone, opaque: one whose
/// colour is the same gets the appearance it had.
///
/// PDFKit also draws an appearance for an annotation without one that is taken off its page and added back, which keeps an
/// object under another application's marks (`PDFPageManager.replaceKeepingItsPlace`). When no page changes, only those
/// annotations are marked, and get back what they were.
public struct PDFCarriedAnnotationEntries {
    static let markKey = "GraphiteAnnotationInFile"

    /// Entries that are not carried: those PDFKit always writes, those that name objects the written file does not have
    /// (pages, form fields, accessibility tags, layers), and Apple's own copy of an annotation, which would be out of date.
    private static let keysLeftOut: Set<String> = [
        "Type", "Subtype", "Rect", "P", "Parent", "Popup", "AP", "AS", "Dest", "StructParent", "OC", applesCopyKey
    ]
    /// The annotation once more, as Apple's applications keep it.
    private static let applesCopyKey = "AAPL:AKExtras"
    /// What PDFKit writes though the file it read has no such entry. A width of 0 hides a line, and an empty appearance all.
    private static let keysPDFKitAdds = ["AP", "Border", "DA", applesCopyKey]
    /// PDFKit writes these kinds with all they need, or as parts of what is lost with a page change anyway.
    private static let kindsLeftOut: Set<String> = ["Popup", "Widget"]
    /// A link is written with all of these. Documents have links by the thousand, so only one with more is marked.
    private static let linkKeysKept: Set<String> = [
        "Type", "Subtype", "Rect", "Border", "C", "F", "H", "A", "Dest", "P", "StructParent", "NM", "M", "BS", "QuadPoints", "Contents"
    ]
    private static let linkActionsKept: Set<String> = ["GoTo", "URI", "Named"]

    private struct MarkedAnnotation {
        let inFile: PDFAnnotationInFile
        let pageIndex: Int
        /// For a highlight, underline or strikethrough that is to look as in the file it was read from.
        let appearance: CGPDFStreamRef?
    }

    private let annotationsByMark: [Int: MarkedAnnotation]

    // MARK: Before the write

    /// Whether an annotation of a file could be written without some of its entries. Graphite's ink, which pages have by
    /// the thousand strokes, never is.
    static func mayLoseEntries(_ dictionary: CGPDFDictionaryRef) -> Bool {
        guard let kind = PDFAnnotationFileEntries.name("Subtype", in: dictionary), !kindsLeftOut.contains(kind),
              !hasEntry(PDFPageManager.groupKey.rawValue, in: dictionary) else { return false }
        guard kind == "Link" else { return true }
        if let actionKind = actionKind(of: dictionary), !linkActionsKept.contains(actionKind) { return true }
        return !linkKeysKept.isSuperset(of: keys(of: dictionary).filter { key in !key.hasPrefix("Graphite") })
    }

    /// The entries in `keysPDFKitAdds` that an annotation does not have.
    static func keysPDFKitAdds(to dictionary: CGPDFDictionaryRef) -> [String] {
        keysPDFKitAdds.filter { key in !hasEntry(key, in: dictionary) }
    }

    /// Marks each annotation on the pages that was read from a file, or only those added back to their page, for the
    /// write (`PDFDocument.carriedAnnotationEntries`). Call it once the edits are made, right before the write.
    static func mark(_ document: PDFDocument, onPages pageIndices: some Sequence<Int>, onlyAddedBack: Bool = false) {
        var annotationsByMark: [Int: MarkedAnnotation] = [:]
        // A file that could not be cleaned up kept its marks: they do not begin at the same number.
        var mark = Int.random(in: 1...1_000_000_000)
        for pageIndex in pageIndices {
            for annotation in document.page(at: pageIndex)?.annotations ?? [] {
                guard let inFile = annotation.inFile, !onlyAddedBack || inFile.isAddedBack else { continue }
                mark += 1
                let appearance = inFile.appearanceOfMark.flatMap { drawn in
                    drawn.color == PDFMarkupDetails(annotation: annotation).color ? drawn.stream : nil
                }
                annotationsByMark[mark] = MarkedAnnotation(inFile: inFile, pageIndex: pageIndex, appearance: appearance)
                annotation.setValue(NSNumber(value: mark), forAnnotationKey: PDFAnnotationKey(rawValue: markKey))
                if document.isEncrypted { setTextAgain(of: inFile.dictionary, on: annotation) }
            }
        }
        document.carriedAnnotationEntries = annotationsByMark.isEmpty ? nil : PDFCarriedAnnotationEntries(annotationsByMark: annotationsByMark)
    }

    /// PDFKit writes, and encrypts, text it does not know once it is set again. In an encrypted file no other text can be
    /// carried. It writes text that begins with a slash as a name, so that is left out. A comment's formatted text, which
    /// PDFKit does not write under its own key, goes under Graphite's, which is then renamed (`TextBoxRichTextPromotion`);
    /// a text box has it there already.
    private static func setTextAgain(of dictionary: CGPDFDictionaryRef, on annotation: PDFAnnotation) {
        if annotation.type != PDFTextBox.annotationTypeName, let richText = PDFAnnotationFileEntries.text(richTextKey, in: dictionary),
           !richText.hasPrefix("/") {
            annotation.setValue(richText, forAnnotationKey: PDFPageManager.textBoxRichTextKey)
        }
        for key in keys(of: dictionary) where key != richTextKey && !isLeftOut(key, of: dictionary) && !writtenByPDFKit.contains(key) {
            var string: CGPDFStringRef?
            guard CGPDFDictionaryGetString(dictionary, key, &string), let string, let text = CGPDFStringCopyTextString(string) as String?,
                  !text.hasPrefix("/") else { continue }
            annotation.setValue(text, forAnnotationKey: PDFAnnotationKey(rawValue: "/" + key))
        }
    }

    // MARK: In the written file

    /// What changes in the written file.
    struct Placement {
        /// The marked annotations' new bytes, by object number.
        fileprivate(set) var replacements: [Int: Data] = [:]
        /// What each of them refers to now.
        fileprivate(set) var references: [Int: [Int]] = [:]
        /// Objects the file did not have. Their bytes are made as they are written, one attached file at a time.
        fileprivate(set) var addedObjects: [(number: Int, bytes: () -> Data)] = []
    }

    /// - Parameters:
    ///   - annotationNumbers: The objects that have a mark.
    ///   - pageNumbersByAnnotation: The page of each object a page names as its annotation. PDFKit writes one with a popup
    ///     twice, once for the popup alone.
    ///   - isEncrypted: Whether the written file is; the text and streams put into it would have to be encrypted too, so
    ///     only entries without any are carried.
    ///   - currentBytes: An object as it will be written so far.
    func placement(annotationNumbers: [Int], pageNumbersByAnnotation: [Int: Int], firstFreeNumber: Int, isEncrypted: Bool,
                   currentBytes: (Int) -> Data?) -> Placement {
        var objects: [(number: Int, mark: Int, object: EditedObject)] = []
        var numbersByMark: [Int: Int] = [:]
        for number in annotationNumbers.sorted() {
            guard let object = currentBytes(number).flatMap(EditedObject.init(bytes:)), case .integer(let mark)? = object.dictionary.entries[Self.markKey]
                else { continue }
            objects.append((number, mark, object))
            if numbersByMark[mark] == nil || pageNumbersByAnnotation[number] != nil { numbersByMark[mark] = number }
        }
        var marksByDictionary: [CGPDFDictionaryRef: [Int]] = [:]
        for (mark, annotation) in annotationsByMark { marksByDictionary[annotation.inFile.dictionary, default: []].append(mark) }

        var placement = Placement()
        var writer = PDFCopiedObjectWriter(firstFreeNumber: firstFreeNumber, takesTextAndStreams: !isEncrypted)
        for (number, mark, object) in objects {
            var edited = object
            if let annotation = annotationsByMark[mark] {
                // A page and its duplicate have annotations of the same object of the file.
                let numberOfAnnotation = { (dictionary: CGPDFDictionaryRef) -> Int? in
                    let marks = marksByDictionary[dictionary] ?? []
                    return marks.first { other in annotationsByMark[other]?.pageIndex == annotation.pageIndex }.flatMap { other in numbersByMark[other] }
                }
                Self.restore(annotation.inFile, in: &edited, writer: &writer, numberOfAnnotation: numberOfAnnotation)
                if let appearance = annotation.appearance.flatMap({ stream in writer.text(ofNormalAppearance: stream) }) {
                    edited.setEntry("AP", to: appearance)
                }
                // A film plays in the page its annotation names; PDFKit names none.
                if annotation.inFile.namesItsPage, let pageNumber = pageNumbersByAnnotation[number] {
                    edited.setEntry("P", to: "\(pageNumber) 0 R")
                }
            }
            edited.removeEntry(Self.markKey)
            edited.removeEntry(Self.markKey, inDictionariesUnder: Self.applesCopyKey)
            var references: [Int] = []
            PDFSyntaxValue.dictionary(edited.dictionary).collectReferences(into: &references)
            placement.replacements[number] = edited.bytes
            placement.references[number] = references
        }
        // The streams are read as they are written, from files these entries keep open.
        placement.addedObjects = writer.objects.map { added in (added.number, { withExtendedLifetime(self) { added.bytes() } }) }
        return placement
    }

    private static func restore(_ inFile: PDFAnnotationInFile, in written: inout EditedObject, writer: inout PDFCopiedObjectWriter,
                                numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) {
        let dictionary = inFile.dictionary
        let isTextBox = written.dictionary.entries["Subtype"] == .name(PDFTextBox.annotationTypeName)
        let contentKeys = PDFAnnotationFileEntries.name("Subtype", in: dictionary).flatMap { kind in contentKeysByKind[kind] } ?? []
        for key in inFile.keysAddedByPDFKit where !(isTextBox && key == "DA") { written.removeEntry(key) }
        for key in keys(of: dictionary).sorted() where !isLeftOut(key, of: dictionary) && !inFile.keysAddedByPDFKit.contains(key) {
            // PDFKit writes these otherwise: the font by another name than the file's form has it (a text box is drawn with
            // it), a link into another file without the file, and before iOS 27 an attached file as one without a content.
            let replacesWritten = key == "DA" && !isTextBox || key == "A" || contentKeys.contains(key)
            guard replacesWritten || written.dictionary.entries[key] == nil,
                  let value = writer.text(of: key, in: dictionary, numberOfAnnotation: numberOfAnnotation) else { continue }
            written.setEntry(key, to: value)
        }
        // How it answers a comment means nothing without the comment.
        if written.dictionary.entries["IRT"] == nil { written.removeEntry("RT") }
    }

    private static func isLeftOut(_ key: String, of dictionary: CGPDFDictionaryRef) -> Bool {
        if keysLeftOut.contains(key) || key.hasPrefix("Graphite") { return true }
        // PDFKit writes a link within the document, which leads nowhere once its page is deleted, and one to an address.
        return key == "A" && actionKind(of: dictionary).map(linkActionsKept.contains) == true
    }

    private static func actionKind(of dictionary: CGPDFDictionaryRef) -> String? {
        var action: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dictionary, "A", &action), let action else { return nil }
        return PDFAnnotationFileEntries.name("S", in: action)
    }

    /// Whether every page still has the annotations marked on it, in the file as it will be used.
    func areKept(in writtenDocument: PDFDocument) -> Bool {
        let countsByPageIndex = Dictionary(grouping: annotationsByMark.values, by: \.pageIndex).mapValues(\.count)
        return countsByPageIndex.allSatisfy { pageIndex, count in
            guard let pageDictionary = writtenDocument.page(at: pageIndex)?.pageRef?.dictionary else { return false }
            return PDFAnnotationInFile.annotationDictionaries(of: pageDictionary).count >= count
        }
    }

    // MARK: Before a page change

    /// The entries with a file, a sound or a film, by the kind of annotation that has them.
    private static let contentKeysByKind: [String: [String]] = [
        "FileAttachment": ["FS"], "Sound": ["Sound"], "Movie": ["Movie"], "Screen": ["A", "AA"], "RichMedia": ["RichMediaContent"]
    ]

    /// Whether a page change, or an export of the page, takes the file, the sound or the film from an annotation of a file: it
    /// cannot be carried into the written file. No text or stream can into an encrypted one.
    static func losesContent(of dictionary: CGPDFDictionaryRef, isEncrypted: Bool = false) -> Bool {
        guard let kind = PDFAnnotationFileEntries.name("Subtype", in: dictionary) else { return false }
        var writer = PDFCopiedObjectWriter(firstFreeNumber: 1, takesTextAndStreams: !isEncrypted)
        return (contentKeysByKind[kind] ?? []).contains { key in
            guard hasEntry(key, in: dictionary), !isLeftOut(key, of: dictionary) else { return false }
            // Which object an annotation is does not matter here: any number does.
            let numberOfAnnotation = { (other: CGPDFDictionaryRef) in PDFCopiedObjectWriter.isAnnotation(other) ? 1 : nil }
            return writer.text(of: key, in: dictionary, numberOfAnnotation: numberOfAnnotation) == nil
        }
    }

    /// The formatted text of a comment or a text box.
    private static let richTextKey = "RC"
    /// Text PDFKit writes itself for every kind.
    private static let writtenByPDFKit: Set<String> = ["Contents", "T", "DA", "M", "NM"]

    static func hasEntry(_ key: String, in dictionary: CGPDFDictionaryRef) -> Bool {
        var object: CGPDFObjectRef?
        return CGPDFDictionaryGetObject(dictionary, key, &object)
    }

    static func keys(of dictionary: CGPDFDictionaryRef) -> Set<String> {
        var keys: Set<String> = []
        CGPDFDictionaryApplyBlock(dictionary, { key, _, _ in
            keys.insert(String(cString: key))
            return true
        }, nil)
        return keys
    }
}

extension PDFDocument {
    /// What the file written next gets back; nil when nothing in the document is marked.
    fileprivate(set) var carriedAnnotationEntries: PDFCarriedAnnotationEntries? {
        get { objc_getAssociatedObject(self, PDFAnnotationInFile.associationKey) as? PDFCarriedAnnotationEntries }
        set { objc_setAssociatedObject(self, PDFAnnotationInFile.associationKey, newValue, .OBJC_ASSOCIATION_RETAIN) }
    }
}
