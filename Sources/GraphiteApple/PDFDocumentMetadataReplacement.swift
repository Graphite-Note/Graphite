/**
 * File: PDFDocumentMetadataReplacement.swift
 * ------------------------------------------
 * Layer: Apple
 * Description: Writes a PDF again with other document metadata and every other object as it is, byte for byte.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import Foundation
import zlib

/// Replaces the XMP metadata of a PDF drawing without drawing its page again: what a drawing shows stays the bytes it was,
/// whatever version of Graphite or of the system wrote them (`PDFDrawingFile.replacingPayload(in:with:)`).
///
/// Only a file in the one form Core Graphics writes is rewritten, as for `PDFObjectCompaction`, whose reading of the
/// cross-reference table and whose writing this shares.
enum PDFDocumentMetadataReplacement {
    /// The PDF with `metadata` as its document metadata; nil when the file has none or is in another form.
    static func replacingMetadata(of pdfData: Data, with metadata: Data) -> Data? {
        guard let compressedMetadata = zlibStream(of: metadata) else { return nil }
        let plan = pdfData.withUnsafeBytes { buffer in
            CompactionPlanner(bytes: buffer, pageOrigins: nil, carriedEntries: nil).planReplacingDocumentMetadata(with: compressedMetadata)
        }
        guard let plan else { return nil }
        var sink = DataSink()
        // A data sink cannot fail.
        try? plan.write(from: pdfData, into: &sink)
        return sink.data
    }

    /// The bytes as a FlateDecode stream holds them (RFC 1950).
    static func zlibStream(of bytes: Data) -> Data? {
        var compressedByteCount = compressBound(uLong(bytes.count))
        var compressed = Data(count: Int(compressedByteCount))
        let status = compressed.withUnsafeMutableBytes { output in
            bytes.withUnsafeBytes { input in
                compress(output.bindMemory(to: Bytef.self).baseAddress, &compressedByteCount,
                         input.bindMemory(to: Bytef.self).baseAddress, uLong(bytes.count))
            }
        }
        guard status == Z_OK else { return nil }
        return compressed.prefix(Int(compressedByteCount))
    }
}

extension CompactionPlanner {
    /// Every object of the file as it is, but the metadata stream the catalog names, which holds `compressedMetadata`.
    func planReplacingDocumentMetadata(with compressedMetadata: Data) -> CompactionPlan? {
        guard let structure = singleSectionStructure(), let metadataNumber = documentMetadataNumber(in: structure),
              let metadataEntry = structure.entries[metadataNumber] else { return nil }
        var object = Data("\(metadataNumber) \(metadataEntry.generation) obj\n<< /Type /Metadata /Subtype /XML /Length \(compressedMetadata.count) /Filter /FlateDecode >>\nstream\n".utf8)
        object.append(compressedMetadata)
        object.append(Data("\nendstream\nendobj\n".utf8))
        let metadataObject = object
        let inUseNumbers = structure.entries.filter { _, entry in entry.inUse }
            .sorted { first, second in first.value.offset < second.value.offset }.map(\.key)
        var keptObjects: [CompactionPlan.KeptObject] = []
        for (position, number) in inUseNumbers.enumerated() {
            guard let entry = structure.entries[number] else { return nil }
            let nextNumber = position + 1 < inUseNumbers.count ? inUseNumbers[position + 1] : nil
            let end = nextNumber.flatMap { nextNumber in structure.entries[nextNumber]?.offset } ?? structure.crossReferenceOffset
            guard entry.offset < end else { return nil }
            keptObjects.append(CompactionPlan.KeptObject(number: number, generation: entry.generation, sourceRange: entry.offset..<end,
                                                         replacement: number == metadataNumber ? { metadataObject } : nil))
        }
        guard let firstObject = keptObjects.first else { return nil }
        let freeGenerations = structure.entries.filter { _, entry in !entry.inUse }.mapValues(\.generation)
        return CompactionPlan(headerRange: 0..<firstObject.sourceRange.lowerBound, keptObjects: keptObjects, crossReferenceSize: structure.crossReferenceSize,
                              freeGenerations: freeGenerations, trailerDictionaryRange: structure.trailerRange, trailerSizeRange: structure.trailerSizeRange,
                              report: .init(removedObjectCount: 0, removedByteCount: 0, picturesStoredAsJPEG: 0, pictureMarkupCopiesRemoved: 0,
                                            textBoxRichTextsNamed: 0, streamLengthsRepaired: 0, inkMarkupCopiesRemoved: 0, colorProfileCopiesShared: 0))
    }

    /// The number of the stream the catalog names as the document's metadata.
    private func documentMetadataNumber(in structure: SingleSectionStructure) -> Int? {
        guard case .reference(let catalogNumber)? = structure.trailer.entries["Root"], let catalogEntry = structure.entries[catalogNumber], catalogEntry.inUse else {
            return nil
        }
        var scanner = PDFSyntaxScanner(bytes: bytes)
        scanner.position = catalogEntry.offset
        guard scanner.readUnsignedInteger() == catalogNumber, scanner.readUnsignedInteger() == catalogEntry.generation, scanner.readKeyword() == "obj",
              case .dictionary(let catalog)? = scanner.readValue(), case .reference(let metadataNumber)? = catalog.entries["Metadata"],
              let metadataEntry = structure.entries[metadataNumber], metadataEntry.inUse else { return nil }
        // The entry must point at the stream itself.
        scanner.position = metadataEntry.offset
        guard scanner.readUnsignedInteger() == metadataNumber, scanner.readUnsignedInteger() == metadataEntry.generation,
              scanner.readKeyword() == "obj" else { return nil }
        return metadataNumber
    }
}
