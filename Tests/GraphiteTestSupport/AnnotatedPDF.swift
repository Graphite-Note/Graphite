/**
 * File: AnnotatedPDF.swift
 * ------------------------
 * Layer: Tests
 * Description: Made-up PDFs with annotations as other applications write them, their objects written out one by one, in the
 *              forms such files have: in one part, with an update added at the end, and with objects packed in a stream,
 *              also where the table is wrong about their places in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 28/12/2026
 */

import Foundation
import PDFKit
import XCTest

public enum AnnotatedPDF {
    public enum Form: CaseIterable {
        case oneSection
        /// The annotations are written by an update at the end of the file, over others of their numbers.
        case updated
        /// Everything but the streams is in an object stream, found through a cross-reference stream.
        case packed
        /// As `packed`, but the table says every object is the first of its stream; readers find each by its number.
        case packedWithWrongPositions
    }

    /// What the first page says, which text on it is checked after a save.
    public static let words = "The quick brown fox"
    /// The number of the first annotation's object; the others follow.
    private static let firstAnnotationNumber = 10
    /// The number of the first of the other objects.
    private static let firstObjectNumber = 60

    /// How an annotation is named in another object, by its place among the annotations.
    public static func annotation(_ index: Int) -> String { "\(firstAnnotationNumber + index) 0 R" }

    /// How one of the other objects is named, by its place among them.
    public static func object(_ index: Int) -> String { "\(firstObjectNumber + index) 0 R" }

    /// A stream object.
    /// - Parameter entries: What its dictionary holds beside its length.
    public static func stream(_ entries: String, _ contents: String) -> String {
        "<< \(entries) /Length \(contents.utf8.count) >>\nstream\n\(contents)\nendstream"
    }

    /// Two pages, the first with `words` and the annotations.
    /// - Parameters:
    ///   - annotations: The entries of each annotation's dictionary, its kind among them.
    ///   - objects: What the annotations name through `object(_:)`: whole objects, such as `stream(_:_:)` makes.
    ///   - page: The first page's boxes and turn.
    ///   - catalog: What the document's catalog holds beside its pages.
    public static func file(annotations: [String], objects: [String] = [], form: Form = .oneSection,
                            page: String = "/MediaBox [0 0 612 792]", catalog: String = "") -> Data {
        var bodies: [Int: String] = [
            1: "<< /Type /Catalog /Pages 2 0 R \(catalog) >>",
            2: "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
            3: "<< /Type /Page /Parent 2 0 R \(page) /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> /Annots ["
                + annotations.indices.map(annotation).joined(separator: " ") + "] >>",
            4: "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>",
            5: stream("", "BT /F1 24 Tf 80 610 Td (\(words)) Tj ET"),
            6: "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        ]
        for (index, entries) in annotations.enumerated() { bodies[firstAnnotationNumber + index] = "<< /Type /Annot \(entries) >>" }
        for (index, object) in objects.enumerated() { bodies[firstObjectNumber + index] = object }
        var file = Writer()
        switch form {
        case .oneSection: file.addSection(bodies)
        case .updated:
            let annotationNumbers = annotations.indices.map { index in firstAnnotationNumber + index }
            var earlier = bodies
            for number in annotationNumbers { earlier[number] = "<< /Type /Annot /Subtype /Square /Rect [1 1 2 2] >>" }
            file.addSection(earlier)
            file.addSection(bodies.filter { number, _ in annotationNumbers.contains(number) })
        case .packed: file.addPackedSection(bodies)
        case .packedWithWrongPositions: file.addPackedSection(bodies, hasWrongPositions: true)
        }
        return file.bytes
    }

    private struct Writer {
        private(set) var bytes = Data("%PDF-1.7\n".utf8)
        private var previousTableOffset: Int?
        private var size = 0

        private mutating func add(_ number: Int, _ body: Data) -> Int {
            let offset = bytes.count
            bytes.append(Data("\(number) 0 obj\n".utf8) + body + Data("\nendobj\n".utf8))
            size = max(size, number + 1)
            return offset
        }

        /// The objects, a table of where they are and a trailer; a second one is an update of the first.
        mutating func addSection(_ bodies: [Int: String]) {
            var table = "xref\n0 1\n0000000000 65535 f \n"
            for number in bodies.keys.sorted() {
                let offset = String(add(number, Data((bodies[number] ?? "").utf8)))
                table += "\(number) 1\n" + String(repeating: "0", count: 10 - offset.count) + offset + " 00000 n \n"
            }
            let tableOffset = bytes.count
            let previous = previousTableOffset.map { offset in " /Prev \(offset)" } ?? ""
            bytes.append(Data((table + "trailer\n<< /Size \(size) /Root 1 0 R\(previous) >>\nstartxref\n\(tableOffset)\n%%EOF\n").utf8))
            previousTableOffset = tableOffset
        }

        mutating func addPackedSection(_ bodies: [Int: String], hasWrongPositions: Bool = false) {
            // One row of the table for each number: a kind, four bytes of offset or stream number, and one of position.
            var rows: [Int: [UInt8]] = [:]
            func bigEndianBytes(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { shift in UInt8(value >> shift & 255) } }
            let packedNumbers = bodies.keys.filter { number in bodies[number]?.contains("\nstream\n") == false }.sorted()
            for number in bodies.keys.sorted() where !packedNumbers.contains(number) {
                rows[number] = [1] + bigEndianBytes(add(number, Data((bodies[number] ?? "").utf8))) + [0]
            }
            let streamNumber = (bodies.keys.max() ?? 0) + 1, tableNumber = streamNumber + 1
            var places = "", packed = ""
            for (position, number) in packedNumbers.enumerated() {
                places += "\(number) \(packed.utf8.count) "
                packed += (bodies[number] ?? "") + "\n"
                rows[number] = [2] + bigEndianBytes(streamNumber) + [hasWrongPositions ? 0 : UInt8(position)]
            }
            let objectStream = AnnotatedPDF.stream("/Type /ObjStm /N \(packedNumbers.count) /First \(places.utf8.count)", places + packed)
            rows[streamNumber] = [1] + bigEndianBytes(add(streamNumber, Data(objectStream.utf8))) + [0]
            let tableOffset = bytes.count
            rows[tableNumber] = [1] + bigEndianBytes(tableOffset) + [0]
            let table = (0...tableNumber).flatMap { number in rows[number] ?? [0, 0, 0, 0, 0, 0] }
            let entries = "<< /Type /XRef /Size \(tableNumber + 1) /W [1 4 1] /Root 1 0 R /Length \(table.count) >>\nstream\n"
            _ = add(tableNumber, Data(entries.utf8) + Data(table) + Data("\nendstream".utf8))
            bytes.append(Data("startxref\n\(tableOffset)\n%%EOF\n".utf8))
        }
    }
}

public extension XCTestCase {
    /// The PDF opened from a file, as the app opens one: a save on iOS 26 takes the pages from that file.
    func openedPDF(_ data: Data) throws -> PDFDocument {
        let location = try TemporaryVault.make(prefix: "OpenedPDF", for: self).writeFile("opened.pdf", data: data)
        return try XCTUnwrap(PDFDocument(url: location))
    }
}
