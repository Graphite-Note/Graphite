/**
 * File: PDFPencilInk.swift
 * ------------------------
 * Layer: Apple
 * Description: Identifies a PencilKit stroke's visible state without comparing its points.
 *
 * Authors: Bahey Shalash
 * Version: 1.0
 * Date: 22/12/2026
 */
import Foundation
import PencilKit
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Identifies a PencilKit stroke's visible state without comparing its points. A stroke
/// the lasso moved, recolored or resized, or the pixel eraser cut, gets a new fingerprint.
///
/// A stroke keeps its fingerprint through the page's stored drawing record, which undo
/// relies on after a page's canvas is made again. PencilKit stores a stroke's color and
/// transform as 32-bit numbers, so a stroke in a color made from a hex value, or one the
/// lasso moved, reads back a little different from the stroke drawn; the fingerprint
/// keeps those numbers at the stored precision. Point locations and the creation date
/// read back as they were.
///
/// Built for every stroke of the page on every change, so it stores only values and
/// references, never arrays.
struct PDFStrokeFingerprint: Hashable {
    let creationDate: Date
    let randomSeed: UInt32
    let pointCount: Int
    let firstLocation: CGPoint
    let lastLocation: CGPoint
    let transform: CGAffineTransform
    /// The eraser cuts a stroke by changing its mask, not its path. A second cut inside a
    /// stroke that already has one leaves the mask's bounds unchanged, so the whole mask
    /// is compared (CGPath equality compares its elements).
    let maskPath: CGPath?
    let inkType: PKInk.InkType
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let alpha: CGFloat

    init(stroke: PKStroke) {
        creationDate = stroke.path.creationDate
        randomSeed = stroke.randomSeed
        pointCount = stroke.path.count
        firstLocation = stroke.path.first?.location ?? .zero
        lastLocation = stroke.path.last?.location ?? .zero
        let strokeTransform = stroke.transform
        transform = CGAffineTransform(a: Self.atStoredPrecision(strokeTransform.a), b: Self.atStoredPrecision(strokeTransform.b),
                                      c: Self.atStoredPrecision(strokeTransform.c), d: Self.atStoredPrecision(strokeTransform.d),
                                      tx: Self.atStoredPrecision(strokeTransform.tx), ty: Self.atStoredPrecision(strokeTransform.ty))
        maskPath = stroke.mask?.cgPath
        inkType = stroke.ink.inkType
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #if canImport(UIKit)
        stroke.ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        // AppKit raises for a color outside an RGB space, so the ink is compared in extended sRGB.
        stroke.ink.color.usingColorSpace(.extendedSRGB)?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        self.red = Self.atStoredPrecision(red); self.green = Self.atStoredPrecision(green)
        self.blue = Self.atStoredPrecision(blue); self.alpha = Self.atStoredPrecision(alpha)
    }

    /// A number as PencilKit's stored drawing gives it back.
    private static func atStoredPrecision(_ number: CGFloat) -> CGFloat {
        CGFloat(Float(number))
    }

    static func == (leftFingerprint: Self, rightFingerprint: Self) -> Bool {
        leftFingerprint.creationDate == rightFingerprint.creationDate && leftFingerprint.randomSeed == rightFingerprint.randomSeed
            && leftFingerprint.pointCount == rightFingerprint.pointCount && leftFingerprint.firstLocation == rightFingerprint.firstLocation
            && leftFingerprint.lastLocation == rightFingerprint.lastLocation && leftFingerprint.transform == rightFingerprint.transform
            && leftFingerprint.maskPath == rightFingerprint.maskPath && leftFingerprint.inkType == rightFingerprint.inkType
            && leftFingerprint.red == rightFingerprint.red && leftFingerprint.green == rightFingerprint.green
            && leftFingerprint.blue == rightFingerprint.blue && leftFingerprint.alpha == rightFingerprint.alpha
    }

