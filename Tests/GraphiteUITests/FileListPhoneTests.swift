/**
 * File: FileListPhoneTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The iPhone's file list: names without .md, the delete policy and Undo bar, the pull-down's stages, the widths of the tabs and the
 *              shared New flow.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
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
        XCTAssertNil(gesture.update(pull: 0, isFingerDown: true, at: .seconds(0)))
        XCTAssertNil(gesture.update(pull: 40, isFingerDown: true, at: .seconds(1)))
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 100, isFingerDown: true, at: .seconds(2)))
        XCTAssertEqual(gesture.stage, .search)
        XCTAssertEqual(gesture.update(pull: 100, isFingerDown: false, at: .seconds(3)), .search)
    }

    func testPullingMuchFurtherMakesANewNote() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .seconds(0))
        _ = gesture.update(pull: 120, isFingerDown: true, at: .seconds(1))
        _ = gesture.update(pull: 210, isFingerDown: true, at: .seconds(2))
        XCTAssertEqual(gesture.stage, .newNote)
        XCTAssertEqual(gesture.update(pull: 210, isFingerDown: false, at: .seconds(3)), .newNote)
    }

    func testAQuickPullPastSearchStillSearches() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .zero)
        _ = gesture.update(pull: 100, isFingerDown: true, at: .milliseconds(100))
        _ = gesture.update(pull: 160, isFingerDown: true, at: .milliseconds(200))
        XCTAssertEqual(gesture.stage, .newNote, "The hint already offers a new note.")
        XCTAssertEqual(gesture.update(pull: 170, isFingerDown: false, at: .milliseconds(300)), .search,
                       "The finger lifted before those words could be read, so no note is made.")
    }

    func testANewNoteGivenUpAndReachedAgainIsHeldFromTheSecondTime() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .zero)
        _ = gesture.update(pull: 160, isFingerDown: true, at: .milliseconds(100))
        _ = gesture.update(pull: 90, isFingerDown: true, at: .milliseconds(500))
        _ = gesture.update(pull: 160, isFingerDown: true, at: .milliseconds(900))
        XCTAssertEqual(gesture.update(pull: 160, isFingerDown: false, at: .milliseconds(1000)), .search)
    }

    func testAShortPullDoesNothing() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .seconds(0))
        _ = gesture.update(pull: 60, isFingerDown: true, at: .seconds(1))
        XCTAssertNil(gesture.update(pull: 60, isFingerDown: false, at: .seconds(2)))
    }

    func testAPullGivenUpBeforeLettingGoDoesNothing() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .seconds(0))
        _ = gesture.update(pull: 130, isFingerDown: true, at: .seconds(1))
        _ = gesture.update(pull: 20, isFingerDown: true, at: .seconds(2))
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 20, isFingerDown: false, at: .seconds(3)))
    }

    func testADragThatBeganBelowTheTopNeverFires() {
        var gesture = PullDownGesture()
        // The finger landed while the list still bounced back from a flick: not a pull from the top.
        _ = gesture.update(pull: 30, isFingerDown: true, at: .seconds(0))
        _ = gesture.update(pull: 150, isFingerDown: true, at: .seconds(1))
        XCTAssertEqual(gesture.stage, .resting)
        XCTAssertNil(gesture.update(pull: 150, isFingerDown: false, at: .seconds(2)))
    }

    func testTheBounceAfterAFlickWithNoFingerDownNeverFires() {
        var gesture = PullDownGesture()
        XCTAssertNil(gesture.update(pull: 120, isFingerDown: false, at: .seconds(0)))
        XCTAssertNil(gesture.update(pull: 0, isFingerDown: false, at: .seconds(1)))
    }

    func testAStageIsKeptAFewPointsBelowItsThreshold() {
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 5, keeping: .resting), .resting)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 5, keeping: .search), .search)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.searchDistance - 40, keeping: .search), .resting)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.newNoteDistance - 5, keeping: .newNote), .newNote)
        XCTAssertEqual(PullDownGesture.stage(forPull: PullDownGesture.newNoteDistance - 5, keeping: .search), .search)
    }

    /// The hint went back to its first words the moment the finger let go, while it was still on screen (IOS-18).
    func testTheHintKeepsItsWordsWhileTheListGoesBack() {
        var gesture = PullDownGesture()
        _ = gesture.update(pull: 0, isFingerDown: true, at: .seconds(0))
        _ = gesture.update(pull: 80, isFingerDown: true, at: .seconds(1))
        XCTAssertEqual(gesture.hintStage, .search)
        XCTAssertEqual(gesture.update(pull: 80, isFingerDown: false, at: .seconds(2)), .search)
        XCTAssertEqual(gesture.stage, .resting)
        _ = gesture.update(pull: 30, isFingerDown: false, at: .seconds(3))
        XCTAssertEqual(gesture.hintStage, .search)
        _ = gesture.update(pull: 0, isFingerDown: true, at: .seconds(4))
        XCTAssertEqual(gesture.hintStage, .resting, "A new pull starts with the first words.")
    }

    // MARK: Deleting

    func testAPhoneDeletesFromTheFileListAtOnceUnlessItDeletesForGood() {
        for method in [DeletionMethod.systemTrash, .vaultTrash] {
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: true), "\(method)")
        }
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: true, undoIsVisible: true))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: false, undoIsVisible: true))
    }

    /// Found in the review of 2026-12-03: on iCloud Drive or a file provider the system's trash is out of Graphite's reach, so
    /// a swipe deleted the item with only a notice and no Undo.
    func testAPhoneAsksFirstBeforeDeletingIntoATrashItCannotUndoFrom() {
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: false))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: true))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: false, undoIsVisible: true, trashIsUndoable: false),
                       "Confirm file deletion, switched off, is kept.")
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .vaultTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: false),
                       "The vault's own trash is the vault's folder: Undo reaches it wherever the vault lives.")
    }

    func testTheSystemTrashIsUndoneOnlyForAVaultInTheAppsOwnFolder() {
        let home = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/1234")
        func canUndo(_ vault: String) -> Bool {
            VaultTrashReach.systemTrashCanBeUndone(vaultFolder: URL(fileURLWithPath: vault), applicationHome: home)
        }
        XCTAssertTrue(canUndo("/private/var/mobile/Containers/Data/Application/1234/Documents/Recipes"))
        XCTAssertFalse(canUndo("/private/var/mobile/Containers/Data/Application/12345/Documents/Recipes"), "Another folder that starts with the same letters.")
        XCTAssertFalse(canUndo("/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Recipes"), "iCloud Drive.")
        XCTAssertFalse(canUndo("/private/var/mobile/Containers/Data/Application/1234/Library/Mobile Documents/iCloud~app/Documents/Recipes"),
                       "iCloud Drive's folder even where it sits in the app's own.")
        XCTAssertFalse(canUndo("/private/var/mobile/Library/CloudStorage/Dropbox/Recipes"), "A file provider.")
        XCTAssertFalse(canUndo("/private/var/mobile/Library/LiveFiles/com.apple.filesystems.smbclientd/share/Recipes"), "A network share.")
        XCTAssertFalse(canUndo("/private/var/mobile/Containers/Shared/AppGroup/ABCD/File Provider Storage/Recipes"), "A file provider's own storage.")
        XCTAssertFalse(canUndo("/private/var/mobile/Containers/Data/Application/9999/Documents/Recipes"), "Another app's folder.")
    }

    func testAPhoneKeepsTheConfirmationWhereTheUndoBarIsNotOnScreen() {
        for method in DeletionMethod.allCases {
            XCTAssertTrue(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: false), "\(method)")
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: false, undoIsVisible: false), "\(method)")
        }
    }

    /// The iPad's sidebar has the Undo bar too: its cases are in `FileUndoOnPadTests`.
    func testTheIPadKeepsConfirmFileDeletionWhereNoUndoBarIsVisible() {
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, undoIsVisible: false))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: false, undoIsVisible: false))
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

    func testANewOfferReplacesTheOldOne() throws {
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

    // MARK: Tabs

    /// iPhone Duo's sidebar (2026-12-24): the wide names get their room, the others share what is left, and the row ends
    /// where it should.
    func testTabsAreAsWideAsTheirNamesAndOtherwiseEven() {
        let narrow = FileListPhoneTabLayout.tabWidths(needed: [48, 48, 64, 68, 56], available: 287)
        XCTAssertEqual(narrow, [49.5, 49.5, 64, 68, 56])
        XCTAssertEqual(FileListPhoneTabLayout.tabWidths(needed: [48, 48, 64, 68, 56], available: 370), [74, 74, 74, 74, 74])
        XCTAssertEqual(FileListPhoneTabLayout.tabWidths(needed: [], available: 370), [])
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
