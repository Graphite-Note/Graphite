/**
 * File: PDFOutlineFilePlace.swift
 * -------------------------------
 * Layer: Apple
 * Description: The place on its page an outline entry names, read from the PDF's file where PDFKit does not tell it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import PDFKit

/// The height (`/FitH`), upright edge (`/FitV`) or rectangle (`/FitR`) an outline entry goes to: PDFKit gives such an
/// entry's page alone, only `/XYZ` with its place.
public enum PDFOutlineFilePlace {
    /// The place on `page`, in the page's own points, that the entry at `path` (child indices from the outline's root)
    /// names in the file `document` was read from; a part the entry leaves out is PDFKit's unspecified value. Nil when the
    /// file's entry there has another label or page, as after the outline was changed. It reads only the entries it
    /// passes, and changes nothing.
    @MainActor public static func point(ofEntryAt path: [Int], labelled label: String?, on page: PDFPage, in document: PDFDocument) -> CGPoint? {
        guard let catalog = document.documentRef?.catalog, let entry = entry(at: path, in: catalog),
              let label, PDFLinkedFile.text("Title", in: entry) == label,
              let destination = destination(of: entry, in: catalog) else { return nil }
        var pageDictionary: CGPDFDictionaryRef?
        guard CGPDFArrayGetDictionary(destination, 0, &pageDictionary), let pageDictionary, page.pageRef?.dictionary == pageDictionary,
              let place = PDFLinkedFile.place(of: destination), place.left != nil || place.top != nil else { return nil }
        return CGPoint(x: place.left.map { left in CGFloat(left) } ?? kPDFDestinationUnspecifiedValue,
                       y: place.top.map { top in CGFloat(top) } ?? kPDFDestinationUnspecifiedValue)
    }

    private static func entry(at path: [Int], in catalog: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
        var entry: CGPDFDictionaryRef?
        guard !path.isEmpty, CGPDFDictionaryGetDictionary(catalog, "Outlines", &entry) else { return nil }
        for childIndex in path {
            guard let parent = entry, CGPDFDictionaryGetDictionary(parent, "First", &entry) else { return nil }
            for _ in 0..<childIndex {
                guard let earlierEntry = entry, CGPDFDictionaryGetDictionary(earlierEntry, "Next", &entry) else { return nil }
            }
        }
        return entry
    }

    /// The entry's own `/Dest`, or that of its action, which goes to a page of this file.
    private static func destination(of entry: CGPDFDictionaryRef, in catalog: CGPDFDictionaryRef) -> CGPDFArrayRef? {
        var action: CGPDFDictionaryRef?, kind: UnsafePointer<CChar>?, object: CGPDFObjectRef?
        if CGPDFDictionaryGetObject(entry, "Dest", &object), let object { return PDFLinkedFile.destination(writtenAs: object, in: catalog) }
        guard CGPDFDictionaryGetDictionary(entry, "A", &action), let action, CGPDFDictionaryGetName(action, "S", &kind), let kind,
              String(cString: kind) == "GoTo", CGPDFDictionaryGetObject(action, "D", &object), let object else { return nil }
        return PDFLinkedFile.destination(writtenAs: object, in: catalog)
    }
}
