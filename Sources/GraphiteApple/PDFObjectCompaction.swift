/**
 * File: PDFObjectCompaction.swift
 * -------------------------------
 * Layer: Apple
 * Description: Rewrites a PDF as PDFKit wrote it without the objects nothing refers to, and with its pictures as the JPEG they are.
 *
 * Authors: Bahey Shalash
 * Version: 0.41
 * Date: 30/12/2026
 */

import Foundation
import ImageIO

/// Removes the objects nothing refers to from a PDF that PDFKit wrote, and stores the
/// pictures Graphite placed as the JPEG they are.
///
/// PDFKit writes every object of the file it read, whether or not anything still refers
/// to it, unless the page tree changed. A picture moved, turned or cropped on a page, an
/// erased stroke or removed markup therefore stayed in the file as an unreachable copy,
/// and each save of a re-read file added more: four moves of one 200 KB photo left 4.4 MB
/// of copies in a 5.5 MB file. Compaction copies only the objects reachable from the
/// trailer, byte for byte, so everything any reader can see or use (pages, annotations of
/// every application, outline, links, forms, page labels, metadata, Graphite's own keys)
/// stays exactly as PDFKit wrote it.
///
/// PDFKit also writes the appearance of a picture's stamp as inflated pixels with an
/// opaque soft mask, several times the size of the JPEG it was drawn from. When the
/// picture's own bytes (kept under one of `PDFPageManager.storedPictureKeys`: the key of a picture
/// turned by hand or of an upright one) are a JPEG of exactly the
/// appearance image's size and color components, and the soft mask is fully opaque, the
/// image is written as that JPEG (`DCTDecode`), as Core Graphics itself writes a JPEG in a
/// newly made PDF, with the same color space. A turned picture's
/// appearance draws the same image through a rotation in its content stream, which stays as
/// it is, so only the image's own object is replaced. The copy of the picture's bytes PDFKit puts
/// in its own markup data is removed too (see `PictureMarkupCopyRemoval`).
///
/// PDFKit does not write a `/FreeText` annotation's rich text `/RC`, so Graphite's text
/// boxes keep theirs under `PDFPageManager.textBoxRichTextKey`; here that key is renamed
/// `/RC`, the standard key every reader takes rich text from, and Apple's markup copy of
/// the box is left out (`TextBoxRichTextPromotion`). Apple's markup copy of each Graphite ink
/// annotation is left out too (`InkMarkupCopyRemoval`): it doubled the room every stroke took.
/// The appearances PDFKit wrote each with a colour profile of its own share one copy of each
/// (`ColorProfileSharing`).
///
/// PDFKit writes the font a text box's appearance embeds without its stream's `/Length`
/// when the document was read from a file (seen with PDFKit on macOS 27, for its own
/// `/FreeText` as for Graphite's); readers that need the length, Ghostscript among them,
/// then draw the text in another font. Such a stream is given its length
/// (`StreamLengthRepair`).
///
/// Pages PDFKit moved to begin at zero are given their beginning back (`PDFPageOriginRestoration`), and the annotations of
/// other applications what PDFKit left out of them (`PDFCarriedAnnotationEntries`). An answer to a comment that was
/// deleted no longer names it (`AnswersToRemovedComments`), so the comment is not kept in the file.
///
/// Only the single-section, uncompressed cross-reference table PDFKit writes is
/// understood. Anything else (an incremental update, a cross-reference stream, a
/// syntax error) leaves the file as PDFKit wrote it. In an encrypted file, whose text and
/// streams each have a key of their object, only annotations get their kinds and the
/// entries without either back, and every other object stays as it is.
public enum PDFObjectCompaction {
    public struct Report: Sendable, Equatable {
        public let removedObjectCount: Int
        /// Bytes of removed objects, before the JPEG pictures are counted.
        public let removedByteCount: Int
        public let picturesStoredAsJPEG: Int
        /// Pictures whose bytes PDFKit had also copied into its own markup data.
        public let pictureMarkupCopiesRemoved: Int
        /// Text boxes whose rich text was given its standard key, `/RC`.
        public let textBoxRichTextsNamed: Int
        /// Streams PDFKit wrote without `/Length`, given theirs (`StreamLengthRepair`).
        public let streamLengthsRepaired: Int
        /// Graphite ink annotations whose markup copy PDFKit wrote was left out (`InkMarkupCopyRemoval`).
        public let inkMarkupCopiesRemoved: Int
        /// Copies of colour profiles no appearance names any more (`ColorProfileSharing`).
        public let colorProfileCopiesShared: Int
    }

    /// Writes the compacted PDF to `destination` and reports what changed. Returns nil, and
    /// creates nothing, when nothing would change or the file is not in the form PDFKit
    /// writes.
    /// - Parameters:
    ///   - pageOrigins: Where the pages of the document written begin; nil leaves them where PDFKit put them.
    ///   - carriedEntries: What the document's annotations had in the file they were read from; nil leaves them as written.
    public static func compact(fileAt source: URL, writingTo destination: URL, pageOrigins: PDFPageOrigins? = nil,
                               carriedEntries: PDFCarriedAnnotationEntries? = nil) throws -> Report? {
        try compact(Data(contentsOf: source, options: .alwaysMapped), writingTo: destination, pageOrigins: pageOrigins, carriedEntries: carriedEntries)
    }

