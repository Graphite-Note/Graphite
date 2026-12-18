/**
 * File: PhotoLibraryPictureSaving.swift
 * -------------------------------------
 * Layer: Apple
 * Description: Carries out Save All Images to Photos: reads each selected picture's file and adds it to the photo library,
 *              one picture at a time, each filed under its date, and reports what happened to each.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import Foundation
import OSLog
import GraphiteCore

/// One picture's file as Save All Images to Photos reads it: its bytes, and the date the file system gives it
/// (`PhotoLibraryPictures.fileDate(of:)`), nil when it knows none.
public struct PhotoLibraryPictureFile: Sendable {
    public let pictureData: Data
    public let fileDate: Date?

    public init(pictureData: Data, fileDate: Date?) {
        self.pictureData = pictureData
        self.fileDate = fileDate
    }
}

/// Adds the pictures a `PhotoLibraryPictures.Selection` chose to the photo library. One picture's bytes are held at a
/// time, and a picture that cannot be read or that the library refuses is reported and the rest are still added; the
/// vault's files are only read.
public enum PhotoLibraryPictureSaving {
    private static let log = Logger(subsystem: "com.graphite.study", category: "PhotoLibrary")

    /// Reads each picture to add with `read`, which returns a file's bytes and date or throws, and adds it to `library`
    /// under its file name. A picture whose bytes record when it was taken keeps that date and the place they record,
    /// which the library reads itself. Any other, as a drawing or a screenshot, is filed under its file's date rather
    /// than the moment of saving. Stops before the next picture when the task is cancelled.
    public static func add(_ selection: PhotoLibraryPictures.Selection, readingWith read: @Sendable (VaultPath) async throws -> PhotoLibraryPictureFile,
                           to library: any PhotoLibrary) async -> PhotoLibrarySaveReport {
        var report = PhotoLibrarySaveReport(selection: selection)
        for path in selection.picturesToAdd {
            guard !Task.isCancelled else { break }
            let pictureFile: PhotoLibraryPictureFile
            do {
                pictureFile = try await read(path)
            } catch {
                log.error("A picture was not read for the photo library: \(String(describing: error), privacy: .private)")
                report.unreadablePictures.append(path)
                continue
            }
            do {
                let creationDate = PictureCaptureDate.isRecorded(in: pictureFile.pictureData) ? nil : pictureFile.fileDate
                try await library.addPicture(pictureFile.pictureData, fileName: path.name, creationDate: creationDate)
                report.addedPictures.append(path)
            } catch {
                log.error("The photo library did not take a picture: \(String(describing: error), privacy: .private)")
                report.refusedPictures.append(path)
            }
        }
        return report
    }
}
