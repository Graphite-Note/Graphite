/**
 * File: ImportedPagePlan.swift
 * ----------------------------
 * Layer: Planning
 * Description: One page of an imported notebook as plain values, as Graphite will write it.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */
import CoreGraphics
import Foundation

/// One page of an imported notebook as Graphite will write it: a PDF page of `sizeInPoints`, its background as page
/// content, and its ink as PencilKit strokes. Every position is in page points with the origin at the page's top-left
/// corner and y downwards, the drawing space of Graphite's page canvas (`PageCoordinates` with an overlay the page's
/// size). Planned by `GoodnotesPagePlanner` and `NotabilityPagePlanner`, written by GraphiteApple's import writer.
public struct ImportedPagePlan: Sendable, Equatable {
    /// The source page this plan was made from, from 1.
    public let sourcePageNumber: Int
    public let sizeInPoints: CGSize
    public let background: ImportedPageBackground
    /// The colour of the paper the source records for the page, beside a background that is a PDF page; nil when it
    /// records none.
    public let recordedPaperColor: NotebookImportColor?
    /// In drawing order.
    public let strokes: [ImportedStroke]
    /// The pictures, shapes and text boxes under the ink, in drawing order (the first drawn first).
    public let objectsUnderInk: [ImportedPageObject]
    /// The pictures, shapes and text boxes over the ink, in drawing order. All of a page's ink is one layer in Graphite.
    public let objectsOverInk: [ImportedPageObject]
    /// The positions in `objectsUnderInk` of the objects the report counts as `stackedUnderInk`, so that a picture that
    /// cannot be written is not counted there as well.
    public let countedPositionsUnderInk: Set<Int>
    /// The same for `objectsOverInk` and `stackedOverInk`.
    public let countedPositionsOverInk: Set<Int>
    /// Typed text that starts on this page and flows onto the next ones (Notability's body text).
    public let flowingText: ImportedFlowingText?
    /// Web links over parts of the page.
    public let links: [ImportedLink]
    /// Over everything else on the page, in drawing order.
    public let tapes: [ImportedTape]
    /// The source bookmarks the page (Goodnotes' favorites, Notability's bookmarked PDF pages).
    public let isBookmarked: Bool
    /// What was simplified or left out on this page, and why.
    public let report: [ImportReportEntry]

    /// A page with no recorded paper colour, pictures, shapes, text, links or tape, and not bookmarked, unless they are given.
    public init(sourcePageNumber: Int, sizeInPoints: CGSize, background: ImportedPageBackground,
                recordedPaperColor: NotebookImportColor? = nil, strokes: [ImportedStroke],
                objectsUnderInk: [ImportedPageObject] = [], objectsOverInk: [ImportedPageObject] = [],
                countedPositionsUnderInk: Set<Int> = [], countedPositionsOverInk: Set<Int> = [],
                flowingText: ImportedFlowingText? = nil, links: [ImportedLink] = [], tapes: [ImportedTape] = [], isBookmarked: Bool = false,
                report: [ImportReportEntry]) {
        self.sourcePageNumber = sourcePageNumber
        self.sizeInPoints = sizeInPoints
        self.background = background
        self.recordedPaperColor = recordedPaperColor
        self.strokes = strokes
        self.objectsUnderInk = objectsUnderInk
        self.objectsOverInk = objectsOverInk
        self.countedPositionsUnderInk = countedPositionsUnderInk
        self.countedPositionsOverInk = countedPositionsOverInk
        self.flowingText = flowingText
        self.links = links
        self.tapes = tapes
        self.isBookmarked = isBookmarked
        self.report = report
    }

    /// Every picture, shape and text box of the page, those under the ink first.
    public var objects: [ImportedPageObject] { objectsUnderInk + objectsOverInk }

    /// Every picture of the page, those under the ink first.
    public var pictures: [ImportedPicture] {
        objects.compactMap { object in if case .picture(let picture) = object { picture } else { nil } }
    }

