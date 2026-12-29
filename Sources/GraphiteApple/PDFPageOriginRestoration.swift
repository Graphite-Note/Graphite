/**
 * File: PDFPageOriginRestoration.swift
 * ------------------------------------
 * Layer: Apple
 * Description: Gives the pages of a file PDFKit wrote the beginning of their boxes back, where PDFKit moved each page to
 *              begin at zero, so a place on a page has the same coordinates before and after a save.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 28/12/2026
 */
import Foundation
import PDFKit

/// Where the pages of a document begin: the lower left corner of each page box that is elsewhere than at zero, as in many
/// journals and cropped pages.
public struct PDFPageOrigins: Equatable, Sendable {
    let pageCount: Int
    let originsByPageIndex: [Int: CGPoint]

    /// How far, in points, an origin in a written file may be from the page's: a file holds rounded numbers.
    private static let tolerance: CGFloat = 0.01

    public init(of document: PDFDocument) {
        pageCount = document.pageCount
        var originsByPageIndex: [Int: CGPoint] = [:]
        for pageIndex in 0..<document.pageCount {
            guard let origin = document.page(at: pageIndex)?.bounds(for: .mediaBox).origin, origin != .zero else { continue }
            originsByPageIndex[pageIndex] = origin
        }
        self.originsByPageIndex = originsByPageIndex
    }

    /// Whether every page begins at zero, so nothing can have moved.
    var isEmpty: Bool { originsByPageIndex.isEmpty }

    /// Whether each page of the document, as it was written and read again, begins where it did.
    func areKept(in writtenDocument: PDFDocument) -> Bool {
        originsByPageIndex.allSatisfy { pageIndex, origin in
            guard let writtenOrigin = writtenDocument.page(at: pageIndex)?.bounds(for: .mediaBox).origin else { return false }
            return abs(writtenOrigin.x - origin.x) <= Self.tolerance && abs(writtenOrigin.y - origin.y) <= Self.tolerance
        }
    }
}

/// The objects of a file PDFKit wrote that change so that its pages begin where they did.
///
/// When pages or outline entries change, PDFKit draws every page anew, moved to begin at zero. It moves what it draws, the
/// page's boxes, the patterns, and each annotation's `/Rect`, `/L` and `/QuadPoints`; it leaves the `/InkList` of ink, the
/// destinations of links and outline entries, and keys it does not know as they were. So the ink's points and the
/// destinations no longer fitted the page, a link in a note to a place on the page (`#page=3&rect=…`) showed another part
/// of it, and edits made on the pages still shown were put elsewhere by the next save. Moving back what was moved makes
/// all of them right again: the page's drawing, unchanged, runs inside a shift, and the rest gets its numbers back.
struct PDFPageOriginRestoration {
    /// New bytes by object number.
    private(set) var replacements: [Int: Data] = [:]
    /// Objects the file did not have, numbered from `firstFreeNumber` on.
    private(set) var addedObjects: [(number: Int, bytes: Data)] = []

    private struct Shift: Hashable {
        let x: Double
        let y: Double
        var isNone: Bool { abs(x) < 0.000_005 && abs(y) < 0.000_005 }
    }

    private static let pageBoxKeys = ["MediaBox", "CropBox", "BleedBox", "TrimBox", "ArtBox"]
    /// The coordinates of an annotation PDFKit moves with the page, each a list of alternating x and y.
    private static let annotationPlaceKeys = ["Rect", "L", "QuadPoints"]
    /// How deep the page tree is followed: a damaged one could go in a circle.
    private static let maximumPageTreeDepth = 32

    /// An object as it will be written so far.
    private let currentBytes: (Int) -> Data?
    private let firstFreeNumber: Int
    private var shiftsByObject: [Int: Shift] = [:]
    private var shiftDrawingsByShift: [Shift: Int] = [:]
    private var endOfShiftNumber: Int?

