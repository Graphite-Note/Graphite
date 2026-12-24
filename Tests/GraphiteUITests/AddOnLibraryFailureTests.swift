/**
 * File: AddOnLibraryFailureTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Checks which reason an add-on download failure is given, and that a failure ends the download.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import XCTest
import GraphiteApple
@testable import GraphiteUI

/// HUNT-233: errors other than four network ones fell to "could not be saved on this device", which blames local storage.
@MainActor
final class AddOnLibraryFailureTests: XCTestCase {
    func testEveryNetworkErrorIsAFailedConnection() {
        let networkCodes: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
                                             .dnsLookupFailed, .dataNotAllowed, .secureConnectionFailed, .internationalRoamingOff, .callIsActive]
        for code in networkCodes {
            XCTAssertEqual(AddOnLibrary.failure(for: URLError(code)), .noConnection, "\(code.rawValue)")
        }
    }

    /// A button of the Guide pressed before the failure still opened the vault once another button's download arrived.
    func testAFailureEndsTheDownloadAButtonWaitsFor() {
        XCTAssertTrue(AddOnPackState.failed(.noConnection).endsDownload)
        XCTAssertTrue(AddOnPackState.downloaded.endsDownload)
        XCTAssertFalse(AddOnPackState.checking.endsDownload)
        XCTAssertFalse(AddOnPackState.downloading.endsDownload)
        XCTAssertFalse(AddOnPackState.notDownloaded.endsDownload, "The state between a look at the app's own copy and the download.")
    }

    func testFileErrorsStayCouldNotSave() {
        XCTAssertEqual(AddOnLibrary.failure(for: CocoaError(.fileWriteOutOfSpace)), .couldNotSave)
        XCTAssertEqual(AddOnLibrary.failure(for: CocoaError(.fileWriteNoPermission)), .couldNotSave)
    }

    /// `URLSession` gives a full disk as a `URLError`, which read "could not connect to the internet".
    func testADownloadThisDeviceCouldNotWriteIsNotAFailedConnection() {
        for code in [URLError.Code.cannotCreateFile, .cannotOpenFile, .cannotCloseFile, .cannotWriteToFile, .cannotRemoveFile, .cannotMoveFile] {
            XCTAssertEqual(AddOnLibrary.failure(for: URLError(code)), .couldNotSave, "\(code.rawValue)")
        }
    }

    func testTheStoresOwnErrorsKeepTheirReasons() {
        XCTAssertEqual(AddOnLibrary.failure(for: AddOnPackStore.InstallError.fileDoesNotMatch(fileName: "a.png")), .damagedFile)
        XCTAssertEqual(AddOnLibrary.failure(for: AddOnPackStore.InstallError.unexpectedResponse(fileName: "a.png", statusCode: 404)), .serverRefused)
    }
}
