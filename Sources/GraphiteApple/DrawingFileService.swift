/**
 * File: DrawingFileService.swift
 * ------------------------------
 * Layer: Apple
 * Description: Saves Pencil drawings as PNG, PDF or SVG files with their editing record, reads them back for editing,
 *              and decodes images, drawings and SVG files for display (ImageFileService).
 *
 * Authors: Bahey Shalash
 * Version: 0.10
 * Date: 29/12/2026
 */
import Foundation
import ImageIO
import CoreGraphics
import GraphiteCore
#if canImport(UIKit)
import UIKit
import PencilKit
#endif

/// What the drawing editor produces: PencilKit strokes on a canvas of a fixed width, on
/// paper that may have a pattern, over a picture when the drawing was made on an image,
/// and over any pictures placed on the drawing.
public struct DrawingContent: Sendable {
    public let strokeData: Data
    /// The strokes of `strokeData` drawn with monoline ink, which PencilKit's archive gives back as pen ink.
    public let monolineStrokeIndexes: IndexSet
    public let canvasWidth: Double
    public let background: DrawingBackground
    public let backgroundImage: DrawingBackgroundImage?
    /// Pictures placed on the drawing, the lowest first; the ink is over all of them.
    public let pictures: [DrawingBackgroundImage]
    public let paper: DrawingPaper
    /// The recordings the strokes may have been written during; the file names those some stroke was written during.
    public let inkRecordings: [InkRecording]
    public init(strokeData: Data, canvasWidth: Double, background: DrawingBackground, backgroundImage: DrawingBackgroundImage? = nil,
                pictures: [DrawingBackgroundImage] = [], paper: DrawingPaper = .plain, monolineStrokeIndexes: IndexSet = [],
                inkRecordings: [InkRecording] = []) {
        self.strokeData = strokeData
        self.monolineStrokeIndexes = monolineStrokeIndexes
        self.canvasWidth = canvasWidth
        self.background = background
        self.backgroundImage = backgroundImage
        self.pictures = pictures
        self.paper = paper
        self.inkRecordings = inkRecordings
    }
}

/// A drawing file whose embedded stroke data is current and can be edited again.
public struct EditableDrawing: Sendable {
    public let format: DrawingFormat
    public let payload: DrawingPayload
    public let revision: FileRevision
}

public enum DrawingMetadataReader {
    /// Base64 text of the largest payload `DrawingPayload.encoded()` produces. Metadata
    /// text longer than this is refused before it is decoded.
    static let maximumBase64PayloadBytes = (DrawingLimits.maximumPayloadBytes + 2) / 3 * 4

    /// Reads editing metadata from any supported drawing format, by file extension.
    public static func readMetadata(_ fileData: Data, format: DrawingFormat) throws -> DrawingMetadataReading {
        switch format {
        case .png:
            let decodedImage = try GraphitePNG.decode(fileData)
            return DrawingMetadataReading(payload: decodedImage.drawing, metadataWasDiscarded: decodedImage.metadataWasDiscarded)
        case .svg: return SVGDrawingFile.readMetadata(fileData)
        case .pdf: return PDFDrawingFile.readMetadata(fileData)
        }
    }

    /// Whether the file is a Graphite drawing whose strokes can still be edited. Reads the
    /// file synchronously; call it off the main actor.
    ///
    /// Embeds call this for every image they show, so it avoids reading what cannot
    /// matter: a PNG without a `grPK` chunk is answered from its chunk headers, a PDF is
    /// opened lazily, and no revision digest is computed because nothing is written.
    public static func hasEditableStrokes(at location: URL) -> Bool {
        readMetadata(at: location)?.payload != nil
    }

    /// The editing metadata of a drawing file, read as cheaply as `hasEditableStrokes(at:)`
    /// reads it. Nil when the file is not a drawing format or cannot be read. Reads the
    /// file synchronously; call it off the main actor.
    public static func readMetadata(at location: URL) -> DrawingMetadataReading? {
        guard let format = DrawingFormat(fileExtension: location.pathExtension) else { return nil }
        var reading: DrawingMetadataReading?
        var coordinationError: NSError?
        AtomicFileWriter().makeCoordinator().coordinate(readingItemAt: location, options: [], error: &coordinationError) { readableLocation in
            reading = readMetadata(atCoordinatedLocation: readableLocation, format: format)
        }
        return coordinationError == nil ? reading : nil
    }

