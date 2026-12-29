/**
 * File: RecordingOriginTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The note and vault a recording belongs to, taking a finished one in once, and the recordings and drawings a window holds.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// No sound is recorded: only what a recording belongs to is kept here.
@MainActor
final class RecordingOriginTests: XCTestCase {
    private func makeAccess() throws -> FolderAccess {
        FolderAccess(root: try TemporaryVault.make(prefix: "RecordingOrigin", for: self).root)
    }

    func testTheNoteFollowsAMoveInItsOwnVault() throws {
        let origin = RecordingOrigin(), vault = UUID()
        origin.begin(note: try VaultPath("Course/Lecture.md"), vaultIdentifier: vault, access: try makeAccess())
        origin.followMove(from: try VaultPath("Course"), to: try VaultPath("Archive"), inVault: vault)
        XCTAssertEqual(origin.note, try VaultPath("Archive/Lecture.md"))
    }

    func testTheNoteStaysWhenOneOfTheSameNameMovesInAnotherVault() throws {
        let origin = RecordingOrigin(), note = try VaultPath("Lecture.md")
        origin.begin(note: note, vaultIdentifier: UUID(), access: try makeAccess())
        origin.followMove(from: note, to: try VaultPath("Renamed.md"), inVault: UUID())
        XCTAssertEqual(origin.note, note)
    }

    func testTheVaultIsHeldUntilTheRecordingEnds() throws {
        let origin = RecordingOrigin(), vault = UUID()
        weak var heldAccess: FolderAccess?
        try autoreleasepool {
            let access = try makeAccess()
            heldAccess = access
            origin.begin(note: nil, vaultIdentifier: vault, access: access)
        }
        XCTAssertNotNil(heldAccess)
        XCTAssertTrue(origin.isOfVault(vault))
        XCTAssertFalse(origin.isOfVault(UUID()))
        origin.end()
        XCTAssertNil(heldAccess)
        XCTAssertFalse(origin.isOfVault(vault))
    }

    func testARecordingWithoutAVaultIdentifierIsOfNoVaultByIdentifier() throws {
        let origin = RecordingOrigin()
        origin.begin(note: nil, vaultIdentifier: nil, access: try makeAccess())
        XCTAssertFalse(origin.isOfVault(nil))
    }

    // MARK: Finished

    func testAFinishedRecordingToldOfTwiceIsTakenInOnceAndBothWait() async throws {
        let finished = FinishedRecordingWork(), location = URL(fileURLWithPath: "/vault/Lecture Recording.m4a")
        let (embedded, embed) = AsyncStream.makeStream(of: Void.self)
        var beginnings = 0, returned = 0
        func tell() -> Task<Void, Never> {
            Task {
                await finished.once(for: location) {
                    beginnings += 1
                    return Task { for await _ in embedded {} }
                }
                returned += 1
            }
        }
        let first = tell(), second = tell()
        try await waitUntil("the work has begun") { beginnings == 1 }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(returned, 0, "Whoever tells of it goes on only once it is in the note.")
        embed.finish()
        await first.value
        await second.value
        XCTAssertEqual(beginnings, 1)
        XCTAssertEqual(returned, 2)
    }

    func testTheNextRecordingIsTakenInToo() async {
        let finished = FinishedRecordingWork()
        var taken: [String] = []
        for name in ["First.m4a", "Second.m4a", "Second.m4a"] {
            await finished.once(for: URL(fileURLWithPath: "/vault/" + name)) {
                taken.append(name)
                return Task {}
            }
        }
        XCTAssertEqual(taken, ["First.m4a", "Second.m4a"])
    }

    // MARK: Unfinished ones

    func testTheFirstUnfinishedRecordingIsOfferedAndOneThatFailedIsPassedOver() {
        let offers = RecordingRecoveryOffers()
        let first = makeUnfinishedRecording("First.m4a"), second = makeUnfinishedRecording("Second.m4a")
        offers.offerFirst(of: [first, second])
        XCTAssertEqual(offers.current, first)
        offers.doNotOfferAgain(first)
        offers.offerFirst(of: [first, second])
        XCTAssertEqual(offers.current, second)
        offers.offerFirst(of: [first])
        XCTAssertNil(offers.current, "The one that failed waits for the next launch.")
    }

    private func makeUnfinishedRecording(_ name: String) -> RecoverableRecording {
        RecoverableRecording(mediaLocation: URL(fileURLWithPath: "/unfinished/" + name), manifest: nil, startedAt: .now, byteCount: 1)
    }

    // MARK: Drawings

    func testANewDrawingKnowsTheTextOfItsNoteUntilItIsSaved() {
        let drawing = DrawingBeingEdited()
        let request = makeDrawingRequest(), recovered = makeDrawingRequest()
        drawing.beginNew(request, inNoteWith: "text at the start")
        XCTAssertEqual(drawing.request?.id, request.id)
        XCTAssertEqual(drawing.noteTextAtStart(of: request), "text at the start")
        XCTAssertNil(drawing.noteTextAtStart(of: recovered), "A drawing not begun here is placed another way.")

        drawing.forgetNoteText(of: recovered)
        XCTAssertNotNil(drawing.noteTextAtStart(of: request), "Another drawing's end leaves it.")
        drawing.request = nil // The editor closes before the drawing is saved.
        XCTAssertNotNil(drawing.noteTextAtStart(of: request))
        drawing.forgetNoteText(of: request)
        XCTAssertNil(drawing.noteTextAtStart(of: request))
    }

    private func makeDrawingRequest() -> DrawingEditorRequest {
        DrawingEditorRequest(target: .drawingOnImage(imagePath: .root, notePath: nil), title: "Drawing", initialStrokeData: Data(), canvasWidth: nil,
                             background: .white, format: .png)
    }
}