    /// The same for a PDF held in memory, so the one that is compacted never has to be written (HUNT-2028).
    /// The parameters are those of `compact(fileAt:writingTo:pageOrigins:carriedEntries:)`.
    static func compact(_ fileBytes: Data, writingTo destination: URL, pageOrigins: PDFPageOrigins? = nil,
                        carriedEntries: PDFCarriedAnnotationEntries? = nil) throws -> Report? {
        let plan = fileBytes.withUnsafeBytes { buffer in
            CompactionPlanner(bytes: buffer, pageOrigins: pageOrigins, carriedEntries: carriedEntries).plan()
        }
        guard let plan else { return nil }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        var sink = FileSink(handle: handle)
        try plan.write(from: fileBytes, into: &sink)
        try sink.flush()
        return plan.report
    }

    /// The compacted PDF, or nil when nothing would change or the data is not in the form
    /// PDFKit writes.
    /// The parameters are those of `compact(fileAt:writingTo:pageOrigins:carriedEntries:)`.
    public static func compacted(_ pdfData: Data, pageOrigins: PDFPageOrigins? = nil,
                                 carriedEntries: PDFCarriedAnnotationEntries? = nil) -> (data: Data, report: Report)? {
        let plan = pdfData.withUnsafeBytes { buffer in
            CompactionPlanner(bytes: buffer, pageOrigins: pageOrigins, carriedEntries: carriedEntries).plan()
        }
        guard let plan else { return nil }
        var sink = DataSink()
        // A data sink cannot fail.
        try? plan.write(from: pdfData, into: &sink)
        return (sink.data, plan.report)
    }
}

// MARK: Writing

protocol CompactionSink {
    mutating func write(_ bytes: Data) throws
}

struct DataSink: CompactionSink {
    var data = Data()
    mutating func write(_ bytes: Data) { data.append(bytes) }
}

/// Collects small writes, so thousands of small objects are not as many system calls.
struct FileSink: CompactionSink {
    private static let bufferByteCount = 1_048_576
    let handle: FileHandle
    private var buffer = Data()

    init(handle: FileHandle) { self.handle = handle }

    mutating func write(_ bytes: Data) throws {
        if buffer.count + bytes.count > Self.bufferByteCount { try flush() }
        if bytes.count >= Self.bufferByteCount { try handle.write(contentsOf: bytes) } else { buffer.append(bytes) }
    }

    mutating func flush() throws {
        guard !buffer.isEmpty else { return }
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }
}

/// What the compacted file holds, found without writing anything.
struct CompactionPlan {
    struct KeptObject {
        let number: Int
        let generation: Int
        /// The object's bytes in the source, from its header to where it ends.
        let sourceRange: Range<Int>
        /// The object's new bytes, for a picture image written as its JPEG and the like; an added object has only these.
        /// They are asked for as the object is written, so the files carried over are in memory one at a time.
        let replacement: (() -> Data)?
    }

    /// The bytes before the first object: the header and its binary comment.
    let headerRange: Range<Int>
    let keptObjects: [KeptObject]
    let crossReferenceSize: Int
    /// The generation each number that is free in the written file is next used with.
    let freeGenerations: [Int: Int]
    let trailerDictionaryRange: Range<Int>
    /// The trailer's number of objects, `crossReferenceSize` when no object was added.
    let trailerSizeRange: Range<Int>
    let report: PDFObjectCompaction.Report

    func write<Sink: CompactionSink>(from source: Data, into sink: inout Sink) throws {
        var writtenByteCount = 0
        func write(_ bytes: Data) throws {
            try sink.write(bytes)
            writtenByteCount += bytes.count
        }
        func sourceBytes(_ range: Range<Int>) -> Data { source[(source.startIndex + range.lowerBound)..<(source.startIndex + range.upperBound)] }
        try write(sourceBytes(headerRange))
        var offsets: [Int: (offset: Int, generation: Int)] = [:]
        // Neighbouring kept objects are copied as one run.
        var pendingRun: Range<Int>?
        func writePendingRun() throws {
            if let run = pendingRun { try write(sourceBytes(run)) }
            pendingRun = nil
        }
        for object in keptObjects {
            if let replacement = object.replacement {
                try writePendingRun()
                offsets[object.number] = (writtenByteCount, object.generation)
                try write(replacement())
            } else if let run = pendingRun, run.upperBound == object.sourceRange.lowerBound {
                offsets[object.number] = (writtenByteCount + run.count, object.generation)
                pendingRun = run.lowerBound..<object.sourceRange.upperBound
            } else {
                try writePendingRun()
                offsets[object.number] = (writtenByteCount, object.generation)
                pendingRun = object.sourceRange
            }
        }
        try writePendingRun()
        let crossReferenceOffset = writtenByteCount
        var table = "xref\n0 \(crossReferenceSize)\n"
        table.reserveCapacity(table.utf8.count + crossReferenceSize * 20)
        // Free entries form a list through their offset fields, from entry 0 back to 0.
        let freeNumbers = (0..<crossReferenceSize).filter { number in offsets[number] == nil }
        var nextFreeNumber: [Int: Int] = [:]
        for (position, number) in freeNumbers.enumerated() { nextFreeNumber[number] = position + 1 < freeNumbers.count ? freeNumbers[position + 1] : 0 }
        for number in 0..<crossReferenceSize {
            if let entry = offsets[number] {
                table += Self.entry(entry.offset, entry.generation, kind: "n")
            } else {
                let generation = number == 0 ? 65_535 : freeGenerations[number] ?? 0
                table += Self.entry(nextFreeNumber[number] ?? 0, generation, kind: "f")
            }
        }
        try write(Data(table.utf8))
        try write(Data("trailer\n".utf8))
        try write(sourceBytes(trailerDictionaryRange.lowerBound..<trailerSizeRange.lowerBound))
        try write(Data(String(crossReferenceSize).utf8))
        try write(sourceBytes(trailerSizeRange.upperBound..<trailerDictionaryRange.upperBound))
        try write(Data("\nstartxref\n\(crossReferenceOffset)\n%%EOF\n".utf8))
    }