    /// Nil when nothing has to move, or when the pages are not written as PDFKit writes them; the caller checks the written
    /// file (`PDFPageOrigins.areKept`).
    /// - Parameter catalogNumber: The object the trailer's `/Root` names.
    init?(origins: PDFPageOrigins, catalogNumber: Int, firstFreeNumber: Int, currentBytes: @escaping (Int) -> Data?) {
        guard !origins.isEmpty else { return nil }
        self.currentBytes = currentBytes
        self.firstFreeNumber = firstFreeNumber
        guard case .reference(let rootNumber)? = object(catalogNumber)?.dictionary.entries["Pages"] else { return nil }
        var pageNumbers: [Int] = []
        guard collectPages(below: rootNumber, depth: 0, into: &pageNumbers), pageNumbers.count == origins.pageCount else { return nil }
        for (pageIndex, origin) in origins.originsByPageIndex.sorted(by: { first, second in first.key < second.key }) {
            guard movePage(pageNumbers[pageIndex], to: origin) else { return nil }
        }
        guard !replacements.isEmpty else { return nil }
    }

    // MARK: Moving

    private func collectPages(below number: Int, depth: Int, into pageNumbers: inout [Int]) -> Bool {
        guard depth < Self.maximumPageTreeDepth, let node = object(number)?.dictionary else { return false }
        guard case .array(let children)? = node.entries["Kids"] else {
            pageNumbers.append(number)
            return true
        }
        return children.allSatisfy { child in
            guard case .reference(let childNumber) = child else { return false }
            return collectPages(below: childNumber, depth: depth + 1, into: &pageNumbers)
        }
    }

    private mutating func movePage(_ number: Int, to origin: CGPoint) -> Bool {
        guard var page = object(number), let mediaBox = page.numbers(of: "MediaBox"), mediaBox.count == 4 else { return false }
        let shift = Shift(x: Double(origin.x) - min(mediaBox[0], mediaBox[2]), y: Double(origin.y) - min(mediaBox[1], mediaBox[3]))
        // PDFKit wrote the page as it was: nothing about pages or outline entries changed.
        if shift.isNone { return true }
        for key in Self.pageBoxKeys where page.dictionary.entries[key] != nil {
            guard page.shiftNumbers(of: key, by: [shift.x, shift.y]) else { return false }
        }
        guard moveDrawing(of: &page, by: shift), movePatterns(of: page, by: shift), moveAnnotations(of: page, by: shift) else { return false }
        replacements[number] = page.bytes
        return true
    }

    /// Runs the page's drawing inside a shift.
    private mutating func moveDrawing(of page: inout EditedObject, by shift: Shift) -> Bool {
        guard let contents = page.dictionary.entries["Contents"] else { return true }
        var streamNumbers: [Int] = []
        guard case .reference(let contentsNumber) = contents else { return false }
        if case .array(let streams)? = value(contentsNumber) {
            for stream in streams {
                guard case .reference(let streamNumber) = stream else { return false }
                streamNumbers.append(streamNumber)
            }
        } else {
            streamNumbers = [contentsNumber]
        }
        let shiftedStreams = [beginningOfShift(shift)] + streamNumbers + [endOfShift()]
        page.replaceValue(of: "Contents", with: "[ " + shiftedStreams.map { number in "\(number) 0 R" }.joined(separator: " ") + " ]")
        return true
    }

    private mutating func beginningOfShift(_ shift: Shift) -> Int {
        if let number = shiftDrawingsByShift[shift] { return number }
        let number = addStream("q 1 0 0 1 \(PDFNumberText.text(shift.x)) \(PDFNumberText.text(shift.y)) cm\n")
        shiftDrawingsByShift[shift] = number
        return number
    }

    private mutating func endOfShift() -> Int {
        if let endOfShiftNumber { return endOfShiftNumber }
        let number = addStream("\nQ\n")
        endOfShiftNumber = number
        return number
    }

