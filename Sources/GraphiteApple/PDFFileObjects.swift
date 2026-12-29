/**
 * File: PDFFileObjects.swift
 * --------------------------
 * Layer: Apple
 * Description: Reads the objects of any unencrypted PDF as they are in the file: through cross-reference tables and
 *              streams, incremental updates and object streams.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation

/// The objects of a PDF file, by number, each with its bytes as the file has them.
///
/// Core Graphics reads a file's values but tells neither an object's number nor its bytes, which a file written anew
/// around the same objects needs (`PDFKeptFileWriter`). A file whose cross-reference is damaged is refused: guessing at
/// objects is for readers, not for a writer.
final class PDFFileObjects {
    struct Object {
        let generation: Int
        let value: PDFSyntaxValue
        /// The value's text, and for a stream its data and `endstream` after it.
        let body: Data
        /// How much of `body` is the value's text.
        let valueByteCount: Int
        var isStream: Bool { body.dropFirst(valueByteCount).range(of: Data("stream".utf8)) != nil }
    }

    private enum Entry {
        case atOffset(Int, generation: Int)
        case inStream(number: Int, position: Int)
        case free
    }

    /// The unpacked data of a stream of objects, and the number and the place of each.
    private struct ObjectStream {
        let contents: Data
        let places: [(number: Int, offset: Int)]

        /// A file may say the wrong position for an object, which other readers find by its number.
        func offset(of number: Int, at position: Int) -> Int? {
            if places.indices.contains(position), places[position].number == number { return places[position].offset }
            return places.last { place in place.number == number }?.offset
        }
    }

    /// One cross-reference section: its trailer with the trailer's text, and the numbers it alone calls free so far.
    private struct Section {
        let dictionary: PDFSyntaxDictionary
        let text: Data
        var freedNumbers: [Int] = []
    }

    /// The most entries read, bounding memory for a damaged file.
    private static let maximumObjectCount = 10_000_000
    private static let maximumDecodedByteCount = 512 * 1_048_576
    /// How far from the end `startxref` is searched for.
    private static let trailerSearchDistance = 4_096
    private static let maximumPageTreeDepth = 256
    private static let streamEndKeyword = Data("endstream".utf8)
    /// The highest number a table can have a place for.
    private static let maximumObjectNumber = 9_999_999_999
    /// How many references in a row are followed to a value.
    private static let maximumReferenceDepth = 32
    /// How many times `endstream` is looked for in a stream whose length is wrong.
    private static let maximumStreamEndCount = 64
    /// The highest number looked at for one to use again.
    private static let maximumReusedNumber = 1_000_000

    private let bytes: Data
    private var entries: [Int: Entry] = [:]
    /// The newest trailer, and the text of its entries.
    private(set) var trailer = PDFSyntaxDictionary()
    private var trailerText = Data()
    private var objectStreams: [Int: ObjectStream] = [:]
    /// The objects being read: one whose length is written in itself is not read for ever.
    private var numbersBeingRead: Set<Int> = []
    /// An object the file names could not be read where it says it is.
    private(set) var isDamaged = false
    private var knownReferences: [Int: [Int]] = [:]
    /// Whether every object the document uses can be read.
    private(set) lazy var isWhole: Bool = {
        _ = namedNumbers
        return !isDamaged
    }()
    /// Every number the document names, of an object or of none.
    private lazy var namedNumbers: Set<Int> = {
        var pending: [Int] = [], reached: Set<Int> = []
        PDFSyntaxValue.dictionary(trailer).collectReferences(into: &pending)
        while let number = pending.popLast(), !isDamaged {
            if reached.insert(number).inserted { pending += references(of: number) }
        }
        return reached
    }()

    init?(bytes: Data) {
        self.bytes = bytes.startIndex == 0 ? bytes : Data(bytes)
        guard var sectionOffset = findCrossReferenceOffset() else { return nil }
        var visited: Set<Int> = []
        var isNewest = true
        while visited.insert(sectionOffset).inserted {
            guard let section = readSection(at: sectionOffset) else { return nil }
            if isNewest { (trailer, trailerText, isNewest) = (section.dictionary, section.text, false) }
            if case .integer(let hybridOffset)? = section.dictionary.entries["XRefStm"], visited.insert(hybridOffset).inserted {
                // Objects a reader of tables is not to see are free in the table: the stream beside it says where they are.
                for number in section.freedNumbers { entries[number] = nil }
                guard readSection(at: hybridOffset) != nil else { return nil }
                for number in section.freedNumbers { note(.free, for: number) }
            }
            guard case .integer(let previousOffset)? = section.dictionary.entries["Prev"] else { break }
            sectionOffset = previousOffset
        }
        guard trailer.entries["Encrypt"] == nil, case .reference? = trailer.entries["Root"], !entries.isEmpty else { return nil }
    }

    var firstFreeNumber: Int { (entries.keys.max() ?? 0) + 1 }

    /// The numbers below `firstFreeNumber` that nothing uses or names, the lowest last. Without them the table of a file
    /// saved often would grow with each save.
    var freeNumbers: [Int] {
        (1..<max(min(firstFreeNumber, Self.maximumReusedNumber), 2)).reversed().filter { number in
            !namedNumbers.contains(number) && generation(of: number) == 0
        }
    }

    /// Whether something names the number, which may be of no object: a new object of that number would then show there.
    func isNamed(_ number: Int) -> Bool { namedNumbers.contains(number) }

    /// The first line of the file, which names its version.
    var header: Data {
        let end = bytes.prefix(32).firstIndex { byte in byte == 0x0A || byte == 0x0D } ?? 0
        let line = bytes[0..<end]
        return line.starts(with: Data("%PDF-".utf8)) ? Data(line) : Data("%PDF-1.7".utf8)
    }

    /// The text of a trailer entry's value.
    func trailerText(of key: String) -> Data? {
        trailer.sourceRanges[key].map { range in trailerText.subdata(in: range) }
    }

    /// The numbers of the objects an object names. They are kept, so a file's objects are gone through again without being read.
    func references(of number: Int) -> [Int] {
        if let known = knownReferences[number] { return known }
        var references: [Int] = []
        object(number)?.value.collectReferences(into: &references)
        knownReferences[number] = references
        return references
    }

    /// The generation an object's references give; 0 for an object the file does not have.
    func generation(of number: Int) -> Int {
        if case .atOffset(_, let generation)? = entries[number] { generation } else { 0 }
    }

    /// Nil for a number the file does not use, which means the null object, and, with `isDamaged`, for one that is not
    /// where the file says.
    func object(_ number: Int) -> Object? {
        guard let entry = entries[number] else { return nil }
        if case .free = entry { return nil }
        guard numbersBeingRead.insert(number).inserted else { isDamaged = true; return nil }
        defer { numbersBeingRead.remove(number) }
        guard let object = object(number, of: entry) else { isDamaged = true; return nil }
        return object
    }

    private func object(_ number: Int, of entry: Entry) -> Object? {
        switch entry {
        case .free: return nil
        case .atOffset(let offset, let generation): return object(number, generation: generation, at: offset)
        case .inStream(let streamNumber, let position):
            guard let stream = objectStream(streamNumber), let offset = stream.offset(of: number, at: position) else { return nil }
            return object(at: offset, in: stream.contents)
        }
    }

    func dictionary(_ value: PDFSyntaxValue?) -> PDFSyntaxDictionary? {
        if case .dictionary(let dictionary)? = resolved(value) { dictionary } else { nil }
    }

    func array(_ value: PDFSyntaxValue?) -> [PDFSyntaxValue]? {
        if case .array(let elements)? = resolved(value) { elements } else { nil }
    }

    /// The value a reference leads to, or the value itself.
    private func resolved(_ value: PDFSyntaxValue?) -> PDFSyntaxValue? {
        var value = value
        for _ in 0..<Self.maximumReferenceDepth {
            guard case .reference(let number)? = value else { return value }
            value = object(number)?.value
        }
        return nil
    }

    /// The elements of an array, or of the one a reference leads to, each with its text.
    func elements(ofArrayIn arrayText: Data) -> [(value: PDFSyntaxValue, text: Data)] {
        var text = arrayText
        for _ in 0..<Self.maximumReferenceDepth {
            guard case .reference(let number)? = Self.object(generation: 0, body: text)?.value else { break }
            guard let object = object(number) else { return [] }
            text = Data(object.body.prefix(object.valueByteCount))
        }
        return text.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            var elements: [(value: PDFSyntaxValue, text: Data)] = []
            guard scanner.skipWhitespaceAndComments() < buffer.count, buffer[scanner.position] == UInt8(ascii: "[") else { return [] }
            scanner.position += 1
            while true {
                let start = scanner.skipWhitespaceAndComments()
                guard let value = scanner.readValue() else { return elements }
                elements.append((value, Data(UnsafeRawBufferPointer(rebasing: buffer[start..<scanner.position]))))
            }
        }
    }

    /// The objects of the pages in their order; nil when the page tree is damaged.
    func pageNumbers() -> [Int]? {
        guard let catalog = dictionary(trailer.entries["Root"]), case .reference(let rootNumber)? = catalog.entries["Pages"] else { return nil }
        var pageNumbers: [Int] = [], visited: Set<Int> = []
        func collect(_ number: Int, depth: Int) -> Bool {
            guard depth < Self.maximumPageTreeDepth, visited.insert(number).inserted, let node = dictionary(.reference(number)) else { return false }
            guard node.entries["Type"] == .name("Pages") || node.entries["Kids"] != nil else {
                pageNumbers.append(number)
                return true
            }
            return (array(node.entries["Kids"]) ?? []).allSatisfy { kid in
                guard case .reference(let kidNumber) = kid else { return false }
                return collect(kidNumber, depth: depth + 1)
            }
        }
        return collect(rootNumber, depth: 0) ? pageNumbers : nil
    }

    /// The text of an entry a page may take from the nodes above it; nil when it has one of its own, or there is none.
    func inheritedText(of key: String, forPage number: Int) -> Data? {
        var node = object(number), depth = 0
        while let current = node, case .dictionary(let dictionary) = current.value, depth < Self.maximumPageTreeDepth {
            if let range = dictionary.sourceRanges[key] { return depth == 0 ? nil : current.body.subdata(in: range) }
            guard case .reference(let parentNumber)? = dictionary.entries["Parent"] else { return nil }
            node = object(parentNumber)
            depth += 1
        }
        return nil
    }

    // MARK: Objects

    private func object(_ number: Int, generation: Int, at offset: Int) -> Object? {
        bytes.withUnsafeBytes { buffer -> Object? in
            guard offset > 0, offset < buffer.count else { return nil }
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            guard scanner.readUnsignedInteger() == number, scanner.readUnsignedInteger() != nil, scanner.readKeyword() == "obj" else { return nil }
            let start = scanner.skipWhitespaceAndComments()
            guard let rawValue = scanner.readObjectValue() else { return nil }
            let valueEnd = scanner.position
            let end: Int
            if case .dictionary(let dictionary) = rawValue, let dataStart = scanner.streamDataStart(before: buffer.count) {
                guard let streamEnd = streamEnd(after: dataStart, length: dictionary.entries["Length"], in: buffer) else { return nil }
                end = streamEnd
            } else {
                end = valueEnd
            }
            // Read again from the object's own text, so its ranges are places in `body`.
            let body = Data(UnsafeRawBufferPointer(rebasing: buffer[start..<end]))
            return Self.object(generation: generation, body: body)
        }
    }

    /// Where a stream's `endstream` ends, whether or not its length is right.
    private func streamEnd(after dataStart: Int, length: PDFSyntaxValue?, in buffer: UnsafeRawBufferPointer) -> Int? {
        var byteCount: Int?
        switch length {
        case .integer(let count)?: byteCount = count
        case .reference(let number)?: if case .integer(let count)? = object(number)?.value { byteCount = count }
        case nil, .otherNumber?, .boolean?, .null?, .name?, .string?, .array?, .dictionary?: break
        }
        if let byteCount, byteCount >= 0, byteCount <= buffer.count - dataStart {
            var position = dataStart + byteCount
            // Whitespace alone may come before the word: a comment sign there is data.
            while position < buffer.count, PDFSyntaxScanner.isWhitespace(buffer[position]) { position += 1 }
            if bytes[position...].starts(with: Self.streamEndKeyword) { return position + Self.streamEndKeyword.count }
        }
        // The word may be in the data too: the one an object ends after closes the stream.
        var searchStart = dataStart, firstEnd: Int?
        for _ in 0..<Self.maximumStreamEndCount {
            guard let end = bytes.range(of: Self.streamEndKeyword, in: searchStart..<bytes.count)?.upperBound else { break }
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = end
            if scanner.readKeyword()?.hasPrefix("endobj") == true { return end }
            firstEnd = firstEnd ?? end
            searchStart = end
        }
        return firstEnd
    }

    private func object(at offset: Int, in contents: Data) -> Object? {
        contents.withUnsafeBytes { buffer -> Object? in
            guard offset < buffer.count else { return nil }
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            let start = scanner.skipWhitespaceAndComments()
            guard scanner.readValue() != nil else { return nil }
            return Self.object(generation: 0, body: Data(UnsafeRawBufferPointer(rebasing: buffer[start..<scanner.position])))
        }
    }

    private static func object(generation: Int, body: Data) -> Object? {
        body.withUnsafeBytes { buffer -> Object? in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            guard !buffer.isEmpty else { return Object(generation: generation, value: .null, body: Data("null".utf8), valueByteCount: 4) }
            guard let value = scanner.readValue() else { return nil }
            return Object(generation: generation, value: value, body: body, valueByteCount: scanner.position)
        }
    }

    private func objectStream(_ number: Int) -> ObjectStream? {
        if let stream = objectStreams[number] { return stream }
        guard case .atOffset(let offset, let generation)? = entries[number], let holder = object(number, generation: generation, at: offset),
              case .dictionary(let dictionary) = holder.value, case .integer(let count)? = dictionary.entries["N"],
              case .integer(let first)? = dictionary.entries["First"], count >= 0, count <= Self.maximumObjectCount, first >= 0,
              let contents = decodedStream(of: holder), first <= contents.count else { return nil }
        let places = contents.withUnsafeBytes { buffer -> [(number: Int, offset: Int)]? in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            var places: [(number: Int, offset: Int)] = []
            for _ in 0..<count {
                guard let number = scanner.readUnsignedInteger(), let offset = scanner.readUnsignedInteger(),
                      offset <= buffer.count - first else { return nil }
                places.append((number, first + offset))
            }
            return places
        }
        guard let places else { return nil }
        let stream = ObjectStream(contents: contents, places: places)
        objectStreams[number] = stream
        return stream
    }

    // MARK: Streams

    /// A stream's data without its filter; nil for a filter no cross-reference or object stream is written with.
    private func decodedStream(of object: Object) -> Data? {
        guard case .dictionary(let dictionary) = object.value else { return nil }
        let stored = object.body.withUnsafeBytes { buffer -> Data? in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = object.valueByteCount
            guard let dataStart = scanner.streamDataStart(before: buffer.count) else { return nil }
            let end = buffer.count - "endstream".utf8.count
            guard end >= dataStart else { return nil }
            if case .integer(let count)? = dictionary.entries["Length"], count >= 0, count <= end - dataStart {
                return Data(UnsafeRawBufferPointer(rebasing: buffer[dataStart..<(dataStart + count)]))
            }
            return Data(UnsafeRawBufferPointer(rebasing: buffer[dataStart..<end]))
        }
        guard let stored else { return nil }
        var decoded = Data()
        switch dictionary.entries["Filter"] {
        case nil, .array([])?: return stored
        case .name("FlateDecode")?, .array([.name("FlateDecode")])?:
            guard PDFDrawingStreamDecoder.inflate(stored, maximumDecodedBytes: Self.maximumDecodedByteCount, into: &decoded,
                                                  append: { contents, chunk in contents.append(chunk) }) != nil else { return nil }
        case .some: return nil
        }
        var parameters = dictionary.entries["DecodeParms"]
        if case .array(let elements)? = parameters { parameters = elements.first }
        guard let parameters = self.dictionary(parameters), case .integer(let predictor)? = parameters.entries["Predictor"],
              predictor > 1 else { return decoded }
        guard predictor >= 10, parameters.entries["Colors"] ?? .integer(1) == .integer(1),
              parameters.entries["BitsPerComponent"] ?? .integer(8) == .integer(8) else { return nil }
        var columnCount = 1
        if case .integer(let columns)? = parameters.entries["Columns"] { columnCount = columns }
        return Self.withoutPNGPrediction(decoded, columnCount: columnCount)
    }

    /// Takes PNG's row filters off bytes of one component each (ISO 32000-1, section 7.4.4.4).
    private static func withoutPNGPrediction(_ predicted: Data, columnCount: Int) -> Data? {
        guard columnCount > 0, columnCount <= 1_048_576 else { return nil }
        let source = [UInt8](predicted), rowByteCount = columnCount + 1
        var previous = [UInt8](repeating: 0, count: columnCount), row = previous
        var output = Data(capacity: source.count)
        for rowStart in stride(from: 0, to: source.count - columnCount, by: rowByteCount) {
            for column in 0..<columnCount {
                let stored = source[rowStart + 1 + column]
                let left = column > 0 ? row[column - 1] : 0, above = previous[column], aboveLeft = column > 0 ? previous[column - 1] : 0
                switch source[rowStart] {
                case 0: row[column] = stored
                case 1: row[column] = stored &+ left
                case 2: row[column] = stored &+ above
                case 3: row[column] = stored &+ UInt8((Int(left) + Int(above)) / 2)
                case 4:
                    let estimate = Int(left) + Int(above) - Int(aboveLeft)
                    let distances = (abs(estimate - Int(left)), abs(estimate - Int(above)), abs(estimate - Int(aboveLeft)))
                    let nearest = distances.0 <= distances.1 && distances.0 <= distances.2 ? left : distances.1 <= distances.2 ? above : aboveLeft
                    row[column] = stored &+ nearest
                default: return nil
                }
            }
            output.append(contentsOf: row)
            previous = row
        }
        return output
    }

    // MARK: Cross-reference

    private func findCrossReferenceOffset() -> Int? {
        let searchStart = max(0, bytes.count - Self.trailerSearchDistance)
        guard let keyword = bytes.range(of: Data("startxref".utf8), options: .backwards, in: searchStart..<bytes.count) else { return nil }
        return bytes.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = keyword.upperBound
            return scanner.readUnsignedInteger()
        }
    }

    /// Reads one cross-reference section and its trailer. An object an earlier read, newer section names stays as that says.
    private func readSection(at offset: Int) -> Section? {
        guard offset >= 0, offset < bytes.count else { return nil }
        let isTable = bytes.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            return scanner.readKeyword() == "xref"
        }
        return isTable ? readTable(at: offset) : readCrossReferenceStream(at: offset)
    }

    @discardableResult
    private func note(_ entry: Entry, for number: Int) -> Bool {
        guard entries[number] == nil else { return false }
        entries[number] = entry
        return true
    }

    /// Whether a part of a section is of numbers a file can have, and not too many of them.
    private func canRead(_ count: Int, from firstNumber: Int) -> Bool {
        firstNumber >= 0 && firstNumber <= Self.maximumObjectNumber && count >= 0 && count <= Self.maximumObjectCount - entries.count
    }

    private func readTable(at offset: Int) -> Section? {
        bytes.withUnsafeBytes { buffer in
            var freedNumbers: [Int] = []
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            guard scanner.readKeyword() == "xref" else { return nil }
            while true {
                let keywordStart = scanner.position
                if scanner.readKeyword() == "trailer" { break }
                scanner.position = keywordStart
                guard let firstNumber = scanner.readUnsignedInteger(), let count = scanner.readUnsignedInteger(),
                      canRead(count, from: firstNumber) else { return nil }
                for number in firstNumber..<(firstNumber + count) {
                    guard let entryOffset = scanner.readUnsignedInteger(), let generation = scanner.readUnsignedInteger(),
                          let kind = scanner.readKeyword(), kind == "n" || kind == "f" else { return nil }
                    // An object cannot be at the file's first byte: some writers list numbers they never used so.
                    if kind == "n", entryOffset > 0 {
                        note(.atOffset(entryOffset, generation: generation), for: number)
                    } else if note(.free, for: number) {
                        freedNumbers.append(number)
                    }
                }
            }
            let start = scanner.skipWhitespaceAndComments()
            guard scanner.readValue() != nil else { return nil }
            let text = Data(UnsafeRawBufferPointer(rebasing: buffer[start..<scanner.position]))
            guard case .dictionary(let dictionary)? = Self.object(generation: 0, body: text)?.value else { return nil }
            return Section(dictionary: dictionary, text: text, freedNumbers: freedNumbers)
        }
    }

    private func readCrossReferenceStream(at offset: Int) -> Section? {
        let number = bytes.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            return scanner.readUnsignedInteger()
        }
        guard let number, let holder = object(number, generation: 0, at: offset), case .dictionary(let dictionary) = holder.value,
              dictionary.entries["Type"] == .name("XRef"), case .array(let widthValues)? = dictionary.entries["W"],
              case .integer(let size)? = dictionary.entries["Size"], let contents = decodedStream(of: holder) else { return nil }
        let widths = widthValues.compactMap { width -> Int? in if case .integer(let count) = width, (0...8).contains(count) { count } else { nil } }
        guard widths.count == 3, widthValues.count == 3 else { return nil }
        var index = [0, size]
        if case .array(let elements)? = dictionary.entries["Index"] {
            index = elements.compactMap { element in if case .integer(let number) = element, number >= 0 { number } else { nil } }
            guard index.count == elements.count, index.count.isMultiple(of: 2) else { return nil }
        }
        let fields = [UInt8](contents)
        var position = 0
        func field(_ width: Int, default defaultValue: Int) -> Int {
            guard width > 0 else { return defaultValue }
            defer { position += width }
            return fields[position..<(position + width)].reduce(0) { value, byte in value &<< 8 | Int(byte) }
        }
        for sectionStart in stride(from: 0, to: index.count, by: 2) {
            let firstNumber = index[sectionStart], count = index[sectionStart + 1]
            guard canRead(count, from: firstNumber) else { return nil }
            for number in firstNumber..<(firstNumber + count) {
                guard position + widths.reduce(0, +) <= fields.count else { return nil }
                let kind = field(widths[0], default: 1), second = field(widths[1], default: 0), third = field(widths[2], default: 0)
                switch kind {
                case 1: note(.atOffset(second, generation: third), for: number)
                case 2: note(.inStream(number: second, position: third), for: number)
                default: note(.free, for: number)
                }
            }
        }
        return Section(dictionary: dictionary, text: holder.body)
    }
}
