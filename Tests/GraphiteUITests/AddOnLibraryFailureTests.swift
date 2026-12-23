/**
 * File: AddOnLibraryFailureTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Checks which reason an add-on download failure is given.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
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
