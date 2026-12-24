/**
 * File: DrawingReplayInk.swift
 * ----------------------------
 * Layer: UI
 * Description: A drawing's writing as a replay needs it: the strips it is shown in, and the parts of the drawing the writing goes to.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import GraphiteApple
import GraphiteCore
import PencilKit

/// The strokes of a drawing during the replay of one recording.
///
/// A drawing has no pages and can be as tall as many screens, so a replay cuts it twice. Strips, each a square of the
/// drawing's width, are what is drawn: the ones on screen take the place of a PDF's pages (`InkReplayPageView`). Parts, a
/// quarter as tall, are what the replay follows: a whole strip would not say where on the screen the writing goes on.
struct DrawingReplayInk: Sendable {
    /// Writing the replay goes to as one place.
    struct Part: Equatable, Sendable {
        /// What the strokes written during the recording cover, in the drawing's points.
        let region: CGRect
        /// When they were written, in seconds since the reference date.
        let strokeDates: [Double]
    }

    private static let partsInStrip: CGFloat = 4

    let recording: InkRecording
    let canvasWidth: CGFloat
    /// From the top of the drawing down; only parts with writing from the recording. What the timeline calls pages.
    let parts: [Part]
    private let strokes: [PKStroke]
    private let strokeBounds: [CGRect]

    init(drawing: PKDrawing, recording: InkRecording, canvasWidth: CGFloat) {
        self.recording = recording
        self.canvasWidth = canvasWidth
        strokes = drawing.strokes
        strokeBounds = strokes.map(\.renderBounds)
        let partHeight = canvasWidth / Self.partsInStrip
        var strokeIndicesByPart: [Int: [Int]] = [:]
        for (strokeIndex, stroke) in strokes.enumerated() where recording.seconds(ofWritingAt: stroke.path.creationDate) != nil {
            strokeIndicesByPart[Self.place(of: strokeBounds[strokeIndex].midY, inRowsOf: partHeight), default: []].append(strokeIndex)
        }
        parts = strokeIndicesByPart.sorted { first, second in first.key < second.key }.map { [strokes, strokeBounds] _, strokeIndices in
            Part(region: strokeIndices.reduce(CGRect.null) { covered, strokeIndex in covered.union(strokeBounds[strokeIndex]) },
                 strokeDates: strokeIndices.map { strokeIndex in strokes[strokeIndex].path.creationDate.timeIntervalSinceReferenceDate })
        }
    }

    /// The row a height of the drawing is in. A damaged file can hold a stroke at any height.
    private static func place(of height: CGFloat, inRowsOf rowHeight: CGFloat) -> Int {
        guard height.isFinite, rowHeight > 0 else { return 0 }
        return Int(min(max(height / rowHeight, 0), 1_000_000))
    }

    /// The strips that show some of `region`.
    func strips(in region: CGRect) -> ClosedRange<Int> {
        let first = Self.place(of: region.minY, inRowsOf: canvasWidth)
        return first...max(first, Self.place(of: region.maxY, inRowsOf: canvasWidth))
    }

    func region(ofStrip strip: Int) -> CGRect {
        CGRect(x: 0, y: CGFloat(strip) * canvasWidth, width: canvasWidth, height: canvasWidth)
    }

    /// The strokes of a strip, in its points from its top; a stroke over an edge is in both strips, each of which shows its
    /// part. Nil for a strip without writing from the recording, which stays as it is.
    func ink(ofStrip strip: Int) -> InkReplayPageInk? {
        let region = region(ofStrip: strip)
        let shown = strokes.indices.filter { strokeIndex in strokeBounds[strokeIndex].intersects(region) }.map { strokeIndex in strokes[strokeIndex] }
        let moved = PKDrawing(strokes: shown).transformed(using: CGAffineTransform(translationX: 0, y: -region.minY))
        let ink = InkReplayPageInk(strokes: moved.strokes, recording: recording, pageSize: region.size)
        return ink.times.strokeIndicesInWritingOrder.isEmpty ? nil : ink
    }
}

extension InkReplayModel {
    /// Opens the player on a drawing's writing as it is in the editor, whether or not it is saved.
    /// - Parameters:
    ///   - recordings: The recordings the drawing may name; those a stroke was written during are offered.
    ///   - drawing: The writing, and its version (`documentDidChange(to:)`).
    ///   - fileLocation: The drawing's file; nil for one that has none yet.
    func open(_ chosenRecording: InkRecording, among recordings: [InkRecording], in drawing: (ink: PKDrawing, canvasWidth: Double, version: Int),
              fileLocation: URL?, vaultRoot: URL?, makeDisplay: @escaping @MainActor (DrawingReplayInk, InkReplayDisplayActions) -> any InkReplayDisplay) {
        let (drawnInk, canvasWidth, version) = drawing
        open(chosenRecording, changeVersion: version) {
            let ink = DrawingReplayInk(drawing: drawnInk, recording: chosenRecording, canvasWidth: canvasWidth)
            let file = InkReplayFile.location(of: chosenRecording, vaultRoot: vaultRoot, besideFileAt: fileLocation)
            let named = PencilDrawingArchive.recordings(among: recordings, of: drawnInk)
            return (InkReplayReading(recordings: named, recording: chosenRecording, file: file, strokeDates: ink.parts.map(\.strokeDates)), ink)
        } makeDisplay: { ink, actions in makeDisplay(ink, actions) }
    }

    /// Offers the recordings a stroke of the drawing was written during. Read away from the main actor.
    func findRecordings(among recordings: [InkRecording], in drawing: PKDrawing) async {
        guard !recordings.isEmpty else { return offer([]) }
        let named = await Task.detached(priority: .utility) { PencilDrawingArchive.recordings(among: recordings, of: drawing) }.value
        guard !Task.isCancelled else { return }
        offer(named)
    }
}
