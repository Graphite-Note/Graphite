/**
 * File: PencilDrawingArchive.swift
 * --------------------------------
 * Layer: Apple
 * Description: Reads a PencilKit drawing back from its archive with the monoline ink the archive loses: whatever stores
 *              `PKDrawing.dataRepresentation()` stores beside it which strokes were monoline, and those strokes get
 *              that ink again with their path, transform, mask and random seed.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 31/12/2026
 */
import Foundation
import PencilKit
import GraphiteCore

/// PencilKit's archive of a drawing gives a monoline stroke back as pen ink (iPadOS 27.2; every other ink comes back as
/// it was), which draws it otherwise and no longer matches the stroke that was drawn. A drawing file's editing record
/// (`DrawingPayload.monolineStrokeIndexes`), a drawing draft and the lasso's copied ink keep the indexes of the
/// monoline strokes beside the archive; a PDF page's ink keeps them on the strokes' annotations
/// (`PDFPageManager.inkMonolineKey`).
public enum PencilDrawingArchive {
    /// The indexes of the drawing's monoline strokes, to keep beside its archive.
    public static func monolineStrokeIndexes(of drawing: PKDrawing) -> IndexSet {
        let strokes = drawing.strokes // PencilKit makes the whole list again each time it is asked.
        return IndexSet(strokes.indices.filter { strokeIndex in strokes[strokeIndex].ink.inkType == .monoline })
    }

    /// The drawing archived in `strokeData`, with monoline ink again on the strokes at `monolineStrokeIndexes`.
    public static func drawing(fromStrokeData strokeData: Data, monolineStrokeIndexes: IndexSet) throws -> PKDrawing {
        drawing(try PKDrawing(data: strokeData), withMonolineInkAt: monolineStrokeIndexes)
    }

    /// `archivedDrawing` with monoline ink again on the strokes at `monolineStrokeIndexes`. An index past the drawing's
    /// last stroke means the indexes were not kept with this archive: the drawing is returned as it is.
    public static func drawing(_ archivedDrawing: PKDrawing, withMonolineInkAt monolineStrokeIndexes: IndexSet) -> PKDrawing {
        guard let highestIndex = monolineStrokeIndexes.last, highestIndex < archivedDrawing.strokes.count else { return archivedDrawing }
        var strokes = archivedDrawing.strokes
        var hasChanged = false
        for strokeIndex in monolineStrokeIndexes where strokes[strokeIndex].ink.inkType != .monoline {
            strokes[strokeIndex] = monolineStroke(from: strokes[strokeIndex])
            hasChanged = true
        }
        return hasChanged ? PKDrawing(strokes: strokes) : archivedDrawing
    }

    /// The recordings during which one of the drawing's strokes was written.
    public static func recordings(among recordings: [InkRecording], of drawing: PKDrawing) -> [InkRecording] {
        guard !recordings.isEmpty else { return [] }
        return DrawingInkRecordings.named(among: recordings, byStrokesWrittenAt: strokeDates(of: drawing))
    }

    /// When each of the drawing's strokes was written, in seconds since the reference date.
    static func strokeDates(of drawing: PKDrawing) -> [Double] {
        drawing.strokes.map { stroke in stroke.path.creationDate.timeIntervalSinceReferenceDate }
    }

    /// The stroke with monoline ink of its color, and everything else of its own.
    static func monolineStroke(from archivedStroke: PKStroke) -> PKStroke {
        PKStroke(ink: PKInk(.monoline, color: archivedStroke.ink.color), path: archivedStroke.path, transform: archivedStroke.transform,
                 mask: archivedStroke.mask, randomSeed: archivedStroke.randomSeed)
    }
}