    /// Every editable shape of the page, those under the ink first.
    public var shapes: [ImportedShape] {
        objects.compactMap { object in if case .shape(let shape) = object { shape } else { nil } }
    }

    /// Every text box of the page, those under the ink first.
    public var textBoxes: [ImportedTextBox] {
        objects.compactMap { object in if case .textBox(let textBox) = object { textBox } else { nil } }
    }
}

/// A picture placed on a page: an image file of the source, shown in `frame` before it is turned, turned clockwise by
/// `rotationRadiansClockwise` about the frame's center.
public struct ImportedPicture: Sendable, Equatable {
    public let file: ImportedSourceFile
    /// The upright frame in page points, before turning.
    public let frame: CGRect
    public let rotationRadiansClockwise: Double
    /// The part of the image shown, in the image's pixels from its top-left corner; nil for the whole image.
    public let cropRectangleInPixels: CGRect?
    public let isFlippedHorizontally: Bool
    public let isFlippedVertically: Bool

    public init(file: ImportedSourceFile, frame: CGRect, rotationRadiansClockwise: Double, cropRectangleInPixels: CGRect?,
                isFlippedHorizontally: Bool, isFlippedVertically: Bool) {
        self.file = file
        self.frame = frame
        self.rotationRadiansClockwise = rotationRadiansClockwise
        self.cropRectangleInPixels = cropRectangleInPixels
        self.isFlippedHorizontally = isFlippedHorizontally
        self.isFlippedVertically = isFlippedVertically
    }
}

/// A web link over an area of a page, written as a standard `/Link` annotation.
public struct ImportedLink: Sendable, Equatable {
    /// The area in page points (axis-aligned; a turned source box is given by the box around it).
    public let area: CGRect
    public let url: URL

    public init(area: CGRect, url: URL) {
        self.area = area
        self.url = url
    }
}

/// What became of one source page: planned, or left out with the reason.
public enum ImportedPageOutcome: Sendable, Equatable {
    case planned(ImportedPagePlan)
    case leftOut(sourcePageNumber: Int, report: [ImportReportEntry])
}

/// A file inside the source notebook, by its path from the notebook's own root (`attachments/<id>` in a Goodnotes
/// archive, `PDFs/<name>.pdf` inside a Notability note's folder), read through `ImportSourceFiles`.
public struct ImportedSourceFile: Sendable, Hashable {
    public let path: NotebookArchivePath

    public init(path: NotebookArchivePath) {
        self.path = path
    }

    public var pathInSource: String { path.text }
}

/// What a page shows under its ink.
public enum ImportedPageBackground: Sendable, Equatable {
    /// A page of a PDF in the source, drawn as it is, scaled to the page: Goodnotes' paper (template or imported PDF)
    /// and Notability's imported PDF pages.
    case pdfPage(ImportedSourceFile, pageNumber: Int)
    /// A plain paper of this colour.
    case plainColor(NotebookImportColor)
    /// Ruled or grid paper, drawn by Graphite's paper system with the source's own ruling.
    case ruledPaper(ImportedRuledPaper)
}

/// Ruled or grid paper as the source draws it, in page points from the top-left corner: rows from `firstRowFromTop`
/// every `spacing` to the bottom edge, each from `leftEdge` to `rightEdge`, and on grid paper columns at
/// `gridColumnAnchor` and every spacing to both sides, the page's full height.
public struct ImportedRuledPaper: Sendable, Equatable {
    public let paperColor: NotebookImportColor
    public let lineColor: NotebookImportColor
    public let lineWidth: Double
    public let spacing: Double
    public let firstRowFromTop: Double
    public let leftEdge: Double
    public let rightEdge: Double
    /// Nil for ruled paper.
    public let gridColumnAnchor: Double?

