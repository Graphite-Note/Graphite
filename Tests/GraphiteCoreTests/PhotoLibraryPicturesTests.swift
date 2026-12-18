/**
 * File: PhotoLibraryPicturesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Which of a note's embedded pictures Save All Images to Photos adds to the photo library.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 17/12/2026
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

    func testAReportStartsWithWhatTheSelectionLeftOutAndNothingTried() throws {
        let diagram = try VaultPath("diagram.svg")
        let report = PhotoLibrarySaveReport(selection: PhotoLibraryPictures.selection(fromResolvedEmbeds: [diagram, nil]))

        XCTAssertEqual(report.unsupportedPictures, [diagram])
        XCTAssertEqual(report.missingEmbedCount, 1)
        XCTAssertEqual(report.addedPictures, [])
        XCTAssertEqual(report.failedPictures, [])
    }
}