    /// The same, without asking for coordinated access: for a caller that is inside one, or that may not ask for it because
    /// a file provider answers by downloading the file (`DrawingEditingDataCheck`).
    static func readMetadata(atCoordinatedLocation location: URL, format: DrawingFormat) -> DrawingMetadataReading? {
        guard let fileSize = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              fileSize <= maximumFileBytes(for: format) else { return nil }
        switch format {
        case .pdf:
            return PDFDrawingFile.readMetadata(at: location)
        case .png:
            guard pngHasDrawingChunk(at: location) else { return DrawingMetadataReading(payload: nil, metadataWasDiscarded: false) }
            fallthrough
        case .svg:
            guard let fileData = try? Data(contentsOf: location) else { return nil }
            return try? readMetadata(fileData, format: format)
        }
    }

    /// Walks the PNG chunk headers, seeking past chunk data, and reports whether a `grPK`
    /// chunk comes before `IEND`. False only where `GraphitePNG.decode` would also find no
    /// editing data, so it can short-circuit the full read.
    static func pngHasDrawingChunk(at location: URL) -> Bool {
        let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])
        let chunkHeaderLength = 8, chunkLengthAndChecksumLength: UInt64 = 12, maximumChunkCount = 100_000
        guard let fileHandle = try? FileHandle(forReadingFrom: location) else { return false }
        defer { try? fileHandle.close() }
        guard let fileSignature = try? fileHandle.read(upToCount: signature.count), fileSignature == signature else { return false }
        var chunkOffset = UInt64(signature.count)
        for _ in 0..<maximumChunkCount {
            guard let header = try? fileHandle.read(upToCount: chunkHeaderLength), header.count == chunkHeaderLength else { return false }
            let dataLength = header.prefix(4).reduce(UInt64(0)) { total, byte in total << 8 | UInt64(byte) }
            switch String(decoding: header.suffix(4), as: UTF8.self) {
            case "grPK": return true
            case "IEND": return false
            default: break
            }
            chunkOffset += chunkLengthAndChecksumLength + dataLength
            guard (try? fileHandle.seek(toOffset: chunkOffset)) != nil else { return false }
        }
        return false
    }

    /// The check a save runs before it returns a file: the editing record read back from
    /// the encoded bytes holds the same strokes, pictures, paper and recordings as the payload it was
    /// written from. A file that fails it is never returned, so a broken encoder cannot
    /// write a drawing whose strokes are lost (invariant M-18).
    static func verifyEditingData(in fileData: Data, format: DrawingFormat, payload: DrawingPayload) throws {
        let reading = try readMetadata(fileData, format: format).payload
        guard reading?.strokes == payload.strokes, reading?.monolineStrokeIndexes == payload.monolineStrokeIndexes,
              reading?.backgroundImage == payload.backgroundImage,
              reading?.pictures == payload.pictures, reading?.paper == payload.paper, reading?.inkRecordings == payload.inkRecordings else {
            throw GraphiteError.invalidFile("The drawing's editing data could not be verified. Nothing was saved.")
        }
    }

    public static func maximumFileBytes(for format: DrawingFormat) -> Int {
        switch format {
        case .png: GraphitePNG.maximumFileBytes
        case .svg: SVGDrawingFile.maximumFileBytes
        case .pdf: PDFDrawingFile.maximumFileBytes
        }
    }
}

