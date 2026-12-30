/**
 * File: PresentationInkKeptHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The ink of a talk kept in its note on the iPad: only when asked, one drawing for each slide written on,
 *              under the slide.
 *
 * Authors: Bahey Shalash
 * Version: 0.21
 * Date: 30/12/2026
 */
#if os(iOS)
import XCTest
import PencilKit
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class PresentationInkKeptHostedTests: SettingsHostedTestCase {
    private static let talk = "# Bread\n\nFlour, water, salt.\n\n---\n\n## Kneading\n\n---\n\n## Baking\n"

    private func presentation(in workspace: WorkspaceModel, tool: PresentationPencilTool = .fadingInk) throws -> NotePresentation {
        let vault = try XCTUnwrap(ReadingVault(workspace.folderAccess?.root, workspace.index, store: workspace.store))
        let source = NotePresentationSource(text: Self.talk, path: try VaultPath("Bread.md"), vault: vault, configuration: ReadingConfiguration())
        return NotePresentation.started(from: source, clock: LiveApplicationClock(), pencil: PresentationPencilChoices(tool: tool, inkColor: .blue, laserStyle: .line))
    }

    private func drawLine(on presentation: NotePresentation, atHeight height: CGFloat) {
        presentation.draw(.begin(point: CGPoint(x: 100, y: height), width: 6), slideWidth: 1_280)
        for step in 1...10 { presentation.draw(.extend(point: CGPoint(x: 100 + CGFloat(step) * 40, y: height), width: 6), slideWidth: 1_280) }
        presentation.draw(.end, slideWidth: 1_280)
    }

    func testInkIsHeldBySlideAndHandedOverOnlyWhenAsked() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "KeptInkHeld", files: ["Bread.md": Self.talk], for: self).root)
        let presentation = try presentation(in: workspace)
        drawLine(on: presentation, atHeight: 200)
        presentation.move(.last)
        drawLine(on: presentation, atHeight: 300)
        drawLine(on: presentation, atHeight: 360)
        XCTAssertNil(presentation.keptInk, "Nobody asked for it.")
        presentation.keepsInk = true
        let ink = try XCTUnwrap(presentation.keptInk, "Asked for after it was written.")
        XCTAssertEqual(ink.slides.map(\.number), [1, 3])
        XCTAssertEqual(ink.slides.map(\.ink.strokes.count), [1, 2])
        presentation.marks.choose(PresentationPencilTool.laser)
        drawLine(on: presentation, atHeight: 100)
        XCTAssertEqual(presentation.keptInk?.slides.last?.ink.strokes.count, 2, "The laser leaves nothing.")
        presentation.end()
        XCTAssertNil(presentation.keptInk)
    }

    /// An iPad turned during the talk shows its slides narrower; what is written on them then went to the wrong place.
    func testInkWrittenAfterTheScreenTurnedStaysWhereItWasOnTheSlide() async throws {
        var ink = PresentationInk()
        ink.beginStroke(at: CGPoint(x: 640, y: 100), width: 8, color: .blue, onSlideAt: 0, slideWidth: 1_280)
        ink.endStroke()
        ink.beginStroke(at: CGPoint(x: 320, y: 50), width: 4, color: .blue, onSlideAt: 0, slideWidth: 640)
        ink.extendStroke(to: CGPoint(x: 640, y: 50), width: 4)
        ink.endStroke()
        let held = try XCTUnwrap(ink.inkBySlide[0])
        XCTAssertEqual(held.slideWidth, 1_280)
        XCTAssertEqual(held.strokes.last?.points, [CGPoint(x: 640, y: 100), CGPoint(x: 1_280, y: 100)])
        XCTAssertEqual(held.strokes.last?.widths, [8, 8])
    }

    func testInkThatCannotBeSavedIsHandedBackToTryAgain() async throws {
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "UnkeptInk", files: ["Bread.md": Self.talk, "Pictures": "A file where the folder should be."], for: self)
        try vault.writeFile(".obsidian/app.json", data: Data(#"{"attachmentFolderPath": "Pictures"}"#.utf8))
        try await workspace.openFolderAsVault(vault.root)
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()
        let refused = await workspace.keepPresentationInk(ink)
        let unkept = try XCTUnwrap(refused)
        XCTAssertEqual(unkept.ink.slides.map(\.number), [1])
        XCTAssertFalse(unkept.message.isEmpty)

        try FileManager.default.removeItem(at: vault.root.appendingPathComponent("Pictures"))
        let refusedAgain = await workspace.keepPresentationInk(unkept.ink)
        XCTAssertNil(refusedAgain)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent("Pictures/Bread Slide 1.png").path))
    }

    /// The ink could not be saved, and the window showed another vault when it was tried again: it went into that one.
    func testInkTriedAgainInAnotherVaultGoesToItsOwn() async throws {
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "InkOfItsVault", files: ["Bread.md": Self.talk, "Pictures": "A file where the folder should be."], for: self)
        try vault.writeFile(".obsidian/app.json", data: Data(#"{"attachmentFolderPath": "Pictures"}"#.utf8))
        let otherVault = try TemporaryVault.make(prefix: "InkOfAnotherVault", files: ["Bread.md": Self.talk], for: self)
        try await workspace.openFolderAsVault(vault.root)
        let keepInk = try XCTUnwrap(workspace.presentationInkKeeper)
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()
        let refused = await keepInk(ink)
        let unkept = try XCTUnwrap(refused)

        try await workspace.openFolderAsVault(otherVault.root)
        try FileManager.default.removeItem(at: vault.root.appendingPathComponent("Pictures"))
        let refusedAgain = await keepInk(unkept.ink)
        XCTAssertNil(refusedAgain)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent("Pictures/Bread Slide 1.png").path))
        let otherFiles = try FileManager.default.subpathsOfDirectory(atPath: otherVault.root.path)
        XCTAssertFalse(otherFiles.contains { path in path.hasSuffix(".png") }, "\(otherFiles)")
        XCTAssertEqual(try String(contentsOf: otherVault.root.appendingPathComponent("Bread.md"), encoding: .utf8), Self.talk)
    }

    /// The note opens for the ink, and one Undo takes the drawings out of it again.
    func testUndoTakesTheInkOutOfTheNoteThatOpenedForIt() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "KeptInkUndo", files: ["Bread.md": Self.talk], for: self).root)
        let controller = try host(GraphiteRootView(workspace: workspace))
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()
        let unkept = await workspace.keepPresentationInk(ink)
        XCTAssertNil(unkept)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: try VaultPath("Bread.md")))
        try await waitUntil("the drawing is in the note") { session.text.contains("Bread Slide 1.png") }
        func textView(in view: UIView) -> MarkdownTextView? {
            (view as? MarkdownTextView) ?? view.subviews.lazy.compactMap(textView(in:)).first
        }
        let editor = try XCTUnwrap(textView(in: controller.view))
        try await waitUntil("Undo is offered") { editor.undoManager?.canUndo == true }
        editor.undoManager?.undo()
        try await waitUntil("the note is as it was") { session.text == Self.talk }
    }

    /// The other vault can have a note of the same path and text, which got embeds of drawings it does not have.
    func testInkIsNotPutIntoANoteOfAVaultOpenedMeanwhile() async throws {
        let clock = HostedControlledClock()
        let workspace = device.makeWorkspace(clock: clock)
        let firstVault = try TemporaryVault.make(prefix: "KeptInkFirstVault", files: ["Bread.md": Self.talk], for: self)
        let secondVault = try TemporaryVault.make(prefix: "KeptInkSecondVault", files: ["Bread.md": Self.talk], for: self)
        try await workspace.openFolderAsVault(firstVault.root)
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()
        let keeping = Task { await workspace.keepPresentationInk(ink) }
        // The note was opened for the ink, and its editor is waited for.
        try await waitUntil("the editor is waited for") { clock.requestedDurations.contains(.seconds(2)) }

        workspace.folderAccess = FolderAccess(root: secondVault.root)
        workspace.store = VaultStore(root: secondVault.root)
        clock.endSleeps()

        let unkept = await keeping.value
        XCTAssertNil(unkept, "The drawing is in the first vault.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstVault.root.appendingPathComponent("Bread Slide 1.png").path))
        XCTAssertEqual(workspace.openMarkdownSession(at: try VaultPath("Bread.md"))?.text, Self.talk)
        XCTAssertTrue(workspace.errorMessage?.contains("another vault was opened") == true, workspace.errorMessage ?? "No message")
    }

    /// The reading view has no editor whose autosave takes the embeds to the file.
    func testTheInkIsInTheFileOfANoteShownInTheReadingView() async throws {
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "KeptInkReading", files: ["Bread.md": Self.talk], for: self)
        try await workspace.openFolderAsVault(vault.root)
        let notePath = try VaultPath("Bread.md")
        await workspace.open(notePath)
        try XCTUnwrap(workspace.openMarkdownSession(at: notePath)).viewMode = .reading
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()

        let unkept = await workspace.keepPresentationInk(ink)

        XCTAssertNil(unkept)
        let savedText = try String(contentsOf: vault.root.appendingPathComponent("Bread.md"), encoding: .utf8)
        XCTAssertTrue(savedText.contains("Bread Slide 1.png"), savedText)
    }

    func testTheInkOfEachSlideIsADrawingUnderIt() async throws {
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "KeptInk", files: ["Bread.md": Self.talk], for: self)
        try await workspace.openFolderAsVault(vault.root)
        let notePath = try VaultPath("Bread.md")
        let presentation = try presentation(in: workspace)
        presentation.keepsInk = true
        drawLine(on: presentation, atHeight: 200)
        presentation.move(.last)
        drawLine(on: presentation, atHeight: 300)
        let ink = try XCTUnwrap(presentation.keptInk)
        presentation.end()

        // Presented from the file list, so its note is not open yet.
        XCTAssertNil(workspace.openMarkdownSession(at: notePath))
        let unkept = await workspace.keepPresentationInk(ink)
        XCTAssertNil(unkept)
        XCTAssertNil(workspace.errorMessage)
        let session = try XCTUnwrap(workspace.openMarkdownSession(at: notePath), "The note opens, to show where the ink went.")
        session.flushPendingInsertions()
        let slides = NoteSlides.slides(in: session.text)
        XCTAssertEqual(slides.count, 3, session.text)
        XCTAssertTrue(slides[0].markdown.contains("Bread Slide 1.png"), session.text)
        XCTAssertFalse(slides[1].markdown.contains("![["), session.text)
        XCTAssertTrue(slides[2].markdown.contains("Bread Slide 3.png"), session.text)

        let names = try FileManager.default.subpathsOfDirectory(atPath: vault.root.path).filter { path in path.hasSuffix(".png") }.sorted()
        XCTAssertEqual(names.map { path in (path as NSString).lastPathComponent }, ["Bread Slide 1.png", "Bread Slide 3.png"])
        let drawing = try await DrawingFileService().openForEditing(vault.root.appendingPathComponent(try XCTUnwrap(names.first)))
        let strokes = try PKDrawing(data: drawing.payload.strokes).strokes
        XCTAssertEqual(strokes.count, 1, "The drawing opens for editing with the line as a stroke.")
        XCTAssertEqual(drawing.payload.width, 1_280, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(strokes.first).renderBounds.height, 6, accuracy: 3, "As wide as it was on the slide.")
        XCTAssertEqual(try XCTUnwrap(strokes.first).renderBounds.midX, 300, accuracy: 6, "Where it was across the slide.")
    }
}
#endif
