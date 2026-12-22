/**
 * File: PDFAnnotationObjectLookup.swift
 * -------------------------------------
 * Layer: Apple
 * Description: The rectangle of a PDF annotation found by its object number in the file, for links that name one
 *              (`#page=3&annotation=42R`) as Obsidian and PDF++ write them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteCore

/// Finds an annotation by its object number, which neither PDFKit nor Core Graphics tells.
///
/// The number is looked for in the file's bytes, and in its compressed object streams, where
/// PDF++ writes its highlights. The file's cross-reference is not read, so a number may find
/// an object the file no longer uses: whoever asks checks that the page has an annotation at
/// the rectangle (`PDFLinkedRegion.isAnnotated`).
public enum PDFAnnotationObjectLookup {
    /// The most a file's object streams may expand to together, so a small file cannot
    /// demand an unbounded allocation.
    private static let maximumDecodedByteCount = 64 * 1_048_576
    /// How far before an object stream's type its object's header is looked for.
    private static let headerSearchDistance = 1_024

    /// The annotation's `/Rect`, or nil when the file cannot be read or has no such
    /// annotation. Reads the whole file, so it is called off the main thread.
    public static func rectangle(of annotation: PDFLinkPlace.AnnotationObject, inFileAt location: URL) -> CGRect? {
        guard let fileBytes = try? Data(contentsOf: location, options: .mappedIfSafe) else { return nil } // Unreadable: the link opens its page.
        return rectangle(of: annotation, in: fileBytes)
    }

    static func rectangle(of annotation: PDFLinkPlace.AnnotationObject, in fileBytes: Data) -> CGRect? {
        rectangleWrittenOut(of: annotation, in: fileBytes)
            // Objects in object streams always have generation 0.
            ?? (annotation.generation == 0 ? rectangleInObjectStreams(ofObject: annotation.number, in: fileBytes) : nil)
    }

    /// The last object with the number, as an updated file writes the new version after the old.
    private static func rectangleWrittenOut(of annotation: PDFLinkPlace.AnnotationObject, in fileBytes: Data) -> CGRect? {
        let header = Data("\(annotation.number) \(annotation.generation) obj".utf8)
        for headerRange in ranges(of: header, in: fileBytes).reversed() {
            // "142 0 obj" ends as "42 0 obj" does.
            guard headerRange.lowerBound == 0 || !isDigit(fileBytes[fileBytes.startIndex + headerRange.lowerBound - 1]) else { continue }
            if let rectangle = annotationRectangle(at: headerRange.upperBound, in: fileBytes) { return rectangle }
        }
        return nil
    }

    private static func rectangleInObjectStreams(ofObject number: Int, in fileBytes: Data) -> CGRect? {
        var remainingByteCount = maximumDecodedByteCount
        for typeRange in ranges(of: Data("/ObjStm".utf8), in: fileBytes).reversed() {
            guard let objectStream = decodedObjectStream(aroundTypeAt: typeRange.lowerBound, in: fileBytes,
                                                         maximumDecodedByteCount: remainingByteCount) else { continue }
            remainingByteCount -= objectStream.contents.count
            // A damaged file can name an offset too large to add to the first object's.
            if let offset = offset(ofObject: number, in: objectStream), offset < objectStream.contents.count,
               let rectangle = annotationRectangle(at: objectStream.firstObjectOffset + offset, in: objectStream.contents) { return rectangle }
        }
        return nil
    }

    private struct ObjectStream {
        let contents: Data
        let objectCount: Int
        let firstObjectOffset: Int
    }

    /// The object stream whose dictionary holds the type at `typeOffset`, inflated; nil for
    /// one stored in a way no writer of annotations is known to use.
    private static func decodedObjectStream(aroundTypeAt typeOffset: Int, in fileBytes: Data, maximumDecodedByteCount: Int) -> ObjectStream? {
        let searchStart = max(0, typeOffset - headerSearchDistance)
        let precedingBytes = fileBytes[(fileBytes.startIndex + searchStart)..<(fileBytes.startIndex + typeOffset)]
        guard let header = precedingBytes.range(of: Data(" obj".utf8), options: .backwards) else { return nil }
        let dictionaryOffset = header.upperBound - fileBytes.startIndex
        let stream = fileBytes.withUnsafeBytes { buffer -> (dictionary: PDFSyntaxDictionary, dataStart: Int)? in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = dictionaryOffset
            guard case .dictionary(let dictionary)? = scanner.readValue(), let dataStart = scanner.streamDataStart(before: buffer.count) else { return nil }
            return (dictionary, dataStart)
        }
        guard let stream, case .integer(let objectCount)? = stream.dictionary.entries["N"],
              case .integer(let firstObjectOffset)? = stream.dictionary.entries["First"],
              objectCount > 0, firstObjectOffset > 0, stream.dictionary.entries["DecodeParms"] == nil else { return nil }
        let storedStart = fileBytes.startIndex + stream.dataStart
        guard let storedEnd = fileBytes.range(of: Data("endstream".utf8), in: storedStart..<fileBytes.endIndex)?.lowerBound else { return nil }
        let storedBytes = fileBytes[storedStart..<storedEnd]
        var contents = Data()
        switch stream.dictionary.entries["Filter"] {
        case nil:
            guard storedBytes.count <= maximumDecodedByteCount else { return nil }
            contents = Data(storedBytes)
        case .name("FlateDecode")?, .array([.name("FlateDecode")])?:
            guard PDFDrawingStreamDecoder.inflate(storedBytes, maximumDecodedBytes: maximumDecodedByteCount, into: &contents,
                                                  append: { decodedBytes, chunk in decodedBytes.append(chunk) }) != nil else { return nil }
        case .some:
            return nil
        }
        return firstObjectOffset < contents.count ? ObjectStream(contents: contents, objectCount: objectCount, firstObjectOffset: firstObjectOffset) : nil
    }

    /// Where an object is after the stream's first one: the stream begins with a number and
    /// an offset for each.
    private static func offset(ofObject number: Int, in objectStream: ObjectStream) -> Int? {
        objectStream.contents.withUnsafeBytes { buffer in
            var scanner = PDFSyntaxScanner(bytes: buffer)
            for _ in 0..<objectStream.objectCount {
                guard scanner.position < objectStream.firstObjectOffset, let objectNumber = scanner.readUnsignedInteger(),
                      let offset = scanner.readUnsignedInteger() else { return nil }
                if objectNumber == number { return offset }
            }
            return nil
        }
    }

    /// The `/Rect` of the annotation dictionary at an offset; nil for another kind of object.
    private static func annotationRectangle(at offset: Int, in bytes: Data) -> CGRect? {
        bytes.withUnsafeBytes { buffer in
            guard offset < buffer.count else { return nil }
            var scanner = PDFSyntaxScanner(bytes: buffer)
            scanner.position = offset
            guard case .dictionary(let dictionary)? = scanner.readValue(), case .name? = dictionary.entries["Subtype"],
                  let rectangleRange = dictionary.sourceRanges["Rect"] else { return nil }
            let rectangleText = String(decoding: UnsafeRawBufferPointer(rebasing: buffer[rectangleRange]), as: UTF8.self)
            let coordinates = rectangleText.split { character in character.isWhitespace || character == "[" || character == "]" }.map { part in Double(part) }
            guard coordinates.count == 4, let left = coordinates[0], let bottom = coordinates[1], let right = coordinates[2], let top = coordinates[3],
                  [left, bottom, right, top].allSatisfy(\.isFinite) else { return nil }
            return CGRect(x: min(left, right), y: min(bottom, top), width: abs(right - left), height: abs(top - bottom))
        }
    }

    private static func isDigit(_ byte: UInt8) -> Bool { byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") }

    /// Every place `text` occurs, as offsets from the first byte.
    private static func ranges(of text: Data, in bytes: Data) -> [Range<Int>] {
        var found: [Range<Int>] = []
        var searchStart = bytes.startIndex
        while let range = bytes.range(of: text, in: searchStart..<bytes.endIndex) {
            found.append((range.lowerBound - bytes.startIndex)..<(range.upperBound - bytes.startIndex))
            searchStart = range.upperBound
        }
        return found
    }
}