    private mutating func addStream(_ drawing: String) -> Int {
        let number = firstFreeNumber + addedObjects.count
        addedObjects.append((number, Data("\(number) 0 obj\n<< /Length \(drawing.utf8.count) >>\nstream\n\(drawing)\nendstream\nendobj\n".utf8)))
        return number
    }

    /// A pattern counts from the page's own beginning, whatever shift the page's drawing runs in.
    private mutating func movePatterns(of page: EditedObject, by shift: Shift) -> Bool {
        guard let resources = dictionary(page.dictionary.entries["Resources"]), let patterns = dictionary(resources.entries["Pattern"]) else { return true }
        for pattern in patterns.entries.values {
            guard case .reference(let number) = pattern else { return false }
            let isMoved = moveObject(number, by: shift) { pattern in
                guard pattern.dictionary.entries["Matrix"] != nil else {
                    pattern.addEntry("/Matrix [ 1 0 0 1 \(PDFNumberText.text(shift.x)) \(PDFNumberText.text(shift.y)) ]")
                    return true
                }
                return pattern.shiftNumbers(of: "Matrix", by: [0, 0, 0, 0, shift.x, shift.y])
            }
            guard isMoved else { return false }
        }
        return true
    }

    private mutating func moveAnnotations(of page: EditedObject, by shift: Shift) -> Bool {
        guard let annotations = page.dictionary.entries["Annots"] else { return true }
        guard case .array(let elements)? = resolved(annotations) else { return false }
        for element in elements {
            guard case .reference(let number) = element, moveAnnotation(number, by: shift) else { return false }
            // PDFKit writes a note's popup twice, once among the page's annotations and once for the note alone, and that
            // one with a copy of the note.
            for key in ["Popup", "Parent"] {
                guard case .reference(let companionNumber)? = object(number)?.dictionary.entries[key] else { continue }
                guard moveAnnotation(companionNumber, by: shift) else { return false }
            }
        }
        return true
    }

    private mutating func moveAnnotation(_ number: Int, by shift: Shift) -> Bool {
        moveObject(number, by: shift) { annotation in
            Self.annotationPlaceKeys.allSatisfy { key in
                annotation.dictionary.entries[key] == nil || annotation.shiftNumbers(of: key, by: [shift.x, shift.y])
            }
        }
    }

    /// Moves an object once, however many name it; false when pages that move differently name the same one.
    private mutating func moveObject(_ number: Int, by shift: Shift, _ move: (inout EditedObject) -> Bool) -> Bool {
        if let shiftBefore = shiftsByObject[number] { return shiftBefore == shift }
        guard var moved = object(number), move(&moved) else { return false }
        shiftsByObject[number] = shift
        replacements[number] = moved.bytes
        return true
    }

    // MARK: Reading

    private func object(_ number: Int) -> EditedObject? {
        (replacements[number] ?? currentBytes(number)).flatMap(EditedObject.init(bytes:))
    }

    private func value(_ number: Int) -> PDFSyntaxValue? {
        currentBytes(number).flatMap { bytes in EditedObject.value(in: bytes) }
    }

    /// The value itself, or the one of the object it refers to.
    private func resolved(_ value: PDFSyntaxValue) -> PDFSyntaxValue? {
        guard case .reference(let number) = value else { return value }
        return self.value(number)
    }

    private func dictionary(_ value: PDFSyntaxValue?) -> PDFSyntaxDictionary? {
        guard let value, case .dictionary(let dictionary)? = resolved(value) else { return nil }
        return dictionary
    }
}

/// The bytes of one object whose value is a dictionary, with entries of it changed.
struct EditedObject {
    private(set) var bytes: Data
    private(set) var dictionary: PDFSyntaxDictionary

    init?(bytes: Data) {
        guard case .dictionary(let dictionary)? = Self.value(in: bytes) else { return nil }
        (self.bytes, self.dictionary) = (bytes, dictionary)
    }

