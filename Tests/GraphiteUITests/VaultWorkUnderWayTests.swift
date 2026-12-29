/**
 * File: VaultWorkUnderWayTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: What quitting waits for while a window moves, renames and copies files, and what it was asked about
 *              before deleting.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class VaultWorkUnderWayTests: XCTestCase {
    private let workUnderWay = VaultWorkUnderWay()

    func testNothingUnderWayHoldsUpNothing() {
        XCTAssertTrue(workUnderWay.isEmpty)
        XCTAssertFalse(workUnderWay.wouldBeCutOff)
    }

    func testAChangeOnlyAskedForIsWaitedForButLosesNothing() async {
        await workUnderWay.changesAskedFor.including {
            XCTAssertFalse(workUnderWay.isEmpty)
            XCTAssertFalse(workUnderWay.wouldBeCutOff)
        }
        XCTAssertTrue(workUnderWay.isEmpty)
    }

    func testFilesBeingChangedCountAsAskedForToo() async {
        let outcome = await workUnderWay.changingFiles(in: nil) {
            XCTAssertFalse(workUnderWay.changesAskedFor.isEmpty)
            XCTAssertFalse(workUnderWay.changesOfFiles.isEmpty)
            XCTAssertTrue(workUnderWay.wouldBeCutOff)
            return "written"
        }
        XCTAssertEqual(outcome, "written")
        XCTAssertTrue(workUnderWay.isEmpty)
        XCTAssertFalse(workUnderWay.wouldBeCutOff)
    }

    func testACopyWouldBeCutOff() async {
        await workUnderWay.copies.including {
            XCTAssertFalse(workUnderWay.isEmpty)
            XCTAssertTrue(workUnderWay.wouldBeCutOff)
        }
    }

    func testAnotherVaultIsAskedAboutNoneOfTheDeletions() throws {
        let questions = DeletionQuestions()
        let picture = try VaultPath("Picture.png"), note = try VaultPath("Note.md")
        questions.item = note
        questions.chosenItems = [note, picture]
        questions.picture = PictureDeletionQuestion(picture: picture, note: note, otherNoteCount: nil)
        questions.forgetVault()
        XCTAssertNil(questions.item)
        XCTAssertNil(questions.chosenItems)
        XCTAssertNil(questions.picture)
    }
}
