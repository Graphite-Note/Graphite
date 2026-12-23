/**
 * File: PDFPictureComparison.swift
 * --------------------------------
 * Layer: Apple
 * Description: Whether the pictures and figures of two versions of a PDF hold the same bytes, decoding only those that the
 *              files' stored bytes leave in doubt.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import CoreGraphics
import Foundation

/// A picture or a figure (an image or form XObject) of a PDF.
struct PDFStoredPicture {
    let stream: CGPDFStreamRef
    /// The hash of its dictionary, without how its bytes are stored; 0 while it is being read.
    var dictionaryHash = 0
    /// The hash of how its stored bytes are to be decompressed.
    var compressionHash = 0
    /// The pictures and figures among its own resources, by their place in the file's list.
    var nestedPictureIndices: [Int] = []

    /// How many bytes the file stores for it, still compressed; nil when the dictionary does not say.
    var storedByteCount: Int? {
        var length: CGPDFInteger = 0
        guard let dictionary = CGPDFStreamGetDictionary(stream), CGPDFDictionaryGetInteger(dictionary, "Length", &length), length >= 0 else { return nil }
        return Int(length)
    }
}

/// Compares the pictures of two files whose pages are otherwise equal.
///
/// Apps that mark a PDF copy its pictures as they are stored, so the stored bytes are compared first. Decoding every picture
/// took seconds for a book of scanned pages. Core Graphics does not say where a picture is stored: when every stream of its
/// stored length holds the same bytes in both files, the picture does too. Any other picture is decoded, up to a limit.
struct PDFPictureComparison {
    /// The most bytes decompressed in all, about five colour scans of a page. A picture still in doubt then counts as equal
    /// when both files store the same contents of its length: only two pictures of one size, stored in exactly as many bytes,
    /// that changed places are missed. Otherwise it counts as changed, as when another app compressed every picture again:
    /// the PDF is then read again whole.
    static let maximumDecompressedByteCount = 128 * 1_048_576

    private struct Pair: Hashable { let oldIndex: Int, newIndex: Int }

    private let oldFile: PDFFileFingerprint
    private let newFile: PDFFileFingerprint
    private lazy var oldStreams = PDFStoredStreams(location: oldFile.location)
    private lazy var newStreams = PDFStoredStreams(location: newFile.location)
    private var storedContentsByLength: [Int: PDFStoredStreams.Contents] = [:]
    private let decompressedByteLimit: Int
    private var decompressedByteCount = 0

    init(oldFile: PDFFileFingerprint, newFile: PDFFileFingerprint, decompressedByteLimit: Int = maximumDecompressedByteCount) {
        self.oldFile = oldFile
        self.newFile = newFile
        self.decompressedByteLimit = decompressedByteLimit
    }

    /// Whether each page draws the same pictures in both files; it stops at the first one that differs.
    mutating func picturesAreEqual() -> Bool {
        var comparedPairs = Set<Pair>()
        for (oldPage, newPage) in zip(oldFile.pages, newFile.pages) {
            guard var pendingPairs = Self.pairs(oldPage.pictureIndices, newPage.pictureIndices) else { return false }
            while let pair = pendingPairs.popLast() {
                guard comparedPairs.insert(pair).inserted else { continue }
                let oldPicture = oldFile.pictures[pair.oldIndex], newPicture = newFile.pictures[pair.newIndex]
                guard oldPicture.dictionaryHash == newPicture.dictionaryHash,
                      let nestedPairs = Self.pairs(oldPicture.nestedPictureIndices, newPicture.nestedPictureIndices),
                      bytesAreEqual(oldPicture, newPicture) else { return false }
                pendingPairs += nestedPairs
            }
        }
        return true
    }

    private static func pairs(_ oldIndices: [Int], _ newIndices: [Int]) -> [Pair]? {
        guard oldIndices.count == newIndices.count else { return nil }
        return zip(oldIndices, newIndices).map { oldIndex, newIndex in Pair(oldIndex: oldIndex, newIndex: newIndex) }
    }

    private mutating func bytesAreEqual(_ oldPicture: PDFStoredPicture, _ newPicture: PDFStoredPicture) -> Bool {
        let storedContents = storedContents(oldPicture, newPicture)
        if storedContents == .one { return true }
        guard decompressedByteCount < decompressedByteLimit else { return storedContents == .sameSeveral }
        return decodedBytesAreEqual(oldPicture, newPicture)
    }

    /// What the files store at the two pictures' length.
    private mutating func storedContents(_ oldPicture: PDFStoredPicture, _ newPicture: PDFStoredPicture) -> PDFStoredStreams.Contents {
        guard let byteCount = oldPicture.storedByteCount, byteCount == newPicture.storedByteCount,
              oldPicture.compressionHash == newPicture.compressionHash else { return .different }
        if let contents = storedContentsByLength[byteCount] { return contents }
        guard let oldStreams, let newStreams else { return .different }
        let contents = oldStreams.contents(ofLength: byteCount, comparedWith: newStreams)
        storedContentsByLength[byteCount] = contents
        return contents
    }

    private mutating func decodedBytesAreEqual(_ oldPicture: PDFStoredPicture, _ newPicture: PDFStoredPicture) -> Bool {
        // A scanned page can be 25 MB decoded: each is let go before the next is read.
        autoreleasepool {
            var oldFormat = CGPDFDataFormat.raw, newFormat = CGPDFDataFormat.raw
            guard let oldBytes = CGPDFStreamCopyData(oldPicture.stream, &oldFormat) as Data?,
                  let newBytes = CGPDFStreamCopyData(newPicture.stream, &newFormat) as Data? else { return false }
            // A JPEG, or a picture stored as it is, comes back undecompressed and costs next to nothing.
            for (bytes, picture) in [(oldBytes, oldPicture), (newBytes, newPicture)] {
                decompressedByteCount += max(bytes.count - (picture.storedByteCount ?? 0), 0)
            }
            return oldFormat == newFormat && oldBytes == newBytes
        }
    }
}

/// Where a PDF file stores the bytes of its streams, by how many they are.
struct PDFStoredStreams {
    private let fileBytes: Data
    private var dataStartsByLength: [Int: [Int]] = [:]

    /// How far before its data a stream's `/Length` is looked for.
    private static let lengthSearchDistance = 1_024
    private static let streamKeyword = Array("stream".utf8), endKeyword = Array("endstream".utf8), lengthKey = Array("/Length".utf8)

    /// Finds the streams in one pass, which steps over the data of each stream that says its length. Nil when the file cannot
    /// be read.
    init?(location: URL) {
        guard let fileBytes = try? Data(contentsOf: location, options: .mappedIfSafe) else { return nil } // The pictures are decoded then.
        self.fileBytes = fileBytes
        dataStartsByLength = fileBytes.withUnsafeBytes { buffer in Self.dataStartsByLength(in: buffer) }
    }

    /// What two files store in their streams of one length.
    enum Contents {
        /// Every such stream holds the same bytes, in both files.
        case one
        /// Several contents, each as often in one file as in the other.
        case sameSeveral
        /// Anything else, or no such stream was found.
        case different
    }

    func contents(ofLength length: Int, comparedWith other: PDFStoredStreams) -> Contents {
        guard let starts = dataStartsByLength[length], let otherStarts = other.dataStartsByLength[length] else { return .different }
        return fileBytes.withUnsafeBytes { buffer in
            other.fileBytes.withUnsafeBytes { otherBuffer in
                guard let base = buffer.baseAddress, let otherBase = otherBuffer.baseAddress else { return .different }
                let contents = starts.map { start in base + start }.sorted { left, right in memcmp(left, right, length) < 0 }
                let otherContents = otherStarts.map { start in otherBase + start }.sorted { left, right in memcmp(left, right, length) < 0 }
                guard let first = contents.first, let last = contents.last, let otherFirst = otherContents.first, let otherLast = otherContents.last,
                      memcmp(first, otherFirst, length) == 0, memcmp(last, otherLast, length) == 0 else { return .different }
                if memcmp(first, last, length) == 0 { return .one }
                let areSame = contents.count == otherContents.count
                    && zip(contents, otherContents).allSatisfy { content, otherContent in memcmp(content, otherContent, length) == 0 }
                return areSame ? .sameSeveral : .different
            }
        }
    }

    private static func dataStartsByLength(in buffer: UnsafeRawBufferPointer) -> [Int: [Int]] {
        var startsByLength: [Int: [Int]] = [:]
        var searchStart = 0
        while let keywordStart = PDFDrawingStreamDecoder.firstOffset(of: streamKeyword, in: buffer, from: searchStart, to: buffer.count) {
            searchStart = keywordStart + streamKeyword.count
            guard !PDFDrawingStreamDecoder.followsEnd(keywordStart, in: buffer),
                  let dataStart = PDFDrawingStreamDecoder.streamDataStart(after: searchStart, in: buffer) else { continue }
            if let length = writtenLength(before: keywordStart, in: buffer), length <= buffer.count - dataStart,
               PDFDrawingStreamDecoder.isEndOfStream(at: dataStart + length, in: buffer) {
                startsByLength[length, default: []].append(dataStart)
                searchStart = dataStart + length
                continue
            }
            // The length is written in another object: the data ends before `endstream`, less a line break that may be the writer's.
            guard var dataEnd = PDFDrawingStreamDecoder.firstOffset(of: endKeyword, in: buffer, from: dataStart, to: buffer.count) else { break }
            searchStart = dataEnd
            startsByLength[dataEnd - dataStart, default: []].append(dataStart)
            for _ in 0..<2 where dataEnd > dataStart && [UInt8(ascii: "\r"), UInt8(ascii: "\n")].contains(buffer[dataEnd - 1]) {
                dataEnd -= 1
                startsByLength[dataEnd - dataStart, default: []].append(dataStart)
            }
        }
        return startsByLength
    }

    /// The number after the last `/Length` before the `stream` keyword; nil when there is none, as for `/Length1`. The first
    /// number of a reference (`/Length 5 0 R`) is no length: no `endstream` is found there.
    private static func writtenLength(before keywordStart: Int, in buffer: UnsafeRawBufferPointer) -> Int? {
        var searchEnd = keywordStart
        while let keyStart = PDFDrawingStreamDecoder.lastOffset(of: lengthKey, in: buffer, before: searchEnd,
                                                                searchDistance: max(lengthSearchDistance - (keywordStart - searchEnd), 0)) {
            var offset = keyStart + lengthKey.count
            let isLengthKey = [UInt8(ascii: " "), UInt8(ascii: "\r"), UInt8(ascii: "\n")].contains(buffer[offset])
            while offset < keywordStart, buffer[offset] <= UInt8(ascii: " ") { offset += 1 }
            var length = 0, digitCount = 0
            while offset < keywordStart, digitCount < 12, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(buffer[offset]) {
                length = length * 10 + Int(buffer[offset] - UInt8(ascii: "0"))
                digitCount += 1
                offset += 1
            }
            if isLengthKey, digitCount > 0 { return length }
            searchEnd = keyStart
        }
        return nil
    }
}