    /// One 20-byte cross-reference entry.
    private static func entry(_ offset: Int, _ generation: Int, kind: Character) -> String {
        let offsetText = String(offset), generationText = String(generation)
        return String(repeating: "0", count: max(0, 10 - offsetText.count)) + offsetText + " "
            + String(repeating: "0", count: max(0, 5 - generationText.count)) + generationText + " \(kind)\r\n"
    }
}

// MARK: Planning

/// Reads the cross-reference table, the trailer and each object's references, and decides
/// what the compacted file holds.
struct CompactionPlanner {
    private struct SourceObject {
        let generation: Int
        let range: Range<Int>
        let references: [Int]
        let candidacy: Candidacy
    }

    /// What an object may be rewritten for, found as it is read.
    private struct Candidacy: OptionSet {
        let rawValue: Int
        /// A dictionary with a Graphite picture's bytes.
        static let picture = Candidacy(rawValue: 1 << 0)
        /// A `/FreeText` with a Graphite text box's rich text, or an annotation with text written as a name.
        static let annotationText = Candidacy(rawValue: 1 << 1)
        /// A stream whose dictionary has no `/Length`.
        static let streamWithoutLength = Candidacy(rawValue: 1 << 2)
        /// Graphite ink with Apple's markup copy.
        static let inkWithMarkupCopy = Candidacy(rawValue: 1 << 3)
        /// A form whose own resources name a colour profile.
        static let formWithProfiles = Candidacy(rawValue: 1 << 4)
        /// An annotation marked for the entries it gets back.
        static let markedAnnotation = Candidacy(rawValue: 1 << 5)
        static let page = Candidacy(rawValue: 1 << 6)
        /// An annotation that names the one it answers.
        static let answer = Candidacy(rawValue: 1 << 7)
    }

    private static func candidacy(of value: PDFSyntaxValue, isStream: Bool) -> Candidacy {
        guard case .dictionary(let dictionary) = value else { return [] }
        var candidacy: Candidacy = []
        if PictureStorage.storedImage(in: dictionary) != nil { candidacy.insert(.picture) }
        if TextBoxRichTextPromotion.needsRepair(dictionary) { candidacy.insert(.annotationText) }
        if isStream, dictionary.entries["Length"] == nil { candidacy.insert(.streamWithoutLength) }
        if !isStream, InkMarkupCopyRemoval.holdsMarkupCopy(dictionary) { candidacy.insert(.inkWithMarkupCopy) }
        if isStream, ColorProfileSharing.namesProfiles(dictionary) { candidacy.insert(.formWithProfiles) }
        if case .integer? = dictionary.entries[PDFCarriedAnnotationEntries.markKey] { candidacy.insert(.markedAnnotation) }
        if dictionary.entries["Type"] == .name("Page") { candidacy.insert(.page) }
        if !isStream, case .reference? = dictionary.entries["IRT"] { candidacy.insert(.answer) }
        return candidacy
    }

    /// The most objects or cross-reference entries read, bounding memory for a damaged file.
    private static let maximumObjectCount = 10_000_000
    /// How far from the end `startxref` is searched for.
    private static let trailerSearchDistance = 4_096

    let bytes: UnsafeRawBufferPointer
    let pageOrigins: PDFPageOrigins?
    let carriedEntries: PDFCarriedAnnotationEntries?

    /// What a file with one uncompressed cross-reference table says of its objects.
    struct SingleSectionStructure {
        let entries: [Int: CrossReferenceEntry]
        let crossReferenceOffset: Int
        let crossReferenceSize: Int
        let trailer: PDFSyntaxDictionary
        let trailerRange: Range<Int>
        let trailerSizeRange: Range<Int>
        var isEncrypted: Bool { trailer.entries["Encrypt"] != nil }
    }

    /// The table and the trailer; nil for a file of another form.
    /// - Parameter allowsEncrypted: Whether the caller leaves every text and stream of an encrypted file as it is, in the
    ///   object it is in.
    func singleSectionStructure(allowsEncrypted: Bool = false) -> SingleSectionStructure? {
        var scanner = PDFSyntaxScanner(bytes: bytes)
        guard let crossReferenceOffset = findCrossReferenceOffset(), crossReferenceOffset < bytes.count else { return nil }
        scanner.position = crossReferenceOffset
        guard scanner.readKeyword() == "xref" else { return nil }
        guard let entries = Self.crossReferenceEntries(with: &scanner) else { return nil }
        let trailerStart = scanner.skipWhitespaceAndComments()
        guard case .dictionary(let trailer)? = scanner.readValue() else { return nil }
        let trailerRange = trailerStart..<scanner.position
        // An incremental update, a hybrid file or an encrypted one is left as it is.
        guard trailer.entries["Prev"] == nil, trailer.entries["XRefStm"] == nil, allowsEncrypted || trailer.entries["Encrypt"] == nil,
              case .integer(let crossReferenceSize)? = trailer.entries["Size"], let trailerSizeRange = trailer.sourceRanges["Size"],
              crossReferenceSize > 0, crossReferenceSize <= Self.maximumObjectCount,
              entries.keys.allSatisfy({ number in number < crossReferenceSize }) else { return nil }
        return SingleSectionStructure(entries: entries, crossReferenceOffset: crossReferenceOffset, crossReferenceSize: crossReferenceSize,
                                      trailer: trailer, trailerRange: trailerRange, trailerSizeRange: trailerSizeRange)
    }

