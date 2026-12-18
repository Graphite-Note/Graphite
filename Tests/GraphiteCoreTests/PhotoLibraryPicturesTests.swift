/**
 * File: PhotoLibraryPicturesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Which of a note's embedded pictures Save All Images to Photos adds to the photo library, and the file date a
 *              picture that records no date is filed under.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import XCTest
@testable import GraphiteCore

/// A note's pictures go to the photo library each once, where the note first embeds them; SVG files and embeds that name
/// no file are left out and counted.
final class PhotoLibraryPicturesTests: XCTestCase {
    func testEachPictureIsAddedOnceWhereTheNoteFirstEmbedsIt() throws {
        let photo = try VaultPath("Trips/photo.JPG")
        let drawing = try VaultPath("Attachments/Drawing.png")
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [drawing, photo, drawing, photo])

        XCTAssertEqual(selection.picturesToAdd, [drawing, photo])
        XCTAssertEqual(selection.unsupportedPictures, [])
        XCTAssertEqual(selection.missingEmbedCount, 0)
    }

    func testSVGPicturesAndEmbedsWithoutAFileAreLeftOutAndCounted() throws {
        let photo = try VaultPath("photo.heic")
        let diagram = try VaultPath("diagram.svg")
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [diagram, nil, photo, diagram, nil])

        XCTAssertEqual(selection.picturesToAdd, [photo])
        XCTAssertEqual(selection.unsupportedPictures, [diagram], "A picture left out is named once, however often the note embeds it.")
        XCTAssertEqual(selection.missingEmbedCount, 2)
    }

    func testEveryPictureFormatOfTheVaultButSVGGoesToThePhotoLibrary() {
        XCTAssertEqual(DocumentKind.imageFileExtensions.subtracting(PhotoLibraryPictures.fileExtensions), ["svg"])
    }

    func testAPictureIsFiledUnderTheEarlierOfItsFilesCreationAndLastChange() throws {
        let path = try VaultPath("Drawing.png")
        let drawnDate = Date(timeIntervalSince1970: 1_600_000_000), editedDate = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertEqual(PhotoLibraryPictures.fileDate(of: VaultEntry(path: path, isDirectory: false, size: 1, modified: editedDate, created: drawnDate)),
                       drawnDate, "A drawing edited later keeps the day it was drawn.")
        XCTAssertEqual(PhotoLibraryPictures.fileDate(of: VaultEntry(path: path, isDirectory: false, size: 1, modified: drawnDate, created: editedDate)),
                       drawnDate, "A copied file, created after its last change, keeps the date of its last change.")
        XCTAssertEqual(PhotoLibraryPictures.fileDate(of: VaultEntry(path: path, isDirectory: false, size: 1, modified: drawnDate)), drawnDate,
                       "Without a creation date the last change is the date.")
    }

    func testAFileWhoseDatesAreUnknownGivesNoDate() throws {
        let path = try VaultPath("Drawing.png")
        let drawnDate = Date(timeIntervalSince1970: 1_600_000_000)

        XCTAssertNil(PhotoLibraryPictures.fileDate(of: VaultEntry(path: path, isDirectory: false, size: 1, modified: .distantPast)))
        XCTAssertEqual(PhotoLibraryPictures.fileDate(of: VaultEntry(path: path, isDirectory: false, size: 1, modified: .distantPast, created: drawnDate)),
                       drawnDate, "An unknown last change does not hide a known creation.")
    }

    func testAReportStartsWithWhatTheSelectionLeftOutAndNothingTried() throws {
        let diagram = try VaultPath("diagram.svg")
        let report = PhotoLibrarySaveReport(selection: PhotoLibraryPictures.selection(fromResolvedEmbeds: [diagram, nil]))

        XCTAssertEqual(report.unsupportedPictures, [diagram])
        XCTAssertEqual(report.missingEmbedCount, 1)
        XCTAssertEqual(report.addedPictures, [])
        XCTAssertEqual(report.failedPictures, [])
    }
}