    /// How far the bounds of a stroke's mask may move and still be the mask a step of the undo history recorded,
    /// in the drawing's points (`isSameStroke(asRecorded:)`).
    static let maskBoundsTolerance: CGFloat = 0.035

    /// Whether this is the stroke a step of the undo history recorded, as PencilKit gives it back: equal in all
    /// but its mask, and with a mask whose bounds are within `maskBoundsTolerance` of the recorded one's.
    ///
    /// The pixel eraser cuts a stroke by giving it a mask, and PencilKit does not give a mask back as it was
    /// given. Measured on iPadOS 27.2 (2026-12-03), it keeps a mask's points to a hundredth of a point and
    /// rounds them down again when a stroke is built from its parts (as Undo and Redo put strokes back) and when
    /// the drawing is stored, which moves a point 0.02 at most. Building a stroke can also begin an outline at
    /// another of its corners, drop a corner that the rounding puts on its neighbour, and split or join the
    /// outlines of a stroke cut into many small pieces. A stroke cut on a PDF page then no longer matched its
    /// step once the page's ink was read back from the file (a tab switch, a page scrolled far away) or put back
    /// by Undo or Redo, and Undo said "The ink on this page changed in a way this step does not know". The
    /// bounds of the mask stay within a hundredth or two, and the pieces of one cut lie in different bounds.
    ///
    /// PencilKit's stored drawing also gives monoline ink back as pen ink (iPadOS 27.2). A page puts monoline back on the
    /// strokes whose annotations say they are monoline (`PDFPageInkTracker.withMonolineInkAgain`), but a stroke that shows
    /// no ink, such as a sliver the pixel eraser left, has no annotation and stays pen. Reported 2026-12-16 from a page
    /// of monoline handwriting where 6 of 690 strokes were such slivers: once the page's ink was read back, Undo of the
    /// erase that made them said the ink changed in a way the step does not know. A stroke read as pen therefore
    /// matches the monoline stroke a step recorded; nothing else about it may differ.
    func isSameStroke(asRecorded recordedFingerprint: Self) -> Bool {
        guard creationDate == recordedFingerprint.creationDate, randomSeed == recordedFingerprint.randomSeed,
              pointCount == recordedFingerprint.pointCount, firstLocation == recordedFingerprint.firstLocation,
              lastLocation == recordedFingerprint.lastLocation, transform == recordedFingerprint.transform,
              Self.isSameInk(inkType, asRecorded: recordedFingerprint.inkType), red == recordedFingerprint.red, green == recordedFingerprint.green,
              blue == recordedFingerprint.blue, alpha == recordedFingerprint.alpha else { return false }
        guard let maskPath, let recordedMaskPath = recordedFingerprint.maskPath else {
            return maskPath == nil && recordedFingerprint.maskPath == nil
        }
        if maskPath == recordedMaskPath { return true }
        let maskBounds = maskPath.boundingBoxOfPath, recordedMaskBounds = recordedMaskPath.boundingBoxOfPath
        let tolerance = Self.maskBoundsTolerance
        return abs(maskBounds.minX - recordedMaskBounds.minX) <= tolerance && abs(maskBounds.minY - recordedMaskBounds.minY) <= tolerance
            && abs(maskBounds.maxX - recordedMaskBounds.maxX) <= tolerance && abs(maskBounds.maxY - recordedMaskBounds.maxY) <= tolerance
    }

    /// Whether ink read from a stroke is the ink a step recorded, as PencilKit's stored drawing gives it back: monoline
    /// ink comes back as pen ink.
    private static func isSameInk(_ inkType: PKInk.InkType, asRecorded recordedInkType: PKInk.InkType) -> Bool {
        inkType == recordedInkType || (inkType == .pen && recordedInkType == .monoline)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(creationDate)
        hasher.combine(randomSeed)
        hasher.combine(pointCount)
        hasher.combine(firstLocation.x); hasher.combine(firstLocation.y)
        hasher.combine(transform.a); hasher.combine(transform.b); hasher.combine(transform.c)
        hasher.combine(transform.d); hasher.combine(transform.tx); hasher.combine(transform.ty)
    }
}

