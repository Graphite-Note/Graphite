/**
 * File: PDFLinkedFile.swift
 * -------------------------
 * Layer: Apple
 * Description: The other file a link on a PDF's page names and the place in it, read from the link's dictionary, as
 *              PDFKit gives such a link without its page; and the place of a PDF that a name stands for.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */
import CoreGraphics
import Foundation
import PDFKit

/// The other file a link on a PDF's page names (`/GoToR`, `/Launch`), as an address from the PDF's own folder.
///
/// PDFKit gives a link to a page of another PDF without the page, and reads the file's name wrongly when it has an accent:
/// it takes the old spelling (`/F`) byte by byte and leaves out the one meant for every script (`/UF`).
public enum PDFLinkedFile {
    /// The part of an address after `#` that names a place by its name, as Acrobat writes it.
    private static let namedPlaceKey = "nameddest="
    /// The most entries of a PDF's list of names looked at, so a damaged one that runs in a circle ends.
    private static let maximumNameCount = 200_000

    /// The percent-encoded address of the file `link` names, with its place: `Exercises/Sheet%202.pdf#page=3&offset=72,400,0`.
    /// Nil for a link that names no other file, and for one its page's file no longer has.
    public static func address(of link: PDFAnnotation) -> String? {
        PDFAnnotationFileEntries.withFileDictionary(of: link) { dictionary in
            var action: CGPDFDictionaryRef?, kind: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetDictionary(dictionary, "A", &action), let action, CGPDFDictionaryGetName(action, "S", &kind), let kind,
                  ["GoToR", "Launch"].contains(String(cString: kind)), let path = path(in: action),
                  let address = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
            return address + (fragment(ofDestinationIn: action).map { fragment in "#" + fragment } ?? "")
        }
    }

    /// The name of a place in an address's part after `#`: `nameddest=intro`, or the name alone, as LaTeX writes it.
    public static func placeName(inFragment fragment: String) -> String? {
        if fragment.lowercased().hasPrefix(namedPlaceKey) { return String(fragment.dropFirst(namedPlaceKey.count)).removingPercentEncoding }
        return fragment.isEmpty || fragment.contains("=") ? nil : fragment.removingPercentEncoding
    }

    /// The page and place that `name` stands for in the PDF at `location`, as a link's part after `#`: `page=3&offset=72,400,0`.
    /// It reads the file, off the main thread.
    public static func fragment(ofPlaceNamed name: String, inFileAt location: URL) -> String? {
        guard let document = CGPDFDocument(location as CFURL), document.isUnlocked, let catalog = document.catalog,
              let destination = destination(named: name, in: catalog) else { return nil }
        var pageDictionary: CGPDFDictionaryRef?
        guard CGPDFArrayGetDictionary(destination, 0, &pageDictionary), let pageDictionary, document.numberOfPages > 0,
              let pageNumber = (1...document.numberOfPages).first(where: { number in document.page(at: number)?.dictionary == pageDictionary })
        else { return nil }
        return fragment(ofPage: pageNumber, destination)
    }

    // MARK: The file

    private static func path(in action: CGPDFDictionaryRef) -> String? {
        var specification: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(action, "F", &specification), let specification else { return text("F", in: action) }
        return text("UF", in: specification) ?? text("F", in: specification)
    }

