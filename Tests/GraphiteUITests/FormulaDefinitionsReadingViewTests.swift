/**
 * File: FormulaDefinitionsReadingViewTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Macros of a note's formulas in the reading view (Textual patch 68).
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI
@testable import Textual

@MainActor
final class FormulaDefinitionsReadingViewTests: XCTestCase {
    private static let definition = #"$$\newcommand{\R}{\mathbb{R}}$$"#
    private var vault: TemporaryVault!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "FormulaDefinitionsVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    private func build(_ source: String) async throws -> ReadingViewBuild {
        try await ReadingViewBuilder().build(source: source, note: try VaultPath("Note.md"), root: vault.root, index: index, configuration: ReadingConfiguration())
    }

    /// The prepared text of the blocks, those inside callouts and embedded notes too.
    private func texts(_ blocks: [RenderedBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .markdown(_, let text), .displayMath(_, let text), .heading(_, _, let text, _): [text]
            case .callout(_, _, _, _, let body): texts(body)
            case .transclusion(_, _, _, let body): texts(body)
            default: []
            }
        }
    }

    private func isDrawnWithMacros(_ text: String) -> Bool { text.contains(ReadingMarkers.expandedFormulaStartMarker) }

    func testEveryPartOfANoteKnowsTheMacrosAboveIt() async throws {
        let note = [Self.definition, #"Let $\R$."#, "| a |\n|---|\n| $\\R$ |", "- item\n  $$\\R$$", "> [!note] Title\n> In $\\R$", "> quoted $\\R$"].joined(separator: "\n\n")
        let blocks = texts(try await build(note).blocks)
        for place in ["Let", "| a |", "item", "In ", "quoted"] {
            let text = try XCTUnwrap(blocks.first { text in text.contains(place) }, "\(place) in \(blocks)")
            XCTAssertTrue(isDrawnWithMacros(text), "\(place): \(text.debugDescription)")
        }
        let earlier = texts(try await build(#"Let $\R$."# + "\n\n" + Self.definition).blocks)
        XCTAssertFalse(earlier.contains(where: isDrawnWithMacros), "A formula above the definition does not know it.")
    }

    /// The text of a section is what tells whether it is drawn again.
    func testAChangedDefinitionChangesOnlyTheTextThatUsesIt() async throws {
        let rest = "\n\n# One\n\nLet $\\R$.\n\n# Two\n\nLet $\\alpha$.\n\n# Three\n\nAnd $\\R^2$."
        let before = texts(try await build(Self.definition + rest).blocks)
        let after = texts(try await build(#"$$\newcommand{\R}{\mathbf{R}}$$"# + rest).blocks)
        XCTAssertEqual(before.count, after.count)
        for (textBefore, textAfter) in zip(before, after) {
            XCTAssertEqual(textBefore != textAfter, isDrawnWithMacros(textBefore), textBefore.debugDescription)
        }
        XCTAssertTrue(before.contains(where: isDrawnWithMacros))
    }

    /// A note reads the same wherever it is embedded.
    func testAnEmbeddedNoteKnowsItsOwnMacrosOnly() async throws {
        try Data("$$\\newcommand{\\own}{1}$$\n\n# Part\n\nThe embedded $\\own + \\R$.\n".utf8).write(to: vault.root.appendingPathComponent("Other.md"))
        let blocks = texts(try await build(Self.definition + "\n\n![Part](Other.md#Part)\n\nAfter $\\own$ and $\\R$.").blocks)
        let embedded = try XCTUnwrap(blocks.first { text in text.contains("The embedded") }, "\(blocks)")
        XCTAssertTrue(isDrawnWithMacros(embedded), "The definitions above the section are its own.")
        XCTAssertFalse(embedded.contains("mathbb"), embedded.debugDescription)
        let after = try XCTUnwrap(blocks.first { text in text.contains("After") }, "\(blocks)")
        XCTAssertEqual(after.components(separatedBy: String(ReadingMarkers.expandedFormulaStartMarker)).count - 1, 1, "Only the note's own macro: \(after.debugDescription)")
    }

    func testACopyHasTheFormulaAsItIsWritten() throws {
        var definitions = FormulaDefinitionReading()
        _ = ObsidianInlineMarkup.preparedForReading(Self.definition, colorsEnabled: false, paletteHexByName: [:], definitions: &definitions)
        let prepared = ObsidianInlineMarkup.preparedForReading(#"So $x \in \R$ holds."#, colorsEnabled: false, paletteHexByName: [:], definitions: &definitions)
        let parser = AttributedStringMarkdownParser(baseURL: nil, syntaxExtensions: [.math(drawnAs: ReadingMathPreparation.drawnLatex, writtenAs: ReadingMathPreparation.writtenLatex)])
        let text = try parser.attributedString(for: prepared)
        XCTAssertTrue(text.runs.contains { run in run.textual.attachment != nil }, "It is drawn.")
        XCTAssertEqual(Formatter(text).plainText().replacingOccurrences(of: " ", with: ""), #"So$x\in\R$holds."#)
    }

    /// A formula the typesetter does not know shows its source: what the note says, without what it was to be drawn from.
    func testAFormulaThatCannotBeDrawnShowsWhatIsWritten() throws {
        var definitions = FormulaDefinitionReading()
        _ = ObsidianInlineMarkup.preparedForReading(Self.definition, colorsEnabled: false, paletteHexByName: [:], definitions: &definitions)
        let prepared = ObsidianInlineMarkup.preparedForReading(#"So $\nosuchcommand \R$ holds."#, colorsEnabled: false, paletteHexByName: [:], definitions: &definitions)
        let shown = String(try ObsidianMarkdownParser(baseURL: vault.root, textSize: 17).attributedString(for: prepared).characters)
        XCTAssertTrue(shown.contains(#"\nosuchcommand \R"#), shown.debugDescription)
        XCTAssertFalse(shown.contains("mathbb"), shown.debugDescription)
        XCTAssertFalse(shown.unicodeScalars.contains { scalar in (0xE000...0xE03F).contains(scalar.value) }, shown.debugDescription)
    }
}