#if canImport(UIKit)
public actor DrawingFileService {
    private let writer: AtomicFileWriter
    public init(writer: AtomicFileWriter = AtomicFileWriter()) { self.writer = writer }

    /// Encodes a complete, ordinary file with optional re-editing metadata.
    public func fileData(for content: DrawingContent, format: DrawingFormat) throws -> Data {
        guard content.canvasWidth.isFinite, content.canvasWidth > 0, content.canvasWidth <= DrawingLimits.maximumCanvasWidth,
              content.strokeData.count <= DrawingLimits.maximumStrokeBytes else {
            throw GraphiteError.oversized("This drawing exceeds the supported canvas size. Your strokes are still open.")
        }
        let originalDrawing = try PencilDrawingArchive.drawing(fromStrokeData: content.strokeData, monolineStrokeIndexes: content.monolineStrokeIndexes)
        let inkBounds = originalDrawing.strokes.isEmpty ? nil : originalDrawing.bounds
        let allPictures = [content.backgroundImage].compactMap { picture in picture } + content.pictures
        guard allPictures.allSatisfy(\.hasValidGeometry), content.pictures.count <= DrawingLimits.maximumPictureCount,
              allPictures.reduce(0, { total, picture in total + picture.imageData.count }) <= DrawingLimits.maximumBackgroundImageBytes else {
            throw GraphiteError.oversized("The images on this drawing are too large to save with it. Your strokes are still open.")
        }
        let contentBounds = DrawingCanvasGeometry.contentBounds(inkBounds: inkBounds, pictureFrames: content.pictures.map(\.boundingFrame))
        let unalignedBounds = content.backgroundImage.map { backgroundImage in
            DrawingCanvasGeometry.exportBounds(inkBounds: contentBounds, backgroundImageFrame: backgroundImage.frame)
        } ?? DrawingCanvasGeometry.exportBounds(inkBounds: contentBounds, canvasWidth: content.canvasWidth)
        let exportBounds = DrawingCanvasGeometry.startingOnPaperLines(unalignedBounds, of: content.paper.pattern, spacing: content.paper.spacing)
        guard exportBounds.width <= DrawingLimits.maximumCanvasWidth, exportBounds.height <= DrawingLimits.maximumCanvasHeight else {
            throw GraphiteError.oversized("This drawing is taller than Graphite can save as one file. Your strokes are still open.")
        }
        // Store strokes and pictures relative to the saved region so re-editing shows what was saved.
        let drawing = originalDrawing.transformed(using: CGAffineTransform(translationX: -exportBounds.minX, y: -exportBounds.minY))
        let backgroundImage = content.backgroundImage?.offsetBy(dx: -exportBounds.minX, dy: -exportBounds.minY)
        let pictures = content.pictures.map { picture in picture.offsetBy(dx: -exportBounds.minX, dy: -exportBounds.minY) }
        let payload = DrawingPayload(width: exportBounds.width, height: exportBounds.height, background: content.background,
                                     strokes: drawing.dataRepresentation(), backgroundImage: backgroundImage, pictures: pictures, paper: content.paper,
                                     monolineStrokeIndexes: PencilDrawingArchive.monolineStrokeIndexes(of: drawing),
                                     inkRecordings: PencilDrawingArchive.recordings(among: content.inkRecordings, of: drawing))
        let visiblePaper = content.paper.isVisibleInSavedDrawing ? content.paper : DrawingPaper.plain
        switch format {
        case .png:
            let encodedImage = try pngImage(for: drawing, size: exportBounds.size, background: content.background, backgroundImage: backgroundImage,
                                            pictures: pictures, paper: visiblePaper)
            let fileData = try GraphitePNG.encode(imageData: encodedImage.pngData, drawing: payload)
            // An ordinary decoder must see the same picture, not merely accept the file:
            // an extended-range bitmap taller than 32,768 pixels once encoded as solid black.
            guard BandedPNGEncoder.decodedContentMatches(fileData, reference: encodedImage.reference) else {
                throw GraphiteError.invalidFile("The drawing failed ordinary PNG decoder verification. Nothing was saved.")
            }
            try DrawingMetadataReader.verifyEditingData(in: fileData, format: format, payload: payload)
            return fileData
        case .svg:
            let fileData = try SVGDrawingFile.encode(Self.vectorDrawing(from: drawing, size: exportBounds.size, background: content.background, paper: visiblePaper,
                                                                        backgroundImage: backgroundImage, pictures: pictures), payload: payload)
            try DrawingMetadataReader.verifyEditingData(in: fileData, format: format, payload: payload)
            return fileData
        case .pdf:
            // `encode` reads the finished file back and checks its strokes, pictures and digest.
            return try PDFDrawingFile.encode(Self.vectorDrawing(from: drawing, size: exportBounds.size, background: content.background, paper: visiblePaper,
                                                                backgroundImage: backgroundImage, pictures: pictures), payload: payload)
        }
    }

    /// The drawing as outlines, composed as `pngImage` composes a PNG: white under a picture
    /// drawn on, the paper pattern when the saved drawing shows it, the picture drawn on and
    /// the pictures placed on the drawing, then the ink.
    private static func vectorDrawing(from drawing: PKDrawing, size: CGSize, background: DrawingBackground, paper: DrawingPaper,
                                      backgroundImage: DrawingBackgroundImage?, pictures: [DrawingBackgroundImage]) -> VectorDrawing {
        let visibleBackground = backgroundImage == nil ? background : .white
        let inkDrawing = PencilVectorConverter.vectorDrawing(from: drawing, size: size, background: visibleBackground)
        let paperShapes = DrawingPaperRenderer.shapes(for: paper, in: CGRect(origin: .zero, size: size))
        return VectorDrawing(size: size, background: visibleBackground, shapesUnderPictures: paperShapes,
                             pictures: [backgroundImage].compactMap { picture in picture } + pictures, shapes: inkDrawing.shapes)
    }

    /// A draft of unsaved work, kept outside the vault while the app is in the background:
    /// an SVG drawing whose metadata holds the strokes, the paper and the pictures, so the
    /// draft reopens exactly. Its visible content shows only the ink.
    public func draftFileData(for content: DrawingContent) throws -> Data {
        let drawing = try PencilDrawingArchive.drawing(fromStrokeData: content.strokeData, monolineStrokeIndexes: content.monolineStrokeIndexes)
        let allPictures = [content.backgroundImage].compactMap { picture in picture } + content.pictures
        let height = max(allPictures.map(\.boundingFrame.maxY).max() ?? 0, drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY, DrawingLimits.minimumExportHeight)
        let width = max(content.canvasWidth, allPictures.map(\.boundingFrame.maxX).max() ?? 0)
        let payload = DrawingPayload(width: width, height: height, background: content.background, strokes: drawing.dataRepresentation(),
                                     backgroundImage: content.backgroundImage, pictures: content.pictures, paper: content.paper,
                                     monolineStrokeIndexes: PencilDrawingArchive.monolineStrokeIndexes(of: drawing),
                                     inkRecordings: PencilDrawingArchive.recordings(among: content.inkRecordings, of: drawing))
        let fileData = try SVGDrawingFile.encode(PencilVectorConverter.vectorDrawing(from: drawing, size: CGSize(width: width, height: height),
                                                                                    background: content.background), payload: payload)
        try DrawingMetadataReader.verifyEditingData(in: fileData, format: .svg, payload: payload)
        return fileData
    }

    public func save(_ content: DrawingContent, format: DrawingFormat, to destination: URL, expecting: WriteExpectation) throws -> FileRevision {
        let encodedFile = try fileData(for: content, format: format)
        return try writer.write(encodedFile, to: destination, expecting: expecting)
    }

    /// Opens a drawing for editing, or explains why its strokes cannot be edited.
    public func openForEditing(_ location: URL) throws -> EditableDrawing {
        guard let format = DrawingFormat(fileExtension: location.pathExtension) else {
            throw GraphiteError.unavailable("Graphite drawings are PNG, PDF, or SVG files.")
        }
        let snapshot = try writer.read(location, maximumBytes: DrawingMetadataReader.maximumFileBytes(for: format))
        let reading = try DrawingMetadataReader.readMetadata(snapshot.data, format: format)
        guard let payload = reading.payload else {
            throw GraphiteError.unavailable(reading.metadataWasDiscarded
                ? "This drawing was changed by another app, so its Pencil strokes can no longer be edited. The file itself is intact."
                : "This file has no editable Pencil strokes. It is an ordinary \(format.rawValue.uppercased()) file.")
        }
        return EditableDrawing(format: format, payload: payload, revision: snapshot.revision)
    }

    /// Renders one horizontal band at a time and streams it into the PNG encoder, so peak
    /// memory is about one band rather than the whole bitmap (up to 192 MB at 48 MP).
    private func pngImage(for drawing: PKDrawing, size: CGSize, background: DrawingBackground, backgroundImage: DrawingBackgroundImage? = nil,
                          pictures: [DrawingBackgroundImage] = [], paper: DrawingPaper = .plain) throws -> BandedPNGEncoder.EncodedImage {
        let decodedPictures = try ([backgroundImage].compactMap { picture in picture } + pictures).map { picture in
            UnderInk.Picture(image: try Self.decodedPicture(picture.imageData), placement: picture)
        }
        // A picture drawn on fills its region with its own pixels; around it the paper is white.
        let paperColor = DrawingPaperRenderer.paperColor(of: backgroundImage == nil ? background : .white)
        let isOpaque = paperColor != nil
        let underInk = UnderInk(paperColor: paperColor, paper: paper, pictures: decodedPictures)
        guard let scale = DrawingCanvasGeometry.pngScale(for: size),
              let raster = BandedPNGEncoder.Raster(size: size, preferredScale: scale, isOpaque: isOpaque) else {
            throw GraphiteError.oversized("This drawing is too large for a sharp PNG. Save it as PDF or SVG instead. Your strokes are still open.")
        }
        let lightAppearance = UITraitCollection(userInterfaceStyle: .light)
        return try BandedPNGEncoder.encode(raster) { bandIndex in
            var bandImage: CGImage?
            autoreleasepool {
                lightAppearance.performAsCurrent {
                    let bandRectangle = raster.bandRectangle(at: bandIndex)
                    let inkImage = drawing.image(from: bandRectangle, scale: raster.scale).cgImage
                    if let inkImage, underInk.drawsAnything {
                        bandImage = Self.composite(inkImage, over: underInk, bandRectangle: bandRectangle)
                    } else {
                        bandImage = inkImage
                    }
                }
            }
            guard let bandImage else { throw GraphiteError.invalidFile("Cannot encode the drawing image. Your strokes are still open.") }
            return bandImage
        }
    }

    /// What a PNG drawing shows under its ink, besides the background PencilKit draws.
    private struct UnderInk {
        struct Picture {
            let image: CGImage
            /// Where the picture is and how it is turned; its bytes are `image`.
            let placement: DrawingBackgroundImage
        }
        /// Nil for a drawing without paper.
        let paperColor: VectorInkColor?
        let paper: DrawingPaper
        let pictures: [Picture]
        /// The encoder puts an opaque drawing on white by itself.
        var drawsAnything: Bool {
            paper.pattern != .plain || !pictures.isEmpty || (paperColor != nil && paperColor != DrawingPaperRenderer.paperColor(of: .white))
        }
    }

    private static func decodedPicture(_ imageData: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw GraphiteError.invalidFile("A picture on this drawing could not be read. Your strokes are still open.")
        }
        return image
    }

    /// One band of the paper and the pictures with the ink over them, at the ink band's pixel size.
    private static func composite(_ inkImage: CGImage, over underInk: UnderInk, bandRectangle: CGRect) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: inkImage.width, height: inkImage.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pixelBounds = CGRect(x: 0, y: 0, width: inkImage.width, height: inkImage.height)
        if let paperColor = underInk.paperColor {
            context.setFillColor(CGColor(srgbRed: paperColor.red, green: paperColor.green, blue: paperColor.blue, alpha: 1))
            context.fill(pixelBounds)
        }
        let pixelsPerPoint = Double(inkImage.width) / bandRectangle.width
        context.saveGState()
        // The drawing's coordinates: its top-left corner is the origin and rows count down,
        // while Core Graphics counts them up from the bottom of the band.
        context.translateBy(x: 0, y: Double(inkImage.height))
        context.scaleBy(x: pixelsPerPoint, y: -pixelsPerPoint)
        context.translateBy(x: -bandRectangle.minX, y: -bandRectangle.minY)
        DrawingPaperRenderer.draw(underInk.paper, in: bandRectangle, context: context)
        context.interpolationQuality = .high
        for picture in underInk.pictures where picture.placement.boundingFrame.intersects(bandRectangle) {
            VectorDrawingRenderer.drawPicture(picture.image, placedAs: picture.placement, in: context)
        }
        context.restoreGState()
        context.draw(inkImage, in: pixelBounds)
        return context.makeImage()
    }
}
#endif

