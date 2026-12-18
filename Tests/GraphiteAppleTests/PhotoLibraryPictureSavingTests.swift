/**
 * File: PhotoLibraryPictureSavingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Adding a note's selected pictures to the photo library: each with its file's bytes and name, filed under its
 *              file's date only when it records none, and a picture that cannot be read or that the library refuses reported
 *              while the others are still added.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import XCTest
import ImageIO
import UniformTypeIdentifiers
import GraphiteCore
@testable import GraphiteApple
import GraphiteTestSupport

/// Save All Images to Photos over a photo library in memory: no test asks for access to, or adds to, the photo library of
/// the machine that runs it.
final class PhotoLibraryPictureSavingTests: XCTestCase {
    private struct UnreadableFile: Error {}

    private let firstPictureData = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
    private let secondPictureData = Data([0xFF, 0xD8, 0xFF, 0x02])
    private let thirdPictureData = Data([0x47, 0x49, 0x46, 0x03])

    /// Reads the files of `files`, each dated `fileDate`, and fails for any other path.
    private func reading(_ files: [VaultPath: Data], fileDate: Date? = nil) -> @Sendable (VaultPath) async throws -> PhotoLibraryPictureFile {
        { path in
            guard let pictureData = files[path] else { throw UnreadableFile() }
            return PhotoLibraryPictureFile(pictureData: pictureData, fileDate: fileDate)
        }
    }

    func testEachPictureIsAddedWithItsFilesBytesAndNameInOrder() async throws {
        let first = try VaultPath("Trips/beach.png"), second = try VaultPath("photo.jpg")
        let library = FakePhotoLibrary(access: .granted)
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [first, second])

        let report = await PhotoLibraryPictureSaving.add(selection, readingWith: reading([first: firstPictureData, second: secondPictureData]), to: library)

        XCTAssertEqual(report.addedPictures, [first, second])
        XCTAssertEqual(report.failedPictures, [])
        let addedPictures = await library.addedPictures
        XCTAssertEqual(addedPictures, [FakePhotoLibrary.AddedPicture(fileName: "beach.png", pictureData: firstPictureData),
                                       FakePhotoLibrary.AddedPicture(fileName: "photo.jpg", pictureData: secondPictureData)])
    }

    func testAPictureThatCannotBeReadIsReportedAndTheOthersAreStillAdded() async throws {
        let first = try VaultPath("first.png"), unreadable = try VaultPath("in iCloud.heic"), third = try VaultPath("third.gif")
        let library = FakePhotoLibrary(access: .granted)
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [first, unreadable, third])

        let report = await PhotoLibraryPictureSaving.add(selection, readingWith: reading([first: firstPictureData, third: thirdPictureData]), to: library)

        XCTAssertEqual(report.addedPictures, [first, third])
        XCTAssertEqual(report.unreadablePictures, [unreadable])
        XCTAssertEqual(report.refusedPictures, [])
        let addedFileNames = await library.addedPictures.map(\.fileName)
        XCTAssertEqual(addedFileNames, ["first.png", "third.gif"])
    }

    func testAPictureThePhotoLibraryRefusesIsReportedAndTheOthersAreStillAdded() async throws {
        let first = try VaultPath("first.png"), refused = try VaultPath("broken.webp"), third = try VaultPath("third.gif")
        let library = FakePhotoLibrary(access: .granted, refusedFileNames: ["broken.webp"])
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [first, refused, third])

        let report = await PhotoLibraryPictureSaving.add(
            selection, readingWith: reading([first: firstPictureData, refused: secondPictureData, third: thirdPictureData]), to: library)

        XCTAssertEqual(report.addedPictures, [first, third])
        XCTAssertEqual(report.refusedPictures, [refused])
        XCTAssertEqual(report.unreadablePictures, [])
    }

    func testOnlyAPictureThatRecordsNoDateIsFiledUnderItsFilesDate() async throws {
        let photo = try VaultPath("camera.jpg"), drawing = try VaultPath("Drawing.png")
        let library = FakePhotoLibrary(access: .granted)
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [photo, drawing])
        let fileDate = Date(timeIntervalSince1970: 1_600_000_000)
        let photoData = try PictureCaptureDateTests.picture(.jpeg, properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2019:05:04 13:14:15"]])
        let drawingData = try PictureCaptureDateTests.picture(.png, properties: [:])

        _ = await PhotoLibraryPictureSaving.add(selection, readingWith: reading([photo: photoData, drawing: drawingData], fileDate: fileDate), to: library)

        let addedPictures = await library.addedPictures
        XCTAssertEqual(addedPictures, [FakePhotoLibrary.AddedPicture(fileName: "camera.jpg", pictureData: photoData, creationDate: nil),
                                       FakePhotoLibrary.AddedPicture(fileName: "Drawing.png", pictureData: drawingData, creationDate: fileDate)],
                       "The photo keeps the date its bytes record, which Photos reads; the drawing takes its file's date.")
    }

    func testWhatTheSelectionLeftOutIsInTheReportAndIsNeverRead() async throws {
        let photo = try VaultPath("photo.png"), diagram = try VaultPath("diagram.svg")
        let library = FakePhotoLibrary(access: .granted)
        let selection = PhotoLibraryPictures.selection(fromResolvedEmbeds: [diagram, photo, nil])

        // Only the photo can be read: reading the diagram would report it as unreadable.
        let report = await PhotoLibraryPictureSaving.add(selection, readingWith: reading([photo: firstPictureData]), to: library)

        XCTAssertEqual(report.addedPictures, [photo])
        XCTAssertEqual(report.unsupportedPictures, [diagram])
        XCTAssertEqual(report.missingEmbedCount, 1)
        XCTAssertEqual(report.failedPictures, [])
    }
}