    static func text(_ key: String, in dictionary: CGPDFDictionaryRef) -> String? {
        var string: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dictionary, key, &string), let string,
              let text = CGPDFStringCopyTextString(string) as String?, !text.isEmpty else { return nil }
        return text
    }

    // MARK: The place

    /// The place a link names: a page by its number, counted from 0, or a name for the other file to find.
    private static func fragment(ofDestinationIn action: CGPDFDictionaryRef) -> String? {
        var destination: CGPDFArrayRef?, pageIndex: CGPDFInteger = 0
        if CGPDFDictionaryGetArray(action, "D", &destination), let destination {
            guard CGPDFArrayGetInteger(destination, 0, &pageIndex), pageIndex >= 0, pageIndex < Int.max else { return nil }
            return fragment(ofPage: Int(pageIndex) + 1, destination)
        }
        var name: UnsafePointer<CChar>?
        let placeName = text("D", in: action) ?? (CGPDFDictionaryGetName(action, "D", &name) ? name.map { name in String(cString: name) } : nil)
        return placeName?.addingPercentEncoding(withAllowedCharacters: .alphanumerics).map { name in namedPlaceKey + name }
    }

    private static func fragment(ofPage pageNumber: Int, _ destination: CGPDFArrayRef) -> String {
        guard let place = place(of: destination), let top = place.top else { return "page=\(pageNumber)" }
        return "page=\(pageNumber)&offset=\(place.left ?? 0),\(top),0"
    }

    /// The left and top edges a destination scrolls to, each nil where it leaves it out; nil for one that names a page alone.
    static func place(of destination: CGPDFArrayRef) -> (left: Double?, top: Double?)? {
        var kind: UnsafePointer<CChar>?
        guard CGPDFArrayGetName(destination, 1, &kind), let kind else { return nil }
        func number(_ index: Int) -> Double? {
            var number: CGPDFReal = 0
            return CGPDFArrayGetNumber(destination, index, &number) ? Double(number) : nil
        }
        return switch String(cString: kind) {
        case "XYZ": (number(2), number(3))
        case "FitV", "FitBV": (number(2), nil)
        case "FitH", "FitBH": (nil, number(2))
        case "FitR": (number(2), number(5))
        default: nil
        }
    }

    // MARK: Names

    /// The place `name` stands for: in the catalog's dictionary of names, as the first PDFs had it, or in its tree of names.
    private static func destination(named name: String, in catalog: CGPDFDictionaryRef) -> CGPDFArrayRef? {
        var dictionary: CGPDFDictionaryRef?, object: CGPDFObjectRef?
        if CGPDFDictionaryGetDictionary(catalog, "Dests", &dictionary), let dictionary, CGPDFDictionaryGetObject(dictionary, name, &object), let object {
            return destination(in: object)
        }
        var names: CGPDFDictionaryRef?, root: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names,
              CGPDFDictionaryGetDictionary(names, "Dests", &root), let root else { return nil }
        return search(forPlaceNamed: name, inTreeFrom: root).place
    }

    /// Looks for `name` in the tree of names below `root`, and says how many branches it read. It reads no more branches than
    /// names, however often a damaged tree names the same ones.
    static func search(forPlaceNamed name: String, inTreeFrom root: CGPDFDictionaryRef,
                       maximumNameCount: Int = maximumNameCount) -> (place: CGPDFArrayRef?, readBranchCount: Int) {
        var pendingNodes = [root], entriesLeft = maximumNameCount, readBranchCount = 0
        while let node = pendingNodes.popLast(), entriesLeft > 0 {
            var children: CGPDFArrayRef?, entries: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(node, "Kids", &children), let children {
                for childIndex in 0..<min(CGPDFArrayGetCount(children), maximumNameCount - readBranchCount) {
                    readBranchCount += 1
                    var child: CGPDFDictionaryRef?
                    if CGPDFArrayGetDictionary(children, childIndex, &child), let child { pendingNodes.append(child) }
                }
            }
            entriesLeft -= 1
            guard CGPDFDictionaryGetArray(node, "Names", &entries), let entries else { continue }
            // Each name is followed by its place.
            for nameIndex in stride(from: 0, to: CGPDFArrayGetCount(entries) - 1, by: 2) where entriesLeft > 0 {
                entriesLeft -= 1
                var writtenName: CGPDFStringRef?, object: CGPDFObjectRef?
                guard CGPDFArrayGetString(entries, nameIndex, &writtenName), let writtenName, CGPDFStringCopyTextString(writtenName) as String? == name,
                      CGPDFArrayGetObject(entries, nameIndex + 1, &object), let object else { continue }
                return (destination(in: object), readBranchCount)
            }
        }
        return (nil, readBranchCount)
    }

    /// A place in this file as a link or an outline entry has it: written out, or by its name.
    static func destination(writtenAs object: CGPDFObjectRef, in catalog: CGPDFDictionaryRef) -> CGPDFArrayRef? {
        var string: CGPDFStringRef?, name: UnsafePointer<CChar>?
        if CGPDFObjectGetValue(object, .string, &string), let string, let placeName = CGPDFStringCopyTextString(string) as String? {
            return destination(named: placeName, in: catalog)
        }
        if CGPDFObjectGetValue(object, .name, &name), let name { return destination(named: String(cString: name), in: catalog) }
        return destination(in: object)
    }

    /// A named place, written as it is or in a dictionary's `/D`.
    private static func destination(in object: CGPDFObjectRef) -> CGPDFArrayRef? {
        var array: CGPDFArrayRef?, dictionary: CGPDFDictionaryRef?
        if CGPDFObjectGetValue(object, .array, &array) { return array }
        guard CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary, CGPDFDictionaryGetArray(dictionary, "D", &array) else { return nil }
        return array
    }
}