public actor ImageFileService {
    private let cloudFileArrival: CloudFileArrival
    private let cloudPictureThumbnail: CloudPictureThumbnail

    public init() { self.init(cloudFileArrival: .live) }

    /// - Parameters:
    ///   - cloudFileArrival: How a file only in the cloud is waited for, which a test stands in for.
    ///   - cloudPictureThumbnail: How such a file's thumbnail is found, which a test stands in for.
    init(cloudFileArrival: CloudFileArrival, cloudPictureThumbnail: CloudPictureThumbnail = .live) {
        self.cloudFileArrival = cloudFileArrival
        self.cloudPictureThumbnail = cloudPictureThumbnail
    }

    /// Downsampled display pixels as PNG data, rather than a potentially enormous source
    /// image. PDF and SVG drawings created by Graphite are rendered from their vector content.
    public func thumbnailData(at location: URL, maximumDimension: Int = 1800) async throws -> Data {
        let limit = PreviewPixelLimit(maximumPixelDimension: maximumDimension)
        return try await withPreviewImage(at: location, limit: limit) { image in try ImageEncoding.pngData(from: image) }
    }

    /// The same pixels as `thumbnailData`, already decoded for display. Views should
    /// prefer this: encoding a preview to PNG and decoding it again took most of the
    /// time of showing a photo.
    public func displayImage(at location: URL, maximumPixelDimension: Int) async throws -> CGImage {
        try await displayImage(at: location, limit: PreviewPixelLimit(maximumPixelDimension: maximumPixelDimension))
    }

    /// `displayImage` for a picture shown small, such as a card's cover: a photo only in the cloud is shown from the
    /// thumbnail its provider keeps, and is downloaded only where there is none.
    public func thumbnailImage(at location: URL, maximumPixelDimension: Int) async throws -> CGImage {
        if let thumbnail = await cloudPictureThumbnail.image(at: location, maximumPixelDimension: maximumPixelDimension) { return thumbnail }
        return try await displayImage(at: location, maximumPixelDimension: maximumPixelDimension)
    }

    /// `displayImage` for a picture among many being looked through: a photo only in the cloud is shown from its provider's
    /// thumbnail, however small. Nil where there is none: nothing is downloaded for a picture that is only passed by.
    public func imageWithoutDownload(at location: URL, limit: PreviewPixelLimit, maximumCloudPixelDimension: Int) async throws -> CGImage? {
        guard cloudFileArrival.isOnlyInTheCloud(location) else { return try await displayImage(at: location, limit: limit) }
        return await cloudPictureThumbnail.anyImage(at: location, maximumPixelDimension: maximumCloudPixelDimension)
    }

    /// Decoded pixels no larger than the place the image is shown needs: an embed shown at
    /// the width of a note's column is decoded at that width, not at the longest side the
    /// limit allows.
    public func displayImage(at location: URL, limit: PreviewPixelLimit) async throws -> CGImage {
        try await withPreviewImage(at: location, limit: limit) { image in image }
    }

    /// How wide, in points, an SVG or the first page of a PDF says it is: both are drawn at any number of pixels, so their
    /// pictures do not tell. Nil for any other file, and for an SVG that states no width.
    public func statedWidth(ofVectorPictureAt location: URL) async -> CGFloat? {
        let fileExtension = location.pathExtension.lowercased()
        guard ["svg", "pdf"].contains(fileExtension) else { return nil }
        do { try await cloudFileArrival.wait(for: location) } catch { return nil } // Not here: its picture says so.
        switch fileExtension {
        case "svg": return SVGStatedWidth.points(ofFileAt: location).map { points in CGFloat(points) }
        default: return CGPDFDocument(location as CFURL)?.page(at: 1).map { page in Self.displayedSize(of: page).width }
        }
    }

    /// Whether a PDF is a Graphite drawing (and so should be shown inline like an image). One only in the cloud is waited for.
    public func isEditableDrawingPDF(at location: URL) async -> Bool {
        do { try await cloudFileArrival.wait(for: location) } catch { return false } // Not here: opened as any PDF, which says so.
        return PDFDrawingFile.readMetadata(at: location).payload != nil
    }

    /// `isEditableDrawingPDF(at:)` for a PDF embedded in a note, which is not kept waiting for it: a PDF only in the cloud
    /// is embedded as any PDF, and drawn as what it is once it has arrived, when the vault reports it changed.
    public func isEmbeddedDrawingPDF(at location: URL) -> Bool {
        !cloudFileArrival.isOnlyInTheCloud(location) && PDFDrawingFile.readMetadata(at: location).payload != nil
    }

    /// Decodes a preview and makes `Output` from it while its slot is held. A file only in the cloud is waited for first,
    /// without a slot. An SVG that takes long to draw gives the shared slot back at once, and is read again when the one for
    /// large SVGs is free, so that none waits in memory.
    private func withPreviewImage<Output>(at location: URL, limit: PreviewPixelLimit, _ makeOutput: (CGImage) throws -> Output) async throws -> Output {
        try await cloudFileArrival.wait(for: location)
        do {
            return try await withDecodingSlot(of: .shared) {
                try makeOutput(previewImage(at: location, limit: limit, maximumSVGElements: SVGImageRenderer.maximumElementsInSharedSlot))
            }
        } catch is LargeSVGFound {
            return try await withDecodingSlot(of: .largeSVGs) {
                try makeOutput(previewImage(at: location, limit: limit, maximumSVGElements: .max))
            }
        }
    }

    /// Each `ImageFileService` is its own actor, and a note creates one per embed, so the
    /// decode budget is shared through `ImageDecodingLimiter`.
    private func withDecodingSlot<Output>(of limiter: ImageDecodingLimiter, _ decode: () throws -> Output) async throws -> Output {
        await limiter.acquire()
        let outcome: Result<Output, any Error> = Task.isCancelled ? .failure(CancellationError()) : Result { try decode() }
        await limiter.release()
        return try outcome.get()
    }

    private func previewImage(at location: URL, limit: PreviewPixelLimit, maximumSVGElements: Int) throws -> CGImage {
        switch location.pathExtension.lowercased() {
        case "svg":
            let fileData = try AtomicFileWriter().read(location, maximumBytes: SVGDrawingFile.maximumFileBytes).data
            // A drawing Graphite wrote, unchanged since, is drawn from its own shapes; any other
            // SVG, including a drawing another app changed, as a browser draws it.
            guard SVGDrawingFile.readMetadata(fileData).payload != nil else {
                return try SVGImageRenderer.image(fromFileData: fileData, limit: limit, maximumElements: maximumSVGElements)
            }
            let drawing = try SVGDrawingFile.vectorDrawing(from: fileData)
            return try VectorDrawingRenderer.image(for: drawing, maximumPixelDimension: limit.longestPixelSide(forWidth: drawing.size.width, height: drawing.size.height))
        case "pdf":
            return try firstPDFPageImage(at: location, limit: limit)
        default:
            // Decoding immediately keeps the work here, off the main actor, instead of at
            // first draw.
            guard let source = CGImageSourceCreateWithURL(location as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: Self.longestPixelSide(of: source, limit: limit),
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { throw GraphiteError.invalidFile("Cannot preview this image.") }
            return image
        }
    }

    /// The longest side to decode a raster image with, from its header: its width and height
    /// as shown, after its EXIF orientation, which the thumbnail applies.
    private static func longestPixelSide(of source: CGImageSource, limit: PreviewPixelLimit) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let storedWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let storedHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else {
            return limit.maximumPixelDimension
        }
        // Orientations 5 to 8 turn the image a quarter, so its stored width is shown as height.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let isQuarterTurned = (5...8).contains(orientation)
        return limit.longestPixelSide(forWidth: isQuarterTurned ? storedHeight : storedWidth, height: isQuarterTurned ? storedWidth : storedHeight)
    }

    /// The size of a page's crop box, turned by its `/Rotate`.
    private static func displayedSize(of page: CGPDFPage) -> CGSize {
        let pageBox = page.getBoxRect(.cropBox)
        let isQuarterTurned = (((Int(page.rotationAngle) % 360) + 360) % 360) % 180 != 0
        return isQuarterTurned ? CGSize(width: pageBox.height, height: pageBox.width) : pageBox.size
    }

    /// The first page as every PDF viewer shows it: its crop box, turned by its `/Rotate`.
    private func firstPDFPageImage(at location: URL, limit: PreviewPixelLimit) throws -> CGImage {
        guard let document = CGPDFDocument(location as CFURL), let page = document.page(at: 1) else {
            throw GraphiteError.invalidFile("Cannot preview this PDF.")
        }
        let displayedSize = Self.displayedSize(of: page)
        let longestSide = max(displayedSize.width, displayedSize.height)
        guard longestSide > 0 else { throw GraphiteError.invalidFile("This PDF page has no size.") }
        let maximumPixelDimension = limit.longestPixelSide(forWidth: displayedSize.width, height: displayedSize.height)
        let scale = min(2, Double(maximumPixelDimension) / longestSide)
        let pixelWidth = max(1, Int((displayedSize.width * scale).rounded())), pixelHeight = max(1, Int((displayedSize.height * scale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw GraphiteError.unavailable("Cannot allocate the PDF preview.")
        }
        context.scaleBy(x: scale, y: scale)
        // A target exactly the displayed size makes this transform only the page's
        // rotation and crop-box offset; it never scales up, so scaling is applied above.
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: displayedSize), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw GraphiteError.unavailable("Cannot render the PDF preview.") }
        return image
    }
}

