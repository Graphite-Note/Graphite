/**
 * File: LibraryGridKeysTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The library's grid with a keyboard, as the Finder's icon view: where the arrow keys take the highlight,
 *              ⇧ with an arrow extending it from the anchor, type-select's matching and pause, and the column count.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class LibraryGridKeysTests: XCTestCase {
    private func paths(_ names: String...) throws -> [VaultPath] { try names.map(VaultPath.init) }

    func testTheArrowsMoveAcrossARowAndBetweenRowsAndStopAtTheEdges() {
        // Seven tiles in three columns: rows 0 1 2 / 3 4 5 / 6.
        XCTAssertEqual(LibraryGridMove.target(from: nil, direction: .down, count: 7, columnCount: 3), 0, "Nothing highlighted: the first tile.")
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .right, count: 7, columnCount: 3), 2)
        XCTAssertEqual(LibraryGridMove.target(from: 2, direction: .right, count: 7, columnCount: 3), 3, "Right at a row's end goes on to the next row.")
        XCTAssertEqual(LibraryGridMove.target(from: 0, direction: .left, count: 7, columnCount: 3), 0)
        XCTAssertEqual(LibraryGridMove.target(from: 6, direction: .right, count: 7, columnCount: 3), 6)
        XCTAssertEqual(LibraryGridMove.target(from: 4, direction: .up, count: 7, columnCount: 3), 1)
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .up, count: 7, columnCount: 3), 1, "The top row stays.")
        XCTAssertEqual(LibraryGridMove.target(from: 1, direction: .down, count: 7, columnCount: 3), 4)
        XCTAssertEqual(LibraryGridMove.target(from: 5, direction: .down, count: 7, columnCount: 3), 6, "Down over a shorter last row reaches its last tile.")
        XCTAssertEqual(LibraryGridMove.target(from: 6, direction: .down, count: 7, columnCount: 3), 6, "The last row stays.")
        XCTAssertNil(LibraryGridMove.target(from: nil, direction: .right, count: 0, columnCount: 3), "An empty folder has nothing to reach.")
    }

    func testTheColumnCountIsWhatTheAdaptiveGridFits() {
        // 140 pt tiles, 20 pt apart, inside 20 pt of padding: 3 fit in 500, 2 in 499.
        XCTAssertEqual(LibraryGridMove.columnCount(width: 500, padding: 20, minimumColumnWidth: 140, spacing: 20), 3)
        XCTAssertEqual(LibraryGridMove.columnCount(width: 499, padding: 20, minimumColumnWidth: 140, spacing: 20), 2)
        XCTAssertEqual(LibraryGridMove.columnCount(width: 0, padding: 20, minimumColumnWidth: 140, spacing: 20), 1)
    }

    func testAnArrowHighlightsTheTileItReachesAloneAndShiftExtendsFromTheAnchor() throws {
        let shown = try paths("A.md", "B.md", "C.md", "D.md", "E.md", "F.md")
        var selection = LibrarySelection()
        selection.move(.right, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[0]], "Nothing highlighted: the first tile.")
        XCTAssertFalse(selection.isSelecting, "The highlight is not the Select mode with its bar.")
        selection.apply(.replace, to: shown[1], among: shown)
        selection.move(.down, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[4]])

        selection.move(.left, extending: true, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, Set(shown[3...4]))
        selection.move(.up, extending: true, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, Set(shown[0...4]), "⇧↑ from D reaches A: every tile from A to the anchor E.")
        selection.move(.right, extending: false, among: shown, columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[1]], "A plain arrow moves on from the tile last reached, alone.")
    }

    func testTypeSelectFindsTheFirstNameThatBeginsWithWhatWasTypedAndForgetsItAfterAPause() {
        let names = ["Lecture 1", "Lab", "écoute", "Notes"]
        var typeSelect = LibraryTypeSelect()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(LibraryTypeSelect.match(typeSelect.type("l", at: start), in: names), 0)
        XCTAssertEqual(LibraryTypeSelect.match(typeSelect.type("a", at: start.addingTimeInterval(0.3)), in: names), 1, "“la” is Lab.")
        XCTAssertEqual(typeSelect.type("e", at: start.addingTimeInterval(2)), "e", "A pause starts a new name.")
        XCTAssertEqual(LibraryTypeSelect.match("E", in: names), 2, "Case and accents are ignored.")
        XCTAssertNil(LibraryTypeSelect.match("z", in: names))
        XCTAssertNil(LibraryTypeSelect.match("", in: names))
    }

    func testTheHighlightKeepsOnlyListedTilesAndForgetsWhereTheKeysMovedFrom() throws {
        let shown = try paths("A.md", "B.md", "C.md")
        var selection = LibrarySelection()
        selection.apply(.replace, to: shown[2], among: shown)
        selection.keepListed(Array(shown[0...1]))
        XCTAssertEqual(selection.chosenCount, 0)
        XCTAssertNil(selection.focusPath)
        selection.move(.right, extending: false, among: Array(shown[0...1]), columnCount: 3)
        XCTAssertEqual(selection.chosenPaths, [shown[0]], "A moved or deleted tile leaves the keys to start over.")
    }

    func testReturnRenamesTheOneChosenTileNotTheOneJustTakenOutOfTheChoice() throws {
        let shown = try paths("A.md", "B.md", "C.md")
        var selection = LibrarySelection()
        XCTAssertNil(selection.onlyChosenPath(in: shown))
        selection.apply(.replace, to: shown[0], among: shown)
        selection.apply(.toggle, to: shown[1], among: shown)
        XCTAssertNil(selection.onlyChosenPath(in: shown), "Two tiles are not renamed at once.")
        selection.apply(.toggle, to: shown[1], among: shown)

        XCTAssertEqual(selection.focusPath, shown[1], "The keys go on from the tile clicked last.")
        XCTAssertEqual(selection.onlyChosenPath(in: shown), shown[0])
        XCTAssertNil(selection.onlyChosenPath(in: Array(shown[1...2])), "A tile not listed has no name to edit.")
    }

    /// HUNT-630: with Caps Lock on, Return did not rename and letters found nothing; nor did the number pad's digits.
    func testCapsLockAndTheNumberPadAreNoModifierKeysHeldDown() {
        XCTAssertTrue(EventModifiers.capsLock.heldModifierKeys.isEmpty)
        XCTAssertTrue(EventModifiers.numericPad.heldModifierKeys.isEmpty)
        XCTAssertEqual(EventModifiers([.capsLock, .shift, .command]).heldModifierKeys, [.shift, .command])
    }

    @MainActor func testARenameEndsWithItsTileSoTheKeysWorkInTheNextFolder() throws {
        let naming = LibraryTileNaming()
        let lecture = try VaultPath("Course/Lecture.md"), exercises = try VaultPath("Course/Exercises.md")
        naming.renamingPath = lecture
        naming.keepListed([exercises, lecture])
        XCTAssertEqual(naming.renamingPath, lecture, "A new listing with the file leaves its name being edited.")

        naming.keepListed([])

        XCTAssertNil(naming.renamingPath, "The folder was left: no field is open any more.")
    }

    /// What was typed under a tile was lost when another tile's rename began, or another vault opened, with the field open.
    @MainActor func testANameBeingTypedUnderATileIsKeptWhenItsFieldGoes() async throws {
        let naming = LibraryTileNaming()
        let lecture = try VaultPath("Lecture.md"), exercises = try VaultPath("Exercises.md")
        naming.listedPaths = { [exercises, lecture] }
        var renames: [String] = []
        func renaming(of path: VaultPath) -> LibraryTileRenaming {
            let entry = VaultEntry(path: path, isDirectory: false, size: 0, modified: Date(timeIntervalSinceReferenceDate: 0))
            return naming.renaming(of: entry, namesInFolder: ["Exercises.md", "Lecture.md"], rename: { path, name in
                renames.append(path.rawValue + " to " + name)
            }, ended: { _ in })
        }
        XCTAssertTrue(naming.beginNaming(.rename(lecture)))
        let lectureField = renaming(of: lecture)
        lectureField.typedNameDidChange("Lecture 1")

        XCTAssertTrue(naming.beginNaming(.rename(exercises)))
        lectureField.finish(.rename(lecture, to: "Lecture 1")) // The field says so too as it leaves the screen.
        XCTAssertEqual(naming.renamingPath, exercises)
        renaming(of: exercises).typedNameDidChange("Exercises 1")
        await naming.keepNameBeingTyped()

        XCTAssertNil(naming.renamingPath)
        XCTAssertEqual(renames, ["Lecture.md to Lecture 1", "Exercises.md to Exercises 1"])
        await naming.keepNameBeingTyped()
        XCTAssertEqual(renames.count, 2, "A name is kept once.")
    }
}
