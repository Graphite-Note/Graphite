/**
 * File: MacPDFObjectAccessibilityTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: What VoiceOver finds of the objects of a PDF page on the Mac: an element for each, with its name and place,
 *              through which it is chosen, opened, moved and deleted; and nothing before it asks.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteApple
import GraphiteCore
import PDFKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacPDFObjectAccessibilityTests: XCTestCase {
    private var openedHarness: MacPDFPageToolHarness?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        openedHarness = try await MacPDFPageToolHarness.open(for: self, prefix: "MacPDFObjectAccessibility")
    }

    private func makeFixture() async throws -> MacPDFPageToolHarness {
        let fixture = try XCTUnwrap(openedHarness)
        try await fixture.addOneOfEachKind(endingWith: .shapes)
        return fixture
    }

    private func surface(of fixture: MacPDFPageToolHarness) -> MacPDFToolSurface? {
        fixture.view.subviews.compactMap { subview in subview as? MacPDFToolSurface }.first
    }

    /// The elements as an assistive technology asks for them.
    private func elements(of fixture: MacPDFPageToolHarness) throws -> [MacPDFObjectElement] {
        try XCTUnwrap(try XCTUnwrap(surface(of: fixture)).accessibilityChildren() as? [MacPDFObjectElement])
    }

    private func perform(_ name: String, on element: MacPDFObjectElement) throws -> Bool {
        let action = try XCTUnwrap(element.accessibilityCustomActions()?.first { action in action.name == name }, "No action \(name).")
        return try XCTUnwrap(action.handler)()
    }

    func testNoElementIsMadeBeforeOneIsAskedForOrWithoutAPageTool() async throws {
        let fixture = try await makeFixture()
        XCTAssertTrue(try fixture.pressTab())
        XCTAssertEqual(surface(of: fixture)?.subviews.count, 0, "Choosing with the keyboard makes no elements.")
        XCTAssertEqual(try elements(of: fixture).count, 5)
        fixture.choose(.textSelection)
        XCTAssertNil(surface(of: fixture), "While text is selected the page is as PDFKit describes it.")
    }

    func testEachObjectIsAnElementWithItsNameAndPlaceFromTheTopDown() async throws {
        let fixture = try await makeFixture()
        let elements = try elements(of: fixture)
        XCTAssertEqual(elements.map { element in element.accessibilityLabel() }, ["Title", "Buy milk", "Rectangle", "Signature", "Picture"])
        XCTAssertTrue(elements.allSatisfy { element in element.isAccessibilityElement() && element.accessibilityRole() == .button })
        XCTAssertEqual(elements.map { element in element.accessibilityRoleDescription() }, ["text box", "note", "shape", "signature", "picture"])
        let rectangle = fixture.view.convert(MacPDFPageToolHarness.rectangle.bounds, from: fixture.page)
        let onScreen = fixture.window.convertToScreen(fixture.view.convert(rectangle, to: nil))
        XCTAssertEqual(elements[2].accessibilityFrame().minX, onScreen.minX, accuracy: 1)
        XCTAssertEqual(elements[2].accessibilityFrame().midY, onScreen.midY, accuracy: 1)
        XCTAssertEqual(elements[2].accessibilityFrame().width, onScreen.width, accuracy: 2)
    }

    func testPressingAnElementChoosesItsObjectAndSaysSo() async throws {
        let fixture = try await makeFixture()
        let elements = try elements(of: fixture)
        XCTAssertFalse(elements.contains { element in element.isAccessibilitySelected() })
        XCTAssertTrue(elements[1].accessibilityPerformPress())
        XCTAssertEqual(fixture.chosenObject?.kind, .note)
        XCTAssertEqual(fixture.toolbar.chosenTool, .note)
        XCTAssertEqual(elements.map { element in element.isAccessibilitySelected() }, [false, true, false, false, false])
        XCTAssertTrue(fixture.window.firstResponder === fixture.view, "The arrow keys then move it.")
    }

    func testAnElementMovesItsObjectAndStaysItsElement() async throws {
        let fixture = try await makeFixture()
        let rectangle = try elements(of: fixture)[2]
        let before = rectangle.object.bounds
        try fixture.step { XCTAssertTrue(try perform("Move Down", on: rectangle)) }
        XCTAssertTrue(try perform("Move Right", on: rectangle), "Moves in a row are one step of the history.")
        XCTAssertEqual(try XCTUnwrap(fixture.chosenObject).bounds.minX, before.minX + 10, accuracy: 0.3)
        XCTAssertEqual(try XCTUnwrap(fixture.chosenObject).bounds.minY, before.minY - 10, accuracy: 0.3)
        XCTAssertTrue(try elements(of: fixture)[2] === rectangle, "VoiceOver's cursor stays on it.")
        fixture.session.undoManager.undo()
        XCTAssertEqual(try elements(of: fixture)[2].object.bounds.minY, before.minY, accuracy: 0.3)
    }

    func testAnElementDeletesItsObject() async throws {
        let fixture = try await makeFixture()
        let picture = try XCTUnwrap(try elements(of: fixture).last)
        try fixture.step { XCTAssertTrue(try perform("Delete", on: picture)) }
        XCTAssertTrue(fixture.session.pictures(on: fixture.page).isEmpty)
        XCTAssertEqual(try elements(of: fixture).map { element in element.accessibilityLabel() }, ["Title", "Buy milk", "Rectangle", "Signature"])
        XCTAssertNil(picture.superview)
    }

    func testOnlyWhatHoldsTextIsOpenedToEdit() async throws {
        let fixture = try await makeFixture()
        let elements = try elements(of: fixture)
        let opened = elements.map { element in element.accessibilityCustomActions()?.contains { action in action.name == "Edit" } }
        XCTAssertEqual(opened, [true, true, false, false, false])
        XCTAssertTrue(try perform("Edit", on: elements[0]))
        XCTAssertEqual((fixture.window.firstResponder as? NSTextView)?.string, "Title")
    }

    func testALongTextBoxIsToldByItsBeginningAndAnEmptyNoteIsNamed() throws {
        let fixture = try XCTUnwrap(openedHarness)
        try fixture.addTextBox(String(repeating: "word ", count: 100), at: CGPoint(x: 40, y: 580))
        try fixture.step { try fixture.session.addNote(PDFNote(contents: " ", iconBounds: CGRect(x: 40, y: 40, width: 24, height: 24)), on: fixture.page) }
        fixture.choose(.note)
        let names = try elements(of: fixture).map { element in try XCTUnwrap(element.accessibilityLabel()) }
        XCTAssertEqual(names.count, 2)
        XCTAssertLessThan(try XCTUnwrap(names.first).count, 210)
        XCTAssertTrue(try XCTUnwrap(names.first).hasPrefix("word word"))
        XCTAssertEqual(names.last, "Empty Note")
    }
}
#endif
