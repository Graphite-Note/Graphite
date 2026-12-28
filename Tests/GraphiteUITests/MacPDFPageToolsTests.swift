/**
 * File: MacPDFPageToolsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac markup row's page tools in a PDF view: Draw writing the iPad's editable ink, the stroke eraser,
 *              and the Text Box tool placing, typing, moving, formatting, duplicating and deleting boxes, each one
 *              step of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 28/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import PencilKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFPageToolsTests: XCTestCase {
    private static let pageSize = CGSize(width: 400, height: 600)

    @MainActor private struct Fixture {
        let location: URL
        let session: PDFSession
        let view: GraphiteMacPDFView
        let window: NSWindow
        let interaction: MacPDFMarkupInteraction
        let toolbar: PDFMarkupToolbar
        let page: PDFPage
        /// Made by the first page tool chosen, as every test chooses one.
        var tools: MacPDFPageTools? { interaction.pageTools }
    }

    /// Opened before each test: the tests themselves run synchronously, as AppKit's events
    /// and text views do, which an asynchronous test body crashed under (Swift's task allocator).
    private var openedFixture: Fixture?

    override func setUp() async throws {
        try await super.setUp()
        openedFixture = try await openFixture()
    }

    private func makeFixture(tool: PDFMarkupTool) throws -> Fixture {
        let fixture = try XCTUnwrap(openedFixture)
        fixture.interaction.input.markupTool = tool
        return fixture
    }

    private func openFixture() async throws -> Fixture {
        let directory = try TemporaryVault.make(prefix: "MacPDFPageTools", for: self).root
        let location = directory.appendingPathComponent("Worksheet.pdf")
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()

        let session = try await PDFSession.open(location)
        session.undoManager.groupsByEvent = false
        let view = GraphiteMacPDFView(frame: CGRect(origin: .zero, size: Self.pageSize))
        view.documentUndoManager = session.undoManager
        view.document = session.document
        view.autoScales = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = view
        window.showInvisibly()
        view.layoutSubtreeIfNeeded()
        session.pdfView = view
        let toolbar = PDFMarkupToolbar()
        let interaction = MacPDFMarkupInteraction(session: session, view: view)
        let suiteName = "MacPDFPageToolsTests-\(UUID().uuidString)"
        interaction.pageToolPreferences = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        interaction.toolbar = toolbar
        view.markupInteraction = interaction
        interaction.input = PDFAnnotationInput(isEnabled: true, drawsWithFinger: false, showsToolPicker: false)
        addTeardownBlock {
            interaction.stopObservingSelection()
            window.orderOut(nil)
        }
        return Fixture(location: location, session: session, view: view, window: window, interaction: interaction, toolbar: toolbar,
                       page: try XCTUnwrap(session.document.page(at: 0)))
    }

    private func event(_ type: NSEvent.EventType, at pagePoint: CGPoint, in fixture: Fixture, clickCount: Int = 1, time: TimeInterval = 0) throws -> NSEvent {
        let viewPoint = fixture.view.convert(pagePoint, from: fixture.page)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: fixture.view.convert(viewPoint, to: nil), modifierFlags: [], timestamp: time,
                                                windowNumber: fixture.window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
    }

    private func key(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in fixture: Fixture) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: fixture.window.windowNumber,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
    }

    /// A press, drag and release through the points, as one user action closing its undo group.
    private func drag(through pagePoints: [CGPoint], in fixture: Fixture, clickCount: Int = 1) throws {
        guard let first = pagePoints.first, let last = pagePoints.last else { return }
        fixture.session.undoManager.beginUndoGrouping()
        fixture.tools?.mouseDown(try event(.leftMouseDown, at: first, in: fixture, clickCount: clickCount))
        for (index, point) in pagePoints.dropFirst().enumerated() {
            fixture.tools?.mouseDragged(try event(.leftMouseDragged, at: point, in: fixture, time: Double(index + 1) / 60))
        }
        fixture.tools?.mouseUp(try event(.leftMouseUp, at: last, in: fixture, time: Double(pagePoints.count) / 60))
        fixture.session.undoManager.endUndoGrouping()
    }

    private func step(in session: PDFSession, _ operation: () -> Void) {
        session.undoManager.beginUndoGrouping()
        operation()
        session.undoManager.endUndoGrouping()
    }

    private func inkAnnotations(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in annotation.type == "Ink" }
    }

    private func storedStrokeCount(on page: PDFPage) throws -> Int {
        guard let group = PDFInkGroups.editableGroup(on: page) else { return 0 }
        return try PKDrawing(data: group.record.drawingData).strokes.count
    }

    // MARK: Draw and erase

    func testAPageToolPutsTheSurfaceOverTheViewAndTextSelectionTakesItAway() throws {
        let fixture = try makeFixture(tool: .draw)
        let middle = fixture.view.convert(CGPoint(x: 200, y: 300), from: fixture.page)
        XCTAssertTrue(fixture.view.hitTest(middle) is MacPDFToolSurface, "With Draw chosen, a press on the page is the tool's.")
        fixture.interaction.input.markupTool = .textSelection
        XCTAssertFalse(fixture.view.hitTest(middle) is MacPDFToolSurface, "With text selection, PDFKit takes the press again.")
        XCTAssertFalse(fixture.view.subviews.contains { subview in subview is MacPDFToolSurface })
    }

    func testAStrokeDrawnWithTheMouseIsTheIPadsEditableInkAndOneUndoStep() throws {
        let fixture = try makeFixture(tool: .draw)
        fixture.toolbar.useInkStyle(PDFMarkupInkStyle(color: PDFTextColor(red: 0, green: 0, blue: 1), width: .bold))
        try drag(through: [CGPoint(x: 60, y: 300), CGPoint(x: 120, y: 330), CGPoint(x: 200, y: 310)], in: fixture)

        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 1)
        let strokeCount = try storedStrokeCount(on: fixture.page)
        XCTAssertEqual(strokeCount, 1, "The page keeps the PencilKit drawing the iPad edits.")
        let group = try XCTUnwrap(PDFInkGroups.editableGroup(on: fixture.page))
        let drawing = try PKDrawing(data: group.record.drawingData)
        XCTAssertNotNil(PDFPageInkTracker.restoring(group), "The iPad's canvas can restore the group.")
        let pointSize = try XCTUnwrap(drawing.strokes.first?.path.first?.size.width)
        XCTAssertEqual(PencilStrokeSampler.drawnWidth(ofPointSize: pointSize, inkType: .pen), 5, accuracy: 0.01, "Bold is drawn 5 points wide.")
        let annotation = try XCTUnwrap(inkAnnotations(on: fixture.page).first)
        XCTAssertTrue(annotation.bounds.contains(CGPoint(x: 120, y: 330)) || annotation.bounds.insetBy(dx: -4, dy: -4).contains(CGPoint(x: 120, y: 330)))
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Drawing")

        fixture.session.undoAvailability.undo()
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 0, "One undo takes the whole stroke away.")
        fixture.session.undoAvailability.redo()
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 1)

        try drag(through: [CGPoint(x: 60, y: 200), CGPoint(x: 200, y: 200)], in: fixture)
        let strokeCountAfterRedo = try storedStrokeCount(on: fixture.page)
        XCTAssertEqual(strokeCountAfterRedo, 2, "A stroke after an undo and redo joins the same group.")
    }

    func testTheEraserRemovesWholeStrokesItPassesAsOneStep() throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        try drag(through: [CGPoint(x: 50, y: 300), CGPoint(x: 350, y: 300)], in: fixture)
        try drag(through: [CGPoint(x: 50, y: 100), CGPoint(x: 350, y: 100)], in: fixture)
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 3)

        fixture.interaction.input.markupTool = .eraseInk
        try drag(through: [CGPoint(x: 200, y: 450), CGPoint(x: 200, y: 350), CGPoint(x: 200, y: 250)], in: fixture)
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 1, "The two strokes the eraser crossed are gone, whole.")
        let remainingStrokeCount = try storedStrokeCount(on: fixture.page)
        XCTAssertEqual(remainingStrokeCount, 1)

        fixture.session.undoAvailability.undo()
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 3, "One undo puts back both strokes of the pass.")
    }

    func testTheEraserRemovesAShapeWithTheStrokesOfItsPassAsOneStep() throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        let box = PDFShape(name: "box", kind: .rectangle, start: CGPoint(x: 100, y: 250), end: CGPoint(x: 300, y: 320),
                           borderColor: PDFTextColor(red: 0, green: 0, blue: 1), lineWidth: 2)
        let history = fixture.session.undoManager
        history.beginUndoGrouping()
        try fixture.session.addShape(box, on: fixture.page)
        history.endUndoGrouping()
        func shapeCount() -> Int { fixture.page.annotations.compactMap(PDFShape.init(annotation:)).count }

        fixture.interaction.input.markupTool = .eraseInk
        // Down across the stroke and the box's upper line.
        try drag(through: [CGPoint(x: 200, y: 450), CGPoint(x: 200, y: 350), CGPoint(x: 200, y: 300)], in: fixture)
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 0)
        XCTAssertEqual(shapeCount(), 0)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Erase")
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1)
        XCTAssertEqual(shapeCount(), 1, "One undo puts back the stroke and the box.")

        // Inside the hollow box, clear of its lines and of the stroke.
        try drag(through: [CGPoint(x: 150, y: 285), CGPoint(x: 250, y: 285)], in: fixture)
        XCTAssertEqual(shapeCount(), 1, "Writing in a drawn box is erased without the box.")
        XCTAssertNil(fixture.session.errorMessage)
    }

    /// Choosing another tool with the mouse still down left what was erased out of Undo (HUNT-643).
    func testAnErasersPassCutShortByAnotherToolIsOneUndoStep() throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300), CGPoint(x: 300, y: 300)], in: fixture)
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1)
        fixture.interaction.input.markupTool = .eraseInk
        let press = try event(.leftMouseDown, at: CGPoint(x: 200, y: 320), in: fixture)
        let pass = try event(.leftMouseDragged, at: CGPoint(x: 200, y: 280), in: fixture, time: 1 / 60)
        step(in: fixture.session) {
            fixture.tools?.mouseDown(press)
            fixture.tools?.mouseDragged(pass)
            fixture.interaction.input.markupTool = .textSelection
        }
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 0)
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1, "Undo brings the erased stroke back.")
    }

    /// The pass went on with the ink as it was before the undo, and wrote the stroke taken back into the page's drawing again.
    func testUndoInTheMiddleOfAnErasersPassTakesBackThePassAndThePassGoesOn() throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        try drag(through: [CGPoint(x: 50, y: 300), CGPoint(x: 350, y: 300)], in: fixture)
        fixture.interaction.input.markupTool = .eraseInk
        let press = try event(.leftMouseDown, at: CGPoint(x: 200, y: 450), in: fixture)
        let overTheUpperLine = try event(.leftMouseDragged, at: CGPoint(x: 200, y: 370), in: fixture, time: 1 / 60)
        let overTheLowerLine = try event(.leftMouseDragged, at: CGPoint(x: 200, y: 250), in: fixture, time: 2 / 60)
        let release = try event(.leftMouseUp, at: CGPoint(x: 200, y: 250), in: fixture, time: 3 / 60)
        fixture.tools?.mouseDown(press)
        fixture.tools?.mouseDragged(overTheUpperLine)
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1)

        fixture.session.undoManager.groupsByEvent = true
        fixture.session.undoManager.undo()
        XCTAssertNil(fixture.session.errorMessage)
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 2, "Undo brings back what the pass erased so far.")
        fixture.session.undoManager.undo()
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1, "The next takes back the lower line.")

        fixture.tools?.mouseDragged(overTheLowerLine)
        fixture.tools?.mouseUp(release)
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1)
        XCTAssertEqual(inkAnnotations(on: fixture.page).count, 1, "The page's drawing and its annotations are the same strokes.")
        XCTAssertNotNil(PDFInkGroups.editableGroup(on: fixture.page))
    }

    /// The page turned by its shortcut with the eraser still down is another change of the page, after which the pass reads
    /// the ink again: what it had erased by then was in no step, and Undo could not bring it back.
    func testAPageTurnedInTheMiddleOfAnErasersPassLosesNothingToUndo() throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        try drag(through: [CGPoint(x: 50, y: 300), CGPoint(x: 350, y: 300)], in: fixture)
        fixture.interaction.input.markupTool = .eraseInk
        fixture.tools?.mouseDown(try event(.leftMouseDown, at: CGPoint(x: 200, y: 450), in: fixture))
        fixture.tools?.mouseDragged(try event(.leftMouseDragged, at: CGPoint(x: 200, y: 370), in: fixture, time: 1 / 60))
        XCTAssertEqual(try storedStrokeCount(on: fixture.page), 1)
        let history = fixture.session.undoManager
        history.beginUndoGrouping()
        try fixture.session.rotatePages([0], clockwise: true)
        history.endUndoGrouping()
        history.beginUndoGrouping()
        fixture.tools?.mouseDragged(try event(.leftMouseDragged, at: CGPoint(x: 200, y: 250), in: fixture, time: 2 / 60))
        fixture.tools?.mouseUp(try event(.leftMouseUp, at: CGPoint(x: 200, y: 250), in: fixture, time: 3 / 60))
        history.endUndoGrouping()
        XCTAssertEqual(try PDFSession.editableInk(on: fixture.page).drawing.strokes.count, 0)

        history.undo()
        XCTAssertNil(fixture.session.errorMessage)
        XCTAssertEqual(try PDFSession.editableInk(on: fixture.page).drawing.strokes.count, 2, "Both lines come back.")
    }

    /// Adds a line at `verticalPosition` as another device's Pencil does.
    private func drawElsewhere(at verticalPosition: CGFloat, in otherDevice: PDFSession) throws {
        let page = try XCTUnwrap(otherDevice.document.page(at: 0))
        let line = try XCTUnwrap(PDFPointerInk.stroke(through: [
            PDFPointerInkSample(pagePoint: CGPoint(x: 50, y: verticalPosition), timeSeconds: 0),
            PDFPointerInkSample(pagePoint: CGPoint(x: 350, y: verticalPosition), timeSeconds: 1),
        ], style: .default, coordinates: try PDFPointerInk.coordinates(of: page.bounds(for: .cropBox)), creationDate: Date(timeIntervalSince1970: 1)))
        _ = try otherDevice.addPointerStroke(line, on: page, to: try otherDevice.pointerInk(on: page, cached: nil))
    }

    /// Ink that came from another device while the mouse was down was left out of the page's drawing, and none of the
    /// page's ink could be erased or changed any more.
    func testAStrokeUnderWayWhenAnotherDevicesInkArrivesJoinsIt() async throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        let press = try event(.leftMouseDown, at: CGPoint(x: 50, y: 200), in: fixture)
        let move = try event(.leftMouseDragged, at: CGPoint(x: 200, y: 200), in: fixture, time: 1 / 60)
        let release = try event(.leftMouseUp, at: CGPoint(x: 300, y: 200), in: fixture, time: 2 / 60)
        fixture.tools?.mouseDown(press)
        try await fixture.session.takeVersionOfAnotherDevice { otherDevice in try drawElsewhere(at: 500, in: otherDevice) }
        fixture.tools?.mouseDragged(move)
        fixture.tools?.mouseUp(release)

        let page = try XCTUnwrap(fixture.session.document.page(at: 0))
        XCTAssertEqual(inkAnnotations(on: page).count, 3)
        XCTAssertEqual(try storedStrokeCount(on: page), 3, "All three strokes can be changed.")
        let drawn = try XCTUnwrap(try PDFSession.editableInk(on: page).drawing.strokes.last?.renderBounds)
        XCTAssertEqual(drawn.midY, Self.pageSize.height - 200, accuracy: 3)
        XCTAssertEqual(drawn.width, 250, accuracy: 6)
    }

    func testAnErasersPassUnderWayWhenAnotherDevicesInkArrivesKeepsThatInk() async throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 50, y: 400), CGPoint(x: 350, y: 400)], in: fixture)
        fixture.interaction.input.markupTool = .eraseInk
        let press = try event(.leftMouseDown, at: CGPoint(x: 200, y: 450), in: fixture)
        let pass = try event(.leftMouseDragged, at: CGPoint(x: 200, y: 350), in: fixture, time: 1 / 60)
        let release = try event(.leftMouseUp, at: CGPoint(x: 200, y: 340), in: fixture, time: 2 / 60)
        fixture.tools?.mouseDown(press)
        try await fixture.session.takeVersionOfAnotherDevice { otherDevice in try drawElsewhere(at: 500, in: otherDevice) }
        fixture.tools?.mouseDragged(pass)
        fixture.tools?.mouseUp(release)

        let page = try XCTUnwrap(fixture.session.document.page(at: 0))
        XCTAssertEqual(inkAnnotations(on: page).count, 1, "The other device's line stays.")
        XCTAssertEqual(try storedStrokeCount(on: page), 1)
        fixture.session.undoManager.undo()
        XCTAssertEqual(try storedStrokeCount(on: page), 2, "The line erased comes back beside it.")
    }

    func testInkDrawnOnTheMacIsSavedAsEditableInk() async throws {
        let fixture = try makeFixture(tool: .draw)
        try drag(through: [CGPoint(x: 60, y: 300), CGPoint(x: 200, y: 310)], in: fixture)
        try await fixture.session.save()

        let reopened = try XCTUnwrap(PDFDocument(url: fixture.location)?.page(at: 0))
        XCTAssertEqual(inkAnnotations(on: reopened).count, 1)
        let reopenedStrokeCount = try storedStrokeCount(on: reopened)
        XCTAssertEqual(reopenedStrokeCount, 1, "Another device reads the stroke back as PencilKit ink.")
    }

    // MARK: Text boxes

    private func typeInEditor(_ text: String, in fixture: Fixture) {
        guard let textView = fixture.window.firstResponder as? NSTextView else { return XCTFail("Typing has the keyboard.") }
        textView.insertText(text, replacementRange: textView.selectedRange())
    }

    private func boxes(_ fixture: Fixture) -> [PDFTextBox] { fixture.session.textBoxes(on: fixture.page) }

    func testAClickPlacesABoxToTypeInAndAClickAwayCommitsItAsOneStep() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        XCTAssertTrue(fixture.session.textBoxActivity.isEditing)
        typeInEditor("Gain stage", in: fixture)
        XCTAssertNotNil(fixture.session.textBoxFormat, "The row's text controls show the box's format while typing.")

        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        XCTAssertEqual(fixture.session.textBoxActivity, .idle)
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Gain stage"])
        XCTAssertEqual(boxes(fixture).first?.origin.x ?? 0, 80, accuracy: 0.5)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Add Text Box")
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(boxes(fixture), [])
    }

    func testABoxIsSelectedMovedFormattedDuplicatedAndDeleted() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Bandwidth", in: fixture)
        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        guard let placed = boxes(fixture).first else { return XCTFail("The typed box is on the page.") }
        let inside = CGPoint(x: placed.middle.x, y: placed.middle.y)

        try drag(through: [inside, CGPoint(x: inside.x + 15, y: inside.y - 10), CGPoint(x: inside.x + 30, y: inside.y - 20)], in: fixture)
        guard let moved = boxes(fixture).first else { return XCTFail("The moved box is on the page.") }
        XCTAssertEqual(moved.origin.x, placed.origin.x + 30, accuracy: 0.5)
        XCTAssertEqual(moved.origin.y, placed.origin.y - 20, accuracy: 0.5)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Move Text Box")
        XCTAssertEqual(fixture.session.textBoxActivity.selection?.boxName, placed.name)

        guard let applyFormat = fixture.session.applyTextBoxFormat else { return XCTFail("The tool formats the selected box.") }
        step(in: fixture.session) { applyFormat(.bold(true)) }
        XCTAssertEqual(boxes(fixture).first?.leadingAttributes.isBold, true, "The row's Bold acts on the selected box.")

        // With Caps Lock on, which is no key held down (HUNT-564).
        let duplicateKey = try key("D", keyCode: 2, modifiers: [.command, .capsLock], in: fixture)
        step(in: fixture.session) { XCTAssertTrue(fixture.interaction.handleKeyDown(duplicateKey)) }
        XCTAssertEqual(boxes(fixture).count, 2)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Duplicate Text Box")

        let deleteKey = try key("\u{7F}", keyCode: 51, in: fixture)
        step(in: fixture.session) { XCTAssertTrue(fixture.interaction.handleKeyDown(deleteKey)) }
        XCTAssertEqual(boxes(fixture).count, 1, "Delete removes the selected box, the duplicate.")
        XCTAssertEqual(fixture.session.textBoxActivity, .idle)
        XCTAssertFalse(fixture.interaction.handleKeyDown(deleteKey), "With no box selected, Delete goes on.")

        fixture.session.undoAvailability.undo()
        XCTAssertEqual(boxes(fixture).count, 2)
    }

    func testAClickThatSlipsByTwoPointsSelectsABoxWithoutMovingIt() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Bandwidth", in: fixture)
        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        let placed = try XCTUnwrap(boxes(fixture).first)
        let version = fixture.session.changeVersion
        let slipOfTwoScreenPoints = 2 / fixture.view.scaleFactor

        try drag(through: [placed.middle, CGPoint(x: placed.middle.x + slipOfTwoScreenPoints, y: placed.middle.y)], in: fixture)
        XCTAssertEqual(fixture.session.textBoxActivity.selection?.boxName, placed.name)
        XCTAssertEqual(boxes(fixture), [placed])
        XCTAssertEqual(fixture.session.changeVersion, version, "No step.")
    }

    /// Two boxes as another application writes them without `/NM`: "Lower" at y 100 and "Upper" at y 400.
    private func addBoxesWithoutNames(in fixture: Fixture) {
        for (text, verticalPosition) in [("Lower", 100.0), ("Upper", 400.0)] {
            let annotation = PDFAnnotation(bounds: CGRect(x: 100, y: verticalPosition, width: 150, height: 30), forType: .freeText, withProperties: nil)
            annotation.contents = text
            fixture.page.addAnnotation(annotation)
        }
    }

    /// Every box without a name was taken for the page's first one.
    func testTheBoxClickedIsTheOneChangedWhenBoxesOfAnotherApplicationHaveNoNames() throws {
        let fixture = try makeFixture(tool: .textBox)
        addBoxesWithoutNames(in: fixture)
        let lower = try XCTUnwrap(boxes(fixture).first)
        XCTAssertEqual(boxes(fixture).map(\.name), ["", ""])

        try drag(through: [CGPoint(x: 175, y: 415), CGPoint(x: 185, y: 415), CGPoint(x: 205, y: 415)], in: fixture)
        XCTAssertEqual(boxes(fixture).first, lower, "The other box stays as it was.")
        let moved = try XCTUnwrap(boxes(fixture).last)
        XCTAssertEqual(moved.plainText, "Upper")
        XCTAssertEqual(moved.origin.x, 130, accuracy: 0.5)
        XCTAssertEqual(fixture.session.textBoxActivity.selection?.boxName, moved.name, "The box moved stays selected.")

        step(in: fixture.session) { _ = try? fixture.tools?.handleKeyDown(key(String(UnicodeScalar(UInt8(NSDeleteCharacter))), keyCode: 51, in: fixture)) }
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Lower"])
        fixture.session.undoManager.undo()
        fixture.session.undoManager.undo()
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Lower", "Upper"])
        XCTAssertEqual(boxes(fixture).last?.origin.x ?? 0, 100, accuracy: 0.5)
    }

    /// Of two boxes without names in the same rectangle, the change went to the lower one, whose text was lost for good.
    func testTheUpperOfTwoBoxesWithoutNamesInTheSamePlaceIsTheOneChanged() throws {
        let fixture = try makeFixture(tool: .textBox)
        let rectangle = CGRect(x: 100, y: 400, width: 150, height: 30)
        for text in ["Under", "Over"] {
            let annotation = PDFAnnotation(bounds: rectangle, forType: .freeText, withProperties: nil)
            annotation.contents = text
            fixture.page.addAnnotation(annotation)
        }
        let click = [CGPoint(x: 175, y: 415)]

        try drag(through: click, in: fixture)
        step(in: fixture.session) { _ = try? fixture.tools?.handleKeyDown(key(String(UnicodeScalar(UInt8(NSDeleteCharacter))), keyCode: 51, in: fixture)) }
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Under"])
        fixture.session.undoManager.undo()
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Under", "Over"])

        try drag(through: click, in: fixture, clickCount: 2)
        XCTAssertEqual(fixture.page.annotations.map(\.shouldDisplay), [true, false])
        fixture.interaction.input.markupTool = .draw
        fixture.interaction.input.markupTool = .textBox

        try drag(through: click + [CGPoint(x: 185, y: 415), CGPoint(x: 205, y: 415)], in: fixture)
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Under", "Over"])
        XCTAssertEqual(boxes(fixture).first?.origin.x ?? 0, 100, accuracy: 0.5)
        XCTAssertEqual(boxes(fixture).last?.origin.x ?? 0, 130, accuracy: 0.5)
        fixture.session.undoManager.undo()
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Under", "Over"])
        XCTAssertEqual(boxes(fixture).last?.origin.x ?? 0, 100, accuracy: 0.5)
    }

    func testTypingInABoxWithoutANameHidesTheBoxUnderTheTextAndLeavingItChangesNothing() throws {
        let fixture = try makeFixture(tool: .textBox)
        addBoxesWithoutNames(in: fixture)
        let boxesBefore = boxes(fixture)
        let version = fixture.session.changeVersion

        try drag(through: [CGPoint(x: 175, y: 415)], in: fixture, clickCount: 2)
        XCTAssertTrue(fixture.session.textBoxActivity.isEditing)
        XCTAssertEqual(fixture.page.annotations.map(\.shouldDisplay), [true, false], "The text is not shown twice, and the other box stays.")

        fixture.interaction.input.markupTool = .draw
        XCTAssertFalse(fixture.session.textBoxActivity.isEditing)
        XCTAssertEqual(fixture.page.annotations.map(\.shouldDisplay), [true, true])
        XCTAssertEqual(boxes(fixture), boxesBefore)
        XCTAssertEqual(fixture.session.changeVersion, version, "No step.")
    }

    /// Escape in a box without a name, with nothing typed, left no box selected: the box was looked for by the name typing gave it.
    func testEscapeInABoxWithoutANameLeavesItSelected() throws {
        let fixture = try makeFixture(tool: .textBox)
        addBoxesWithoutNames(in: fixture)
        try drag(through: [CGPoint(x: 175, y: 415)], in: fixture, clickCount: 2)
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
        step(in: fixture.session) { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

        let selection = try XCTUnwrap(fixture.session.textBoxActivity.selection)
        XCTAssertFalse(fixture.session.textBoxActivity.isEditing)
        XCTAssertEqual(fixture.session.textBox(selection)?.plainText, "Upper")
    }

    /// The box got its first name as typing ended, and the press selected it by the rectangle it had before: nothing was selected.
    func testAPressBesideTheShorterTextOfABoxWithoutANameSelectsIt() throws {
        let fixture = try makeFixture(tool: .textBox)
        let annotation = PDFAnnotation(bounds: CGRect(x: 100, y: 300, width: 150, height: 200), forType: .freeText, withProperties: nil)
        annotation.contents = "Tall"
        fixture.page.addAnnotation(annotation)
        try drag(through: [CGPoint(x: 175, y: 490)], in: fixture, clickCount: 2)
        typeInEditor("er", in: fixture)
        try drag(through: [CGPoint(x: 175, y: 310)], in: fixture)

        let selection = try XCTUnwrap(fixture.session.textBoxActivity.selection)
        XCTAssertFalse(fixture.session.textBoxActivity.isEditing)
        XCTAssertEqual(fixture.session.textBox(selection), boxes(fixture).first)
        XCTAssertNotEqual(boxes(fixture).first?.plainText, "Tall")
    }

    /// The box is hidden under its text while it is typed in; its copy on the duplicated page stayed hidden, with nothing over it.
    func testAPageDuplicatedWhileABoxIsTypedInShowsTheBox() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Gain", in: fixture)
        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        try drag(through: [try XCTUnwrap(boxes(fixture).first).middle], in: fixture, clickCount: 2)
        let typedIn = try XCTUnwrap(fixture.page.annotations.first)
        XCTAssertTrue(typedIn.isHiddenWhileTypedIn)
        XCTAssertFalse(typedIn.shouldDisplay)

        step(in: fixture.session) { try? fixture.session.duplicatePages([0]) }
        let duplicate = try XCTUnwrap(fixture.session.document.page(at: 1))
        XCTAssertEqual(duplicate.annotations.map(\.shouldDisplay), [true])
        XCTAssertFalse(typedIn.shouldDisplay, "The text view still shows the box typed in.")
        fixture.interaction.input.markupTool = .draw
        XCTAssertEqual(fixture.page.annotations.map(\.shouldDisplay), [true])
    }

    /// A box with a name that lies over one without, in the same rectangle, was taken for it.
    func testABoxWithANameIsNotTakenForOneWithoutInTheSamePlace() throws {
        let fixture = try makeFixture(tool: .textBox)
        addBoxesWithoutNames(in: fixture)
        let upper = try XCTUnwrap(boxes(fixture).last)
        let selection = PDFTextBoxSelection(box: upper, page: fixture.session.historyPage(for: fixture.page))
        step(in: fixture.session) { try? fixture.session.changeTextBox(from: nil, to: upper.renamed("named"), on: selection.page, actionName: "Add Text Box") }
        XCTAssertEqual(boxes(fixture).last?.name, "named")
        XCTAssertEqual(fixture.session.textBox(selection), upper)
    }

    /// With the PDF on both sides of a split, the side closed took the other's text controls and selection away (HUNT-566).
    func testClosingTheOtherSideOfASplitLeavesTheTextControlsOfTheBoxTypedIn() throws {
        let fixture = try makeFixture(tool: .textBox)
        let otherView = GraphiteMacPDFView(frame: CGRect(origin: .zero, size: Self.pageSize))
        otherView.document = fixture.session.document
        let otherSide = MacPDFMarkupInteraction(session: fixture.session, view: otherView)
        otherSide.pageToolPreferences = fixture.interaction.pageToolPreferences
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Gain", in: fixture)

        otherSide.input = PDFAnnotationInput(isEnabled: true, drawsWithFinger: false, showsToolPicker: false, markupTool: .textBox)
        XCTAssertNotNil(otherSide.pageTools)
        withExtendedLifetime(otherView) { otherSide.stopObservingSelection() }

        XCTAssertTrue(fixture.session.textBoxActivity.isEditing)
        guard let applyFormat = fixture.session.applyTextBoxFormat else { return XCTFail("The text typed in is still formatted.") }
        applyFormat(.bold(true))
        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Gain"])
    }

    func testADoubleClickTypesInABoxAndEscapeLeavesItSelected() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Pole", in: fixture)
        try drag(through: [CGPoint(x: 300, y: 100)], in: fixture)
        let placed = try XCTUnwrap(boxes(fixture).first)

        try drag(through: [placed.middle], in: fixture, clickCount: 2)
        XCTAssertTrue(fixture.session.textBoxActivity.isEditing)
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        textView.insertText(" zero", replacementRange: textView.selectedRange())
        step(in: fixture.session) { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Pole zero"])
        XCTAssertEqual(fixture.session.textBoxActivity.selection?.boxName, placed.name)
        XCTAssertFalse(fixture.session.textBoxActivity.isEditing)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Edit Text")
    }

    /// The box was saved without the word ⌘Z had brought back, as nothing told the box that its text had changed (HUNT-656).
    func testTextBroughtBackByUndoInATextBoxIsKeptWhenTypingEnds() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Pole zero", in: fixture)
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
        let typingHistory = try XCTUnwrap(textView.undoManager)
        textView.breakUndoCoalescing()
        typingHistory.removeAllActions()
        typingHistory.groupsByEvent = false

        textView.setSelectedRange(NSRange(location: 0, length: 5))
        typingHistory.beginUndoGrouping()
        textView.deleteBackward(nil)
        typingHistory.endUndoGrouping()
        typingHistory.undo()
        XCTAssertEqual(textView.string, "Pole zero")
        step(in: fixture.session) { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

        XCTAssertEqual(try XCTUnwrap(boxes(fixture).first).plainText, "Pole zero")
    }

    /// PDFKit magnifies the view the box is typed in, and the zoom was put into the font as well: at 200% the text typed was
    /// four times its size on the page, and jumped to its own size when typing ended.
    func testTextIsTypedAtTheSizeThePageShowsItAtEveryZoom() throws {
        let fixture = try makeFixture(tool: .textBox)
        fixture.view.autoScales = false
        for zoom in [0.5, 1, 2, 3, 3.34] {
            fixture.view.scaleFactor = zoom
            fixture.view.layoutDocumentView()
            fixture.view.go(to: PDFDestination(page: fixture.page, at: CGPoint(x: 0, y: Self.pageSize.height)))
            try drag(through: [CGPoint(x: 40, y: 560)], in: fixture)
            typeInEditor("Pole", in: fixture)
            let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
            let font = try XCTUnwrap(textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            let sizeOnScreen = textView.convert(NSSize(width: font.pointSize, height: font.pointSize), to: fixture.view).height
            let sizeOnPage = try XCTUnwrap(fixture.session.textBoxFormat).attributes.fontSize
            let startOnScreen = textView.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: nil).origin
            let startInView = fixture.view.convert(fixture.window.convertPoint(fromScreen: startOnScreen), from: nil)
            let startOnPage = fixture.view.convert(startInView, to: fixture.page)
            XCTAssertEqual(abs(sizeOnScreen), sizeOnPage * zoom, accuracy: 0.05, "at \(zoom)")
            step(in: fixture.session) { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }
            let box = try XCTUnwrap(boxes(fixture).first)
            XCTAssertEqual(box.runs.first?.attributes.fontSize ?? 0, sizeOnPage, accuracy: 0.01, "The page's own size at \(zoom).")
            XCTAssertEqual(startOnPage.x, box.origin.x + box.style.padding, accuracy: 0.05, "The text starts where the page shows it at \(zoom).")
            step(in: fixture.session) { try? fixture.session.deleteSelectedTextBox() }
        }
    }

    /// Text deleted, then brought back with ⌘Z after a zoom, came back at half its size (HUNT-642).
    func testTextBroughtBackByUndoAfterAZoomKeepsItsSize() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Pole zero", in: fixture)
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
        let typingHistory = try XCTUnwrap(textView.undoManager)
        textView.breakUndoCoalescing()
        typingHistory.removeAllActions()
        typingHistory.groupsByEvent = false
        let typedSize = try XCTUnwrap(fixture.session.textBoxFormat).attributes.fontSize

        textView.setSelectedRange(NSRange(location: 0, length: 4))
        typingHistory.beginUndoGrouping()
        textView.deleteBackward(nil)
        typingHistory.endUndoGrouping()
        fixture.view.scaleFactor *= 2
        typingHistory.undo()
        XCTAssertEqual(textView.string, "Pole zero")
        step(in: fixture.session) { textView.doCommand(by: #selector(NSResponder.cancelOperation(_:))) }

        let box = try XCTUnwrap(boxes(fixture).first)
        XCTAssertEqual(box.plainText, "Pole zero")
        for run in box.runs { XCTAssertEqual(run.attributes.fontSize, typedSize, accuracy: 0.01, "\(run.text)") }
    }

    /// Another device's ink on the page puts a new copy of it in the document, and what was typed in the box from then on
    /// was refused, "This page no longer exists", and lost.
    func testTextTypedInABoxAfterAnotherDeviceWroteOnThePageIsKept() async throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Gain", in: fixture)
        try await fixture.session.takeVersionOfAnotherDevice { otherDevice in
            try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300, y: 100, width: 24, height: 24)),
                                    on: try XCTUnwrap(otherDevice.document.page(at: 0)))
        }
        XCTAssertTrue(fixture.session.textBoxActivity.isEditing, "Typing goes on.")
        typeInEditor(" stage", in: fixture)
        fixture.interaction.input.markupTool = .draw

        let page = try XCTUnwrap(fixture.session.document.page(at: 0))
        XCTAssertEqual(fixture.session.textBoxes(on: page).map(\.plainText), ["Gain stage"], "One box, with what was typed since.")
        XCTAssertNil(fixture.session.errorMessage)
        XCTAssertEqual(page.annotations.filter(PDFNote.isNote).count, 1, "The other device's note stays.")
    }

    /// A box the other device changed is typed on as it left it, and one it deleted ends typing and stays deleted.
    func testABoxChangedOrDeletedOnAnotherDeviceWhileTypedInIsAsItLeftIt() async throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Gain", in: fixture)
        try await fixture.session.takeVersionOfAnotherDevice { otherDevice in
            let page = try XCTUnwrap(otherDevice.document.page(at: 0))
            let box = try XCTUnwrap(otherDevice.textBoxes(on: page).first)
            var changed = box
            changed.runs = [PDFTextRun(text: "Loop gain", attributes: box.leadingAttributes)]
            try otherDevice.changeTextBox(from: box, to: changed, on: otherDevice.historyPage(for: page), actionName: "Edit Text")
        }
        let textView = try XCTUnwrap(fixture.window.firstResponder as? NSTextView)
        XCTAssertEqual(textView.string, "Loop gain")

        try await fixture.session.takeVersionOfAnotherDevice { otherDevice in
            let page = try XCTUnwrap(otherDevice.document.page(at: 0))
            let box = try XCTUnwrap(otherDevice.textBoxes(on: page).first)
            try otherDevice.changeTextBox(from: box, to: nil, on: otherDevice.historyPage(for: page), actionName: "Delete Text Box")
        }
        XCTAssertEqual(fixture.session.textBoxActivity, .idle)
        XCTAssertNil(textView.superview)
        XCTAssertEqual(fixture.session.textBoxes(on: try XCTUnwrap(fixture.session.document.page(at: 0))), [])
        XCTAssertFalse(fixture.session.hasUnsavedChanges)
    }

    func testChoosingAnotherToolEndsTypingAndLetsTheBoxGo() throws {
        let fixture = try makeFixture(tool: .textBox)
        try drag(through: [CGPoint(x: 80, y: 500)], in: fixture)
        typeInEditor("Note", in: fixture)
        step(in: fixture.session) { fixture.interaction.input.markupTool = .draw }
        XCTAssertEqual(boxes(fixture).map(\.plainText), ["Note"])
        XCTAssertEqual(fixture.session.textBoxActivity, .idle)
        XCTAssertNil(fixture.session.textBoxFormat)
    }
}
#endif