/// A page's drawing and stroke names as of one update, to archive as its re-editing record on
/// any thread: archiving grows with the page's strokes, and a stroke begun meanwhile must not wait.
public struct PDFDeferredInkRecordArchive: Sendable {
    fileprivate let drawing: PKDrawing
    fileprivate let strokeNames: [String]
    fileprivate let updateCount: Int

    /// The record, or nil for a page with no strokes left.
    public func archived() -> PDFEditableInkRecord? {
        drawing.strokes.isEmpty ? nil : PDFEditableInkRecord(drawingData: drawing.dataRepresentation(), strokeNames: strokeNames)
    }
}

/// Converts PencilKit strokes on one PDF page into standard ink annotations, remembering
/// which annotation shows which stroke so that each change converts only new strokes.
///
/// Owned by the page's canvas on the main actor. Conversion is proportional to the
/// strokes that changed; comparing fingerprints and archiving the drawing are the only
/// work proportional to the page, and a stroke just drawn after the others skips the
/// comparison (`updateAppending`). Updates can defer the archiving, which then happens
/// once in `deferredEditableRecordUpdate(for:pageIndex:)` instead of at every change.
public struct PDFPageInkTracker {
    public let group: String
    private var namesByFingerprint: [PDFStrokeFingerprint: [String]] = [:]
    /// False until the strokes are matched to annotations; the next update then
    /// replaces the group's annotations as a whole.
    private var knowsAnnotationNames: Bool
    /// The annotation name of each stroke of the drawing last passed to `update`.
    private var strokeNamesInDrawingOrder: [String] = []
    /// True while an update deferred the re-editing record and no later one wrote it.
    public private(set) var hasDeferredEditableRecord = false
    /// Highlights saved as a solid band, read from a file: the next update writes them again,
    /// multiplied into the page. Viewing a page changes nothing in its file.
    private var strokeNamesToRewrite: Set<String> = []
    /// True for a page read from a file with a stroke that shows ink the file has no annotation for: before HUNT-954 the
    /// edges a narrow eraser leaves of a wide stroke got none, so only Graphite's canvas showed them. The next update
    /// writes them; until then the page is as it was, as viewing it changes nothing in its file.
    private var hasInkWithoutAnnotation = false
    /// Counts the updates, so a record archived in the background is known to be still the right one.
    private var updateCount = 0

    /// A tracker for an editable group read from a file, and the drawing to show.
    /// Returns nil when the stored drawing cannot be decoded.
    public static func restoring(_ editableGroup: PDFEditableInkGroup) -> (tracker: PDFPageInkTracker, drawing: PKDrawing)? {
        guard let drawing = try? PKDrawing(data: editableGroup.record.drawingData) else { return nil }
        return restoring(editableGroup, decodedDrawing: drawing)
    }

    /// The same, with the group's drawing already decoded from its record, so the decode,
    /// which takes tens of milliseconds for a full page, can run away from the main actor.
    public static func restoring(_ editableGroup: PDFEditableInkGroup,
                                 decodedDrawing archivedDrawing: PKDrawing) -> (tracker: PDFPageInkTracker, drawing: PKDrawing)? {
        let record = editableGroup.record
        let recordedDrawing = withMonolineInkAgain(archivedDrawing, strokeNames: record.strokeNames, monolineStrokeNames: editableGroup.monolineStrokeNames)
        let drawing = editableGroup.placement?.placed(recordedDrawing, strokeNames: record.strokeNames) ?? recordedDrawing
        var tracker = PDFPageInkTracker(group: editableGroup.group, knowsAnnotationNames: false)
        if editableGroup.hasStrokeNames {
            guard record.strokeNames.count == drawing.strokes.count else { return nil }
            for (stroke, name) in zip(drawing.strokes, record.strokeNames) {
                if name.isEmpty, showsInk(stroke) {
                    // Matches no name, so the next update converts it as a new stroke.
                    tracker.hasInkWithoutAnnotation = true
                    continue
                }
                tracker.namesByFingerprint[PDFStrokeFingerprint(stroke: stroke), default: []].append(name)
                if stroke.ink.inkType == .marker, !name.isEmpty, !editableGroup.multipliedStrokeNames.contains(name) {
                    tracker.strokeNamesToRewrite.insert(name)
                }
            }
            tracker.strokeNamesInDrawingOrder = record.strokeNames
            tracker.knowsAnnotationNames = true
        }
        return (tracker, drawing)
    }

