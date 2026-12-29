/**
 * File: PDFKeptFileWriter.swift
 * -----------------------------
 * Layer: Apple
 * Description: Writes a PDF from the objects of the file it was read from, byte for byte, with the annotations, and after a
 *              page change the new pages and the outline, of the file PDFKit wrote.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation

/// Puts what was changed in a PDF, as PDFKit wrote it, into the file it was read from.
///
/// Before iOS 27 PDFKit draws every page of a document into a new file at each write. The pages look the same, but their
/// fonts are packed anew without the names of their letters, so words with "ffi" and Greek letters of a file made by
/// pdfLaTeX are no longer found; page labels, named places, attached files, form fields and what hidden layers hold are
/// gone. The pages, and all else the file has, are therefore taken from the file as it was, and only the annotations that
/// changed from the one PDFKit wrote (`PDFKeptFile` says which).
struct PDFKeptFileWriter {
    /// A page of the file to write, in its order.
    struct Page {
        /// Which page of the file read it is, or is a copy of; nil for a new one, which is taken whole from the file PDFKit
        /// wrote.
        let originalIndex: Int?
        let isCopy: Bool
        /// Nil when the page's annotations are left as they are.
        let annotations: Annotations?
    }

    struct Annotations {
        /// The page's annotations, in its order.
        let listed: [Annotation]
        /// Places in `/Annots` of the file read that PDFKit does not tell of.
        let positionsUnknownToPDFKit: [Int]
    }

    struct Annotation {
        /// Where in the page's `/Annots` of the file read it was, if it was there.
        let originalPosition: Int?
        let isUnchanged: Bool
        /// Whether PDFKit was not asked to write it: it is only in the file read.
        let isSetAside: Bool
    }

    private enum WriteError: Error { case unreadable }

    /// What a page takes from the nodes above it.
    private static let inheritedKeys = ["Resources", "MediaBox", "CropBox"]
    /// How many free numbers in a row the table lists before it begins a new section.
    private static let maximumFreeEntryCount = 10_000
    /// What leads from a page to parts of the document that a page change leaves out.
    private static let pageKeysLostWithPageChange = ["B", "StructParents", "Tabs"]

    private let original: PDFFileObjects
    private let written: PDFFileObjects
    private let originalPageNumbers: [Int]
    private let writtenPageNumbers: [Int]
    private var nextNumber: Int
    /// Numbers of the file read that nothing uses, taken before new ones.
    private var freeNumbers: [Int]
    /// Whole objects, `1 0 obj` to `endobj`, that replace or join those of the file read.
    private var newObjects: [Int: Data] = [:]
    /// The number an object PDFKit wrote has in the file.
    private var numbersByWrittenNumber: [Int: Int] = [:]
    private var writtenNumbersToCopy: [Int] = []
    /// The annotations of the file read that changed and keep their object's number.
    private var changedNumbers: Set<Int> = []
    /// Annotations two pages or more of the file read name: what is done to one on a page is not done to the others'.
    private lazy var numbersOnSeveralPages: Set<Int> = {
        var seen: Set<Int> = [], repeated: Set<Int> = []
        for pageNumber in originalPageNumbers {
            let numbers = (original.array(original.dictionary(.reference(pageNumber))?.entries["Annots"]) ?? []).compactMap(Self.referencedNumber)
            for number in Set(numbers) where !seen.insert(number).inserted { repeated.insert(number) }
        }
        return repeated
    }()

    /// - Parameters:
    ///   - pages: One for each page of `written`. Unless `changesPages`, a page of the file read that is not among them is
    ///     left as it is.
    ///   - changesPages: Whether pages or the outline changed: the outline is then PDFKit's, and the catalog keeps only
    ///   what a page change keeps on every system (`PDFStructureInspection`).
    /// - Returns: False when either file cannot be read whole; `sink` may then have a part of the file.
    static func write<Sink: CompactionSink>(original: PDFFileObjects, written: Data, pages: [Page], changesPages: Bool, into sink: inout Sink) throws -> Bool {
        guard original.isWhole, let writtenObjects = PDFFileObjects(bytes: written),
              let originalPageNumbers = original.pageNumbers(), let writtenPageNumbers = writtenObjects.pageNumbers(),
              writtenPageNumbers.count == pages.count,
              // A page the file shows twice is one object: a change of one would be a change of both.
              Set(originalPageNumbers).count == originalPageNumbers.count,
              pages.allSatisfy({ page in page.originalIndex.map(originalPageNumbers.indices.contains) ?? changesPages }),
              changesPages || !pages.contains(where: \.isCopy) else { return false }
        var writer = PDFKeptFileWriter(original: original, written: writtenObjects,
                                       originalPageNumbers: originalPageNumbers, writtenPageNumbers: writtenPageNumbers)
        do {
            try writer.write(pages, changesPages: changesPages, into: &sink)
            return true
        } catch WriteError.unreadable {
            return false
        }
    }

    private init(original: PDFFileObjects, written: PDFFileObjects, originalPageNumbers: [Int], writtenPageNumbers: [Int]) {
        self.original = original
        self.written = written
        self.originalPageNumbers = originalPageNumbers
        self.writtenPageNumbers = writtenPageNumbers
        nextNumber = original.firstFreeNumber
        freeNumbers = original.freeNumbers
    }

    private mutating func write<Sink: CompactionSink>(_ pages: [Page], changesPages: Bool, into sink: inout Sink) throws {
        guard case .reference(let originalCatalogNumber)? = original.trailer.entries["Root"] else { throw WriteError.unreadable }
        for (page, writtenNumber) in zip(pages, writtenPageNumbers) {
            let originalNumber = page.isCopy ? nil : page.originalIndex.map { index in originalPageNumbers[index] }
            numbersByWrittenNumber[writtenNumber] = originalNumber ?? takeNumber()
        }
        let pagesNumber = changesPages ? takeNumber() : nil
        for (page, writtenNumber) in zip(pages, writtenPageNumbers) {
            try writePage(page, writtenNumber: writtenNumber, pagesNumber: pagesNumber)
        }
        var rootNumber = originalCatalogNumber
        if let pagesNumber {
            let kids = writtenPageNumbers.compactMap { number in numbersByWrittenNumber[number] }.map { number in reference(to: number) }
            // A deleted page is not kept by a link or an annotation that names it.
            let keptNumbers = Set(numbersByWrittenNumber.values)
            for number in originalPageNumbers where !keptNumbers.contains(number) { removeObject(number) }
            addObject(pagesNumber, body: Data("<< /Type /Pages /Count \(kids.count) /Kids [ \(kids.joined(separator: " ")) ] >>".utf8))
            rootNumber = try writeCatalog(pagesNumber: pagesNumber)
        }
        while let writtenNumber = writtenNumbersToCopy.popLast() { try copyWrittenObject(writtenNumber) }
        try writeFile(rootNumber: rootNumber, into: &sink)
    }

    // MARK: Pages

    private mutating func writePage(_ page: Page, writtenNumber: Int, pagesNumber: Int?) throws {
        guard let writtenPage = written.dictionary(.reference(writtenNumber)),
              let number = numbersByWrittenNumber[writtenNumber] else { throw WriteError.unreadable }
        guard let originalIndex = page.originalIndex else {
            guard let pagesNumber else { throw WriteError.unreadable }
            return try writeInsertedPage(number: number, writtenNumber: writtenNumber, pagesNumber: pagesNumber)
        }
        guard page.annotations != nil || pagesNumber != nil else { return }
        let originalNumber = originalPageNumbers[originalIndex]
        guard let originalObject = original.object(originalNumber) else { throw WriteError.unreadable }
        var edited = try editedObject(number, generation: page.isCopy ? 0 : originalObject.generation, body: originalObject.body)
        if let annotations = page.annotations {
            let references = try annotationReferences(annotations, onOriginalPage: edited, writtenPage: writtenPage, areAllNew: page.isCopy)
            if references.isEmpty { edited.removeEntry("Annots") } else { edited.setEntry("Annots", to: "[ " + references.joined(separator: " ") + " ]") }
            if case .integer(let quarterTurns)? = writtenPage.entries["Rotate"] {
                let hasTurn = edited.dictionary.entries["Rotate"] != nil || original.inheritedText(of: "Rotate", forPage: originalNumber) != nil
                if quarterTurns != 0 || hasTurn { edited.setEntry("Rotate", to: String(quarterTurns)) }
            }
        }
        if let pagesNumber {
            for key in Self.inheritedKeys where edited.dictionary.entries[key] == nil {
                if let value = original.inheritedText(of: key, forPage: originalNumber) { edited.setEntry(key, to: value) }
            }
            for key in Self.pageKeysLostWithPageChange { edited.removeEntry(key) }
            edited.setEntry("Parent", to: "\(pagesNumber) 0 R")
        }
        newObjects[number] = Self.closed(edited)
    }

    /// Writes a page the file did not have, from PDFKit's drawing of it.
    private mutating func writeInsertedPage(number: Int, writtenNumber: Int, pagesNumber: Int) throws {
        guard let writtenObject = written.object(writtenNumber) else { throw WriteError.unreadable }
        // Its parent is the one key that leads out of the page: named first, it is not followed.
        var edited = try editedObject(number, generation: 0, body: writtenObject.body)
        edited.removeEntry("Parent")
        if let elements = written.array(edited.dictionary.entries["Annots"]) {
            let numbers = elements.compactMap(Self.referencedNumber)
            if numbers.count == elements.count {
                let references = numbers.filter { number in !isWrittenPopup(number) }.map { number in "\(number) 0 R" }
                edited.setEntry("Annots", to: "[ " + references.joined(separator: " ") + " ]")
            }
        }
        let body = try renumbered(Self.body(of: edited))
        var renumberedPage = try editedObject(number, generation: 0, body: body)
        for key in Self.inheritedKeys where renumberedPage.dictionary.entries[key] == nil {
            if let value = written.inheritedText(of: key, forPage: writtenNumber) { renumberedPage.setEntry(key, to: try renumbered(value)) }
        }
        renumberedPage.setEntry("Parent", to: "\(pagesNumber) 0 R")
        newObjects[number] = Self.closed(renumberedPage)
    }

    /// The elements of a page's `/Annots`.
    private mutating func annotationReferences(_ annotations: Annotations, onOriginalPage originalPage: EditedObject,
                                               writtenPage: PDFSyntaxDictionary, areAllNew: Bool) throws -> [String] {
        var writtenElements = (written.array(writtenPage.entries["Annots"]) ?? [])[...]
        guard writtenElements.count == annotations.listed.count(where: { annotation in !annotation.isSetAside }) else { throw WriteError.unreadable }
        // An annotation has an object of its own, or is written in the page's list itself.
        let originalElements = areAllNew ? [] : originalPage.dictionary.sourceRanges["Annots"].map { range in
            original.elements(ofArrayIn: originalPage.bytes.subdata(in: range))
        } ?? []
        // All are numbered before any is copied, as they name each other. One that changed keeps its object's number, so
        // what names it, such as the answers to a comment or a form, names it still.
        var takenNumbers: Set<Int> = [], numbers: [Int] = []
        for annotation in annotations.listed {
            let originalElement = annotation.originalPosition.flatMap { position in
                originalElements.indices.contains(position) ? originalElements[position] : nil
            }
            if annotation.isSetAside {
                guard let originalElement else { throw WriteError.unreadable }
                numbers.append(try numberSetAside(originalElement, takenNumbers: &takenNumbers))
                continue
            }
            guard case .reference(let writtenNumber)? = writtenElements.popFirst() else { throw WriteError.unreadable }
            let isUnchanged = annotation.isUnchanged || isWrittenPopup(writtenNumber)
            if let originalElement, let number = Self.referencedNumber(originalElement.value), takenNumbers.insert(number).inserted {
                if isUnchanged || !numbersOnSeveralPages.contains(number) {
                    numbersByWrittenNumber[writtenNumber] = number
                    numbers.append(number)
                    if !isUnchanged {
                        changedNumbers.insert(number)
                        writtenNumbersToCopy.append(writtenNumber)
                    }
                    continue
                }
            } else if let originalElement, case .dictionary = originalElement.value, isUnchanged {
                numbers.append(addedObject(body: originalElement.text))
                numbersByWrittenNumber[writtenNumber] = numbers.last
                continue
            }
            guard !isWrittenPopup(writtenNumber) else { continue }
            numbers.append(number(forWritten: writtenNumber))
        }
        var unknownNumbers: [Int] = []
        for position in annotations.positionsUnknownToPDFKit where originalElements.indices.contains(position) {
            let element = originalElements[position]
            if let number = Self.referencedNumber(element.value) {
                guard !takenNumbers.contains(number), staysWithItsComment(element.value, keptNumbers: takenNumbers) else { continue }
                unknownNumbers.append(number)
            } else if case .dictionary = element.value, staysWithItsComment(element.value, keptNumbers: takenNumbers) {
                unknownNumbers.append(addedObject(body: element.text))
            }
        }
        // What was deleted is not kept by an answer to it.
        let keptNumbers = takenNumbers.union(unknownNumbers).union(numbersOnSeveralPages)
        let deletedNumbers = Set(originalElements.compactMap { element in Self.referencedNumber(element.value) }).subtracting(keptNumbers)
        for number in deletedNumbers { removeObject(number) }
        if !deletedNumbers.isEmpty { try removeAnswers(to: deletedNumbers, from: takenNumbers.union(unknownNumbers)) }
        return (numbers + unknownNumbers).map(reference(to:))
    }

    /// The number of an annotation that only the file read has.
    private mutating func numberSetAside(_ element: (value: PDFSyntaxValue, text: Data), takenNumbers: inout Set<Int>) throws -> Int {
        guard let number = Self.referencedNumber(element.value) else { return addedObject(body: element.text) }
        // A page that lists an annotation twice is written whole.
        guard takenNumbers.insert(number).inserted else { throw WriteError.unreadable }
        return number
    }

    /// Whether an annotation PDFKit does not tell of stays: the popup of a comment goes with the comment.
    private func staysWithItsComment(_ annotation: PDFSyntaxValue, keptNumbers: Set<Int>) -> Bool {
        guard let dictionary = original.dictionary(annotation), dictionary.entries["Subtype"] == .name("Popup"),
              case .reference(let commentNumber)? = dictionary.entries["Parent"] else { return true }
        return keptNumbers.contains(commentNumber)
    }

    private static func referencedNumber(_ value: PDFSyntaxValue) -> Int? {
        if case .reference(let number) = value { number } else { nil }
    }

    /// An answer to a deleted comment is a comment of its own.
    private mutating func removeAnswers(to deletedNumbers: Set<Int>, from numbers: Set<Int>) throws {
        for number in numbers {
            guard let answer = original.object(number), case .dictionary(let dictionary) = answer.value,
                  case .reference(let commentNumber)? = dictionary.entries["IRT"], deletedNumbers.contains(commentNumber) else { continue }
            var edited = try editedObject(number, generation: answer.generation, body: answer.body)
            for key in ["IRT", "RT"] { edited.removeEntry(key) }
            newObjects[number] = Self.closed(edited)
        }
    }

    /// The catalog after a page change: what every system's PDFKit keeps then.
    private mutating func writeCatalog(pagesNumber: Int) throws -> Int {
        guard let originalCatalog = original.dictionary(original.trailer.entries["Root"]),
              let writtenCatalog = written.dictionary(written.trailer.entries["Root"]) else { throw WriteError.unreadable }
        var text = "<< /Type /Catalog /Pages \(pagesNumber) 0 R"
        if case .reference(let metadataNumber)? = originalCatalog.entries["Metadata"] { text += " /Metadata \(reference(to: metadataNumber))" }
        if case .reference(let outlinesNumber)? = writtenCatalog.entries["Outlines"] { text += " /Outlines \(number(forWritten: outlinesNumber)) 0 R" }
        let catalogNumber = takeNumber()
        addObject(catalogNumber, body: Data((text + " >>").utf8))
        return catalogNumber
    }

    // MARK: Objects of the file PDFKit wrote

    private mutating func takeNumber() -> Int {
        if let freeNumber = freeNumbers.popLast() { return freeNumber }
        while original.isNamed(nextNumber) { nextNumber += 1 }
        defer { nextNumber += 1 }
        return nextNumber
    }

    private mutating func addObject(_ number: Int, body: Data) {
        newObjects[number] = Data("\(number) 0 obj\n".utf8) + body + Data("\nendobj\n".utf8)
    }

    /// Gives an object of its own to a value of the file read.
    private mutating func addedObject(body: Data) -> Int {
        let number = takeNumber()
        addObject(number, body: body)
        return number
    }

    /// Leaves nothing of an object of the file read where something still names it.
    private mutating func removeObject(_ number: Int) {
        newObjects[number] = Data("\(number) \(original.generation(of: number)) obj\nnull\nendobj\n".utf8)
    }

    private mutating func number(forWritten writtenNumber: Int) -> Int {
        if let number = numbersByWrittenNumber[writtenNumber] { return number }
        let number = takeNumber()
        numbersByWrittenNumber[writtenNumber] = number
        writtenNumbersToCopy.append(writtenNumber)
        return number
    }

    private mutating func copyWrittenObject(_ writtenNumber: Int) throws {
        guard let number = numbersByWrittenNumber[writtenNumber] else { throw WriteError.unreadable }
        let generation = original.generation(of: number)
        guard let object = written.object(writtenNumber) else {
            if written.isDamaged { throw WriteError.unreadable }
            newObjects[number] = Data("\(number) \(generation) obj\nnull\nendobj\n".utf8)
            return
        }
        guard case .dictionary(let dictionary) = object.value, dictionary.entries["Subtype"] != nil, !object.isStream else {
            let body = try renumbered(object.body, valueByteCount: object.valueByteCount)
            newObjects[number] = Data("\(number) \(generation) obj\n".utf8) + body + Data("\nendobj\n".utf8)
            return
        }
        // Its popup is not followed: PDFKit writes one of its own for every note. The comment keeps the one it had.
        var annotation = try editedObject(number, generation: generation, body: object.body)
        annotation.removeEntry("Popup")
        annotation = try editedObject(number, generation: generation, body: renumbered(Self.body(of: annotation)))
        if changedNumbers.contains(number), case .reference(let popupNumber)? = original.dictionary(.reference(number))?.entries["Popup"] {
            annotation.setEntry("Popup", to: reference(to: popupNumber))
        }
        if dictionary.entries["NM"] == nil, case .string(let name)? = dictionary.entries[PDFPageManager.annotationNameKey.rawValue] {
            // PDFKit leaves an annotation's name out before iOS 27.
            annotation.setEntry("NM", to: "<" + name.map { byte in String(format: "%02X", byte) }.joined() + ">")
        }
        newObjects[number] = Self.closed(annotation)
    }

    /// PDFKit's popups are left out: before iOS 27 it writes one for each note, whose parent is not the note.
    private func isWrittenPopup(_ writtenNumber: Int) -> Bool {
        written.dictionary(.reference(writtenNumber))?.entries["Subtype"] == .name("Popup")
    }

    /// The text of a value PDFKit wrote with the numbers its objects have in the file; a stream's data stays as it is.
    private mutating func renumbered(_ body: Data, valueByteCount: Int? = nil) throws -> Data {
        let end = valueByteCount ?? body.count
        let text = [UInt8](body.prefix(end))
        var output = Data(capacity: body.count + 64)
        var copiedEnd = 0
        for place in PDFReferencePlace.places(in: text) {
            output.append(contentsOf: text[copiedEnd..<place.range.lowerBound])
            // On its own line: within the call below it would copy the table of numbers each time.
            let number = number(forWritten: place.number)
            output.append(contentsOf: Data(reference(to: number).utf8))
            copiedEnd = place.range.upperBound
        }
        output.append(contentsOf: text[copiedEnd...])
        output.append(body.dropFirst(end))
        return output
    }

    // MARK: Texts

    private func reference(to number: Int) -> String {
        "\(number) \(original.generation(of: number)) R"
    }

    private func editedObject(_ number: Int, generation: Int, body: Data) throws -> EditedObject {
        guard let object = EditedObject(bytes: Data("\(number) \(generation) obj\n".utf8) + body) else { throw WriteError.unreadable }
        return object
    }

    private static func closed(_ object: EditedObject) -> Data { object.bytes + Data("\nendobj\n".utf8) }

    private static func body(of object: EditedObject) -> Data {
        guard let lineEnd = object.bytes.firstIndex(of: 0x0A) else { return object.bytes }
        return Data(object.bytes[(lineEnd + 1)...])
    }

    // MARK: The file

    /// Every object something leads to, then the table of where each is.
    private func writeFile<Sink: CompactionSink>(rootNumber: Int, into sink: inout Sink) throws {
        var pending = [rootNumber], reachable: Set<Int> = []
        if case .reference(let informationNumber)? = original.trailer.entries["Info"] { pending.append(informationNumber) }
        while let number = pending.popLast() {
            guard reachable.insert(number).inserted else { continue }
            if let bytes = newObjects[number] {
                EditedObject.value(in: bytes)?.collectReferences(into: &pending)
            } else {
                pending += original.references(of: number)
            }
        }
        var byteCount = 0
        func write(_ bytes: Data) throws {
            try sink.write(bytes)
            byteCount += bytes.count
        }
        try write(original.header + Data("\n%".utf8) + Data([0xE2, 0xE3, 0xCF, 0xD3, 0x0A]))
        let size = (reachable.max() ?? 0) + 1
        var offsets: [Int: (offset: Int, generation: Int)] = [:]
        for number in reachable.sorted() {
            if let bytes = newObjects[number] {
                offsets[number] = (byteCount, original.generation(of: number))
                try write(bytes)
            } else if let object = original.object(number) {
                offsets[number] = (byteCount, object.generation)
                try write(Data("\(number) \(object.generation) obj\n".utf8) + object.body + Data("\nendobj\n".utf8))
            }
        }
        let tableOffset = byteCount
        var table = "xref\n"
        for numbers in Self.tableSections(of: offsets.keys.sorted()) {
            table += "\(numbers.lowerBound) \(numbers.count)\n"
            for number in numbers {
                table += offsets[number].map { place in Self.entry(place.offset, place.generation, "n") } ?? Self.entry(0, number == 0 ? 65_535 : 0, "f")
            }
        }
        var trailer = "trailer\n<< /Size \(size) /Root \(reference(to: rootNumber))"
        if case .reference(let informationNumber)? = original.trailer.entries["Info"] { trailer += " /Info \(reference(to: informationNumber))" }
        try write(Data((table + trailer).utf8))
        if case .array? = original.trailer.entries["ID"], let identifier = original.trailerText(of: "ID") { try write(Data(" /ID ".utf8) + identifier) }
        try write(Data(" >>\nstartxref\n\(tableOffset)\n%%EOF\n".utf8))
    }

    /// The numbers the table lists: all from 0, in one section, unless a file has numbers far beyond the count of its objects.
    private static func tableSections(of sortedNumbers: [Int]) -> [ClosedRange<Int>] {
        var sections = [0...0]
        for number in sortedNumbers {
            let last = sections[sections.count - 1]
            if number - last.upperBound <= maximumFreeEntryCount {
                sections[sections.count - 1] = last.lowerBound...max(number, last.upperBound)
            } else {
                sections.append(number...number)
            }
        }
        return sections
    }

    private static func entry(_ offset: Int, _ generation: Int, _ kind: String) -> String {
        let offsetText = String(offset), generationText = String(generation)
        return String(repeating: "0", count: max(0, 10 - offsetText.count)) + offsetText + " "
            + String(repeating: "0", count: max(0, 5 - generationText.count)) + generationText + " \(kind)\r\n"
    }
}
