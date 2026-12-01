/**
 * File: FileListPhoneTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The iPhone's file list: names without .md, the delete policy and Undo bar, the pull-down's stages and the shared New flow.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

/// The phone's file list: the pull down from its top, what deleting asks, and the sentences of the undo bar.
@MainActor
final class FileListPhoneTests: XCTestCase {
    // MARK: Pull down

    func testPullingFarEnoughFromTheTopAndLettingGoSearches() {
        var gesture = PullDownGesture()
        XCTAssertNil(gesture.update(pull: 0, isFingerDown: true))
        XCTAssertNil(gesture.update(pull: 40, isFingerDown: true))
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 100, isFingerDown: true))
        XCTAssertEqual(gesture.stage, .search)
        XCTAssertEqual(gesture.update(pull: 100, isFingerDown: false), .search)
    }

    func testPullingMuchFurtherMakesANewNote() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true)
        _ = gesture.update(pull: 120, isFingerDown: true)
        _ = gesture.update(pull: 210, isFingerDown: true)
        XCTAssertEqual(gesture.stage, .newNote)
        XCTAssertEqual(gesture.update(pull: 210, isFingerDown: false), .newNote)
    }

    func testAShortPullDoesNothing() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true)
        _ = gesture.update(pull: 60, isFingerDown: true)
        XCTAssertNil(gesture.update(pull: 60, isFingerDown: false))
    }

    func testAPullGivenUpBeforeLettingGoDoesNothing() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true)
        _ = gesture.update(pull: 130, isFingerDown: true)
        _ = gesture.update(pull: 20, isFingerDown: true)
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 20, isFingerDown: false))
    }

    func testADragThatBeganBelowTheTopNeverFires() {
        var gesture = PullDownGesture()
        // The finger landed while the list still bounced back from a flick: not a pull from the top.
        _ = gesture.update(pull: 30, isFingerDown: true)
        _ = gesture.update(pull: 150, isFingerDown: true)
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 150, isFingerDown: false))
    }

    func testTheBounceAfterAFlickWithNoFingerDownNeverFires() {
        var gesture = PullDownGesture()
        XCTAssertNil(gesture.update(pull: 120, isFingerDown: false))
        XCTAssertNil(gesture.update(pull: 0, isFingerDown: false))
    }

    func testAStageIsKeptAFewPointsBelowItsThreshold() {
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 5, keeping: .resting), .resting)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 5, keeping: .search), .search)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 40, keeping: .search), .resting)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.newNoteDistance - 5, keeping: .newNote), .newNote)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.newNoteDistance - 5, keeping: .search), .search)
    }

    // MARK: Deleting

    func testAPhoneDeletesFromTheFileListAtOnceUnlessItDeletesForGood() {
        for method in [DeletionMethod.systemTrash, .vaultTrash] {
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, device: .phone, undoIsVisible: true), "\(method)")
        }
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: true, device: .phone, undoIsVisible: true))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: false, device: .phone, undoIsVisible: true))
    }

    func testAPhoneKeepsTheConfirmationWhereTheUndoBarIsNotOnScreen() {
        for method in DeletionMethod.allCases {
            XCTAssertTrue(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, device: .phone, undoIsVisible: false), "\(method)")
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: false, device: .phone, undoIsVisible: false), "\(method)")
        }
    }

    func testTheIPadAndTheMacKeepConfirmFileDeletion() {
        for device in [SettingsDevice.pad, .mac] {
            for undoIsVisible in [true, false] {
                XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, device: device, undoIsVisible: undoIsVisible))
                XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: false, device: device, undoIsVisible: undoIsVisible))
            }
        }
    }

    // MARK: Undo

    func testTheUndoBarSaysWhatHappened() throws {
        let location = URL(fileURLWithPath: "/tmp/trash/Note.md")
        XCTAssertEqual(FileUndoAction.deletion(path: try VaultPath("Notes/Note.md"), removedFiles: [], trashedLocation: location).message, "Deleted “Note”")
        XCTAssertEqual(FileUndoAction.move(from: try VaultPath("Notes/Old.md"), to: try VaultPath("Notes/New.md")).message,
                       "Renamed “Old” to “New”")
        XCTAssertEqual(FileUndoAction.move(from: try VaultPath("Notes/Old.md"), to: try VaultPath("Archive/Old.md")).message, "Moved “Old” to Archive")
        XCTAssertEqual(FileUndoAction.move(from: try VaultPath("Notes/Old.md"), to: try VaultPath("Old.md")).message, "Moved “Old” to the vault")
    }

    func testANewOfferReplacesTheOldOneAndNothingElseRemovesIt() throws {
        let model = FileUndoModel()
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        let first = model.offer?.id
        model.present(.move(from: try VaultPath("B.md"), to: try VaultPath("C.md")))
        XCTAssertNotEqual(model.offer?.id, first)
        XCTAssertEqual(model.offer?.message, "Renamed “B” to “C”")
        model.clear()
        XCTAssertNil(model.offer)
    }

    func testTakingAMoveBackDoesNotOfferToUndoItself() throws {
        let model = FileUndoModel()
        model.isUndoing = true
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        XCTAssertNil(model.offer)
    }

    // MARK: Icons

    func testEachKindOfFileHasItsOwnIcon() throws {
        func symbol(_ rawPath: String, isDirectory: Bool = false) throws -> String {
            VaultEntry(path: try VaultPath(rawPath), isDirectory: isDirectory, size: 0, modified: .distantPast).listSymbol
        }
        XCTAssertEqual(try symbol("Notes", isDirectory: true), "folder")
        XCTAssertEqual(try symbol("Notes/Idea.md"), "doc.text")
        XCTAssertEqual(try symbol("Slides.pdf"), "doc.richtext")
        XCTAssertEqual(try symbol("Picture.png"), "photo")
        XCTAssertEqual(try symbol("Table.base"), "tablecells")
    }
}