    /// PencilKit's archive of a drawing gives a monoline stroke back as pen ink (iPadOS 27.2), which draws it otherwise and
    /// no longer matches the steps of the undo history that recorded it: the strokes whose annotations say they are monoline
    /// get that ink again, with their path, transform, mask and random seed.
    static func withMonolineInkAgain(_ drawing: PKDrawing, strokeNames: [String], monolineStrokeNames: Set<String>) -> PKDrawing {
        guard !monolineStrokeNames.isEmpty, strokeNames.count == drawing.strokes.count else { return drawing }
        let monolineStrokeIndexes = IndexSet(strokeNames.indices.filter { strokeIndex in monolineStrokeNames.contains(strokeNames[strokeIndex]) })
        return PencilDrawingArchive.drawing(drawing, withMonolineInkAt: monolineStrokeIndexes)
    }

    /// A tracker for a group that has no annotations yet.
    public init(group: String) {
        self.init(group: group, knowsAnnotationNames: true)
    }

    private init(group: String, knowsAnnotationNames: Bool) {
        self.group = group
        self.knowsAnnotationNames = knowsAnnotationNames
    }

    /// The edit that makes the page's annotations match `drawing`, which is in the
    /// page overlay's coordinates. With `defersEditableRecord`, the drawing is not
    /// archived; `deferredEditableRecordUpdate(for:pageIndex:)` must then write the record
    /// before the document is saved or its ink is read for re-editing (see `PDFInkUpdate`).
    public mutating func update(for drawing: PKDrawing, pageIndex: Int, coordinates: PageCoordinates, defersEditableRecord: Bool = false) -> PDFInkUpdate {
        updateCount += 1
        var unmatchedNames = knowsAnnotationNames ? namesByFingerprint : [:]
        // A stroke to write again matches no name: its annotation goes, and it gets a new one.
        if !strokeNamesToRewrite.isEmpty {
            unmatchedNames = unmatchedNames.mapValues { names in names.filter { name in !strokeNamesToRewrite.contains(name) } }
        }
        var matchedNames: [PDFStrokeFingerprint: [String]] = [:]
        var strokeNames: [String] = []
        var addedStrokes: [PortableInkStroke] = []
        for stroke in drawing.strokes {
            let fingerprint = PDFStrokeFingerprint(stroke: stroke)
            let name: String
            if var candidates = unmatchedNames[fingerprint], let existingName = candidates.popLast() {
                unmatchedNames[fingerprint] = candidates
                name = existingName
            } else if let portableStroke = Self.portableStroke(for: stroke, name: UUID().uuidString, coordinates: coordinates) {
                addedStrokes.append(portableStroke)
                name = portableStroke.name ?? ""
            } else {
                // A stroke the eraser left no ink of has no annotation.
                name = ""
            }
            matchedNames[fingerprint, default: []].append(name)
            strokeNames.append(name)
        }
        let removal: PDFInkUpdate.Removal = knowsAnnotationNames
            ? .strokes(Set(unmatchedNames.values.joined().filter { name in !name.isEmpty }).union(strokeNamesToRewrite))
            : .entireGroup
        strokeNamesToRewrite = []
        hasInkWithoutAnnotation = false
        namesByFingerprint = matchedNames
        knowsAnnotationNames = true
        strokeNamesInDrawingOrder = strokeNames
        hasDeferredEditableRecord = defersEditableRecord
        let record = defersEditableRecord ? nil : editableRecord(for: drawing)
        return PDFInkUpdate(pageIndex: pageIndex, group: group, removal: removal, addedStrokes: addedStrokes,
                            editableRecord: record, defersEditableRecord: defersEditableRecord)
    }

