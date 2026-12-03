/**
 * File: NewVaultPlaceTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Where New Vault offers to put a vault: Graphite's iCloud Drive folder, Graphite's folder on the device,
 *              or a picked folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import XCTest
@testable import GraphiteUI

/// Where New Vault offers to put a vault (`NewVaultPlace`): Graphite's iCloud Drive folder
/// first when iCloud is available, Graphite's folder on the device on iOS, and a picked folder.
final class NewVaultPlaceTests: XCTestCase {
    func testICloudDriveIsOfferedFirstAndChosenWhenAvailable() {
        let choices = NewVaultPlace.choices(isApplicationICloudFolderAvailable: true, selection: nil)
        XCTAssertEqual(choices.first, .applicationICloudDocuments)
        XCTAssertEqual(NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: true), .applicationICloudDocuments)
        XCTAssertEqual(choices.contains(.applicationDocuments), NewVaultPlace.offersApplicationDocuments)
    }

    func testWithoutICloudTheDeviceFolderIsChosenOnIOSAndTheMacWaitsForAFolder() {
        XCTAssertFalse(NewVaultPlace.choices(isApplicationICloudFolderAvailable: false, selection: nil).contains(.applicationICloudDocuments))
        #if os(macOS)
        XCTAssertNil(NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: false))
        XCTAssertEqual(NewVaultPlace.choices(isApplicationICloudFolderAvailable: false, selection: nil), [])
        #else
        XCTAssertEqual(NewVaultPlace.defaultPlace(isApplicationICloudFolderAvailable: false), .applicationDocuments)
        #endif
    }

    func testAPickedFolderIsListedLastUnderItsName() {
        let picked = NewVaultPlace.pickedFolder(URL(fileURLWithPath: "/Users/someone/Library/Mobile Documents/iCloud~md~obsidian/Documents", isDirectory: true))
        let choices = NewVaultPlace.choices(isApplicationICloudFolderAvailable: true, selection: picked)
        XCTAssertEqual(choices.last, picked)
        XCTAssertEqual(picked.title(deviceName: "Mac"), "Documents")
        XCTAssertEqual(NewVaultPlace.applicationICloudDocuments.title(deviceName: "iPad"), "iCloud Drive › Graphite")
        XCTAssertEqual(NewVaultPlace.applicationDocuments.title(deviceName: "iPhone"), "On My iPhone › Graphite")
    }
}
