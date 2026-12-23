import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

final class DrawingEditorDraftStoreTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = try TemporaryVault.make(prefix: "DrawingEditorDraftStoreTests", for: self).root
    }

    /// The editor request was made with the original paper; the draft file holds the paper
    /// the person chose afterwards, and that is the one the recovered editor must show.
    @MainActor
    func testRecoveredDraftReopensWithThePaperColourChosenBeforeTheAppWasEnded() async throws {
        let store = DrawingEditorDraftStore(directory: temporaryDirectory.appendingPathComponent("Drafts", isDirectory: true))
        let vaultIdentifier = UUID()
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                           title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png)
        let chosenBackground = DrawingBackground.yellow
        let drawing = VectorDrawing(size: CGSize(width: 760, height: 200), background: chosenBackground, shapes: [])
        let drawingFile = try SVGDrawingFile.encode(drawing, payload: DrawingPayload(width: 760, height: 200, background: chosenBackground,
                                                                                    strokes: Data("pencil strokes".utf8)))

        store.preserve(DrawingEditorDraft(request: request, vaultIdentifier: vaultIdentifier)) { drawingFile }
        let recoveredDrafts = await store.drafts(forVault: vaultIdentifier)
        let reopened = try XCTUnwrap(recoveredDrafts.first).editorRequest(inVaultAt: temporaryDirectory)

        XCTAssertEqual(reopened.background, chosenBackground)
    }

    /// A drawing recovered after a crash went in at its old number of characters, in the middle of a word of a changed note.
    @MainActor
    func testARecoveredDrawingFindsItsPlaceInANoteThatChangedSince() async throws {
        let store = DrawingEditorDraftStore(directory: temporaryDirectory.appendingPathComponent("Drafts", isDirectory: true))
        let vaultIdentifier = UUID()
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 5, length: 0)),
                                           title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png,
                                           insertionSurroundings: InsertionSurroundings(of: 5, in: "One.\n\nTwo.\n"))
        let drawing = VectorDrawing(size: CGSize(width: 760, height: 200), background: .white, shapes: [])
        let drawingFile = try SVGDrawingFile.encode(drawing, payload: DrawingPayload(width: 760, height: 200, background: .white, strokes: Data("strokes".utf8)))
        store.preserve(DrawingEditorDraft(request: request, vaultIdentifier: vaultIdentifier)) { drawingFile }
        let recoveredDrafts = await store.drafts(forVault: vaultIdentifier)
        let reopened = try XCTUnwrap(recoveredDrafts.first).editorRequest(inVaultAt: temporaryDirectory)

        XCTAssertEqual(reopened.recoveredInsertionLocation(in: "One.\n\nTwo.\n"), 5)
        XCTAssertEqual(reopened.recoveredInsertionLocation(in: "Before it.\n\nOne.\n\nTwo.\n"), 17)
        XCTAssertEqual(reopened.insertionSurroundings, request.insertionSurroundings, "Kept again with the next draft.")
    }

    /// Drafts written by earlier versions also described the paper; that copy is ignored.
    func testDraftDescriptionWrittenWithAnEarlierPaperFieldStillDecodes() throws {
        let requestIdentifier = UUID(), vaultIdentifier = UUID()
        let description = """
        {"requestIdentifier":"\(requestIdentifier.uuidString)","vaultIdentifier":"\(vaultIdentifier.uuidString)",
         "target":{"newDrawing":{"notePath":{"rawValue":"Note.md"},"insertionLocation":0,"insertionLength":0}},
         "title":"New Drawing","background":"white","format":"png"}
        """

        let draft = try JSONDecoder().decode(DrawingEditorDraft.self, from: Data(description.utf8))

        XCTAssertEqual(draft.requestIdentifier, requestIdentifier)
        XCTAssertEqual(draft.format, .png)
        let payload = DrawingPayload(width: 760, height: 200, background: .white, strokes: Data())
        let reopened = try RecoveredDrawingDraft(draft: draft, payload: payload).editorRequest(inVaultAt: temporaryDirectory)
        XCTAssertEqual(reopened.recoveredInsertionLocation(in: "Text"), 4, "It says nothing of the note's text: the end.")
    }
}
