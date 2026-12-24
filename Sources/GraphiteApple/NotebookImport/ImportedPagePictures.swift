/**
 * File: ImportedPagePictures.swift
 * --------------------------------
 * Layer: Apple
 * Description: Prepares an imported page's pictures and puts them on its PDF page, under the ink or over it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
import Foundation
import CoreGraphics
import PDFKit
import GraphiteCore
import NotebookImport

/// Puts one page's imported pictures on its PDF page as Graphite's own pictures (`PDFPicture`, invariant M-14), one at a
/// time in the plan's order (`ImportedPageObjects`). Each picture's file is read, prepared (`ImportedPictureImage`) and
/// placed in turn, and its bitmaps are released before the next one.
///
/// A picture whose file the notebook cannot give is left out and counted in the page's report, as the planner counts
/// one the notebook does not list, and so is a file that is not an image ImageIO decodes, as a damaged one; a picture
/// the plan places badly is a typed error.
struct ImportedPagePictures {
    /// The pictures of a page left out as it was written.
    struct LeftOut: Equatable {
        var missingFileCount = 0
        var notDecodableCount = 0

        mutating func add(_ other: LeftOut) {
            missingFileCount += other.missingFileCount
            notDecodableCount += other.notDecodableCount
        }
    }

    enum Placement {
        case placed, fileMissing, notDecodable
    }

    let document: PDFDocument
    let pageIndex: Int
    let coordinates: PageCoordinates
    let sourceFiles: any ImportSourceFiles

    /// The page's report with the pictures left out here: missing files added to the planner's count of them, and
    /// pictures that could not be decoded.
    static func report(_ entries: [ImportReportEntry], adding leftOut: LeftOut) -> [ImportReportEntry] {
        var merged = entries
        if leftOut.missingFileCount > 0 {
            if let entryIndex = merged.firstIndex(where: { entry in if case .pictureFilesMissing = entry { true } else { false } }),
               case .pictureFilesMissing(let plannedCount) = merged[entryIndex] {
                merged[entryIndex] = .pictureFilesMissing(count: plannedCount + leftOut.missingFileCount)
            } else {
                merged.append(.pictureFilesMissing(count: leftOut.missingFileCount))
            }
        }
        if leftOut.notDecodableCount > 0 { merged.append(.picturesNotDecodable(count: leftOut.notDecodableCount)) }
        return merged
    }

    func place(_ picture: ImportedPicture, _ side: ImportedPageObjects.Side) throws -> Placement {
        let frame = picture.frame
        guard [frame.minX, frame.minY, frame.width, frame.height, picture.rotationRadiansClockwise].allSatisfy(\.isFinite),
              frame.width > 0, frame.height > 0 else {
            throw NotebookImportWriterError.pictureGeometryUnusable(picture.file, frame: frame, rotationRadiansClockwise: picture.rotationRadiansClockwise,
                                                                    pageIndex: pageIndex)
        }
        let fileContents: Data
        do {
            fileContents = try sourceFiles.contents(of: picture.file)
        } catch {
            // The reader's error says only that the file is not there to read; the picture is reported as missing.
            return .fileMissing
        }
        guard let imageData = try preparedImageData(fileContents, for: picture) else { return .notDecodable }
        let pdfPicture = PDFPicture(imageData: imageData, bounds: pageBounds(of: frame), quarterTurns: 0,
                                    rotationRadians: picture.rotationRadiansClockwise)
        switch side {
        case .underInk:
            try PDFPageManager.apply(.addPicture(page: pageIndex, picture: pdfPicture), to: document, drawsInkOutlines: true)
        case .overInk:
            // `PDFEdit.addPicture` puts a picture under the page's ink, by taking every stroke off the page and back on.
            document.page(at: pageIndex)?.addAnnotation(try pdfPicture.makeAnnotation(isForWrittenDocument: true, authorName: PDFAnnotationAuthor().name))
        }
        return .placed
    }

    /// Nil when the file is not an image ImageIO decodes.
    private func preparedImageData(_ fileBytes: Data, for picture: ImportedPicture) throws -> Data? {
        do throws(ImportedPictureImage.Failure) {
            return try ImportedPictureImage.imageData(fromFile: fileBytes, for: picture)
        } catch .notDecodable {
            return nil
        } catch .cropUnusable {
            throw NotebookImportWriterError.pictureCropUnusable(picture.file, cropRectangleInPixels: picture.cropRectangleInPixels ?? .null,
                                                                pageIndex: pageIndex)
        }
    }

    /// The upright frame in PDF page space: the same center, mapped from the plan's top-left page points, and the
    /// same size scaled with the page. Turning about the center is the same clockwise turn in both spaces.
    private func pageBounds(of frame: CGRect) -> CGRect {
        let center = coordinates.pdfPoint(fromOverlay: CGPoint(x: frame.midX, y: frame.midY))
        let width = frame.width * coordinates.cropBox.width / coordinates.overlaySize.width
        let height = frame.height * coordinates.cropBox.height / coordinates.overlaySize.height
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }
}