/// How many pixels a preview is decoded with. A preview needs no more pixels than the place
/// it is shown: a photo shown across a note's column needs the column's width in pixels,
/// and decoding it larger only costs time and memory.
public struct PreviewPixelLimit: Hashable, Sendable {
    /// Below this, a preview is too coarse to show, even as a thumbnail.
    static let smallestPixelDimension = 64
    /// Above this, a preview costs more memory than any screen needs.
    static let largestPixelDimension = 4096
    /// The longest side of a very long image: the graphics hardware shows no picture longer than 16,384 pixels.
    static let largestElongatedPixelDimension = 16_000

    /// The longest side, in pixels, of an image up to twice as long as it is wide. A longer one, such as a screenshot of a
    /// whole web page, gets more (`longestPixelSide(ofShapeTimesLongerThanWide:)`): held to this side, its width was left
    /// with so few pixels that its text could not be read at any zoom.
    public let maximumPixelDimension: Int
    /// The widest the image is shown, in pixels; nil when only the longest side is bounded.
    public let displayPixelWidth: Int?

    public init(maximumPixelDimension: Int, displayPixelWidth: Int? = nil) {
        self.maximumPixelDimension = min(max(maximumPixelDimension, Self.smallestPixelDimension), Self.largestPixelDimension)
        self.displayPixelWidth = displayPixelWidth.map { width in max(width, 1) }
    }

