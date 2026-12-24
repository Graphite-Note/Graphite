/**
 * File: CanvasLinkHistoryTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Undo and redo of a canvas over the paths that moves wrote into it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class CanvasLinkHistoryTests: XCTestCase {
    private func canvas(note: String, picture: String, link: String) throws -> CanvasFile {
        try CanvasFixtures.file("""
            {"nodes":[{"id":"n","type":"file","file":"\(note)","x":0,"y":0,"width":200,"height":100},
              {"id":"t","type":"text","text":"see [[\(link)|words]]","x":300,"y":0,"width":200,"height":100},
              {"id":"g","type":"group","background":"\(picture)","x":-50,"y":-50,"width":900,"height":600}]}
            """)
    }

    /// Two steps, a move of what they show, one of them undone, a second move, and all of it back and forth again.
    func testStepsBeforeAndBetweenMovesBringBackTheNewPaths() throws {
        let original = try canvas(note: "Notes/A.md", picture: "Pictures/p.png", link: "A")
        var history = CanvasLinkHistory()
        let first = try original.applying([.remove(nodeIdentifiers: ["n"], edgeIdentifiers: [])])
        let second = try first.file.applying([.remove(nodeIdentifiers: ["g"], edgeIdentifiers: [])])

        let renamedNote = try VaultPath("Notes/B.md")
        let update = try XCTUnwrap(CanvasLinkUpdate(turning: second.file, into: try second.file.applying([.setText("see [[B|words]]", nodeIdentifier: "t")]).file,
                                                    byMoving: try VaultPath("Notes/A.md"), to: renamedNote))
        var file = history.makeUpdate(update, in: second.file)
        let undoneSecond = try history.applying(second.undoPatch, madeIn: 0, isRedo: false, to: file)
        file = undoneSecond.file
        let versionOfUndoneSecond = history.version

        // The group is back, and its picture's folder is renamed.
        let written = try file.replacing(file.linkSources.filter { source in source.kind == .groupBackground }.map { source in (source, "Images/p.png") })
        file = history.makeUpdate(try XCTUnwrap(CanvasLinkUpdate(turning: file, into: written, byMoving: try VaultPath("Pictures"), to: try VaultPath("Images"))), in: file)
        XCTAssertEqual(file.data, written.data)

        let undoneFirst = try history.applying(first.undoPatch, madeIn: 0, isRedo: false, to: file)
        XCTAssertEqual(undoneFirst.file.data, try canvas(note: "Notes/B.md", picture: "Images/p.png", link: "B").data)

        let redoneFirst = try history.applying(undoneFirst.undoPatch, madeIn: history.version, isRedo: true, to: undoneFirst.file)
        XCTAssertEqual(redoneFirst.file.data, written.data)
        let redoneSecond = try history.applying(undoneSecond.undoPatch, madeIn: versionOfUndoneSecond, isRedo: true, to: redoneFirst.file)
        XCTAssertEqual(redoneSecond.file.nodes.map(\.content), [.text("see [[B|words]]")])
        let undoneAgain = try history.applying(redoneSecond.undoPatch, madeIn: history.version, isRedo: false, to: redoneSecond.file)
        XCTAssertEqual(undoneAgain.file.data, written.data)
    }

    /// A text card deleted before the rename and brought back after it linked to the old name: no card on the board held that link.
    func testACardBroughtBackAfterAMoveLinksToTheNewPlace() throws {
        func linkBroughtBack(_ link: String, moving oldPath: String, to newPath: String, isFolder: Bool = false,
                             isOldNameFree: Bool = true, isNewNameUnique: Bool = true) throws -> String? {
            let original = try canvas(note: "Else.md", picture: "p.png", link: link)
            let deletion = try original.applying([.remove(nodeIdentifiers: ["t"], edgeIdentifiers: [])])
            var history = CanvasLinkHistory()
            let names = CanvasLinkUpdate.NamesAfterMove(canvasPath: try VaultPath("Boards/Board.canvas"), isFolder: isFolder,
                                                            isOldNameFree: isOldNameFree, isNewNameUnique: isNewNameUnique)
            let update = try XCTUnwrap(CanvasLinkUpdate(turning: deletion.file, into: deletion.file, byMoving: try VaultPath(oldPath),
                                                               to: try VaultPath(newPath), names: names))
            let undone = try history.applying(deletion.undoPatch, madeIn: 0, isRedo: false, to: history.makeUpdate(update, in: deletion.file))
            guard case .text(let text)? = undone.file.node(withIdentifier: "t")?.content else { return nil }
            return try NoteLinkScanner.links(in: text).first?.target
        }
        XCTAssertEqual(try linkBroughtBack("Notes/A", moving: "Notes/A.md", to: "Notes/B.md"), "Notes/B")
        XCTAssertEqual(try linkBroughtBack("Notes/A#Head", moving: "Notes", to: "Work/Notes", isFolder: true), "Work/Notes/A#Head")
        XCTAssertEqual(try linkBroughtBack("Notes", moving: "Notes", to: "Work", isFolder: true), "Notes", "A note beside the folder.")
        XCTAssertEqual(try linkBroughtBack("a", moving: "Notes/A.md", to: "Notes/B.md"), "B")
        XCTAssertEqual(try linkBroughtBack("A", moving: "Notes/A.md", to: "Notes/B.md", isNewNameUnique: false), "Notes/B")
        XCTAssertEqual(try linkBroughtBack("A", moving: "Notes/A.md", to: "Notes/B.md", isOldNameFree: false), "A", "It may mean the other one.")
        XCTAssertEqual(try linkBroughtBack("Alpha", moving: "Notes/A.md", to: "Notes/B.md"), "Alpha")
    }

    func testAnotherAppsChangeIsNoMove() throws {
        let previous = try canvas(note: "A.md", picture: "p.png", link: "A")
        let oldPath = try VaultPath("A.md"), newPath = try VaultPath("B.md")
        let movedAndRecolored = try canvas(note: "B.md", picture: "p.png", link: "B").applying([.setNodeColor(.preset(2), nodeIdentifiers: ["t"])]).file
        XCTAssertNil(CanvasLinkUpdate(turning: previous, into: movedAndRecolored, byMoving: oldPath, to: newPath))
        XCTAssertNil(CanvasLinkUpdate(turning: previous, into: previous, byMoving: oldPath, to: newPath), "The person chose to leave the links.")
        XCTAssertNotNil(CanvasLinkUpdate(turning: previous, into: try canvas(note: "B.md", picture: "p.png", link: "B"), byMoving: oldPath, to: newPath))
    }
}