    /// The update `update(for:pageIndex:coordinates:defersEditableRecord:)` makes, with the
    /// record deferred, for a drawing whose one change is `stroke`, added after the
    /// `strokeIndex` strokes of the drawing last passed to the tracker: only that stroke is
    /// fingerprinted and converted, none of the others is looked at. Nil when the tracker
    /// cannot vouch for the others, because its strokes are not yet matched to annotations, one
    /// of them is still to be written or it last saw another number of them; the caller then
    /// makes the full update.
    public mutating func updateAppending(_ stroke: PKStroke, at strokeIndex: Int, pageIndex: Int, coordinates: PageCoordinates) -> PDFInkUpdate? {
        guard knowsAnnotationNames, strokeNamesToRewrite.isEmpty, !hasInkWithoutAnnotation, strokeIndex == strokeNamesInDrawingOrder.count else { return nil }
        updateCount += 1
        let portableStroke = Self.portableStroke(for: stroke, name: UUID().uuidString, coordinates: coordinates)
        // A stroke with nothing visible has no annotation, as in `update`.
        let name = portableStroke?.name ?? ""
        namesByFingerprint[PDFStrokeFingerprint(stroke: stroke), default: []].append(name)
        strokeNamesInDrawingOrder.append(name)
        hasDeferredEditableRecord = true
        return PDFInkUpdate(pageIndex: pageIndex, group: group, removal: .strokes([]), addedStrokes: portableStroke.map { [$0] } ?? [],
                            editableRecord: nil, defersEditableRecord: true)
    }

    /// The update that writes the re-editing record earlier updates deferred, or nil when
    /// none is pending. `drawing` is the drawing last passed to `update`.
    public mutating func deferredEditableRecordUpdate(for drawing: PKDrawing, pageIndex: Int) -> PDFInkUpdate? {
        guard hasDeferredEditableRecord else { return nil }
        assert(drawing.strokes.count == strokeNamesInDrawingOrder.count, "The drawing changed without an update.")
        hasDeferredEditableRecord = false
        return PDFInkUpdate(pageIndex: pageIndex, group: group, removal: .strokes([]), addedStrokes: [], editableRecord: editableRecord(for: drawing))
    }

    /// What it takes to archive the deferred record away from the actor that owns the tracker, or
    /// nil when none is pending. `drawing` is the drawing last passed to `update`.
    public func deferredRecordArchive(for drawing: PKDrawing) -> PDFDeferredInkRecordArchive? {
        guard hasDeferredEditableRecord else { return nil }
        return PDFDeferredInkRecordArchive(drawing: drawing, strokeNames: strokeNamesInDrawingOrder, updateCount: updateCount)
    }

    /// The update that writes a record archived in the background, or nil when an update came
    /// after it was asked for: the record is then out of date and stays deferred.
    public mutating func deferredEditableRecordUpdate(archived record: PDFEditableInkRecord?, from archive: PDFDeferredInkRecordArchive,
                                                      pageIndex: Int) -> PDFInkUpdate? {
        guard hasDeferredEditableRecord, archive.updateCount == updateCount else { return nil }
        hasDeferredEditableRecord = false
        return PDFInkUpdate(pageIndex: pageIndex, group: group, removal: .strokes([]), addedStrokes: [], editableRecord: record)
    }

    private func editableRecord(for drawing: PKDrawing) -> PDFEditableInkRecord? {
        PDFDeferredInkRecordArchive(drawing: drawing, strokeNames: strokeNamesInDrawingOrder, updateCount: updateCount).archived()
    }

