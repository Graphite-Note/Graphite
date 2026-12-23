/**
 * File: NotebookPaperPicturesTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The New Notebook sheet's pictures of paper: every paper of the gallery gets its picture, also when another
 *              paper is chosen while they are being drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class NotebookPaperPicturesTests: XCTestCase {
    private let options = NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait))

    /// Choosing a paper stopped the gallery's drawing, and nothing began it again: its tiles stayed empty.
    func testAPaperChosenWhileTheGalleryIsDrawnLeavesNoTileWithoutAPicture() async throws {
        let pictures = NotebookPaperPictures()
        pictures.draw(for: options)
        pictures.draw(for: options.choosing(.squared))
        try await waitUntil("a picture of every paper") { pictures.galleryPictures.count == NotebookPaperChoice.allCases.count }
    }

    /// The sheet's view may go and come back, as in a window hidden and shown.
    func testTheGalleryIsDrawnAfterItsDrawingWasStopped() async throws {
        let pictures = NotebookPaperPictures()
        pictures.draw(for: options)
        pictures.stop()
        pictures.draw(for: options)
        try await waitUntil("a picture of every paper") { pictures.galleryPictures.count == NotebookPaperChoice.allCases.count }
    }
}
