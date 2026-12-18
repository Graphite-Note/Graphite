/**
 * File: PhotoLibrarySaveWordingTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The sentences of Save All Images to Photos, as the iPhone simulator showed them on 2026-12-18, and the
 *              notice banner that shows them keeping a one-line notice at the Dismiss button's height.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class PhotoLibrarySaveWordingTests: XCTestCase {
    /// A note with a JPEG, a PNG drawing, an SVG, the JPEG again and a missing picture.
    func testTheBannerAfterASaveSaysHowManyWentAndWhatWasLeftOut() throws {
        let photo = try VaultPath("Attachments/Sunset trip.jpg"), drawing = try VaultPath("Drawings/Drawing 2026-12-18.png")
        let diagram = try VaultPath("Drawings/Diagram.svg")
        var report = PhotoLibrarySaveReport(selection: PhotoLibraryPictures.selection(fromResolvedEmbeds: [photo, drawing, diagram, photo, nil]))
        report.addedPictures = [photo, drawing]

        XCTAssertEqual(PhotoLibrarySaveWording.notice(for: report),
                       "Saved 2 images to Photos. Photos takes no SVG images, so “Diagram.svg” was left out. 1 embed names no file in the vault.")
        XCTAssertNil(PhotoLibrarySaveWording.failureMessage(for: report))
    }

    /// A note whose only picture is an SVG says once why nothing went.
    func testANoteWithOnlySVGImagesSaysNothingWasSavedAndWhy() throws {
        let diagram = try VaultPath("Drawings/Diagram.svg")
        XCTAssertEqual(PhotoLibrarySaveWording.nothingToSaveNotice(for: PhotoLibraryPictures.selection(fromResolvedEmbeds: [diagram])),
                       "Nothing was saved to Photos. Photos takes no SVG images, so “Diagram.svg” was left out.")
        XCTAssertEqual(PhotoLibrarySaveWording.nothingToSaveNotice(for: PhotoLibraryPictures.selection(fromResolvedEmbeds: [nil, nil])),
                       "This note embeds no images. 2 embeds name no file in the vault.")
    }

    /// The alerts name the failed images, the first five of them, and say where to allow access.
    func testTheAlertsNameTheFailedImagesAndWhereToAllowAccess() throws {
        let paths = try (1...7).map { number in try VaultPath("photo \(number).heic") }
        var report = PhotoLibrarySaveReport(selection: PhotoLibraryPictures.selection(fromResolvedEmbeds: paths))
        report.refusedPictures = paths

        XCTAssertEqual(PhotoLibrarySaveWording.failureMessage(for: report),
                       "Photos did not take “photo 1.heic”, “photo 2.heic”, “photo 3.heic”, “photo 4.heic”, “photo 5.heic” and 2 more.")
        XCTAssertEqual(PhotoLibrarySaveWording.accessMessage(refusedAs: .refused),
                       "Graphite may not add images to your photo library. Allow it in Settings › Privacy & Security › Photos › Graphite.")
    }

    #if os(macOS)
    /// The room under a notice's last line leaves a one-line banner as tall as before it was added: the Dismiss button's
    /// height and the banner's outer margins.
    func testAOneLineNoticeKeepsTheBannerAtTheDismissButtonsHeight() {
        let banner = NSHostingView(rootView: NoticeBanner(notice: .constant("Moved to the vault's trash.")).frame(width: 560))
        banner.layoutSubtreeIfNeeded()
        XCTAssertEqual(banner.fittingSize.height, GraphiteChrome.minimumTarget + 2 * 12, accuracy: 0.5)
    }
    #endif
}