    func plan() -> CompactionPlan? {
        guard let structure = singleSectionStructure(allowsEncrypted: true) else { return nil }
        let entries = structure.entries, crossReferenceOffset = structure.crossReferenceOffset, crossReferenceSize = structure.crossReferenceSize
        let trailer = structure.trailer, isEncrypted = structure.isEncrypted
        let inUseEntries = entries.filter { _, entry in entry.inUse && entry.offset < crossReferenceOffset }
        guard inUseEntries.count == entries.filter({ _, entry in entry.inUse }).count else { return nil }
        let orderedNumbers = inUseEntries.keys.sorted { leftNumber, rightNumber in inUseEntries[leftNumber]!.offset < inUseEntries[rightNumber]!.offset }
        guard let firstNumber = orderedNumbers.first else { return nil }
        guard let objects = sourceObjects(orderedNumbers, entries: inUseEntries, crossReferenceOffset: crossReferenceOffset) else { return nil }

        var trailerReferences: [Int] = []
        PDFSyntaxValue.dictionary(trailer).collectReferences(into: &trailerReferences)
        var reachable = Self.reachableNumbers(from: trailerReferences) { number in objects[number]?.references ?? [] }
        let candidates = { (candidacy: Candidacy) -> Set<Int> in
            if isEncrypted, candidacy != .annotationText { return [] }
            return reachable.filter { number in objects[number]?.candidacy.contains(candidacy) == true }
        }
        let objectLocations = { (number: Int) in objects[number].map { object in (generation: object.generation, range: object.range) } }
        let pictureImages = PictureImageReplacement.find(in: candidates(.picture), objects: objectLocations, bytes: bytes)
        let picturesWithoutMarkupCopy = PictureMarkupCopyRemoval.find(in: candidates(.picture), objects: objectLocations, bytes: bytes)
        let textBoxes = TextBoxRichTextPromotion.find(in: candidates(.annotationText), isEncrypted: isEncrypted, objects: objectLocations, bytes: bytes)
        let repairedStreams = StreamLengthRepair.find(in: candidates(.streamWithoutLength), objects: objectLocations, bytes: bytes)
        let inkWithoutMarkupCopy = InkMarkupCopyRemoval.find(in: candidates(.inkWithMarkupCopy), objects: objectLocations, bytes: bytes)
        let profiles = ColorProfileSharing.find(in: candidates(.formWithProfiles), objects: objectLocations, bytes: bytes)
        let ownReplacement = { (number: Int) -> Data? in
            pictureImages[number]?.objectBytes ?? picturesWithoutMarkupCopy[number] ?? textBoxes.replacements[number]
                ?? repairedStreams[number] ?? inkWithoutMarkupCopy[number] ?? profiles.replacements[number]
        }
        let bytesInSource = { (number: Int) in objects[number].map { object in Data(UnsafeRawBufferPointer(rebasing: bytes[object.range])) } }
        let movedPages = restoredPages(catalog: trailer.entries["Root"], firstFreeNumber: crossReferenceSize) { number in
            ownReplacement(number) ?? bytesInSource(number)
        }
        // The shift of a page moved back is a stream of its own, which would have to be encrypted.
        if isEncrypted, movedPages != nil { return nil }
        // Last, as these entries have the places the file read has: they are not to be moved with the page.
        let marked = carriedAnnotations(in: objects, reachable: reachable, isEncrypted: isEncrypted,
                                        firstFreeNumber: crossReferenceSize + (movedPages?.addedObjects.count ?? 0)) { number in
            movedPages?.replacements[number] ?? ownReplacement(number) ?? bytesInSource(number)
        }
        let answers = answersToRemovedComments(in: objects, reachable: reachable) { number in
            marked?.replacements[number] ?? movedPages?.replacements[number] ?? ownReplacement(number) ?? bytesInSource(number)
        }
        if !pictureImages.isEmpty || !profiles.keptCopyByDuplicate.isEmpty || marked?.replacements.isEmpty == false || !answers.isEmpty {
            // A picture image written as its JPEG no longer refers to its soft mask, nor a rewritten form to a profile's
            // copy; what is not rewritten, such as a page that names the same copy, still refers to it. An annotation that
            // had no appearance no longer refers to the one PDFKit drew, nor an answer to a comment that is gone.
            reachable = Self.reachableNumbers(from: trailerReferences) { number in
                answers[number]?.references ?? marked?.references[number] ?? pictureImages[number]?.references
                    ?? profiles.references[number] ?? objects[number]?.references ?? []
            }
        }
        let removedNumbers = objects.keys.filter { number in !reachable.contains(number) }
        let changesAnnotations = !textBoxes.replacements.isEmpty || marked?.replacements.isEmpty == false || !answers.isEmpty
        // An encrypted file is written again only for its annotations.
        guard changesAnnotations || !isEncrypted && (!removedNumbers.isEmpty || !pictureImages.isEmpty || !picturesWithoutMarkupCopy.isEmpty
                || !repairedStreams.isEmpty || !inkWithoutMarkupCopy.isEmpty || !profiles.replacements.isEmpty || movedPages != nil) else {
            return nil
        }

        var freeGenerations: [Int: Int] = [:]
        for (number, entry) in entries where !entry.inUse { freeGenerations[number] = entry.generation }
        for number in removedNumbers { freeGenerations[number] = min((objects[number]?.generation ?? 0) + 1, 65_535) }
        let keptObjects = orderedNumbers.filter(reachable.contains).compactMap { number -> CompactionPlan.KeptObject? in
            guard let object = objects[number] else { return nil }
            let replacement = answers[number]?.bytes ?? marked?.replacements[number] ?? movedPages?.replacements[number] ?? ownReplacement(number)
            return CompactionPlan.KeptObject(number: number, generation: object.generation, sourceRange: object.range,
                                             replacement: replacement.map { bytes in { bytes } })
        }
        let addedBytes = (movedPages?.addedObjects ?? []).map { added in (number: added.number, bytes: { added.bytes }) } + (marked?.addedObjects ?? [])
        let addedObjects = addedBytes.map { added in
            CompactionPlan.KeptObject(number: added.number, generation: 0, sourceRange: 0..<0, replacement: added.bytes)
        }
        let removedByteCount = removedNumbers.reduce(0) { total, number in total + (objects[number]?.range.count ?? 0) }
        let headerEnd = endOfHeader(before: inUseEntries[firstNumber]!.offset)
        return CompactionPlan(headerRange: 0..<headerEnd, keptObjects: keptObjects + addedObjects, crossReferenceSize: crossReferenceSize + addedObjects.count,
                              freeGenerations: freeGenerations, trailerDictionaryRange: structure.trailerRange, trailerSizeRange: structure.trailerSizeRange,
                              report: .init(removedObjectCount: removedNumbers.count, removedByteCount: removedByteCount,
                                            picturesStoredAsJPEG: pictureImages.count, pictureMarkupCopiesRemoved: picturesWithoutMarkupCopy.count,
                                            textBoxRichTextsNamed: textBoxes.richTextsNamed, streamLengthsRepaired: repairedStreams.count,
                                            inkMarkupCopiesRemoved: inkWithoutMarkupCopy.count,
                                            colorProfileCopiesShared: profiles.keptCopyByDuplicate.count))
    }