    /// The longest side to decode an image of this shape with. An image shown at
    /// `displayPixelWidth` needs that width, so a tall one needs a longer side than a wide
    /// one; the result never exceeds what the image's shape allows.
    public func longestPixelSide(forWidth width: Double, height: Double) -> Int {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return maximumPixelDimension }
        let largestSide = longestPixelSide(ofShapeTimesLongerThanWide: max(width, height) / min(width, height))
        guard let displayPixelWidth else { return largestSide }
        let longestSideAtDisplayWidth = (Double(displayPixelWidth) * max(width, height) / width).rounded(.up)
        guard longestSideAtDisplayWidth < Double(largestSide) else { return largestSide }
        return max(Self.smallestPixelDimension, Int(longestSideAtDisplayWidth))
    }

    /// The longest side an image `proportion` times as long as its short side is decoded with: enough that the short side
    /// keeps half of `maximumPixelDimension`, as long as the image takes no more pixels than a square one of that side.
    private func longestPixelSide(ofShapeTimesLongerThanWide proportion: Double) -> Int {
        let sideForShortSide = Double(maximumPixelDimension) * proportion / 2
        let sideWithinPixelCount = Double(maximumPixelDimension) * proportion.squareRoot()
        let elongatedSide = min(sideForShortSide, sideWithinPixelCount, Double(Self.largestElongatedPixelDimension)).rounded(.down)
        return max(maximumPixelDimension, Int(elongatedSide))
    }
}