    /// Whether the eraser left any ink of a stroke, wherever it is on the page.
    private static func showsInk(_ stroke: PKStroke) -> Bool {
        let anyPage = CGRect(x: 0, y: 0, width: 1_000, height: 1_000)
        guard let coordinates = try? PageCoordinates(cropBox: anyPage, overlaySize: anyPage.size) else { return false } // Never: the page has a size.
        return portableStroke(for: stroke, name: "", coordinates: coordinates) != nil
    }

    /// One stroke as standard ink in page space: its visible pieces as `/InkList`
    /// paths, and its variable-width outline for the appearance stream.
    static func portableStroke(for stroke: PKStroke, name: String, coordinates: PageCoordinates) -> PortableInkStroke? {
        let overlaySegments = PencilStrokeSampler.visibleSegments(of: stroke)
        let widthScale = coordinates.cropBox.width / coordinates.overlaySize.width
        let pageSegments = overlaySegments.map { segment in
            segment.map { sample in VectorStrokeSample(point: coordinates.pdfPoint(fromOverlay: sample.point), width: sample.width * widthScale) }
        }
        let widths = pageSegments.joined().map(\.width)
        let color = PencilStrokeSampler.color(of: stroke)
        let outline = appearanceOutline(for: stroke, pageSegments: pageSegments, widthScale: widthScale, color: color, coordinates: coordinates)
        var lines = pageSegments.map { segment in segment.map(\.point) }
        if widths.isEmpty {
            // A narrow pixel eraser along the middle of a wide stroke takes the whole center line and leaves both edges.
            // The page still shows them, so they are written, as thin lines around each piece of ink that is left.
            lines = (outline ?? []).filter { subpath in subpath.count > 2 }.map { subpath in subpath + subpath.prefix(1) }
            if lines.isEmpty { return nil }
        }
        let averageWidth = widths.isEmpty ? 0 : widths.reduce(0, +) / Double(widths.count)
        return PortableInkStroke(name: name, segments: lines, width: max(0.5, averageWidth),
                                 red: color.red, green: color.green, blue: color.blue, alpha: color.alpha, outline: outline,
                                 multipliesOverPage: stroke.ink.inkType == .marker, isMonoline: stroke.ink.inkType == .monoline)
    }

    /// The appearance outline in page space. A stroke the pixel eraser touched is outlined
    /// whole and clipped to its visible area, as `PencilVectorConverter` does, so the round
    /// caps at the cut ends do not refill the erased gaps.
    private static func appearanceOutline(for stroke: PKStroke, pageSegments: [[VectorStrokeSample]], widthScale: CGFloat,
                                          color: VectorInkColor, coordinates: PageCoordinates) -> [[CGPoint]]? {
        guard let overlayVisibleArea = PencilStrokeSampler.visibleArea(of: stroke) else {
            return StrokeOutliner.shape(forSegments: pageSegments, color: color)?.subpaths
        }
        let cropBox = coordinates.cropBox
        var overlayToPage = CGAffineTransform(a: cropBox.width / coordinates.overlaySize.width, b: 0,
                                              c: 0, d: -cropBox.height / coordinates.overlaySize.height,
                                              tx: cropBox.minX, ty: cropBox.maxY)
        guard let pageVisibleArea = overlayVisibleArea.copy(using: &overlayToPage) else {
            return StrokeOutliner.shape(forSegments: pageSegments, color: color)?.subpaths
        }
        let pageCenterLine = PencilStrokeSampler.centerLineSamples(of: stroke).map { sample in
            VectorStrokeSample(point: coordinates.pdfPoint(fromOverlay: sample.point), width: sample.width * widthScale)
        }
        return StrokeOutliner.shape(forSegments: [pageCenterLine], color: color, clippedTo: pageVisibleArea)?.subpaths
    }
}
