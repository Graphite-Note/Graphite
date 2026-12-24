/**
 * File: NoteFormulaDefinitionsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Macros defined in one formula of a note and used in the formulas after it: in what order they are
 *              known, where they are looked for, and which lines a changed definition reaches.
 *
 * Authors: Bahey Shalash
 * Version: 0.0
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteFormulaDefinitionsTests: XCTestCase {
    private static let start = String(ReadingMarkers.expandedFormulaStartMarker)
    private static let end = String(ReadingMarkers.expandedFormulaEndMarker)

    /// The text the reading view makes of `blocks`, which stand one after another in a note.
    private func prepared(_ blocks: [String], showsDefinitions: Bool = false) -> [String] {
        var definitions = FormulaDefinitionReading(showsDefinitions: showsDefinitions)
        return blocks.map { block in ObsidianInlineMarkup.preparedForReading(block, colorsEnabled: true, paletteHexByName: [:], definitions: &definitions) }
    }

    /// What `name` stands for in the text right before `place` of `note`; nil when it is not known there.
    private func meaning(of name: String, before place: String, in note: String) -> String? {
        let text = note as NSString
        let macros = NoteFormulaDefinitions(noteText: text).macros(neededBy: "\\" + name, before: text.range(of: place).location)
        return macros.isEmpty ? nil : LaTeXMacroExpansion.expanding("\\" + name, with: macros)
    }

    // MARK: One formula after another

    func testAFormulaKnowsTheMacrosOfTheFormulasBeforeIt() {
        var definitions = FormulaDefinitionReading()
        XCTAssertEqual(definitions.read(#"x \in \R"#), .asWritten, "Nothing defines it yet.")
        XCTAssertEqual(definitions.read(#"\newcommand{\R}{\mathbb{R}}"#), .nothing)
        XCTAssertEqual(definitions.read(#"x \in \R"#), .expanded(#"x \in \mathbb{R}"#))
        XCTAssertEqual(definitions.read(#"\newcommand{\Rn}[1]{\R^{#1}} a"#), .expanded(" a"), "A definition may stand in a formula that draws something.")
        XCTAssertEqual(definitions.read(#"\Rn{3}"#), .expanded(#"\mathbb{R}^{3}"#), "Through another macro")
        XCTAssertEqual(definitions.read(#"\renewcommand{\R}{r}\R"#).expandedLatex?.trimmingCharacters(in: .whitespaces), "r")
        XCTAssertEqual(definitions.read(#"\Rn{3}"#), .expanded("r^{3}"), "As in TeX, what a name stands for is looked up where it is drawn.")
        XCTAssertEqual(definitions.read(#"\Real"#), .asWritten, "Another command")
    }

    func testOperatorsEnvironmentsAndColorsAreKnownToo() {
        var definitions = FormulaDefinitionReading()
        _ = definitions.read(#"\DeclareMathOperator{\tr}{tr}\def\half{\frac12}\let\epsilon\varepsilon"#)
        _ = definitions.read(#"\newenvironment{pmat}{\left(\begin{matrix}}{\end{matrix}\right)}\definecolor{mine}{rgb}{1,0,0}"#)
        XCTAssertEqual(definitions.read(#"\tr A"#), .expanded(#"\operatorname{tr} A"#))
        XCTAssertEqual(definitions.read(#"\half"#), .expanded(#"\frac12"#))
        XCTAssertEqual(definitions.read(#"\epsilon"#).expandedLatex?.trimmingCharacters(in: .whitespaces), #"\varepsilon"#)
        XCTAssertEqual(definitions.read(#"\begin{pmat}a\end{pmat}"#), .expanded(#"{\left(\begin{matrix}a\end{matrix}\right)}"#))
        XCTAssertNotNil(definitions.read(#"\textcolor{mine}{x}"#).expandedLatex)
        XCTAssertEqual(definitions.read(#"\textcolor{red}{x}"#), .asWritten)
    }

    /// Every note without definitions, and every formula that uses none, stays the text it was.
    func testTheTextOfFormulasWithoutMacrosOfOthersStaysAsItWas() {
        let blocks = [#"Let $x \in \mathbb{R}$, $\frac{a}{b}$."#, "$$\n\\sum_i x_i \\tag{1}\n$$", "| a | b |\n|---|---|\n| $x$ | $\\|x\\|$ |"]
        let alone = blocks.map { block in ObsidianInlineMarkup.preparedForReading(block, colorsEnabled: true, paletteHexByName: [:]) }
        XCTAssertEqual(prepared(blocks), alone)
        XCTAssertEqual(Array(prepared([#"$$\newcommand{\unused}{1}$$"#] + blocks).dropFirst()), alone, "A definition nothing uses changes nothing.")
    }

    func testTheReadingViewDrawsAFormulaWithTheMacrosAndKeepsWhatIsWritten() throws {
        let text = prepared([#"$$\newcommand{\R}{\mathbb{R}}$$"#, #"Let $x \in \R$."#, "| a |\n|---|\n| $\\R$ |", "> $$\n> \\R^2\n> $$"])
        XCTAssertTrue(text[0].allSatisfy(\.isWhitespace), "A formula of nothing but definitions draws nothing: \(text[0].debugDescription)")
        for (block, count) in zip(text.dropFirst(), [1, 1, 1]) {
            XCTAssertEqual(block.components(separatedBy: Self.start).count - 1, count, block.debugDescription)
            XCTAssertEqual(block.components(separatedBy: Self.end).count - 1, count, block.debugDescription)
        }
        let formula = Self.start + #"x \in \mathbb{R}"# + Self.end + #"x \in \R"#
        XCTAssertEqual(ReadingMathPreparation.drawnLatex(of: formula, isBlock: false), #"x \in \mathbb{R}"#)
        XCTAssertEqual(ReadingMathPreparation.writtenLatex(of: formula), #"x \in \R"#)
        XCTAssertEqual(ReadingMathPreparation.writtenLatex(of: "x"), "x")
    }

    /// In the editor the definitions have to be found again.
    func testTheEditorShowsTheSourceOfAFormulaOfNothingButDefinitions() {
        let text = prepared([#"$$\newcommand{\R}{\mathbb{R}}$$"#, #"$\R$"#], showsDefinitions: true)
        XCTAssertTrue(text[0].contains("newcommand"), text[0])
        XCTAssertTrue(text[1].contains(Self.start), text[1])
    }

    func testAMacroThatCannotBeReadLeavesTheFormulaAsWritten() {
        var definitions = FormulaDefinitionReading()
        _ = definitions.read(#"\newcommand{\pair}[2]{(#1, #2)}"#)
        XCTAssertEqual(definitions.read(#"\pair{a}"#), .asWritten, "An argument is missing.")
    }

    // MARK: In a note

    func testDefinitionsHoldFromWhereTheyAreWrittenOn() {
        let note = """
        before
        $$
        \\newcommand{\\R}{\\mathbb{R}}
        $$
        after $\\def\\R{r}$ later
        > $$
        > \\def\\R{q}
        > $$
        end
        """
        XCTAssertNil(meaning(of: "R", before: "before", in: note))
        XCTAssertEqual(meaning(of: "R", before: "after", in: note), #"\mathbb{R}"#)
        XCTAssertEqual(meaning(of: "R", before: " later", in: note), "r")
        XCTAssertEqual(meaning(of: "R", before: "end", in: note), "q")
    }

    func testDefinitionsInCodeCommentsAndPropertiesAreNone() {
        let definition = #"$\def\R{r}$"#
        for hidden in ["```\n\(definition)\n```\n", "%% \(definition) %%\n", "%%\n\(definition)\n%%\n", "`\(definition)`\n", "---\nformula: \"\(definition)\"\n---\n",
                       #"\def\R{r} without dollars"# + "\n"] {
            XCTAssertNil(meaning(of: "R", before: "end", in: hidden + "end"), hidden)
        }
        XCTAssertEqual(meaning(of: "R", before: "end", in: "---\na: b\n---\n\(definition)\nend"), "r", "The body after the properties is read.")
    }

    func testEverythingAMacroNeedsComesWithIt() {
        let note = #"$$\newcommand{\R}{\mathbb{R}}\newcommand{\Rn}{\R^n}\newcommand{\other}{o}$$"# + "\nend" as NSString
        let definitions = NoteFormulaDefinitions(noteText: note)
        let macros = definitions.macros(neededBy: #"x \in \Rn"#, before: note.length)
        XCTAssertEqual(LaTeXMacroExpansion.expanding(#"\Rn"#, with: macros), #"\mathbb{R}^n"#)
        XCTAssertNil(macros[.command("other")], "Nothing here uses it.")
        XCTAssertTrue(definitions.macros(neededBy: #"\alpha \Rnn"#, before: note.length).isEmpty)
    }

    // MARK: While the note is edited

    func testAChangedDefinitionReachesOnlyTheLinesThatUseIt() {
        let lines = [#"$$\newcommand{\R}{\mathbb{R}}\newcommand{\Rn}{\R^n}$$"#, #"uses $\Rn$"#, #"uses $\alpha$"#, #"uses $\R$"#, "no formula"]
        let before = lines.joined(separator: "\n") as NSString
        let after = before.replacingOccurrences(of: #"{\mathbb{R}}"#, with: #"{\mathbf{R}}"#) as NSString
        let earlier = NoteFormulaDefinitions(noteText: before), changed = NoteFormulaDefinitions(noteText: after)
        let changedLines = changed.lines(of: after, changedSince: earlier).map { line in after.substring(with: line).trimmingCharacters(in: .newlines) }
        XCTAssertEqual(Array(changedLines.dropFirst()), [lines[1], lines[3]], "The first through the macro that uses it")
        XCTAssertTrue(NoteFormulaDefinitions(noteText: before).lines(of: before, changedSince: earlier).isEmpty, "The same definitions change nothing.")
        XCTAssertEqual(NoteFormulaDefinitions.none.lines(of: before, changedSince: earlier).count, 3, "Taken away, they change the same lines.")
    }

    func testAFastLookFindsEveryCommandThatDefines() {
        for command in ["newcommand", "renewcommand", "providecommand", "def", "let", "DeclareMathOperator", "newenvironment", "renewenvironment", "definecolor"] {
            for prefix in ["", String(repeating: "x", count: 4095), String(repeating: #"\left \nu \pi \delta é "#, count: 300)] {
                let text = prefix + "\\" + command + #"\x{1}"# as NSString
                XCTAssertTrue(NoteFormulaDefinitions.mayDefine(in: text, range: NSRange(location: 0, length: text.length)), command)
            }
        }
        let text = #"\left( \lambda \right) \nabla \newline \delta \pi \"# as NSString
        XCTAssertFalse(NoteFormulaDefinitions.mayDefine(in: text, range: NSRange(location: 0, length: text.length)))
    }

    // MARK: Live Preview's blocks and slides

    func testABlockWithOtherMacrosIsAnotherBlock() throws {
        let note = #"$$\newcommand{\R}{\mathbb{R}}$$"# + "\n\n$$\n\\R^2\n$$\n" as NSString
        let block = try XCTUnwrap(LivePreviewBlockScanner.blocks(in: note).last)
        let macros = NoteFormulaDefinitions(noteText: note).macros(neededBy: block.markdown, before: block.range.location)
        XCTAssertFalse(macros.isEmpty)
        let drawnBlock = block.drawn(with: macros)
        XCTAssertNotEqual(drawnBlock.formulaMacrosSignature, block.formulaMacrosSignature)
        XCTAssertEqual(drawnBlock.offset(by: 4).formulaMacrosSignature, drawnBlock.formulaMacrosSignature, "A moved block keeps them.")
    }

    func testASlideKnowsTheMacrosOfTheSlidesBeforeIt() throws {
        let slides = NoteSlides.slides(in: "$$\\def\\q{5}$$\n\n---\n\n$\\q$\n")
        XCTAssertEqual(slides.count, 1, "A slide of nothing but definitions has nothing to show.")
        XCTAssertEqual(LaTeXMacroExpansion.expanding(#"\q"#, with: try XCTUnwrap(slides.first).formulaMacros), "5")
    }
}