    typealias CrossReferenceEntry = (offset: Int, generation: Int, inUse: Bool)

    /// What the cross-reference table says of each object number, read up to the word `trailer`; nil when it can't be read.
    private static func crossReferenceEntries(with scanner: inout PDFSyntaxScanner) -> [Int: CrossReferenceEntry]? {
        var entries: [Int: CrossReferenceEntry] = [:]
        while true {
            let keywordStart = scanner.position
            if scanner.readKeyword() == "trailer" { return entries }
            scanner.position = keywordStart
            guard let firstNumber = scanner.readUnsignedInteger(), let count = scanner.readUnsignedInteger(),
                  entries.count + count <= Self.maximumObjectCount else { return nil }
            for entryIndex in 0..<count {
                guard let offset = scanner.readUnsignedInteger(), let generation = scanner.readUnsignedInteger() else { return nil }
                let kind = scanner.readKeyword()
                guard kind == "n" || kind == "f" else { return nil }
                // Core Graphics lists numbers it reserved and never used, as it does beside many embedded fonts, as objects at
                // the file's first byte, where none can be: readers find nothing under them.
                entries[firstNumber + entryIndex] = (offset, generation, kind == "n" && offset > 0)
            }
        }
    }

    /// The objects of the table, with what each refers to; nil when an entry does not lead to its object.
    /// - Parameter orderedNumbers: The objects' numbers, by where they are in the file.
    private func sourceObjects(_ orderedNumbers: [Int], entries: [Int: CrossReferenceEntry], crossReferenceOffset: Int) -> [Int: SourceObject]? {
        var scanner = PDFSyntaxScanner(bytes: bytes)
        var objects: [Int: SourceObject] = [:]
        objects.reserveCapacity(orderedNumbers.count)
        for (position, number) in orderedNumbers.enumerated() {
            let entry = entries[number]!
            let end = position + 1 < orderedNumbers.count ? entries[orderedNumbers[position + 1]]!.offset : crossReferenceOffset
            guard end > entry.offset else { return nil }
            scanner.position = entry.offset
            // Each entry must point at its own object's header.
            guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() == entry.generation, scanner.readKeyword() == "obj",
                  let value = scanner.readObjectValue(), scanner.position <= end else { return nil }
            var references: [Int] = []
            value.collectReferences(into: &references)
            let dataStart = scanner.streamDataStart(before: end)
            let ownEnd = objectEnd(after: scanner, value: value, streamDataStart: dataStart, nextOffset: end, entries: entries)
            objects[number] = SourceObject(generation: entry.generation, range: entry.offset..<ownEnd, references: references,
                                           candidacy: Self.candidacy(of: value, isStream: dataStart != nil))
        }
        return objects
    }

    /// Where an object ends, with the space after it. Of a file with an update at its end PDFKit writes some objects twice, and
    /// the table names one of the two: the other lies between two objects of the table and is not to be copied with the first.
    /// - Parameters:
    ///   - scanner: Right after the object's value.
    ///   - nextOffset: Where the next object of the table begins, taken as the end when the object's own is not found.
    private func objectEnd(after scanner: PDFSyntaxScanner, value: PDFSyntaxValue, streamDataStart: Int?, nextOffset: Int,
                           entries: [Int: CrossReferenceEntry]) -> Int {
        var scanner = scanner
        if let streamDataStart {
            guard case .dictionary(let dictionary) = value, let length = streamLength(dictionary.entries["Length"], entries: entries),
                  length >= 0, length < nextOffset - streamDataStart else { return nextOffset }
            scanner.position = streamDataStart + length
            guard scanner.readKeyword() == "endstream" else { return nextOffset }
        }
        guard scanner.readKeyword() == "endobj" else { return nextOffset }
        return min(scanner.skipWhitespaceAndComments(), nextOffset)
    }

