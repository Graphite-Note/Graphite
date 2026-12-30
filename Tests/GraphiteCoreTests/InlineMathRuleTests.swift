import XCTest
@testable import GraphiteCore

/// The editor, the reading view and text colors find inline math with one rule, so a
/// formula holding an escaped dollar is one formula for all three (`LSP-MDCORE-01`).
final class InlineMathRuleTests: XCTestCase {
    func testEditorStylesAFormulaWithAnEscapedDollarAsOneFormula() {
        let text = "Pay $a\\$b$ now" as NSString
        let mathRanges = MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length))
            .filter { span in span.style == .math }.map(\.range)
        XCTAssertEqual(mathRanges, [NSRange(location: 4, length: 6)])
    }

    func testReadingViewProtectsAFormulaWithAnEscapedDollarAsOneFormula() {
        XCTAssertEqual(ObsidianInlineMarkup.preparedForReading("Pay $a\\$b$ now", colorsEnabled: false, paletteHexByName: [:]), "Pay $a\\\\\\$b$ now")
    }

    func testColorMarkersInsideAFormulaWithAnEscapedDollarAreFormulaText() {
        XCTAssertTrue(TextColorMarkup.sections(in: "Pay $a\\$b ~={#ff0000}x=~ c$ now" as NSString).isEmpty)
    }

    func testInlineMathFollowsObsidiansDelimiterRules() {
        func latex(_ line: String) -> [String] {
            MarkdownInlineMathSyntax.formulas(in: line, range: NSRange(location: 0, length: (line as NSString).length)).map { formula in
                (line as NSString).substring(with: formula.latexRange)
            }
        }
        XCTAssertEqual(latex("$x$ and $y^2$"), ["x", "y^2"])
        XCTAssertEqual(latex("Costs $5 and $10 today"), [], "A digit after the closing `$` makes both prices.")
        XCTAssertEqual(latex("$ x$ and $x $"), [], "No whitespace just inside either `$`.")
        XCTAssertEqual(latex("\\$x$"), [], "An escaped `$` opens nothing.")
        XCTAssertEqual(latex("$$x$$"), [], "`$$` is display math.")
        XCTAssertEqual(latex("$a\\$b$"), ["a\\$b"], "An escaped `$` is part of the formula.")
        XCTAssertEqual(latex("$a\\\\$"), ["a\\\\"], "An escaped backslash before the closing `$` does not escape it.")
        XCTAssertEqual(latex("$a\nb$"), [], "A formula stays on one line.")
    }

    /// The reading view finds `$$…$$` and `$…$` in one pass for speed; its inline half is
    /// the requested rule, written out.
    func testReadingViewMathPatternEndsWithTheInlineMathRule() {
        XCTAssertTrue(ReadingMathPreparationPattern.mathSpanPattern.rawValue.hasSuffix("|" + MarkdownInlineMathPattern.formula.rawValue))
    }

    /// Of a formula and a link the one that starts first is read, as in Obsidian: a `$` in a link's target is text.
    func testDollarsInLinksOpenNoFormula() {
        func latex(_ line: String) -> [String] {
            MarkdownInlineMathSyntax.formulas(in: line, range: NSRange(location: 0, length: (line as NSString).length)).map { formula in
                (line as NSString).substring(with: formula.latexRange)
            }
        }
        XCTAssertEqual(latex("[[US$]] and [[A$]] cost $x$"), ["x"])
        XCTAssertEqual(latex("[[Plan|costs $5$ now]]"), [])
        XCTAssertEqual(latex("[a](https://example.com/$y) and [b](https://example.com/$z)"), [])
        XCTAssertEqual(latex("[the $x$ law](Law.md) and $y$"), ["x", "y"], "A formula in a link's text is one.")
        XCTAssertEqual(latex("$f[1](x)$ and \\[a $y$"), ["f[1](x)", "y"], "Brackets in a formula are the formula's.")
        for line in ["[[US$]] and [[A$]]", "[a](b$) and [c](d$)"] {
            XCTAssertEqual(ObsidianInlineMarkup.preparedForReading(line, colorsEnabled: false, paletteHexByName: [:]), line)
        }
    }

    /// The renderer looks for formulas in the parsed text, where an escaped `$` has lost its backslash.
    func testReadingViewKeepsEscapedDollarsApartFromFormulas() {
        func prepared(_ line: String) -> String {
            ObsidianInlineMarkup.preparedForReading(line, colorsEnabled: false, paletteHexByName: [:])
        }
        XCTAssertEqual(prepared("\\$HOME:\\$PATH"), ReadingMarkers.escapedDollar + "HOME:" + ReadingMarkers.escapedDollar + "PATH")
        XCTAssertEqual(prepared("`\\$a\\$` [b](c\\$)"), "`\\$a\\$` [b](c\\$)", "Code and addresses are left as written.")
        XCTAssertEqual(prepared("Run:\n\n    echo \\$HOME"), "Run:\n\n    echo \\$HOME", "Indented code is left as written.")
        XCTAssertEqual(prepared("- a\n\n    \\$5"), "- a\n\n    " + ReadingMarkers.escapedDollar + "5", "An item's text is none.")
        XCTAssertEqual(ReadingMarkers.escapedDollar.unicodeScalars.last.flatMap(ReadingMarkers.original(ofStandIn:)), "$")
    }

    func testReadingViewProtectsAFormulaEndingInAnEscapedBackslash() {
        XCTAssertEqual(ObsidianInlineMarkup.preparedForReading("Set $a\\\\$ here", colorsEnabled: false, paletteHexByName: [:]), "Set $a\\\\\\\\$ here")
    }

    /// The `[[` of "Type `[[` for $x$, as in [[Plan]]" was taken for a link reaching over the formula.
    func testAFormulaBetweenBracketsInCodeAndALinkIsMath() {
        for line in ["Type `[[` for $x$, as in [[Plan]]", "Type [[ for $x$, as in [[Plan]]", "`[a](` then $x$ then `)`"] {
            let text = line as NSString
            let formulas = MarkdownInlineMathSyntax.formulas(in: line, range: NSRange(location: 0, length: text.length))
            XCTAssertEqual(formulas.map { formula in text.substring(with: formula.latexRange) }, ["x"], line)
            let math = MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length))
                .filter { span in span.style == .math }.map(\.range)
            XCTAssertEqual(math, [text.range(of: "$x$")], line)
        }
    }
}
