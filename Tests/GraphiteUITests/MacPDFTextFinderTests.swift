/**
 * File: MacPDFTextFinderTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Finding text in a PDF on the Mac: every match found and highlighted, the first on or after the page in
 *              view shown selected, Next and Previous wrapping, a new text replacing the search, the find bar's
 *              keys, how it opens and closes, and its width with the count drawn inside the field, the search run
 *              again after the pages change, and nothing written to the PDF.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacPDFTextFinderTests: XCTestCase {
    /// "bandwidth" is on page 1 once, page 2 twice and page 3 once; "Café" on page 3 only.
    private static let pageLines = [
        ["The gain sets the bandwidth of the stage.", "A second line on the first page."],
        ["Page two halves the bandwidth.", "The bandwidth again, lower down."],
        ["Le Café du coin.", "The last bandwidth is here."],
    ]
    private static let pageSize = CGSize(width: 400, height: 600)

    private struct Fixture {
        let session: PDFSession
        let view: PDFView
        let window: NSWindow
        let finder: MacPDFTextFinder
    }

    private func makeFixture(pageLines: [[String]] = MacPDFTextFinderTests.pageLines, lineSpacing: CGFloat = 200) async throws -> Fixture {
        let directory = try TemporaryVault.make(prefix: "MacPDFTextFinder", for: self).root
        let location = directory.appendingPathComponent("Lecture.pdf")
        var mediaBox = CGRect(origin: .zero, size: Self.pageSize)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for lines in pageLines {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            for (lineIndex, line) in lines.enumerated() {
                NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 18)]).draw(at: CGPoint(x: 40, y: 500 - CGFloat(lineIndex) * lineSpacing))
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()

        let session = try await PDFSession.open(location)
        let view = PDFView(frame: CGRect(origin: .zero, size: Self.pageSize))
        view.document = session.document
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let finder = MacPDFTextFinder(document: session.document, turns: session.searchTurns, view: { [weak view] in view })
        addTeardownBlock { finder.clear() }
        return Fixture(session: session, view: view, window: window, finder: finder)
    }

    /// PDFKit's find runs on the main thread's run loop in slices.
    private func waitForTheSearch(of finder: MacPDFTextFinder) {
        let deadline = Date().addingTimeInterval(10)
        while finder.progress == .searching, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(finder.progress, .finished)
    }

    private func pageIndex(of selection: PDFSelection?, in fixture: Fixture) -> Int? {
        selection?.pages.first.map { page in fixture.session.document.index(for: page) }
    }

    func testEveryMatchIsHighlightedAndTheFirstOnOrAfterThePageInViewIsShownSelected() async throws {
        let fixture = try await makeFixture()
        fixture.view.go(to: try XCTUnwrap(fixture.session.document.page(at: 1)))
        let changeVersion = fixture.session.changeVersion

        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)

        XCTAssertEqual(fixture.finder.matchCount, 4)
        XCTAssertEqual(fixture.view.highlightedSelections?.count, 4, "Every match is highlighted on the pages.")
        XCTAssertEqual(fixture.finder.currentMatchIndex, 1, "The first match of page 2, the page in view.")
        XCTAssertEqual(pageIndex(of: fixture.view.currentSelection, in: fixture), 1)
        XCTAssertEqual(fixture.view.currentSelection?.string, "bandwidth")
        XCTAssertEqual(fixture.finder.statusText, "2 of 4")
        XCTAssertEqual(fixture.session.changeVersion, changeVersion, "Finding changes nothing in the PDF.")
        XCTAssertFalse(fixture.session.hasUnsavedChanges)
        XCTAssertFalse(fixture.session.undoManager.canUndo, "Finding adds no step to the PDF's history.")
    }

    /// A page has a line break where a line ends: a phrase that went on in the next line was "Not found".
    func testAPhraseThatGoesOnInTheNextLineIsFoundInTheOrderOfTheText() async throws {
        let fixture = try await makeFixture(pageLines: [["The first filter", "is a low pass, and", "the filter is a pair."], ["This filter is a", "comb."]],
                                            lineSpacing: 24)
        fixture.finder.search(for: "filter is a")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.statusText, "1 of 3")
        var texts: [String] = []
        for _ in 0..<3 {
            texts.append(try XCTUnwrap(fixture.finder.currentMatchText))
            fixture.finder.showMatch(.forward)
        }
        XCTAssertEqual(texts, ["filter\nis a", "filter is a", "filter is a"])
        XCTAssertEqual(fixture.view.highlightedSelections?.count, 3)
        fixture.finder.search(for: "low pass filter")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.statusText, "Not found")
    }

    /// A narrow column breaks a phrase over three lines, and cuts its words.
    func testAPhraseOverThreeLinesAndAWordCutByAHyphenAreFound() async throws {
        let fixture = try await makeFixture(pageLines: [["The output of a low", "pass", "filter with one tran-", "sistor and a high-", "pass stage."],
                                                        ["A transistor, a low pass filter", "and - a dash -", "stage."],
                                                        ["Both pre-", "and post-tests of a 16-", "bit con-", "verter --", "slow."]], lineSpacing: 24)
        for (text, found) in [("low pass filter", ["low\npass\nfilter", "low pass filter"]), ("Transistor", ["tran-\nsistor", "transistor"]),
                              ("high-pass stage", ["high-\npass stage"]), ("highpass", ["high-\npass"]), ("one transistor and", ["one tran-\nsistor and"]),
                              ("dash stage", []), ("dash - stage", ["dash -\nstage"]), ("16-bit converter", ["16-\nbit con-\nverter"]),
                              ("pre- and post-tests", ["pre-\nand post-tests"]), ("converter -- slow", ["con-\nverter --\nslow"])] {
            fixture.finder.search(for: text)
            waitForTheSearch(of: fixture.finder)
            var texts: [String] = []
            for _ in 0..<fixture.finder.matchCount {
                texts.append(try XCTUnwrap(fixture.finder.currentMatchText))
                fixture.finder.showMatch(.forward)
            }
            XCTAssertEqual(texts, found, text)
        }
        XCTAssertFalse(fixture.session.hasUnsavedChanges)
    }

    func testStraightQuotationMarksFindCurlyOnes() async throws {
        let fixture = try await makeFixture(pageLines: [["We don’t call it “gain” (‘slope’).", "It doesn't matter."]], lineSpacing: 24)
        for (text, found) in [("don't", "don’t"), ("\"gain\"", "“gain”"), ("'slope'", "‘slope’"), ("doesn't", "doesn't"), ("don’t", "don’t")] {
            fixture.finder.search(for: text)
            waitForTheSearch(of: fixture.finder)
            XCTAssertEqual(fixture.finder.currentMatchText, found, text)
        }
    }

    func testNextAndPreviousMoveThroughTheMatchesAndWrapAtBothEnds() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.currentMatchIndex, 0)

        fixture.finder.showMatch(.backward)
        XCTAssertEqual(fixture.finder.currentMatchIndex, 3, "Before the first match comes the last.")
        XCTAssertEqual(pageIndex(of: fixture.view.currentSelection, in: fixture), 2)
        fixture.finder.showMatch(.forward)
        XCTAssertEqual(fixture.finder.currentMatchIndex, 0, "After the last match comes the first.")
        fixture.finder.showMatch(.forward)
        fixture.finder.showMatch(.forward)
        XCTAssertEqual(fixture.finder.currentMatchIndex, 2)
        XCTAssertEqual(pageIndex(of: fixture.view.currentSelection, in: fixture), 1)
        XCTAssertEqual(fixture.finder.statusText, "3 of 4")
    }

    func testCaseAndAccentsAreIgnoredAsInPreview() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "CAFE")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.matchCount, 1)
        XCTAssertEqual(fixture.finder.currentMatchText, "Café")
    }

    func testTextNowhereInThePDFIsReportedNotFound() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "oscillator")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.matchCount, 0)
        XCTAssertNil(fixture.finder.currentMatchIndex)
        XCTAssertEqual(fixture.finder.statusText, "Not found")
        fixture.finder.showMatch(.forward)
        XCTAssertNil(fixture.finder.currentMatchIndex, "Next has nothing to show.")
    }

    func testANewTextReplacesTheSearchBeforeAndKeepsNoneOfItsMatches() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "the")
        // Typed on before the first search ended.
        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.matchCount, 4)
        let highlighted = try XCTUnwrap(fixture.view.highlightedSelections)
        XCTAssertEqual(highlighted.count, 4)
        XCTAssertTrue(highlighted.allSatisfy { match in match.string?.caseInsensitiveCompare("bandwidth") == .orderedSame })
    }

    /// A PDF on both sides of a split is one document, which finds one text at a time: the search on one side ended the
    /// other's, which then said "Not found" or counted only the matches found by then.
    func testASearchOnEachSideOfASplitFindsAllOfItsOwnMatches() async throws {
        let fixture = try await makeFixture()
        let otherView = PDFView(frame: fixture.view.frame)
        otherView.document = fixture.session.document
        let otherFinder = MacPDFTextFinder(document: fixture.session.document, turns: fixture.session.searchTurns, view: { otherView })
        addTeardownBlock { otherFinder.clear() }

        fixture.finder.search(for: "bandwidth")
        otherFinder.search(for: "page")
        try await waitUntil("both searches end") { fixture.finder.progress == .finished && otherFinder.progress == .finished }
        XCTAssertEqual(fixture.finder.matchCount, 4)
        XCTAssertEqual(fixture.view.highlightedSelections?.count, 4)
        XCTAssertEqual(otherFinder.matchCount, 2)
        XCTAssertEqual(otherView.highlightedSelections?.count, 2)

        // A match over a line's end is counted once by the search that was interrupted, too.
        let brokenLines = try await makeFixture(pageLines: [["The low", "pass filter"], ["A low pass", "and a low", "pass"], ["low pass"]], lineSpacing: 24)
        let secondFinder = MacPDFTextFinder(document: brokenLines.session.document, turns: brokenLines.session.searchTurns, view: { nil })
        addTeardownBlock { secondFinder.clear() }
        brokenLines.finder.search(for: "low pass")
        secondFinder.search(for: "filter")
        try await waitUntil("both searches end") { brokenLines.finder.progress == .finished && secondFinder.progress == .finished }
        XCTAssertEqual(brokenLines.finder.matchCount, 4)
        XCTAssertEqual(secondFinder.matchCount, 1)

        // The pages changed: both search again. One is closed before it ends, and the other still ends.
        fixture.finder.documentTextDidChange()
        otherFinder.documentTextDidChange()
        otherFinder.clear()
        try await waitUntil("the search left goes on") { fixture.finder.progress == .finished }
        XCTAssertEqual(fixture.finder.matchCount, 4)
        XCTAssertEqual(otherFinder.progress, .idle)
        XCTAssertTrue(otherView.highlightedSelections?.isEmpty ?? true)
    }

    func testClearingEndsTheSearchAndTakesItsHighlightsOff() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        fixture.finder.clear()
        XCTAssertEqual(fixture.finder.progress, .idle)
        XCTAssertEqual(fixture.finder.query, "")
        XCTAssertEqual(fixture.finder.matchCount, 0)
        XCTAssertNil(fixture.finder.statusText)
        XCTAssertTrue(fixture.view.highlightedSelections?.isEmpty ?? true)
        XCTAssertNil(fixture.view.currentSelection, "The match shown is no longer selected, so nothing looks found.")
        // A find run elsewhere on the document no longer reaches a cleared search.
        _ = fixture.session.document.findString("bandwidth", withOptions: .caseInsensitive)
        XCTAssertEqual(fixture.finder.matchCount, 0)
    }

    func testASelectionMadeByHandAfterTheSearchStaysWhenTheSearchIsCleared() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        let page = try XCTUnwrap(fixture.session.document.page(at: 2))
        let ownSelection = try XCTUnwrap(page.selection(for: NSRange(location: 0, length: 6)))
        fixture.view.setCurrentSelection(ownSelection, animate: false)
        fixture.finder.clear()
        XCTAssertEqual(fixture.view.currentSelection?.string, ownSelection.string)
    }

    func testTheSearchRunsAgainWhenThePagesTextChanges() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        fixture.session.document.removePage(at: 1)
        fixture.finder.documentTextDidChange()
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.matchCount, 2, "The two matches of the removed page are gone.")
        XCTAssertEqual(fixture.view.highlightedSelections?.count, 2)
    }

    func testTheFieldsReturnGoesForwardShiftReturnGoesBackAndEscapeClears() async throws {
        let fixture = try await makeFixture()
        let field = NSSearchField(frame: CGRect(x: 0, y: 0, width: 180, height: 22))
        fixture.view.addSubview(field)
        fixture.finder.attach(field)
        XCTAssertTrue(fixture.finder.focusSearchField(), "Edit › Find in PDF puts the keyboard in the field.")
        XCTAssertNotNil(field.currentEditor())

        let coordinator = PDFFindSearchField.Coordinator(finder: fixture.finder)
        field.stringValue = "bandwidth"
        coordinator.searchFieldChanged(field)
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.currentMatchIndex, 0)

        XCTAssertTrue(coordinator.perform(#selector(NSResponder.insertNewline(_:)), in: field, isShiftHeld: false))
        XCTAssertEqual(fixture.finder.currentMatchIndex, 1)
        XCTAssertTrue(coordinator.perform(#selector(NSResponder.insertNewline(_:)), in: field, isShiftHeld: true))
        XCTAssertTrue(coordinator.perform(#selector(NSResponder.insertNewline(_:)), in: field, isShiftHeld: true))
        XCTAssertEqual(fixture.finder.currentMatchIndex, 3)

        XCTAssertTrue(coordinator.perform(#selector(NSResponder.cancelOperation(_:)), in: field, isShiftHeld: false))
        XCTAssertEqual(field.stringValue, "")
        XCTAssertEqual(fixture.finder.progress, .idle)
        XCTAssertTrue(fixture.window.firstResponder === fixture.view, "Escape gives the keyboard back to the pages.")
        XCTAssertFalse(fixture.finder.isBarShown, "Escape closes the find bar.")
        XCTAssertFalse(coordinator.perform(#selector(NSResponder.moveUp(_:)), in: field, isShiftHeld: false), "Other keys stay the field's.")
    }

    func testTheBarTakesTheKeyboardAsItShowsAndDoneGivesItBackWithTheSearchEnded() async throws {
        let fixture = try await makeFixture()
        XCTAssertFalse(fixture.finder.isBarShown, "Nothing is over the pages until Find in PDF is asked for.")
        fixture.finder.showBar()
        XCTAssertTrue(fixture.finder.isBarShown)
        let field = PDFFindSearchFieldView(frame: CGRect(x: 0, y: 0, width: 180, height: 22))
        field.finder = fixture.finder
        fixture.finder.attach(field)
        fixture.view.addSubview(field)
        XCTAssertNotNil(field.currentEditor(), "The field takes the keyboard once it is in the window.")

        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        XCTAssertEqual(fixture.finder.matchCount, 4)
        fixture.finder.closeBar()
        XCTAssertFalse(fixture.finder.isBarShown)
        XCTAssertEqual(fixture.finder.progress, .idle)
        XCTAssertNil(fixture.view.highlightedSelections)
        XCTAssertTrue(fixture.window.firstResponder === fixture.view)
    }

    func testAFieldThatArrivesWithoutTheBarBeingAskedForLeavesTheKeyboardWhereItIs() async throws {
        let fixture = try await makeFixture()
        let field = PDFFindSearchFieldView(frame: CGRect(x: 0, y: 0, width: 180, height: 22))
        field.finder = fixture.finder
        fixture.finder.attach(field)
        fixture.view.addSubview(field)
        XCTAssertNil(field.currentEditor())
    }

    /// The bar stands over the pages: a count or a button that came with the first match would move its controls.
    func testTheBarKeepsItsWidthOnceMatchesAreFoundAndTheFieldShowsTheCount() async throws {
        let fixture = try await makeFixture()
        let controls = NSHostingView(rootView: PDFFindBar(finder: fixture.finder))
        controls.frame = CGRect(origin: .zero, size: controls.fittingSize)
        fixture.view.addSubview(controls)
        let widthBeforeSearching = controls.fittingSize.width

        fixture.finder.search(for: "bandwidth")
        waitForTheSearch(of: fixture.finder)
        letSwiftUIUpdate()
        controls.layoutSubtreeIfNeeded()

        XCTAssertEqual(controls.fittingSize.width, widthBeforeSearching, "Previous, Next and Done stay where they are.")
        let field = try XCTUnwrap(Self.searchField(in: controls))
        XCTAssertEqual(field.statusText, "1 of 4", "The count is drawn inside the field.")
        let cell = try XCTUnwrap(field.cell as? PDFFindSearchFieldCell)
        let textRectWithCount = cell.searchTextRect(forBounds: field.bounds)
        cell.statusText = nil
        XCTAssertLessThan(textRectWithCount.width, cell.searchTextRect(forBounds: field.bounds).width, "The typed text keeps out of the count's room.")
    }

    /// SwiftUI updates the field after the run loop turns.
    private func letSwiftUIUpdate() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }

    private static func searchField(in view: NSView) -> PDFFindSearchFieldView? {
        if let field = view as? PDFFindSearchFieldView { return field }
        return view.subviews.lazy.map { subview in searchField(in: subview) }.first { found in found != nil } ?? nil
    }

    func testEveryMatchOfASingleLetterIsHighlightedOnceTheSearchEnds() async throws {
        let fixture = try await makeFixture()
        fixture.finder.search(for: "e")
        waitForTheSearch(of: fixture.finder)
        let expected = Self.pageLines.joined().reduce(0) { count, line in count + line.lowercased().filter { character in character == "e" }.count }
        // "é" counts too, as accents are ignored.
        XCTAssertEqual(fixture.finder.matchCount, expected + 1)
        XCTAssertEqual(fixture.view.highlightedSelections?.count, fixture.finder.matchCount)
    }
}
#endif
