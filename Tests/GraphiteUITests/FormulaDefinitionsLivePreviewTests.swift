/**
 * File: FormulaDefinitionsLivePreviewTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Macros of a note's formulas in Live Preview: they are taken in once the cursor has left the definition,
 *              and only the formulas that use a changed one are drawn again.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class FormulaDefinitionsLivePreviewTests: XCTestCase {
    /// A paragraph stands between the formula without a macro and the formula block: styling a line covers the lines beside it.
    private static let note = [#"$$\newcommand{\R}{\mathbb{R}}$$"#, "", #"Let $\R^3$ be."#, "", "Between.", "", #"And $\alpha$ too."#, "", "Between.", "",
                               "$$", #"\R^2"#, "$$", "", "End"]
        .joined(separator: "\n")

    private var styling: MarkdownEditorStyling!
    private var textView: StubStyledTextView!

    override func setUp() async throws {
        styling = MarkdownEditorStyling(configuration: EditorConfiguration(), propertiesSource: .afterEditSource(isShown: false), detachedViewsBudgetMegabytes: 1)
        // Live Preview draws its blocks only with an environment.
        styling.environment = LivePreviewEnvironment(root: URL(fileURLWithPath: "/Vault", isDirectory: true), textSize: 17, colorsEnabled: true,
                                                     paletteHexByName: [:], drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in },
                                                     follow: { _, _ in }, updateProperties: nil)
        textView = StubStyledTextView(text: Self.note, selection: NSRange(location: (Self.note as NSString).length, length: 0))
        styling.observeCharacterEdits(in: textView, settle: {})
        styling.updateTextState(of: textView)
        styling.restyleEverything(in: textView)
    }

    override func tearDown() async throws {
        styling.stopObservingCharacterEdits()
        styling = nil
        textView = nil
    }

    private var text: NSString { textView.styledTextStorage.string as NSString }

    /// Types `characters` right after `place`, with the cursor behind them, as a key does.
    private func type(_ characters: String, after place: String) {
        let location = NSMaxRange(text.range(of: place))
        textView.styledTextStorage.replaceCharacters(in: NSRange(location: location, length: 0), with: characters)
        textView.moveSelection(to: NSRange(location: location + (characters as NSString).length, length: 0))
        styling.updateTextState(of: textView)
        styling.restyleUnstyledEdit(in: textView)
    }

    private func moveCursor(to place: String) {
        textView.moveSelection(to: NSRange(location: text.range(of: place).location, length: 0))
        styling.restyleRevealedMarkup(in: textView)
    }

    /// The LaTeX the inline formula `source` is drawn from; nil while its source shows.
    private func drawnLatex(of source: String) -> String? {
        let range = text.range(of: source)
        guard range.location != NSNotFound else { return nil }
        return (textView.styledTextStorage.attribute(ConcealedReplacement.mathAttributeKey, at: range.location, effectiveRange: nil) as? InlineMathLayout)?.latex
    }

    private func formulaBlock() throws -> LivePreviewBlockEntry {
        try XCTUnwrap(styling.textState.blockEntries.last { entry in entry.block.kind == .mathBlock })
    }

    func testAFormulaIsDrawnWithTheMacrosOfTheFormulasBeforeIt() throws {
        XCTAssertEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}^3"#)
        XCTAssertEqual(drawnLatex(of: #"$\alpha$"#), #"\alpha"#)
        XCTAssertFalse(try formulaBlock().block.formulaMacros.isEmpty)
    }

    /// Until then what is defined may be half written, and every formula that uses it would be drawn again at each key.
    func testADefinitionIsTakenInOnceTheCursorHasLeftIt() throws {
        let keyBefore = try formulaBlock().key
        for character in ["x", "y", "z"] {
            type(character, after: #"{\mathbb{R}"#)
            XCTAssertEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}^3"#, "While it is written the formulas keep what they show.")
            XCTAssertEqual(try formulaBlock().key, keyBefore)
        }
        textView.moveSelection(to: NSRange(location: 3, length: 0))
        styling.restyleRevealedMarkup(in: textView)
        XCTAssertEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}^3"#, "The cursor is still in the definition.")
        moveCursor(to: "End")
        XCTAssertEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}zyx^3"#)
        XCTAssertNotEqual(try formulaBlock().key, keyBefore, "A formula on lines of its own gets a new view and height.")
        XCTAssertEqual(drawnLatex(of: #"$\alpha$"#), #"\alpha"#)
    }

    func testOnlyTheLinesThatUseAChangedMacroAreStyledAgain() throws {
        type("x", after: #"{\mathbb{R}"#)
        let restyledCount = textView.rangesLaidOut.count
        moveCursor(to: "End")
        let restyled = textView.rangesLaidOut.dropFirst(restyledCount).map { range in text.substring(with: range) }
        XCTAssertTrue(restyled.contains { lines in lines.contains(#"$\R^3$"#) }, "\(restyled)")
        XCTAssertFalse(restyled.contains { lines in lines.contains(#"$\alpha$"#) }, "\(restyled)")
    }

    func testTypingElsewhereKeepsTheDefinitions() throws {
        type(" + 1", after: #"And $\alpha"#)
        XCTAssertFalse(styling.textState.formulaDefinitions.areStale)
        type("\n\nMore", after: #"$ be."#)
        XCTAssertFalse(styling.textState.formulaDefinitions.areStale)
        moveCursor(to: "End")
        XCTAssertEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}^3"#)
        type(#" $\R$"#, after: "End")
        moveCursor(to: "More")
        XCTAssertEqual(drawnLatex(of: #"$\R$"#), #"\mathbb{R}"#, "The definitions moved with the text.")
    }

    func testATakenAwayDefinitionShowsTheSourceAgain() throws {
        let range = text.range(of: #"$$\newcommand{\R}{\mathbb{R}}$$"#)
        textView.styledTextStorage.replaceCharacters(in: range, with: "")
        textView.moveSelection(to: NSRange(location: 0, length: 0))
        styling.updateTextState(of: textView)
        styling.restyleUnstyledEdit(in: textView)
        moveCursor(to: "End")
        XCTAssertNotEqual(drawnLatex(of: #"$\R^3$"#), #"\mathbb{R}^3"#)
        XCTAssertTrue(try formulaBlock().block.formulaMacros.isEmpty)
    }

    func testANoteWithoutDefinitionsKeepsItsBlocksKeys() {
        let blocks = LivePreviewBlockScanner.blocks(in: "$$\nx\n$$\n\n| a |\n|---|\n| b |\n" as NSString)
        XCTAssertEqual(LivePreviewBlockKey.keys(for: blocks), LivePreviewBlockKey.keys(for: blocks.map { block in block.drawn(with: .none) }))
    }
}
