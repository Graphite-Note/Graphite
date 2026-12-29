/**
 * File: DrawingMonolineInkHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Monoline ink in a drawing file stays monoline: saved in every format, reopened in the editor, kept in
 *              the editor's draft and recovered from it, and copied and pasted with the lasso, though PencilKit's
 *              archive of a drawing gives monoline strokes back as pen ink. Hosted, since saving a drawing is iOS code.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class DrawingMonolineInkHostedTests: XCTestCase {
    private func stroke(_ inkType: PKInk.InkType, atHeight height: CGFloat) -> PKStroke {
        let points = (0...10).map { step in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(step) * 20, y: height), timeOffset: Double(step) / 60, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(inkType, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }

    private var drawnStrokes: [PKStroke] { [stroke(.monoline, atHeight: 200), stroke(.pen, atHeight: 300), stroke(.monoline, atHeight: 400)] }

    private func content(of drawing: PKDrawing) -> DrawingContent {
        DrawingContent(strokeData: drawing.dataRepresentation(), canvasWidth: 800, background: .white,
                       monolineStrokeIndexes: PencilDrawingArchive.monolineStrokeIndexes(of: drawing))
    }

    func testAMonolineStrokeSavedInEveryFormatReopensInTheEditorAsMonoline() async throws {
        let vault = try TemporaryVault.make(prefix: "DrawingMonoline", for: self).root.resolvingSymlinksInPath()
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        let drawing = PKDrawing(strokes: drawnStrokes)
        for format in DrawingFormat.allCases {
            let path = try VaultPath("Sketch.\(format.fileExtension)")
            _ = try await DrawingFileService(writer: AtomicFileWriter()).save(content(of: drawing), format: format, to: vault.appendingPathComponent(path.rawValue),
                                                                              expecting: .absent)
            workspace.drawingBeingEdited.request = nil
            await workspace.beginEditingDrawing(at: path)
            let request = try XCTUnwrap(workspace.drawingBeingEdited.request, "\(format)")
            XCTAssertEqual(request.initialMonolineStrokeIndexes, [0, 2], "\(format)")
            let reopened = try PencilDrawingArchive.drawing(fromStrokeData: request.initialStrokeData, monolineStrokeIndexes: request.initialMonolineStrokeIndexes)
            XCTAssertEqual(reopened.strokes.map(\.ink.inkType), [.monoline, .pen, .monoline], "\(format)")
        }
    }

    /// The editor reads the strokes with their monoline ink, keeps the ink in the draft it writes once the strokes pause,
    /// and a draft recovered after the app ended gives them back as monoline too.
    func testTheEditorShowsMonolineAndItsDraftKeepsIt() async throws {
        let drawing = PKDrawing(strokes: drawnStrokes)
        let clock = HostedControlledClock()
        var drafts: [DrawingContent] = []
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                           title: "New Drawing", initialStrokeData: drawing.dataRepresentation(), canvasWidth: nil, background: .white,
                                           format: .png, initialMonolineStrokeIndexes: PencilDrawingArchive.monolineStrokeIndexes(of: drawing))
        let editor = DrawingEditor(request: request, clock: clock, save: { _, _ in }, exportCopy: { _, _ in throw CocoaError(.featureUnsupported) },
                                   preserveDraft: { content in drafts.append(content) }, removeDraft: {})
        let controller = UIHostingController(rootView: AnyView(editor))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the drawing's canvas shows") { !self.descendants(of: controller.view, matching: InfiniteCanvasView.self).isEmpty }
        let canvas = try XCTUnwrap(descendants(of: controller.view, matching: InfiniteCanvasView.self).first)
        XCTAssertEqual(canvas.drawing.strokes.map(\.ink.inkType), [.monoline, .pen, .monoline])

        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [stroke(.monoline, atHeight: 500)])
        try await waitUntil("the pause after the stroke is timed") { clock.requestedDurations == [.seconds(5)] }
        clock.endSleeps()
        try await waitUntil("the draft is kept after the pause") { drafts.count == 1 }
        let draftContent = try XCTUnwrap(drafts.last)
        XCTAssertEqual(draftContent.monolineStrokeIndexes, [0, 2, 3])

        let draftFile = try await DrawingFileService().draftFileData(for: draftContent)
        let draftPayload = try XCTUnwrap(DrawingMetadataReader.readMetadata(draftFile, format: .svg).payload)
        let recovered = try RecoveredDrawingDraft(draft: DrawingEditorDraft(request: request, vaultIdentifier: UUID()), payload: draftPayload)
            .editorRequest(inVaultAt: URL(filePath: "/Vault")) // A new drawing's draft names no file of the vault.
        let recoveredDrawing = try PencilDrawingArchive.drawing(fromStrokeData: recovered.initialStrokeData,
                                                                monolineStrokeIndexes: recovered.initialMonolineStrokeIndexes)
        XCTAssertEqual(recoveredDrawing.strokes.map(\.ink.inkType), [.monoline, .pen, .monoline, .monoline])
    }

    func testInkCopiedWithTheLassoIsPastedWithItsMonolineInk() throws {
        let pasteboard = try XCTUnwrap(UIPasteboard(name: UIPasteboard.Name("GraphiteMonolineInk-\(UUID().uuidString)"), create: true))
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        pasteboard.items = [LassoPasteboard.inkRepresentations(of: PKDrawing(strokes: drawnStrokes))]
        guard case .ink(let pasted) = LassoPasteboard.content(of: pasteboard) else { return XCTFail("The pasteboard holds ink.") }
        XCTAssertEqual(pasted.map(\.ink.inkType), [.monoline, .pen, .monoline])

        // Ink copied in another app comes without Graphite's list, and is pasted as PencilKit reads it.
        pasteboard.items = [[PKAppleDrawingTypeIdentifier as String: PKDrawing(strokes: [stroke(.pen, atHeight: 200)]).dataRepresentation()]]
        guard case .ink(let pastedFromElsewhere) = LassoPasteboard.content(of: pasteboard) else { return XCTFail("The pasteboard holds ink.") }
        XCTAssertEqual(pastedFromElsewhere.map(\.ink.inkType), [.pen])
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }
}
#endif
