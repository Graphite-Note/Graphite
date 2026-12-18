/**
 * File: PhotoLibraryPictureSaving.swift
 * -------------------------------------
 * Layer: Apple
 * Description: Carries out Save All Images to Photos: reads each selected picture's file and adds it to the photo library,
 *              one picture at a time, and reports what happened to each.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 17/12/2026
 */

import Foundation
import OSLog
import GraphiteCore

/// Adds the pictures a `PhotoLibraryPictures.Selection` chose to the photo library. One picture's bytes are held at a
/// time, and a picture that cannot be read or that the library refuses is reported and the rest are still added; the
/// vault's files are only read.
public enum PhotoLibraryPictureSaving {
    private static let log = Logger(subsystem: "com.graphite.study", category: "PhotoLibrary")

    /// Reads each picture to add with `read`, which returns a file's bytes or throws, and adds it to `library` under its
    /// file name. Stops before the next picture when the task is cancelled.
    public static func add(_ selection: PhotoLibraryPictures.Selection, readingWith read: @Sendable (VaultPath) async throws -> Data,
                           to library: any PhotoLibrary) async -> PhotoLibrarySaveReport {
        var report = PhotoLibrarySaveReport(selection: selection)
        for path in selection.picturesToAdd {
            guard !Task.isCancelled else { break }
            let pictureData: Data
            do {
                pictureData = try await read(path)
            } catch {
                log.error("A picture was not read for the photo library: \(String(describing: error), privacy: .private)")
                report.unreadablePictures.append(path)
                continue
            }
            do {
                try await library.addPicture(pictureData, fileName: path.name)
                report.addedPictures.append(path)
            } catch {
                log.error("The photo library did not take a picture: \(String(describing: error), privacy: .private)")
                report.refusedPictures.append(path)
            }
        }
        return report
    }
}