/// Bounds how many previews decode at once across the app. Opening a note full of photos
/// started every decode together (20 photos peaked at 1.4 GB), and quality of service
/// alone is not a memory budget.
actor ImageDecodingLimiter {
    static let shared = ImageDecodingLimiter(maximumConcurrentDecodes: 2)
    /// One more, for an SVG of many thousand elements, which is drawn for seconds: in a shared slot it held up the other
    /// pictures. One at a time, so that at most one decode is added to the budget.
    static let largeSVGs = ImageDecodingLimiter(maximumConcurrentDecodes: 1)

    private let maximumConcurrentDecodes: Int
    private var activeDecodeCount = 0
    private var waitingDecodes: [CheckedContinuation<Void, Never>] = []

    init(maximumConcurrentDecodes: Int) {
        self.maximumConcurrentDecodes = max(1, maximumConcurrentDecodes)
    }

    func acquire() async {
        guard activeDecodeCount >= maximumConcurrentDecodes else {
            activeDecodeCount += 1
            return
        }
        await withCheckedContinuation { continuation in waitingDecodes.append(continuation) }
    }

    /// Hands the slot straight to the longest-waiting decode, if any.
    func release() {
        if waitingDecodes.isEmpty {
            activeDecodeCount -= 1
        } else {
            waitingDecodes.removeFirst().resume()
        }
    }
}