    /// The length a stream's dictionary gives, itself or through another object.
    private func streamLength(_ value: PDFSyntaxValue?, entries: [Int: CrossReferenceEntry]) -> Int? {
        if case .integer(let length)? = value { return length }
        guard case .reference(let number)? = value, let entry = entries[number] else { return nil }
        var scanner = PDFSyntaxScanner(bytes: bytes)
        scanner.position = entry.offset
        guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() != nil, scanner.readKeyword() == "obj" else { return nil }
        return scanner.readUnsignedInteger()
    }

    /// Where the header and its comment end: at the first object of the file, which may be one the table does not name.
    private func endOfHeader(before firstOffset: Int) -> Int {
        var scanner = PDFSyntaxScanner(bytes: bytes)
        let end = scanner.skipWhitespaceAndComments()
        guard end < firstOffset, scanner.readUnsignedInteger() != nil, scanner.readUnsignedInteger() != nil, scanner.readKeyword() == "obj" else {
            return firstOffset
        }
        return end
    }

    /// The pages PDFKit moved, back where they began; nil when none was.
    private func restoredPages(catalog: PDFSyntaxValue?, firstFreeNumber: Int, currentBytes: @escaping (Int) -> Data?) -> PDFPageOriginRestoration? {
        guard let pageOrigins, case .reference(let catalogNumber)? = catalog else { return nil }
        return PDFPageOriginRestoration(origins: pageOrigins, catalogNumber: catalogNumber, firstFreeNumber: firstFreeNumber, currentBytes: currentBytes)
    }

    /// The marked annotations with the entries PDFKit left out; nil when nothing is carried.
    private func carriedAnnotations(in objects: [Int: SourceObject], reachable: Set<Int>, isEncrypted: Bool, firstFreeNumber: Int,
                                    currentBytes: (Int) -> Data?) -> PDFCarriedAnnotationEntries.Placement? {
        guard let carriedEntries else { return nil }
        return carriedEntries.placement(annotationNumbers: numbers(.markedAnnotation, in: objects, reachable: reachable),
                                        pageNumbersByAnnotation: pageNumbersByAnnotation(in: objects, reachable: reachable, currentBytes: currentBytes),
                                        firstFreeNumber: firstFreeNumber, isEncrypted: isEncrypted, currentBytes: currentBytes)
    }

    /// The answers to comments no page has any more, as they are written; the pages are read only for a file with answers.
    private func answersToRemovedComments(in objects: [Int: SourceObject], reachable: Set<Int>,
                                          currentBytes: (Int) -> Data?) -> [Int: AnswersToRemovedComments.Answer] {
        let answerNumbers = numbers(.answer, in: objects, reachable: reachable)
        guard !answerNumbers.isEmpty else { return [:] }
        return AnswersToRemovedComments.find(
            among: answerNumbers, pageNumbersByAnnotation: pageNumbersByAnnotation(in: objects, reachable: reachable, currentBytes: currentBytes),
            currentBytes: currentBytes)
    }

    private func numbers(_ candidacy: Candidacy, in objects: [Int: SourceObject], reachable: Set<Int>) -> [Int] {
        reachable.filter { number in objects[number]?.candidacy.contains(candidacy) == true }
    }

    /// The page of each object a page names as its annotation.
    private func pageNumbersByAnnotation(in objects: [Int: SourceObject], reachable: Set<Int>, currentBytes: (Int) -> Data?) -> [Int: Int] {
        var pageNumbersByAnnotation: [Int: Int] = [:]
        for pageNumber in numbers(.page, in: objects, reachable: reachable) {
            var annotations = currentBytes(pageNumber).flatMap(EditedObject.init(bytes:))?.dictionary.entries["Annots"]
            if case .reference(let number)? = annotations { annotations = currentBytes(number).flatMap(EditedObject.value(in:)) }
            guard case .array(let elements)? = annotations else { continue }
            for case .reference(let number) in elements { pageNumbersByAnnotation[number] = pageNumber }
        }
        return pageNumbersByAnnotation
    }

    private static func reachableNumbers(from roots: [Int], references: (Int) -> [Int]) -> Set<Int> {
        var reachable: Set<Int> = []
        var pending = roots
        while let number = pending.popLast() {
            guard reachable.insert(number).inserted else { continue }
            pending.append(contentsOf: references(number))
        }
        return reachable
    }

    /// The offset `startxref` names, found near the end of the file.
    private func findCrossReferenceOffset() -> Int? {
        let keyword = Array("startxref".utf8)
        let searchStart = max(0, bytes.count - Self.trailerSearchDistance)
        var candidate = bytes.count - keyword.count
        while candidate >= searchStart {
            if (0..<keyword.count).allSatisfy({ index in bytes[candidate + index] == keyword[index] }) {
                var scanner = PDFSyntaxScanner(bytes: bytes)
                scanner.position = candidate + keyword.count
                return scanner.readUnsignedInteger()
            }
            candidate -= 1
        }
        return nil
    }
}

// MARK: Pictures

/// Where an annotation keeps a Graphite picture's bytes: under the key of a picture turned
/// by hand or of an upright one, both listed once in `PDFPageManager.storedPictureKeys`.
private enum PictureStorage {
    /// The bytes' key in the annotation dictionary and the prefixed base64 text, for the first
    /// of the keys that holds text.
    static func storedImage(in annotation: PDFSyntaxDictionary) -> (key: String, bytes: Data)? {
        for key in PDFPageManager.storedPictureKeys.map(\.rawValue) {
            if case .string(let storedPicture)? = annotation.entries[key] { return (key, storedPicture) }
        }
        return nil
    }
}

