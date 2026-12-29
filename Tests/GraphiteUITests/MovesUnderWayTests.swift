/**
 * File: MovesUnderWayTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: An item is marked while it moves, the message comes only for a move that takes a moment, and moves
 *              by others are followed in turn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MovesUnderWayTests: XCTestCase {
    private final class ShownMessages {
        var shown: [String] = []
        var removed: [String] = []
    }

    private let clock = ManualClock()
    private let messages = ShownMessages()

    private func makeMoves() -> MovesUnderWay {
        MovesUnderWay(clock: clock, showMessage: { [messages] message in messages.shown.append(message) },
                      removeMessage: { [messages] message in messages.removed.append(message) })
    }

    func testAnItemIsMarkedOnlyWhileItMoves() async throws {
        let moves = makeMoves(), path = try VaultPath("Notes/Lecture.md")
        let outcome = await moves.including(path) {
            XCTAssertEqual(moves.paths, [path])
            return "moved"
        }
        XCTAssertEqual(outcome, "moved")
        XCTAssertTrue(moves.paths.isEmpty)
        XCTAssertTrue(messages.shown.isEmpty, "A quick move says nothing.")
    }

    func testALongMoveSaysSoAndTakesTheMessageBack() async throws {
        let moves = makeMoves()
        let stopShowing = moves.startShowingProgress(of: try VaultPath("Notes/Lecture.md"))
        try await clock.awaitPendingSleepers()
        clock.advance(by: .seconds(1))
        try await waitUntil("the message shows") { self.messages.shown == ["Moving “Lecture.md”…"] }
        stopShowing()
        XCTAssertEqual(messages.removed, ["Moving “Lecture.md”…"])
    }

    // MARK: Moves by others

    func testAMoveIsFollowedOnlyOnceTheOneBeforeHasBeen() async throws {
        let outsideMoves = OutsideMoves(clock: clock)
        let (firstFollowed, letFirstEnd) = AsyncStream.makeStream(of: Void.self)
        var followed: [String] = [], begun: [String] = []
        let first = Task {
            await outsideMoves.inTurn {
                begun.append("first")
                for await _ in firstFollowed {}
                followed.append("first")
            }
        }
        try await waitUntil("the first is being followed") { begun == ["first"] }
        let second = Task { await outsideMoves.inTurn { followed.append("second") } }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(followed, [])
        letFirstEnd.finish()
        await first.value
        await second.value
        XCTAssertEqual(followed, ["first", "second"])
    }

    func testAMoveThatLedNowhereIsGoneOnWithUntilTheVaultIsLeft() throws {
        let outsideMoves = OutsideMoves(clock: clock)
        let old = try VaultPath("Old.md"), between = try VaultPath("Between.md"), new = try VaultPath("New.md")
        let reported = UnfollowedMoves.Move(oldPath: between, newPath: new)
        outsideMoves.remember(UnfollowedMoves.Move(oldPath: old, newPath: between))
        XCTAssertEqual(outsideMoves.ways(goingOnWith: reported), [UnfollowedMoves.Move(oldPath: old, newPath: new), reported])

        outsideMoves.remember(UnfollowedMoves.Move(oldPath: old, newPath: between))
        outsideMoves.forgetVault()
        XCTAssertEqual(outsideMoves.ways(goingOnWith: reported), [reported])
    }
}
