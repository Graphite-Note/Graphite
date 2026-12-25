/**
 * File: MacPDFTapeTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: Tape on the Mac: the Shapes tool lays strips and moves, recolours and deletes them as shapes, a click while no page
 *              tool is in use uncovers a strip and covers it again, and its right-click menu does the same.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFTapeTests: XCTestCase {
    /// Opened before each test, whose body runs synchronously as AppKit's events do (see `MacPDFPageToolsTests`).
    private var openedHarness: MacPDFPageToolHarness?
    private let blue = PDFTextColor(red: 0, green: 0, blue: 1)

    override func setUp() async throws {
        try await super.setUp()
        openedHarness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFTape")
    }

    /// A page with one strip, laid by dragging the Shapes tool with Tape chosen.
    private func fixtureWithTape() throws -> MacPDFPageToolHarness {
        let fixture = try XCTUnwrap(openedHarness)
        fixture.choose(.shapes)
        fixture.toolbar.useShapeStyle(PDFMarkupShapeStyle(kind: .oval, borderColor: .black, fillColor: nil, width: .medium, isTape: true, tapeColor: blue))
        try fixture.drag(through: [CGPoint(x: 100, y: 400), CGPoint(x: 180, y: 400), CGPoint(x: 250, y: 400)])
        return fixture
    }

    private func tape(_ fixture: MacPDFPageToolHarness) throws -> PDFAnnotation {
        try XCTUnwrap(fixture.session.tapeAnnotations(on: fixture.page).first)
    }

    func testTheShapesToolLaysMovesRecoloursAndDeletesTapeEachAsOneStep() throws {
        let fixture = try fixtureWithTape()
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Add Tape")
        let laid = try XCTUnwrap(PDFShape(annotation: try tape(fixture)))
        XCTAssertEqual(laid.boxRectangle.width, 150, accuracy: 0.5)
        XCTAssertEqual(laid.boxRectangle.height, PDFShape.thinnestTape, accuracy: 0.5)
        XCTAssertEqual(laid.tapeColor, blue)
        XCTAssertEqual(fixture.tools?.shapes?.selectedShapeName, laid.name)

        try fixture.drag(through: [CGPoint(x: 150, y: 400), CGPoint(x: 170, y: 380)])
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Move Tape")
        XCTAssertEqual(try XCTUnwrap(PDFShape(annotation: try tape(fixture))).boxRectangle.minX, laid.boxRectangle.minX + 20, accuracy: 0.5)

        let green = PDFTextColor(red: 0, green: 1, blue: 0)
        fixture.step {
            fixture.toolbar.chooseShapeStyle(PDFMarkupShapeStyle(kind: .oval, borderColor: .black, fillColor: nil, width: .medium, isTape: true, tapeColor: green))
        }
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Format Tape")
        XCTAssertEqual(PDFShape(annotation: try tape(fixture))?.tapeColor, green)

        try fixture.step { XCTAssertTrue(try fixture.pressDelete()) }
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Delete Tape")
        XCTAssertEqual(fixture.session.tapeAnnotations(on: fixture.page), [])
        fixture.session.undoManager.undo()
        XCTAssertEqual(fixture.session.tapeAnnotations(on: fixture.page).count, 1)
    }

    func testSelectingTapeKeepsTheLookOfTheNextShapeAndTheReverse() throws {
        let fixture = try fixtureWithTape()
        let red = PDFTextColor(red: 1, green: 0, blue: 0)
        let nextShape = PDFMarkupShapeStyle(kind: .arrow, borderColor: red, fillColor: nil, width: .bold)
        fixture.toolbar.useShapeStyle(nextShape)
        try fixture.drag(through: [CGPoint(x: 100, y: 200), CGPoint(x: 200, y: 150)])

        // A click on the strip selects it.
        fixture.tools?.mouseDown(try fixture.event(.leftMouseDown, at: CGPoint(x: 170, y: 400)))
        fixture.tools?.mouseUp(try fixture.event(.leftMouseUp, at: CGPoint(x: 170, y: 400)))
        var expected = nextShape
        expected.isTape = true
        expected.tapeColor = blue
        XCTAssertEqual(fixture.toolbar.shapeStyle, expected, "Only the tape's own choices follow the strip.")

        // A click on the arrow's shaft selects it.
        fixture.tools?.mouseDown(try fixture.event(.leftMouseDown, at: CGPoint(x: 150, y: 175)))
        fixture.tools?.mouseUp(try fixture.event(.leftMouseUp, at: CGPoint(x: 150, y: 175)))
        expected.isTape = false
        XCTAssertEqual(fixture.toolbar.shapeStyle, expected, "The tape's colour stays while a shape is selected.")
    }

    func testAClickUncoversTapeAndTheNextCoversItWithoutChangingThePDF() throws {
        let fixture = try fixtureWithTape()
        fixture.choose(.textSelection)
        let version = fixture.session.changeVersion
        let onTape = CGPoint(x: 170, y: 400)

        XCTAssertTrue(fixture.interaction.handleMouseDown(try fixture.event(.leftMouseDown, at: onTape)), "The click is the tape's alone.")
        fixture.interaction.mouseUpFinished()
        XCTAssertTrue(try tape(fixture).isUncoveredTape)

        XCTAssertFalse(fixture.interaction.handleMouseDown(try fixture.event(.leftMouseDown, at: onTape)), "PDFKit may select what is uncovered.")
        XCTAssertTrue(try tape(fixture).isUncoveredTape, "It covers only as the button lifts, unless text was selected.")
        fixture.interaction.mouseUpFinished()
        XCTAssertFalse(try tape(fixture).isUncoveredTape)

        XCTAssertFalse(fixture.interaction.handleMouseDown(try fixture.event(.leftMouseDown, at: CGPoint(x: 170, y: 200))))
        fixture.interaction.mouseUpFinished()
        XCTAssertFalse(try tape(fixture).isUncoveredTape, "A click beside it leaves it.")
        XCTAssertEqual(fixture.session.changeVersion, version)
        XCTAssertEqual(fixture.session.undoManager.undoActionName, "Add Tape")
    }

    func testTheRightClickMenuUncoversAndCoversTape() throws {
        let fixture = try fixtureWithTape()
        for tool in [PDFMarkupTool.textSelection, .shapes] {
            fixture.choose(tool)
            for (title, isUncoveredAfterwards) in [("Uncover Tape", true), ("Cover Tape", false)] {
                let menu = try XCTUnwrap(fixture.interaction.menu(for: try fixture.event(.rightMouseDown, at: CGPoint(x: 170, y: 400)), defaultMenu: nil))
                let index = menu.indexOfItem(withTitle: title)
                XCTAssertGreaterThanOrEqual(index, 0, "\(title) in \(menu.items.map(\.title))")
                guard index >= 0 else { return }
                menu.performActionForItem(at: index)
                XCTAssertEqual(try tape(fixture).isUncoveredTape, isUncoveredAfterwards)
            }
            XCTAssertNil(fixture.interaction.menu(for: try fixture.event(.rightMouseDown, at: CGPoint(x: 170, y: 100)), defaultMenu: nil)?.item(withTitle: "Uncover Tape"))
        }
    }

    /// The strip stood over its words until its page was scrolled away and back: PDFKit draws its layer again only when one of
    /// the strip's own values is set.
    func testAStripIsDrawnAgainAtOnceWhenItIsUncoveredAndCovered() async throws {
        let fixture = try fixtureWithTape()
        fixture.choose(.textSelection)
        let strip = try tape(fixture)
        var stripsLayer: CALayer?
        try await waitUntil("PDFKit has made the strip's layer") {
            stripsLayer = fixture.view.annotationLayerResolution.layers { annotation in annotation === strip }.first
            return stripsLayer != nil
        }
        let layer = try XCTUnwrap(stripsLayer)
        for isUncovered in [true, false] {
            layer.displayIfNeeded()
            XCTAssertFalse(layer.needsDisplay())
            fixture.session.setTapeUncovered(isUncovered, [strip], on: fixture.page)
            XCTAssertTrue(layer.needsDisplay(), "Drawn again once \(isUncovered ? "uncovered" : "covered").")
        }
    }
}
#endif