/// A picture's appearance image written as the JPEG the picture was placed from.
private struct PictureImageReplacement {
    let objectBytes: Data
    /// What the image still refers to: its color space's profile.
    let references: [Int]

    /// Bounds the soft mask inflated to check that it is fully opaque.
    private static let maximumMaskPixelCount = 64 * 1_048_576

    /// Replacements by image object number, for the pictures among the candidates that qualify.
    static func find(in candidates: Set<Int>, objects: (Int) -> (generation: Int, range: Range<Int>)?,
                     bytes: UnsafeRawBufferPointer) -> [Int: PictureImageReplacement] {
        func parsedObject(_ number: Int) -> (value: PDFSyntaxValue, streamDataStart: Int?)? {
            guard let object = objects(number) else { return nil }
            var scanner = PDFSyntaxScanner(bytes: bytes)
            scanner.position = object.range.lowerBound
            guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() == object.generation, scanner.readKeyword() == "obj",
                  let value = scanner.readValue() else { return nil }
            return (value, scanner.streamDataStart(before: object.range.upperBound))
        }
        func dictionary(_ value: PDFSyntaxValue?) -> PDFSyntaxDictionary? {
            switch value {
            case .dictionary(let dictionary)?: dictionary
            case .reference(let number)?: parsedObject(number).flatMap { object in dictionary(object.value) }
            default: nil
            }
        }

        var replacements: [Int: PictureImageReplacement] = [:]
        for number in candidates.sorted() {
            guard case .dictionary(let annotation)? = parsedObject(number)?.value,
                  annotation.entries["Subtype"] == .name("Stamp"),
                  let storedPicture = PictureStorage.storedImage(in: annotation)?.bytes,
                  let jpegData = Self.jpegData(fromStoredPicture: storedPicture),
                  let appearance = dictionary(annotation.entries["AP"]),
                  case .reference(let formNumber)? = appearance.entries["N"],
                  let form = dictionary(.reference(formNumber)),
                  let resources = dictionary(form.entries["Resources"]),
                  let images = dictionary(resources.entries["XObject"]), images.entries.count == 1,
                  case .reference(let imageNumber)? = images.entries.values.first,
                  replacements[imageNumber] == nil, let imageObject = parsedObject(imageNumber),
                  case .dictionary(let image) = imageObject.value,
                  let replacement = replacement(for: image, number: imageNumber, generation: objects(imageNumber)?.generation ?? 0,
                                                jpegData: jpegData, dictionary: dictionary, parsedObject: parsedObject, bytes: bytes)
            else { continue }
            replacements[imageNumber] = replacement
        }
        return replacements
    }

    private static func jpegData(fromStoredPicture storedPicture: Data) -> Data? {
        let prefix = Data(PDFPicture.storedImagePrefix.utf8)
        guard storedPicture.starts(with: prefix),
              let pictureData = Data(base64Encoded: storedPicture.dropFirst(prefix.count), options: .ignoreUnknownCharacters),
              pictureData.starts(with: [0xFF, 0xD8]) else { return nil }
        return pictureData
    }

    private static func replacement(for image: PDFSyntaxDictionary, number: Int, generation: Int, jpegData: Data,
                                    dictionary: (PDFSyntaxValue?) -> PDFSyntaxDictionary?,
                                    parsedObject: (Int) -> (value: PDFSyntaxValue, streamDataStart: Int?)?,
                                    bytes: UnsafeRawBufferPointer) -> PictureImageReplacement? {
        // Only a plain 8-bit image with no decoding, masking or filter parameters of its own.
        guard image.entries["Subtype"] == .name("Image"), image.entries["Filter"] == .name("FlateDecode"),
              image.entries["BitsPerComponent"] == .integer(8),
              case .integer(let width)? = image.entries["Width"], case .integer(let height)? = image.entries["Height"],
              ["Decode", "DecodeParms", "Mask", "ImageMask", "SMaskInData", "Alternates", "OC"].allSatisfy({ key in image.entries[key] == nil }),
              let colorSpaceRange = image.sourceRanges["ColorSpace"],
              let componentCount = componentCount(of: image.entries["ColorSpace"], dictionary: dictionary),
              let jpeg = jpegProperties(jpegData), jpeg.width == width, jpeg.height == height, jpeg.componentCount == componentCount
        else { return nil }
        if let softMask = image.entries["SMask"] {
            guard case .reference(let maskNumber) = softMask,
                  isFullyOpaque(maskNumber, width: width, height: height, parsedObject: parsedObject, bytes: bytes) else {
                return nil
            }
        }
        let colorSpaceText = Data(UnsafeRawBufferPointer(rebasing: bytes[colorSpaceRange]))
        var colorSpaceReferences: [Int] = []
        image.entries["ColorSpace"]?.collectReferences(into: &colorSpaceReferences)
        var objectBytes = Data("\(number) \(generation) obj\n<< /Type /XObject /Subtype /Image /Width \(width) /Height \(height) /ColorSpace ".utf8)
        objectBytes.append(colorSpaceText)
        let interpolation = image.entries["Interpolate"] == .boolean(true) ? " /Interpolate true" : ""
        objectBytes.append(Data(" /BitsPerComponent 8\(interpolation) /Filter /DCTDecode /Length \(jpegData.count) >>\nstream\n".utf8))
        objectBytes.append(jpegData)
        objectBytes.append(Data("\nendstream\nendobj\n".utf8))
        return PictureImageReplacement(objectBytes: objectBytes, references: colorSpaceReferences)
    }

