/**
 * File: MacPDFMarkupInteractionTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Text markup with the Mac's pointer and keyboard: the highlighter marking a selection, the right-click
 *              menus of selected text and of a mark, and Delete removing a selected mark, each one undo step.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFMarkupInteractionTests: XCTestCase {
    private static let pageText = "The gain sets the bandwidth of the stage."
    private static let pageSize = CGSize(width: 400, height: 600)

    private struct Fixture {
        let session: PDFSession
        let view: GraphiteMacPDFView
        let window: NSWindow
        let interaction: MacPDFMarkupInteraction
        let page: PDFPage
    }

    private func makeFixture(tool: PDFMarkupTool = .textSelection, style: PDFMarkupStyle = .default) async throws -> Fixture {
        let directory = try TemporaryVault.make(prefix: "MacPDFMarkupInteraction", for: self).root
        let location = directory.appendingPathComponent("Lecture.pdf")
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: Self.pageText, attributes: [.font: NSFont.systemFont(ofSize: 18)]).draw(at: CGPoint(x: 40, y: 500))
        NSGraphicsContext.restoreGraphicsState()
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
        view.layoutSubtreeIfNeeded()
        let interaction = MacPDFMarkupInteraction(session: session, view: view)
        interaction.pageToolPreferences = try IsolatedDeviceState.make(prefix: "MacPDFMarkupInteraction", for: self).preferences
        interaction.input = PDFAnnotationInput(isEnabled: true, drawsWithFinger: false, showsToolPicker: false, markupTool: tool, markupStyle: style)
        view.markupInteraction = interaction
        addTeardownBlock { interaction.stopObservingSelection() }
        return Fixture(session: session, view: view, window: window, interaction: interaction, page: try XCTUnwrap(session.document.page(at: 0)))
    }

    private func select(_ word: String, in fixture: Fixture) throws {
        let range = (Self.pageText as NSString).range(of: word)
        fixture.view.currentSelection = try XCTUnwrap(fixture.page.selection(for: range))
    }

    private func marks(on page: PDFPage) -> [PDFMarkup] {
        page.annotations.compactMap(PDFMarkup.init(annotation:))
    }

    /// A step as one user action makes it, closing its undo group.
    private func step(in session: PDFSession, _ operation: () -> Void) {
        session.undoManager.beginUndoGrouping()
        operation()
        session.undoManager.endUndoGrouping()
    }

    /// A mouse event at the middle of `word` on the page, in window coordinates.
    private func mouseEvent(_ type: NSEvent.EventType, on word: String, modifiers: NSEvent.ModifierFlags = [], in fixture: Fixture) throws -> NSEvent {
        let range = (Self.pageText as NSString).range(of: word)
        let wordBounds = try XCTUnwrap(fixture.page.selection(for: range)).bounds(for: fixture.page)
        let viewPoint = fixture.view.convert(CGPoint(x: wordBounds.midX, y: wordBounds.midY), from: fixture.page)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: fixture.view.convert(viewPoint, to: nil), modifierFlags: modifiers, timestamp: 0,
                                                windowNumber: fixture.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    func testTheHighlighterMarksTheSelectionWhenTheMouseIsLetGo() async throws {
        let fixture = try await makeFixture(tool: .highlight, style: .highlight(.green))
        try select("bandwidth", in: fixture)

        step(in: fixture.session) { fixture.interaction.mouseUpFinished() }

        XCTAssertEqual(marks(on: fixture.page).map(\.kind), [.highlight])
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.green])
        XCTAssertNil(fixture.view.currentSelection, "The marked text is no longer selected.")
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Highlight")
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(marks(on: fixture.page), [], "One undo step takes the mark away.")
    }

    /// Find Next selected its match while the mark clicked before stayed the one Delete and the row's colours changed (HUNT-497).
    func testTextSelectedAfterAMarkWasClickedLetsGoOfTheMark() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.green)) }
        XCTAssertTrue(fixture.interaction.handleMouseDown(try mouseEvent(.leftMouseDown, on: "bandwidth", in: fixture)))
        XCTAssertNotNil(fixture.interaction.selectedMark)
        for _ in 0..<20 { await Task.yield() } // PDFKit may post the change of selection a turn later.
        XCTAssertNotNil(fixture.interaction.selectedMark, "The mark's own text being selected keeps it.")

        try select("gain", in: fixture)
        try await waitUntil("the mark is let go") { fixture.interaction.selectedMark == nil }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.green])
    }

    /// Caps Lock counted as a held key, so a click selected no mark while it was on (HUNT-564).
    func testAClickSelectsAMarkWhileCapsLockIsOnAndNotWithCommandHeld() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.green)) }

        XCTAssertFalse(fixture.interaction.handleMouseDown(try mouseEvent(.leftMouseDown, on: "bandwidth", modifiers: .command, in: fixture)))
        XCTAssertNil(fixture.interaction.selectedMark)
        XCTAssertTrue(fixture.interaction.handleMouseDown(try mouseEvent(.leftMouseDown, on: "bandwidth", modifiers: .capsLock, in: fixture)))
        XCTAssertNotNil(fixture.interaction.selectedMark)
    }

    func testTextSelectionLeavesTheSelectionUnmarked() async throws {
        let fixture = try await makeFixture(tool: .textSelection)
        try select("bandwidth", in: fixture)
        fixture.interaction.mouseUpFinished()
        XCTAssertEqual(marks(on: fixture.page), [])
        XCTAssertNotNil(fixture.view.currentSelection)
    }

    func testAProtectedPDFTakesNoMarks() async throws {
        let fixture = try await makeFixture(tool: .highlight)
        fixture.interaction.input.isEnabled = false
        try select("bandwidth", in: fixture)
        fixture.interaction.mouseUpFinished()
        XCTAssertEqual(marks(on: fixture.page), [])
        let defaultMenu = NSMenu()
        XCTAssertTrue(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: defaultMenu) === defaultMenu)
    }

    func testRightClickingSelectedTextOffersTheMarksAndLinksBeforePDFKitsItems() async throws {
        let fixture = try await makeFixture()
        var copiedLinkPage: Int?
        fixture.interaction.linkActions = PDFLinkActions(copyLink: { pageIndex in copiedLinkPage = pageIndex }, copyTextLink: { _ in }, copyQuote: { _ in },
                                                         quoteInNote: nil, noteName: nil)
        try select("bandwidth", in: fixture)
        let defaultMenu = NSMenu()
        defaultMenu.addItem(withTitle: "Copy", action: nil, keyEquivalent: "")

        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: defaultMenu))

        let titles = menu.items.map { item in item.isSeparatorItem ? "-" : item.title }
        XCTAssertEqual(titles, ["Highlight Yellow", "Highlight Green", "Highlight Blue", "Highlight Pink", "Highlight Purple", "Underline", "Strikethrough",
                                "-", "Copy Link to Selection", "Copy Link to Page", "Copy as Quote", "-", "Copy"])
        let underlineIndex = try XCTUnwrap(titles.firstIndex(of: "Underline"))
        step(in: fixture.session) { menu.performActionForItem(at: underlineIndex) }
        XCTAssertEqual(marks(on: fixture.page).map(\.kind), [.underline])
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.red])

        try select("gain", in: fixture)
        let secondMenu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "gain", in: fixture), defaultMenu: NSMenu()))
        secondMenu.performActionForItem(at: try XCTUnwrap(secondMenu.items.firstIndex { item in item.title == "Copy Link to Page" }))
        XCTAssertEqual(copiedLinkPage, 0)
    }

    func testRightClickingAMarkCopiesALinkToIt() async throws {
        let fixture = try await makeFixture()
        var linkedTexts: [PDFLinkedText] = []
        fixture.interaction.linkActions = PDFLinkActions(copyLink: { _ in }, copyTextLink: { linkedText in linkedTexts.append(linkedText) }, copyQuote: { _ in },
                                                         quoteInNote: nil, noteName: nil)
        for (style, title) in [(PDFMarkupStyle.highlight(.yellow), "Highlight"), (.underline, "Underline"), (.strikeOut, "Strikethrough")] {
            try select("bandwidth", in: fixture)
            step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: style) }
            let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
            menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { item in item.title == "Copy Link to \(title)" }, "\(menu.items.map(\.title))"))
            step(in: fixture.session) { menu.performActionForItem(at: menu.items.count - 1) }
        }
        XCTAssertEqual(linkedTexts.map { linkedText in linkedText.text.trimmingCharacters(in: .whitespacesAndNewlines) }, ["bandwidth", "bandwidth", "bandwidth"])
        XCTAssertEqual(marks(on: fixture.page), [], "Copying a link leaves no mark.")
    }

    /// A PDF protected from changes had no items of Graphite's in its menu, although a link changes nothing.
    func testAPDFThatTakesNoMarksStillOffersLinks() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }
        fixture.interaction.input = PDFAnnotationInput(isEnabled: false, drawsWithFinger: false, showsToolPicker: false, markupTool: .textSelection, markupStyle: .default)
        var linkedText: PDFLinkedText?
        fixture.interaction.linkActions = PDFLinkActions(copyLink: { _ in }, copyTextLink: { copied in linkedText = copied }, copyQuote: { _ in },
                                                         quoteInNote: nil, noteName: nil)
        try select("bandwidth", in: fixture)
        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        XCTAssertEqual(menu.items.map { item in item.isSeparatorItem ? "-" : item.title },
                       ["Copy Link to Highlight", "Copy Link to Selection", "Copy Link to Page", "Copy as Quote", "-"])
        menu.performActionForItem(at: 0)
        XCTAssertEqual(linkedText?.region, marks(on: fixture.page).first.flatMap { _ in fixture.page.annotations.first?.bounds })
    }

    func testRightClickingAMarkRecoloursOrRemovesIt() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }

        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        let titles = menu.items.map { item in item.isSeparatorItem ? "-" : item.title }
        XCTAssertEqual(titles, ["Yellow", "Green", "Blue", "Pink", "Purple", "Other Color…", "-", "Remove Highlight"])
        XCTAssertEqual(menu.items.first?.state, .on, "The mark's colour is ticked.")

        step(in: fixture.session) { menu.performActionForItem(at: 2) }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.blue])

        let secondMenu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        step(in: fixture.session) { secondMenu.performActionForItem(at: secondMenu.items.count - 1) }
        XCTAssertEqual(marks(on: fixture.page), [])
    }

    /// Undo goes to what has the keyboard: a note typed in on the other side kept it, and lost its last words instead.
    func testTheMenuOfAMarkBringsTheKeyboardToThePDFForItsUndo() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }
        fixture.window.makeFirstResponder(nil)
        var focusedSideCount = 0
        fixture.view.focusSide = { focusedSideCount += 1 }
        let menu = try XCTUnwrap(fixture.view.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture)))
        XCTAssertEqual(menu.items.last?.title, "Remove Highlight")
        XCTAssertTrue(fixture.window.firstResponder === fixture.view)
        XCTAssertEqual(focusedSideCount, 1)
    }

    func testAPageTurnedFromThePagesMenuIsTakenBackByUndo() async throws {
        let fixture = try await makeFixture()
        let viewer = PDFSessionViewer()
        viewer.view = fixture.view
        fixture.window.makeFirstResponder(nil)
        let commands = PDFPageCommands(session: fixture.session, viewer: viewer)
        step(in: fixture.session) { commands.rotate(pages: [0], clockwise: true) }
        let page = try XCTUnwrap(fixture.session.document.page(at: 0))
        XCTAssertEqual(page.rotation, 90)
        XCTAssertTrue(fixture.window.firstResponder === fixture.view)
        fixture.window.firstResponder?.undoManager?.undo()
        XCTAssertEqual(page.rotation, 0)
    }

    func testAClickSelectsAMarkAndDeleteRemovesIt() async throws {
        let fixture = try await makeFixture(tool: .highlight)
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.pink)) }

        fixture.window.makeFirstResponder(nil)
        var focusedSideCount = 0
        fixture.view.focusSide = { focusedSideCount += 1 }
        fixture.view.mouseDown(with: try mouseEvent(.leftMouseDown, on: "bandwidth", in: fixture))
        XCTAssertTrue(fixture.window.firstResponder === fixture.view, "A click on a mark gives the PDF the keyboard, for Delete.")
        XCTAssertEqual(focusedSideCount, 1, "A click on the PDF focuses its side of the split, which the side's own tap never sees.")
        XCTAssertEqual(fixture.view.currentSelection?.string?.trimmingCharacters(in: .whitespaces), "bandwidth", "The mark shows as its text selected.")
        fixture.interaction.mouseUpFinished()
        XCTAssertEqual(marks(on: fixture.page).count, 1, "Letting go after choosing a mark does not mark it again.")

        let delete = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: fixture.window.windowNumber,
                                                    context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51))
        step(in: fixture.session) { XCTAssertTrue(fixture.interaction.handleKeyDown(delete)) }
        XCTAssertEqual(marks(on: fixture.page), [])
        XCTAssertFalse(fixture.interaction.handleKeyDown(delete), "With no mark selected, Delete goes on to PDFKit.")

        fixture.session.undoAvailability.undo()
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.pink], "Undo puts the removed mark back.")
    }

    func testEditUndoAndRedoReachThePDFsHistory() async throws {
        let fixture = try await makeFixture()
        XCTAssertTrue(fixture.view.undoManager === fixture.session.undoManager)
        fixture.view.undo(nil)
        XCTAssertNil(fixture.session.errorMessage, "With nothing to undo, Undo does nothing.")
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }

        fixture.view.undo(nil)
        XCTAssertEqual(marks(on: fixture.page), [], "Edit › Undo and ⌘Z undo the PDF's own steps.")
        fixture.view.redo(nil)
        XCTAssertEqual(marks(on: fixture.page).map(\.kind), [.highlight])
    }

    func testAMarkAnotherApplicationMadeIsRecolouredAndItsOwnColourComesBackOnUndo() async throws {
        let fixture = try await makeFixture()
        let wordBounds = try XCTUnwrap(fixture.page.selection(for: (Self.pageText as NSString).range(of: "bandwidth"))).bounds(for: fixture.page)
        let foreignMark = PDFAnnotation(bounds: wordBounds, forType: .highlight, withProperties: nil)
        foreignMark.quadrilateralPoints = [NSPoint(x: 0, y: wordBounds.height), NSPoint(x: wordBounds.width, y: wordBounds.height),
                                           NSPoint(x: 0, y: 0), NSPoint(x: wordBounds.width, y: 0)].map { point in NSValue(point: point) }
        let orange = NSColor(deviceRed: 1, green: 0.5, blue: 0, alpha: 1)
        foreignMark.color = orange
        foreignMark.contents = "Their note"
        fixture.page.addAnnotation(foreignMark)

        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        XCTAssertEqual(menu.items.last?.title, "Remove Highlight")
        XCTAssertEqual(menu.items.first?.title, "#FF8000", "The mark's own colour, none of the saved ones, comes first.")
        XCTAssertEqual(menu.items.first?.state, .on)
        let greenIndex = try XCTUnwrap(menu.items.firstIndex { item in item.title == "Green" })
        step(in: fixture.session) { menu.performActionForItem(at: greenIndex) }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.green])

        fixture.session.undoAvailability.undo()
        let restored = try XCTUnwrap(fixture.page.annotations.first { annotation in annotation.type == "Highlight" })
        let components = try XCTUnwrap(restored.color.usingColorSpace(.deviceRGB))
        XCTAssertEqual(components.redComponent, 1, accuracy: 0.01, "Undo gives the other application's mark its own colour, not the nearest of Graphite's.")
        XCTAssertEqual(components.greenComponent, 0.5, accuracy: 0.01)
        XCTAssertEqual(components.blueComponent, 0, accuracy: 0.01)
        XCTAssertEqual(restored.contents, "Their note")
    }

    /// Clicks the mark on `word`, as the pointer does, with the row's model attached.
    private func clickMark(on word: String, in fixture: Fixture, toolbar: PDFMarkupToolbar) throws {
        fixture.interaction.toolbar = toolbar
        XCTAssertTrue(fixture.interaction.handleMouseDown(try mouseEvent(.leftMouseDown, on: word, in: fixture)))
        fixture.interaction.mouseUpFinished()
    }

    func testASelectedMarkShowsInTheRowAndASwatchRecoloursItWithoutASecondMark() async throws {
        let fixture = try await makeFixture(tool: .highlight, style: .highlight(.yellow))
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { fixture.interaction.mouseUpFinished() }
        let toolbar = PDFMarkupToolbar()
        toolbar.choose(.highlight)

        try clickMark(on: "bandwidth", in: fixture, toolbar: toolbar)
        XCTAssertEqual(toolbar.selectedMarkAppearance, PDFSelectedMarkAppearance(kind: .highlight, color: .yellow))

        step(in: fixture.session) { toolbar.changeSelectedMark(.recolor(.green)) }
        toolbar.selectedMarkMayHaveChanged()
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.green], "Recoloured, with no second mark.")
        XCTAssertEqual(toolbar.selectedMarkAppearance?.color, .green, "The row ticks the new colour; the mark stays selected.")
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Change Color")

        // The row's way before (marking the mark's selected text again) recolours it too.
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.blue)) }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.blue])

        fixture.session.undoAvailability.undo()
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.yellow], "Each recolouring is one step.")
    }

    /// The colour panel, the mark's menu and the row went on naming the page as it was before another device wrote on it, and
    /// a colour chosen then did nothing (HUNT-875).
    func testAMarkIsRecolouredAndRemovedOnThePageAnotherDeviceWroteOn() async throws {
        let fixture = try await makeFixture()
        func marksNow() throws -> [PDFMarkup] { marks(on: try XCTUnwrap(fixture.session.document.page(at: 0))) }
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }
        let toolbar = PDFMarkupToolbar()
        try clickMark(on: "bandwidth", in: fixture, toolbar: toolbar)
        // Other Color… recolours through the same call as the menu's own colours.
        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        for distance in [0, 40] as [CGFloat] {
            try await fixture.session.takeVersionOfAnotherDevice { otherDevice in
                try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300 - distance, y: 100, width: 24, height: 24)),
                                        on: try XCTUnwrap(otherDevice.document.page(at: 0)))
            }
        }

        menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { item in item.title == "Green" }))
        XCTAssertEqual(try marksNow().map(\.color), [.green])
        toolbar.changeSelectedMark(.recolor(.blue))
        XCTAssertEqual(try marksNow().map(\.color), [.blue])
        XCTAssertNotNil(fixture.interaction.selectedMark, "The mark stays selected.")
        toolbar.changeSelectedMark(.remove)
        XCTAssertEqual(try marksNow(), [])
        XCTAssertNil(fixture.session.errorMessage)
    }

    func testRemoveInTheRowDeletesTheSelectedMarkAndKeepsTheOtherChanges() async throws {
        let fixture = try await makeFixture()
        try select("gain", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .underline) }
        let toolbar = PDFMarkupToolbar()

        try clickMark(on: "bandwidth", in: fixture, toolbar: toolbar)
        XCTAssertEqual(toolbar.selectedMarkAppearance, PDFSelectedMarkAppearance(kind: .underline, color: .red))
        step(in: fixture.session) { toolbar.changeSelectedMark(.recolor(.blue)) }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.yellow, .blue], "An underline recolours as a highlight does.")

        step(in: fixture.session) { toolbar.changeSelectedMark(.remove) }
        XCTAssertEqual(marks(on: fixture.page).map(\.kind), [.highlight], "Only the selected mark goes.")
        XCTAssertNil(toolbar.selectedMarkAppearance, "Nothing is selected any more.")
        XCTAssertNil(fixture.view.currentSelection)
        XCTAssertEqual(fixture.session.undoAvailability.undoActionName, "Remove Underline")
        fixture.session.undoAvailability.undo()
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [.yellow, .blue])
    }

    func testARowLeftWithAMarkWhoseMakingWasUndoneLetsGoOfIt() async throws {
        let fixture = try await makeFixture()
        try select("bandwidth", in: fixture)
        step(in: fixture.session) { PDFSelectionMarking.markSelection(of: fixture.view, in: fixture.session, as: .highlight(.yellow)) }
        let toolbar = PDFMarkupToolbar()
        try clickMark(on: "bandwidth", in: fixture, toolbar: toolbar)

        fixture.session.undoAvailability.undo()
        toolbar.selectedMarkMayHaveChanged()
        XCTAssertNil(toolbar.selectedMarkAppearance, "The row no longer shows a mark that is gone.")
        toolbar.changeSelectedMark(.recolor(.green))
        XCTAssertNil(fixture.session.errorMessage)
        XCTAssertEqual(marks(on: fixture.page), [])
    }

    func testTheMenusOfferTheSavedTextMarkColours() async throws {
        let fixture = try await makeFixture()
        let orange = try XCTUnwrap(PDFMarkupColor(hex: "#FF8000"))
        PDFTextMarkColors.save(orange, in: fixture.interaction.pageToolPreferences)
        try select("bandwidth", in: fixture)

        let menu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        let orangeIndex = try XCTUnwrap(menu.items.firstIndex { item in item.title == "Highlight #FF8000" })
        step(in: fixture.session) { menu.performActionForItem(at: orangeIndex) }
        XCTAssertEqual(marks(on: fixture.page).map(\.color), [orange])

        let markMenu = try XCTUnwrap(fixture.interaction.menu(for: try mouseEvent(.rightMouseDown, on: "bandwidth", in: fixture), defaultMenu: NSMenu()))
        XCTAssertEqual(markMenu.items.prefix(6).map(\.title), ["Yellow", "Green", "Blue", "Pink", "Purple", "#FF8000"])
        XCTAssertEqual(markMenu.items[5].state, .on)
    }

    func testAClickBesideTheMarksGoesOnToPDFKit() async throws {
        let fixture = try await makeFixture()
        XCTAssertFalse(fixture.interaction.handleMouseDown(try mouseEvent(.leftMouseDown, on: "gain", in: fixture)))
    }
}
#endif