    static func value(in bytes: Data) -> PDFSyntaxValue? {
        bytes.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            guard scanner.readUnsignedInteger() != nil, scanner.readUnsignedInteger() != nil, scanner.readKeyword() == "obj" else { return nil }
            return scanner.readObjectValue()
        }
    }

    /// The numbers of an entry that is a list of numbers written in the dictionary itself.
    func numbers(of key: String) -> [Double]? {
        guard case .array(let elements)? = dictionary.entries[key], let range = dictionary.sourceRanges[key] else { return nil }
        let text = String(decoding: bytes[(bytes.startIndex + range.lowerBound)..<(bytes.startIndex + range.upperBound)], as: UTF8.self)
        let numbers = text.split { character in character == "[" || character == "]" || character.isWhitespace }.compactMap { word in Double(word) }
        return numbers.count == elements.count ? numbers : nil
    }

    /// Adds `offsets`, as often as it takes, to the numbers of an entry; false when it is no list of that many numbers.
    mutating func shiftNumbers(of key: String, by offsets: [Double]) -> Bool {
        guard let numbers = numbers(of: key), numbers.count.isMultiple(of: offsets.count) else { return false }
        let shifted = numbers.enumerated().map { position, number in PDFNumberText.text(number + offsets[position % offsets.count]) }
        replaceValue(of: key, with: "[ " + shifted.joined(separator: " ") + " ]")
        return true
    }

    mutating func replaceValue(of key: String, with text: String) {
        guard let range = dictionary.sourceRanges[key] else { return }
        replace(range, with: text)
    }

    mutating func addEntry(_ text: String) {
        guard let firstEntry = dictionary.entryRanges.values.map(\.lowerBound).min() else { return }
        replace(firstEntry..<firstEntry, with: text + " ")
    }

    /// Gives the entry this value, a new entry when the dictionary has none of the key.
    mutating func setEntry(_ key: String, to text: String) {
        setEntry(key, to: Data(text.utf8))
    }

    /// The same with a value's bytes as another object has them, which need not be text.
    mutating func setEntry(_ key: String, to value: Data) {
        if let range = dictionary.sourceRanges[key] { return replace(range, with: value) }
        guard let firstEntry = dictionary.entryRanges.values.map(\.lowerBound).min() else { return }
        replace(firstEntry..<firstEntry, with: Data((key.withCString(PDFCopiedObjectWriter.nameText) + " ").utf8) + value + Data(" ".utf8))
    }

    mutating func removeEntry(_ key: String) {
        // A file may have the key twice: the entry before is the key's once the last is gone.
        while let range = dictionary.entryRanges[key] {
            let byteCount = bytes.count
            replace(range, with: "")
            guard bytes.count < byteCount else { return }
        }
    }

    /// Removes the entry from every dictionary within the value of `outerKey`.
    mutating func removeEntry(_ key: String, inDictionariesUnder outerKey: String) {
        func range(in value: PDFSyntaxValue?) -> Range<Int>? {
            guard case .dictionary(let nested)? = value else { return nil }
            return nested.entryRanges[key] ?? nested.entries.values.lazy.compactMap(range(in:)).first
        }
        while let range = range(in: dictionary.entries[outerKey]) {
            let byteCount = bytes.count
            replace(range, with: "")
            guard bytes.count < byteCount else { return }
        }
    }

    private mutating func replace(_ range: Range<Int>, with text: String) { replace(range, with: Data(text.utf8)) }

    private mutating func replace(_ range: Range<Int>, with value: Data) {
        bytes.replaceSubrange((bytes.startIndex + range.lowerBound)..<(bytes.startIndex + range.upperBound), with: value)
        // The places of the entries after it moved.
        if case .dictionary(let changed)? = Self.value(in: bytes) { dictionary = changed }
    }
}

/// A number as a PDF writes it: digits and a point, never an exponent.
enum PDFNumberText {
    static func text(_ number: Double) -> String {
        var text = String(format: "%.5f", number)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
}
