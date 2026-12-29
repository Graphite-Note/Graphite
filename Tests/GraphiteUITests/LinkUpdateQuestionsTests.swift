/**
 * File: LinkUpdateQuestionsTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: One question about links at a time: what waits behind it, what the answer runs, and how whoever
 *              asked for a move hears its end.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// The questions alone: no workspace, and no file is moved.
@MainActor
final class LinkUpdateQuestionsTests: XCTestCase {
    private let questions = LinkUpdateQuestions()

    private func request(_ path: String, to destination: String) throws -> RequestedMove {
        RequestedMove(try VaultPath(path), to: try VaultPath(destination))
    }

    private func question(about request: RequestedMove) throws -> PendingMove {
        let vault = try TemporaryVault.make(prefix: "LinkUpdateQuestions", for: self)
        let cacheDirectory = vault.cacheDirectory
        addTeardownBlock { try? FileManager.default.removeItem(at: cacheDirectory) } // Nothing there when the index was never written.
        let index = try VaultIndex(databaseURL: cacheDirectory.appendingPathComponent("index.sqlite"))
        return PendingMove(request: request, plan: LinkUpdatePlan(moves: [:], updates: [], notesNotUpdated: [:]),
                           fileOperations: VaultFileOperations(store: VaultStore(root: vault.root), index: index))
    }

    func testAMoveIsNotHeldUpWhileNothingIsAsked() throws {
        let move = try request("A.md", to: "B.md")
        XCTAssertNil(questions.outcomeWhileAsking(move))
        XCTAssertFalse(questions.queueBehindCurrent(move))
    }

    func testTheSameItemAskedForAgainWaitsForItsAnswerAndIsNotQueued() throws {
        let open = try question(about: request("A.md", to: "B.md"))
        questions.current = open
        XCTAssertEqual(questions.outcomeWhileAsking(try request("A.md", to: "C.md")), .awaitingAnswer)
        XCTAssertTrue(open.queuedMoves.requests.isEmpty)
    }

    func testAnotherItemWaitsBehindTheOpenQuestionOnce() throws {
        let open = try question(about: request("A.md", to: "B.md"))
        questions.current = open
        XCTAssertEqual(questions.outcomeWhileAsking(try request("C.md", to: "D.md")), .queued)
        XCTAssertEqual(questions.outcomeWhileAsking(try request("C.md", to: "D.md")), .queued)
        XCTAssertEqual(open.queuedMoves.requests.map(\.askedPath.rawValue), ["C.md"])
    }

    func testASecondQuestionWaitsBehindTheFirstWithTheMovesQueuedBehindIt() throws {
        let first = try question(about: request("A.md", to: "B.md")), second = try question(about: request("C.md", to: "D.md"))
        second.queuedMoves.append(try request("E.md", to: "F.md"))
        questions.askInTurn(first)
        questions.askInTurn(second)
        XCTAssertEqual(questions.current?.id, first.id)
        XCTAssertEqual(first.queuedMoves.requests.map(\.askedPath.rawValue), ["C.md", "E.md"])
        XCTAssertTrue(second.queuedMoves.requests.isEmpty)
    }

    func testAnsweringClosesTheQuestionBeforeItsMoveIsMade() async throws {
        let open = try question(about: request("A.md", to: "B.md"))
        questions.current = open
        var isStillAsked: Bool?
        await questions.answering(open) { isStillAsked = questions.current != nil }
        XCTAssertEqual(isStillAsked, false)
    }

    func testAnsweringAnEarlierQuestionLeavesTheOneOpenNow() async throws {
        let earlier = try question(about: request("A.md", to: "B.md")), open = try question(about: request("C.md", to: "D.md"))
        questions.current = open
        await questions.answering(earlier) {}
        XCTAssertEqual(questions.current?.id, open.id)
    }

    func testWhoeverWaitsHearsHowTheMoveEndedAndOnlyOnce() async throws {
        let path = try VaultPath("A.md")
        questions.record(.moved, ofMoveOf: path)
        let outcome = await questions.outcome(ofMoveOf: path, answerDeadline: .zero)
        XCTAssertEqual(outcome, .moved)
        let outcomeAskedAgain = await questions.outcome(ofMoveOf: path, answerDeadline: .zero)
        XCTAssertEqual(outcomeAskedAgain, .refused(.cancelled(movedName: "A.md")))
    }

    func testADismissedQuestionCountsAsCancelled() async throws {
        let open = try question(about: request("A.md", to: "B.md")), path = try VaultPath("A.md")
        questions.current = open
        let waiting = Task { await questions.outcome(ofMoveOf: path, answerDeadline: .zero) }
        await Task.yield()
        questions.current = nil
        let outcome = await waiting.value
        XCTAssertEqual(outcome, .refused(.cancelled(movedName: "A.md")))
    }

    /// The deadline is over at once, so the wait would end if the moves being made did not hold it.
    func testTheWaitLastsForTheWholeMoveAlsoOfOneQueuedBehindTheQuestion() async throws {
        let open = try question(about: request("A.md", to: "B.md")), queuedPath = try VaultPath("C.md")
        open.queuedMoves.append(try request("C.md", to: "D.md"))
        questions.current = open
        let waiting = Task { await questions.outcome(ofMoveOf: queuedPath, answerDeadline: .zero) }
        let (moveMade, letMoveEnd) = AsyncStream.makeStream(of: Void.self)
        let answering = Task {
            await questions.answering(open) {
                _ = open.queuedMoves.removeAll()
                for await _ in moveMade {}
                questions.record(.moved, ofMoveOf: queuedPath)
            }
        }
        try await waitUntil("the answer is being carried out") { self.questions.current == nil && open.queuedMoves.requests.isEmpty }
        letMoveEnd.finish()
        await answering.value
        let outcome = await waiting.value
        XCTAssertEqual(outcome, .moved)
    }

    func testAnotherVaultHasNoneOfTheQuestionsAndOutcomes() async throws {
        let path = try VaultPath("A.md")
        questions.current = try question(about: request("C.md", to: "D.md"))
        questions.record(.moved, ofMoveOf: path)
        questions.forgetVault()
        XCTAssertNil(questions.current)
        let outcome = await questions.outcome(ofMoveOf: path, answerDeadline: .zero)
        XCTAssertEqual(outcome, .refused(.cancelled(movedName: "A.md")))
    }
}