    public init(paperColor: NotebookImportColor, lineColor: NotebookImportColor, lineWidth: Double, spacing: Double, firstRowFromTop: Double,
                leftEdge: Double, rightEdge: Double, gridColumnAnchor: Double?) {
        self.paperColor = paperColor
        self.lineColor = lineColor
        self.lineWidth = lineWidth
        self.spacing = spacing
        self.firstRowFromTop = firstRowFromTop
        self.leftEdge = leftEdge
        self.rightEdge = rightEdge
        self.gridColumnAnchor = gridColumnAnchor
    }
}

/// One stroke, sampled into the points PencilKit needs.
public struct ImportedStroke: Sendable, Equatable {
    public enum Ink: Sendable, Hashable {
        /// One width along the stroke: Goodnotes' ball pen.
        case monoline
        /// A width at each point: Notability's pen.
        case pen
        /// Goodnotes' fountain and brush pens.
        case fountainPen
        case pencil
        case highlighter
    }

    public let ink: Ink
    public let color: NotebookImportColor
    /// At least one sample; the source's points along the stroke, in order.
    public let samples: [ImportedStrokeSample]
    /// The exact filled outline the source app draws, closed subpaths in page points, when the source stores one. The
    /// writer gives it to the stroke's PDF annotation as its appearance, so every PDF reader shows the source's shape.
    public let outline: [[CGPoint]]?
    /// When the stroke was written during a recording of the notebook; nil when it was not.
    public private(set) var writingTime: ImportedWritingTime?

    public init(ink: Ink, color: NotebookImportColor, samples: [ImportedStrokeSample], outline: [[CGPoint]]?,
                writingTime: ImportedWritingTime? = nil) {
        self.ink = ink
        self.color = color
        self.samples = samples
        self.outline = outline
        self.writingTime = writingTime
    }

    /// The same stroke, written at `writingTime`.
    public func written(at writingTime: ImportedWritingTime?) -> ImportedStroke {
        var timed = self
        timed.writingTime = writingTime
        return timed
    }
}

extension ImportedStroke {
    /// How far from the page's top left corner a point may be, and how wide ink may be: more than a hundred pages.
    /// PencilKit's work and memory grow with a stroke's length, and one point ten million points away takes minutes and
    /// gigabytes.
    static let greatestDistanceInPoints = 100_000.0

    /// The stroke without the samples of a damaged source: a position or width that is not a finite number or is beyond
    /// `greatestDistanceInPoints`. Nil when none is left; an outline with such a point is dropped, leaving PencilKit's
    /// own appearance.
    func keepingUsableSamples() -> ImportedStroke? {
        let usableSamples = samples.filter { sample in
            Self.isUsable(sample.location) && (0...Self.greatestDistanceInPoints).contains(sample.width)
        }
        guard !usableSamples.isEmpty else { return nil }
        let usableOutline = outline.flatMap { subpaths in
            subpaths.allSatisfy { subpath in subpath.allSatisfy(Self.isUsable) } ? subpaths : nil
        }
        return ImportedStroke(ink: ink, color: color, samples: usableSamples, outline: usableOutline, writingTime: writingTime)
    }

    /// False for a number that is not finite as well: it compares as neither smaller nor equal.
    static func isUsable(_ point: CGPoint) -> Bool {
        abs(point.x) <= greatestDistanceInPoints && abs(point.y) <= greatestDistanceInPoints
    }
}

/// A point of a stroke with the ink's width there and, when the source recorded them, the Apple Pencil's state.
public struct ImportedStrokeSample: Sendable, Equatable {
    public let location: CGPoint
    /// The stroke's full width at this point, in page points.
    public let width: Double
    /// 0 to the Pencil's maximum, as the source stores it; nil when the source has none.
    public let force: Double?
    /// Radians; nil when the source has none.
    public let azimuthRadians: Double?
    /// Radians, 0 (flat) to π/2 (upright); nil when the source has none.
    public let altitudeRadians: Double?

    public init(location: CGPoint, width: Double, force: Double?, azimuthRadians: Double?, altitudeRadians: Double?) {
        self.location = location
        self.width = width
        self.force = force
        self.azimuthRadians = azimuthRadians
        self.altitudeRadians = altitudeRadians
    }
}
