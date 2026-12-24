/**
 * File: DrawingRecordedWriting.swift
 * ----------------------------------
 * Layer: UI
 * Description: The recordings the drawing in an editor was written on during, which the windows add to and the editor saves.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import Observation
import GraphiteApple
import GraphiteCore

/// What the drawing open in an editor shares with the windows about recordings.
///
/// A recording saved while the editor is open is added to it whether or not it was written on meanwhile: what the drawing
/// names is decided by its strokes, when it is saved or replayed. So a stroke taken back names nothing, and ink that is
/// in no file yet, as in a new drawing, is not forgotten.
@MainActor @Observable
final class DrawingRecordedWriting {
    /// In the order they were made; more than the file names, until a stroke was written during each.
    var recordings: [InkRecording] { changedRecordings ?? openedRecordings }
    /// The recordings the drawing named as it was opened.
    private nonisolated let openedRecordings: [InkRecording]
    private var changedRecordings: [InkRecording]?
    /// The versions of the file Graphite wrote while the editor was open, which hold what the editor opened and a recording.
    private(set) var rewrites: [RewrittenDrawing] = []
    /// Where the editor saved the drawing; nil until it did.
    @ObservationIgnored var savedLocation: URL?

    nonisolated init(recordings: [InkRecording] = []) { openedRecordings = recordings }

    func add(_ recording: InkRecording) {
        let added = DrawingInkRecordings.adding(recording, to: recordings)
        if added != recordings { changedRecordings = added }
    }

    /// The recordings with their files' new addresses, as after they were moved.
    func rewriteAddresses(with rewrite: (String) -> String?) {
        if let rewritten = DrawingInkRecordings.rewritingAddresses(of: recordings, with: rewrite) { changedRecordings = rewritten }
    }

    func fileWasRewritten(_ rewrite: RewrittenDrawing) {
        if !rewrites.contains(rewrite) { rewrites.append(rewrite) }
    }

    /// The version a save replaces: `openedRevision`, or what Graphite made of it since. A version another app wrote is not
    /// one of them, so the save meets a conflict as before.
    func currentRevision(of openedRevision: FileRevision) -> FileRevision {
        rewrites.reduce(openedRevision) { revision, rewrite in rewrite.previousRevision == revision ? rewrite.revision : revision }
    }
}
