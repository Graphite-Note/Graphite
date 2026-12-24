/**
 * File: DrawingEditingDataCheck.swift
 * -----------------------------------
 * Layer: Apple
 * Description: Whether a drawing still holds the data its strokes are edited by, for a check of the vault's files.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

public enum DrawingEditingDataCheck {
    /// Whether a file has the name Graphite gives a new drawing, in a format drawings are saved in. Only such a file is known
    /// to be meant as a drawing: any other picture without editing data is just a picture.
    public static func isNamedLikeADrawing(_ path: VaultPath) -> Bool {
        guard DrawingFormat(fileExtension: path.fileExtension) != nil else { return false }
        // `AttachmentResolver.drawingFileStem`, and what a second drawing of the same second adds to it.
        return path.name.prefixMatch(of: /Drawing \d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2}/) != nil
    }

    /// What is wrong with a drawing file, or nil for one that can be edited and for a picture that never was a drawing.
    ///
    /// Reads the file without coordination, so nothing is downloaded for it: the caller has made sure its contents are here.
    public static func problem(inFileAt location: URL, path: VaultPath) -> VaultProblem? {
        guard let format = DrawingFormat(fileExtension: path.fileExtension) else { return nil }
        guard let reading = DrawingMetadataReader.readMetadata(atCoordinatedLocation: location, format: format) else {
            return .unknownFile(.damagedPicture)
        }
        if reading.metadataWasDiscarded { return .drawingWithoutEditingData(wasDiscarded: true) }
        return reading.payload == nil && isNamedLikeADrawing(path) ? .drawingWithoutEditingData(wasDiscarded: false) : nil
    }
}