    /// The color components of a device or ICC-based color space; nil for any other.
    private static func componentCount(of colorSpace: PDFSyntaxValue?, dictionary: (PDFSyntaxValue?) -> PDFSyntaxDictionary?) -> Int? {
        switch colorSpace {
        case .name("DeviceRGB")?: return 3
        case .name("DeviceGray")?: return 1
        case .array(let elements)? where elements.count == 2 && elements[0] == .name("ICCBased"):
            guard case .integer(let componentCount)? = dictionary(elements[1])?.entries["N"], componentCount == 1 || componentCount == 3 else { return nil }
            return componentCount
        default: return nil
        }
    }

    private static func jpegProperties(_ jpegData: Data) -> (width: Int, height: Int, componentCount: Int)? {
        guard let source = CGImageSourceCreateWithData(jpegData as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              (properties[kCGImagePropertyDepth] as? NSNumber)?.intValue == 8,
              let colorModel = properties[kCGImagePropertyColorModel] as? String else { return nil }
        // CMYK and Lab JPEGs need decode arrays or color spaces of their own; they keep their pixels.
        if colorModel == kCGImagePropertyColorModelRGB as String { return (width, height, 3) }
        if colorModel == kCGImagePropertyColorModelGray as String { return (width, height, 1) }
        return nil
    }

    /// Whether a soft mask is one gray byte of 255 per pixel, so dropping it changes nothing.
    private static func isFullyOpaque(_ maskNumber: Int, width: Int, height: Int,
                                      parsedObject: (Int) -> (value: PDFSyntaxValue, streamDataStart: Int?)?, bytes: UnsafeRawBufferPointer) -> Bool {
        let pixelCount = width.multipliedReportingOverflow(by: height)
        guard !pixelCount.overflow, pixelCount.partialValue <= maximumMaskPixelCount,
              let mask = parsedObject(maskNumber), case .dictionary(let maskDictionary) = mask.value, let dataStart = mask.streamDataStart,
              maskDictionary.entries["Filter"] == .name("FlateDecode"), maskDictionary.entries["DecodeParms"] == nil,
              maskDictionary.entries["Decode"] == nil, maskDictionary.entries["Matte"] == nil,
              maskDictionary.entries["BitsPerComponent"] == .integer(8), maskDictionary.entries["ColorSpace"] == .name("DeviceGray"),
              maskDictionary.entries["Width"] == .integer(width), maskDictionary.entries["Height"] == .integer(height),
              case .integer(let length)? = maskDictionary.entries["Length"], length > 0, dataStart + length <= bytes.count else { return false }
        let compressedMask = Data(UnsafeRawBufferPointer(rebasing: bytes[dataStart..<(dataStart + length)]))
        var isOpaque = true
        let decodedByteCount = PDFDrawingStreamDecoder.inflate(compressedMask, maximumDecodedBytes: pixelCount.partialValue, into: &isOpaque) { isOpaque, chunk in
            if isOpaque, chunk.contains(where: { byte in byte != 255 }) { isOpaque = false }
        }
        return decodedByteCount == pixelCount.partialValue && isOpaque
    }
}

/// A picture's annotation without the copy of the picture's bytes in PDFKit's markup data.
///
/// PDFKit writes an `/AAPL:AKExtras` dictionary into every annotation it creates, with a
/// copy of the whole annotation dictionary for Apple's markup tools, Graphite's picture
/// key included: the picture's base64 text was in the file twice. Readers, PDFKit
/// included, read the annotation's own keys, and PDFKit does not put the copy back when it
/// writes the annotation again. Apple's markup tools, should they rebuild the annotation
/// from their copy, would turn it into an ordinary stamp that still shows the picture.
private enum PictureMarkupCopyRemoval {
    private static let markupDataKey = "AAPL:AKExtras"
    private static let annotationCopyKey = "AAPL:AKPDFAnnotationDictionary"

    /// The annotations' new bytes, by object number.
    static func find(in candidates: Set<Int>, objects: (Int) -> (generation: Int, range: Range<Int>)?, bytes: UnsafeRawBufferPointer) -> [Int: Data] {
        var replacements: [Int: Data] = [:]
        for number in candidates {
            guard let object = objects(number) else { continue }
            var scanner = PDFSyntaxScanner(bytes: bytes)
            scanner.position = object.range.lowerBound
            guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() == object.generation, scanner.readKeyword() == "obj",
                  case .dictionary(let annotation)? = scanner.readValue(), scanner.streamDataStart(before: object.range.upperBound) == nil,
                  let storedKey = PictureStorage.storedImage(in: annotation)?.key,
                  case .dictionary(let markupData)? = annotation.entries[markupDataKey],
                  case .dictionary(let annotationCopy)? = markupData.entries[annotationCopyKey],
                  case .string? = annotationCopy.entries[storedKey],
                  let copyRange = annotationCopy.entryRanges[storedKey],
                  object.range.contains(copyRange.lowerBound), copyRange.upperBound <= object.range.upperBound else { continue }
            var objectBytes = Data(UnsafeRawBufferPointer(rebasing: bytes[object.range.lowerBound..<copyRange.lowerBound]))
            objectBytes.append(Data(UnsafeRawBufferPointer(rebasing: bytes[copyRange.upperBound..<object.range.upperBound])))
            replacements[number] = objectBytes
        }
        return replacements
    }
}
