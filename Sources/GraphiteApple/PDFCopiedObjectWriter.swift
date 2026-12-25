/**
 * File: PDFCopiedObjectWriter.swift
 * ---------------------------------
 * Layer: Apple
 * Description: Writes values of one PDF file, read with Core Graphics, as text for another, with the dictionaries and streams
 *              they hold as objects of their own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import CoreGraphics
import Foundation

/// Copies entries of dictionaries from one PDF file into another.
///
/// Every dictionary and stream a value holds becomes an object, once however often it is named, so a file attached to an
/// annotation and to its copy on a duplicated page is written once, and values that go in a circle end.
struct PDFCopiedObjectWriter {
    /// Values nested deeper, or a single entry of more values than this, are not copied: a damaged file could go on without end.
    private static let maximumNesting = 64
    private static let maximumValueCountPerEntry = 100_000
    /// The filters Core Graphics takes off a stream, or, for the last two, leaves as the picture they are.
    private static let readableFilters: Set<String> = [
        "FlateDecode", "Fl", "LZWDecode", "LZW", "ASCII85Decode", "A85", "ASCIIHexDecode", "AHx", "RunLengthDecode", "RL", "DCTDecode", "DCT", "JPXDecode"
    ]
    /// What says how a stream is packed, which is said anew, and Core Graphics' keys of a stream outside the file.
    private static let streamKeysWrittenAnew: Set<String> = ["Length", "Filter", "DecodeParms", "DP", "DL", "F", "FFilter", "FDecodeParms"]
    /// These lead from an object to one that holds it, so what is copied goes without them.
    private static let kindsNotCopied: Set<String> = ["Page", "Pages", "Catalog", "StructElem", "StructTreeRoot"]

    /// False for an encrypted file: text and streams in it are encrypted, each with a key of its object.
    let takesTextAndStreams: Bool
    private let firstFreeNumber: Int
    private(set) var objects: [(number: Int, bytes: () -> Data)] = []
    private var numbersByObject: [OpaquePointer: Int] = [:]
    /// The dictionary or stream each of `objects` is a copy of.
    private var copiedObjects: [OpaquePointer] = []
    private var valueCount = 0

    init(firstFreeNumber: Int, takesTextAndStreams: Bool) {
        self.firstFreeNumber = firstFreeNumber
        self.takesTextAndStreams = takesTextAndStreams
    }

    /// The value of an entry as it is written in the other file; nil, and no object is added, when it cannot be copied whole.
    /// - Parameter numberOfAnnotation: The object an annotation of the file is in the other file.
    mutating func text(of key: String, in dictionary: CGPDFDictionaryRef, numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        var object: CGPDFObjectRef?
        guard CGPDFDictionaryGetObject(dictionary, key, &object), let object else { return nil }
        return whole { writer in writer.text(of: object, nesting: 0, numberOfAnnotation: numberOfAnnotation) }
    }

    /// The same for an appearance, named as the value of `/AP`.
    mutating func text(ofNormalAppearance stream: CGPDFStreamRef) -> String? {
        guard takesTextAndStreams else { return nil }
        return whole { writer in writer.reference(to: stream, nesting: 0, numberOfAnnotation: { _ in nil }) }.map { reference in "<< /N \(reference) >>" }
    }

    /// What `write` gives, or nil and the objects as they were before.
    private mutating func whole(_ write: (inout Self) -> String?) -> String? {
        let objectCountBefore = objects.count
        valueCount = 0
        if let text = write(&self) { return text }
        for copied in copiedObjects[objectCountBefore...] { numbersByObject[copied] = nil }
        copiedObjects.removeSubrange(objectCountBefore...)
        objects.removeSubrange(objectCountBefore...)
        return nil
    }

    private mutating func text(of object: CGPDFObjectRef, nesting: Int, numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        valueCount += 1
        guard nesting < Self.maximumNesting, valueCount <= Self.maximumValueCountPerEntry else { return nil }
        switch CGPDFObjectGetType(object) {
        case .null: return "null"
        case .boolean:
            var boolean: CGPDFBoolean = 0
            return CGPDFObjectGetValue(object, .boolean, &boolean) ? (boolean != 0 ? "true" : "false") : nil
        case .integer:
            var integer: CGPDFInteger = 0
            return CGPDFObjectGetValue(object, .integer, &integer) ? String(integer) : nil
        case .real:
            var real: CGPDFReal = 0
            return CGPDFObjectGetValue(object, .real, &real) && real.isFinite ? PDFNumberText.text(Double(real)) : nil
        case .name:
            var name: UnsafePointer<CChar>?
            return CGPDFObjectGetValue(object, .name, &name) ? name.map(Self.nameText) : nil
        case .string:
            var string: CGPDFStringRef?
            guard takesTextAndStreams, CGPDFObjectGetValue(object, .string, &string), let string else { return nil }
            return Self.stringText(string)
        case .array:
            var array: CGPDFArrayRef?
            guard CGPDFObjectGetValue(object, .array, &array), let array else { return nil }
            return text(of: array, nesting: nesting, numberOfAnnotation: numberOfAnnotation)
        case .dictionary:
            var dictionary: CGPDFDictionaryRef?
            guard CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary else { return nil }
            return reference(to: dictionary, nesting: nesting, numberOfAnnotation: numberOfAnnotation)
        case .stream:
            var stream: CGPDFStreamRef?
            guard takesTextAndStreams, CGPDFObjectGetValue(object, .stream, &stream), let stream else { return nil }
            return reference(to: stream, nesting: nesting, numberOfAnnotation: numberOfAnnotation)
        @unknown default: return nil
        }
    }

    private mutating func text(of array: CGPDFArrayRef, nesting: Int, numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        var elements: [String] = []
        for index in 0..<CGPDFArrayGetCount(array) {
            var element: CGPDFObjectRef?
            guard CGPDFArrayGetObject(array, index, &element), let element,
                  let text = text(of: element, nesting: nesting + 1, numberOfAnnotation: numberOfAnnotation) else { return nil }
            elements.append(text)
        }
        return "[ " + elements.joined(separator: " ") + " ]"
    }

    // MARK: Objects

    private mutating func addObject(for object: OpaquePointer) -> (number: Int, position: Int) {
        let position = objects.count, number = firstFreeNumber + position
        numbersByObject[object] = number
        copiedObjects.append(object)
        objects.append((number, { Data() }))
        return (number, position)
    }

    private mutating func reference(to dictionary: CGPDFDictionaryRef, nesting: Int, numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        if let number = numberOfAnnotation(dictionary) { return "\(number) 0 R" }
        if let number = numbersByObject[dictionary.rawValue] { return "\(number) 0 R" }
        if Self.isAnnotation(dictionary) { return nil }
        if let kind = PDFAnnotationFileEntries.name("Type", in: dictionary), Self.kindsNotCopied.contains(kind) { return nil }
        let (number, position) = addObject(for: dictionary.rawValue)
        guard let text = entriesText(of: dictionary, without: [], nesting: nesting, numberOfAnnotation: numberOfAnnotation) else { return nil }
        let bytes = Data("\(number) 0 obj\n<< \(text) >>\nendobj\n".utf8)
        objects[position].bytes = { bytes }
        return "\(number) 0 R"
    }

    private mutating func reference(to stream: CGPDFStreamRef, nesting: Int, numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        if let number = numbersByObject[stream.rawValue] { return "\(number) 0 R" }
        guard let dictionary = CGPDFStreamGetDictionary(stream), Self.isReadable(dictionary) else { return nil }
        let (number, position) = addObject(for: stream.rawValue)
        guard let text = entriesText(of: dictionary, without: Self.streamKeysWrittenAnew, nesting: nesting, numberOfAnnotation: numberOfAnnotation) else {
            return nil
        }
        objects[position].bytes = { Self.objectBytes(of: stream, number: number, entriesText: text) }
        return "\(number) 0 R"
    }

    private mutating func entriesText(of dictionary: CGPDFDictionaryRef, without keysLeftOut: Set<String>, nesting: Int,
                                      numberOfAnnotation: (CGPDFDictionaryRef) -> Int?) -> String? {
        var entries: [(key: String, name: String, object: CGPDFObjectRef)] = []
        CGPDFDictionaryApplyBlock(dictionary, { key, object, _ in
            entries.append((String(cString: key), Self.nameText(key), object))
            return true
        }, nil)
        var texts: [String] = []
        for entry in entries.sorted(by: { first, second in first.key < second.key }) where !keysLeftOut.contains(entry.key) {
            // The page an action or a caption is on says nothing the annotation's own page does not.
            if entry.key == "P", Self.isPage(entry.object) { continue }
            guard let text = text(of: entry.object, nesting: nesting + 1, numberOfAnnotation: numberOfAnnotation) else { return nil }
            texts.append(entry.name + " " + text)
        }
        return texts.joined(separator: " ")
    }

    /// An annotation may leave out its type, and has a kind and a rectangle.
    static func isAnnotation(_ dictionary: CGPDFDictionaryRef) -> Bool {
        if let type = PDFAnnotationFileEntries.name("Type", in: dictionary) { return type == "Annot" }
        return PDFAnnotationFileEntries.name("Subtype", in: dictionary) != nil && PDFAnnotationFileEntries.rectangle(in: dictionary) != nil
    }

    private static func isPage(_ object: CGPDFObjectRef) -> Bool {
        var dictionary: CGPDFDictionaryRef?
        guard CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary else { return false }
        return PDFAnnotationFileEntries.name("Type", in: dictionary) == "Page"
    }

    // MARK: Streams

    private static func isReadable(_ dictionary: CGPDFDictionaryRef) -> Bool {
        var object: CGPDFObjectRef?
        // The stream is in a file of its own.
        if CGPDFDictionaryGetObject(dictionary, "F", &object) { return false }
        guard CGPDFDictionaryGetObject(dictionary, "Filter", &object), let object, CGPDFObjectGetType(object) != .null else { return true }
        if let name = PDFAnnotationFileEntries.name("Filter", in: dictionary) { return readableFilters.contains(name) }
        var filters: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "Filter", &filters), let filters else { return false }
        return (0..<CGPDFArrayGetCount(filters)).allSatisfy { index in
            var name: UnsafePointer<CChar>?
            return CGPDFArrayGetName(filters, index, &name) && name.map { name in readableFilters.contains(String(cString: name)) } == true
        }
    }

    /// The stream's object, packed again when that makes it smaller; one Core Graphics cannot read is an empty value.
    private static func objectBytes(of stream: CGPDFStreamRef, number: Int, entriesText: String) -> Data {
        autoreleasepool {
            var format = CGPDFDataFormat.raw
            guard let contents = CGPDFStreamCopyData(stream, &format) as Data? else { return Data("\(number) 0 obj\nnull\nendobj\n".utf8) }
            var stored = contents
            var filter = ""
            switch format {
            case .jpegEncoded: filter = " /Filter /DCTDecode"
            case .JPEG2000: filter = " /Filter /JPXDecode"
            default:
                if let packed = PDFDocumentMetadataReplacement.zlibStream(of: contents), packed.count < contents.count {
                    stored = packed
                    filter = " /Filter /FlateDecode"
                }
            }
            var bytes = Data("\(number) 0 obj\n<< \(entriesText)\(filter) /Length \(stored.count) >>\nstream\n".utf8)
            bytes.append(stored)
            bytes.append(Data("\nendstream\nendobj\n".utf8))
            return bytes
        }
    }

    // MARK: Tokens

    /// A key or a name with its slash, and as `#xx` every byte that would end it.
    static func nameText(_ name: UnsafePointer<CChar>) -> String {
        var text = "/"
        for byte in UnsafeBufferPointer(start: name, count: strlen(name)).map({ character in UInt8(bitPattern: character) }) {
            if byte > 0x20, byte < 0x7F, !"#%()<>[]{}/".utf8.contains(byte) {
                text.append(Character(UnicodeScalar(byte)))
            } else {
                text += "#" + hexadecimalDigits(byte)
            }
        }
        return text
    }

    /// The string's bytes as they are, whatever text they spell: between parentheses when all of them can be read.
    private static func stringText(_ string: CGPDFStringRef) -> String {
        guard let start = CGPDFStringGetBytePtr(string) else { return "()" }
        let bytes = UnsafeBufferPointer(start: start, count: CGPDFStringGetLength(string))
        guard bytes.allSatisfy({ byte in byte >= 0x20 && byte < 0x7F && !"()\\".utf8.contains(byte) }) else {
            return "<" + bytes.map(hexadecimalDigits).joined() + ">"
        }
        return "(" + String(decoding: bytes, as: UTF8.self) + ")"
    }

    private static func hexadecimalDigits(_ byte: UInt8) -> String {
        (byte < 0x10 ? "0" : "") + String(byte, radix: 16, uppercase: true)
    }
}
