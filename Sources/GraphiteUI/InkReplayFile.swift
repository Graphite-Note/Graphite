/**
 * File: InkReplayFile.swift
 * -------------------------
 * Layer: UI
 * Description: Finds a replayed recording's audio file: where the page's or the drawing's link says it is, or beside the file written on.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore

/// Where a recording a page or a drawing names is. Its address follows it when Graphite moves it; a notebook's folder moved by another
/// app, or a vault renamed or opened from its parent folder, still has the recording beside the PDF, where the import put it.
/// A drawing without a file yet has only the vault's place.
enum InkReplayFile {
    /// The file, or nil when neither place has it. Asks the disk: call it away from the main actor.
    static func location(of recording: InkRecording, vaultRoot: URL?, besideFileAt writtenLocation: URL?) -> URL? {
        guard let file = recording.file else { return nil }
        let namedLocation = vaultRoot.flatMap { root in try? file.url(in: root) } // A path outside the vault is looked for beside the file.
        let neighbour = writtenLocation.map { location in location.deletingLastPathComponent().appendingPathComponent(file.name) }
        return [namedLocation, neighbour].compactMap { location in location }.first { location in
            FileManager.default.fileExists(atPath: location.path) || EmbeddedMediaDownload.isNotDownloaded(location)
        }
    }
}
