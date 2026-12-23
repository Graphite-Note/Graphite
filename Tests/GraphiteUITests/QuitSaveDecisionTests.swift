import XCTest
@testable import GraphiteUI

/// Whether Graphite quits once saving the open documents has ended.
final class QuitSaveDecisionTests: XCTestCase {
    private struct RefusedWrite: Error, LocalizedError {
        var errorDescription: String? { "The file is locked." }
    }

    func testQuitsWhenEverySaveSucceeded() {
        let decision = QuitSaveDecision(outcome: .succeeded)
        XCTAssertTrue(decision.allowsTermination)
        XCTAssertNil(decision.blockingReason)
    }

    func testStaysOpenWhenASaveFailedAndCarriesTheFailureToShow() {
        let decision = QuitSaveDecision(outcome: .failed(RefusedWrite()))
        XCTAssertFalse(decision.allowsTermination)
        XCTAssertEqual(decision.blockingReason, .saveFailed(errorDescription: "The file is locked."))
    }

    func testStaysOpenWhenTheDeadlinePassedWhileASaveWasUnfinished() {
        let decision = QuitSaveDecision(outcome: .timedOut)
        XCTAssertFalse(decision.allowsTermination)
        XCTAssertEqual(decision.blockingReason, .saveTooSlow)
    }

    func testEveryBlockingReasonHasAMessageForThePerson() {
        XCTAssertFalse(QuitBlockingReason.saveTooSlow.presentedMessage.isEmpty)
        XCTAssertTrue(QuitBlockingReason.saveFailed(errorDescription: "The file is locked.").presentedMessage.contains("The file is locked."))
    }

    /// HUNT-1486: a disk that never answers refused every quit.
    func testTheSecondRefusalInARowOffersQuittingAllTheSameAndSaysWhatGoes() {
        XCTAssertFalse(QuitAnywayQuestion.isDue(afterRefusalsInARow: 1))
        XCTAssertTrue(QuitAnywayQuestion.isDue(afterRefusalsInARow: 2))
        let loss = "A file you pasted or dropped, which is not in the vault yet."
        XCTAssertTrue(QuitAnywayQuestion(reason: .saveTooSlow, losses: [loss]).message.contains("Quitting now loses:\n• " + loss))
        XCTAssertTrue(QuitAnywayQuestion(reason: .saveFailed(errorDescription: "The file is locked."), losses: []).message.contains("The file is locked."))
    }
}
