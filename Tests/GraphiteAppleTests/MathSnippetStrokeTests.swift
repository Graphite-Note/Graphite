/**
 * File: MathSnippetStrokeTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Strokes typed with LaTeX Suite's own snippets and the text they must give.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteTestSupport
import XCTest

/// One row of the table: a note, what is typed in it, and the note after.
private struct Strokes {
    let start: String
    let typed: String
    let result: String

    init(_ start: String, _ typed: String, _ result: String) {
        self.start = start
        self.typed = typed
        self.result = result
    }
}

/// The table of section 7 of `Docs/Math-snippets-todo.md`. The rows marked "LaTeX Suite's
/// tests" are the cases of its repository's test suite (1.14.0); the others follow from its
/// default snippets and source.
@MainActor
final class MathSnippetStrokeTests: XCTestCase {
    private func check(_ rows: [Strokes], snippets: String? = nil, file: StaticString = #filePath, line: UInt = #line,
                       settings: (inout MathSnippetSettings) -> Void = { _ in }) {
        for row in rows {
            let typist = MathSnippetTypist(row.start, snippets: snippets, settings: settings)
            XCTAssertEqual(typist.type(row.typed), row.result, "\(row.start) then \(row.typed)", file: file, line: line)
            XCTAssertEqual(typist.problems, [], "\(row.start) then \(row.typed)", file: file, line: line)
        }
    }

    func testFormulasStartFromText() {
        check([
            Strokes("Let ¦", "mk", "Let ${}¦{}$"),
            Strokes("Let ¦", "mkx⇥ be", "Let ${}x{}$ be¦"),
            Strokes("¦", "dm", "$$\n¦\n$$"),
            Strokes("so ¦", "dm", "so \n$$\n¦\n$$"),
            Strokes("a line\n¦\nafter", "dm", "a line\n$$\n¦\n$$\nafter"),
            Strokes("> ¦", "dm", "> $$\n> ¦\n> $$"),
            Strokes("> > ¦", "dm", "> > $$\n> > ¦\n> > $$"),
            Strokes("- item ¦", "dm", "- item \n  $$\n  ¦\n  $$"),
            Strokes("text\n1. item ¦", "dm", "text\n1. item \n   $$\n   ¦\n   $$"),
            // A word that holds the trigger, and a formula's snippets in text.
            Strokes("a¦", "dmin", "admin¦"),
            Strokes("¦", "sum sin @a x/ \"", "sum sin @a x/ \"¦")
        ])
    }

    /// HUNT-1912: an iPhone's keyboard writes `mk` at the start of a line as `Mk`.
    func testATriggerWithTheKeyboardsCapitalExpandsWhereASentenceBegins() {
        let snippets = #"[{trigger: "mk", replacement: "$$0$", options: "tA"}, {trigger: "dm", replacement: "$$\n$0\n$$", options: "tAw"}, "#
            + #"{trigger: "td", replacement: "to do", options: "tA"}, {trigger: "Td", replacement: "Today", options: "tA"}, "#
            + #"{trigger: "q", replacement: "quarter", options: "tA"}, {trigger: "sum", replacement: "\\sum", options: "mA"}]"#
        let rows = [
            Strokes("¦", "Mk", "$¦$"), Strokes("A line\n¦", "Mk", "A line\n$¦$"), Strokes("- ¦", "Mk", "- $¦$"), Strokes("1. ¦", "Mk", "1. $¦$"),
            Strokes("Done. ¦", "Mk", "Done. $¦$"), Strokes("¦", "Dm", "$$\n¦\n$$"), Strokes("Let ¦", "mk", "Let $¦$"),
            // One Undo gives the letters back as typed.
            Strokes("¦", "Mk↶", "Mk¦"),
            // A trigger written with the capital is meant as it is, and a letter alone is a word.
            Strokes("¦", "Td", "Today¦"), Strokes("¦", "Q", "Q¦"),
            // A capital of the person's own, inside a sentence, a name and a formula.
            Strokes("Let ¦", "Mk", "Let Mk¦"), Strokes("v1.¦", "Mk", "v1.Mk¦"), Strokes("$$\n¦\n$$", "Sum", "$$\nSum¦\n$$"),
            Strokes("```c\n¦\n```", "Mk", "```c\nMk¦\n```")
        ]
        for row in rows {
            let typist = MathSnippetTypist(row.start, snippets: snippets)
            typist.capitalizesSentences = true
            XCTAssertEqual(typist.type(row.typed), row.result, "\(row.start) then \(row.typed)")
            XCTAssertEqual(typist.problems, [])
        }
        XCTAssertEqual(MathSnippetTypist("¦", snippets: snippets).type("Mk"), "Mk¦", "A keyboard that writes no capitals by itself.")
    }

    func testCodeAndFrontmatterStayAsTyped() {
        check([
            Strokes("```python\n¦\n```", "mk dm sum", "```python\nmk dm sum¦\n```"),
            Strokes("---\ntitle: ¦\n---\n", "mk", "---\ntitle: mk¦\n---\n"),
            Strokes("```math\n¦\n```", "@a", "```math\n\\alpha¦\n```"),
            Strokes("```math\nx¦\n```", "/", "```math\n\\frac{x}{¦}\n```")
        ])
    }

    func testGreekLettersAndSymbols() {
        check([
            Strokes("$¦$", "@a", "$\\alpha¦$"),
            Strokes("$¦$", "@G+@l", "$\\Gamma+\\lambda¦$"),
            Strokes("$¦$", "alpha", "$\\alpha¦$"),
            Strokes("$x ¦$", "beta", "$x \\beta¦$"),
            Strokes("$¦$", "sinx", "$\\sin x¦$"),
            Strokes("$¦$", "arcsin", "$\\arcsin¦$"),
            Strokes("$¦$", "\\top", "$\\top¦$"),
            Strokes("$¦$", "\\topx", "$\\top x¦$"),
            Strokes("$¦$", "\\tox", "$\\to x¦$"),
            Strokes("$a¦$", "->b", "$a\\to b¦$"),
            Strokes("$a¦$", "!=b", "$a\\neq b¦$"),
            Strokes("$a¦$", "<->", "$a\\leftrightarrow¦$"),
            Strokes("$¦$", "ooo", "$\\infty¦$"),
            Strokes("$x¦$", "notin", "$x\\not\\in¦$"),
            Strokes("$A ¦$", "and", "$A \\cap¦$"),
            Strokes("$A b¦$", "and", "$A band¦$"),
            Strokes("$¦$", "RR", "$\\mathbb{R}¦$")
        ])
    }

    func testPowersSubscriptsAndAccents() {
        check([
            Strokes("$x¦$", "sr", "$x^{2}¦$"),
            Strokes("$x¦$", "rdn⇥", "$x^{n}¦$"),
            Strokes("$x¦$", "_n⇥", "$x_{n}¦$"),
            Strokes("$x¦$", "2", "$x_{2}¦$"),
            Strokes("$x¦$", "23", "$x_{23}¦$"),
            Strokes("$\\alpha¦$", "3", "$\\alpha_{3}¦$"),
            Strokes("$\\leq¦$", "1", "$\\leq 1¦$"),
            Strokes("$¦$", "xhat", "$\\hat{x}¦$"),
            Strokes("$¦$", "hatx⇥", "$\\hat{x}¦$"),
            Strokes("$¦$", "xhat3", "$\\hat{x}_{3}¦$"),
            Strokes("$¦$", "x,.", "$\\mathbf{x}¦$"),
            Strokes("$\\alpha¦$", " hat", "$\\hat{\\alpha}¦$"),
            Strokes("$¦$", "3rt", "$\\sqrt[3]{ ¦ }$")
        ])
    }

    func testFractions() {
        check([
            Strokes("$¦$", "x/y⇥", "$\\frac{x}{y}¦$"),
            Strokes("$¦$", "x/y⇥⇥", "$\\frac{x}{y}$¦"),
            Strokes("$a+b¦$", "/", "$a+\\frac{b}{¦}$"),
            Strokes("$(a+b)¦$", "/", "$\\frac{a+b}{¦}$"),
            Strokes("$(a)(b)¦$", "/", "$\\frac{(a)(b)}{¦}$"),
            Strokes("$2\\pi r¦$", "/", "$\\frac{2\\pi r}{¦}$"),
            Strokes("$x \\alpha y¦$", "/", "$x \\frac{\\alpha y}{¦}$"),
            Strokes("$f(x + 1)¦$", "/", "$\\frac{f(x + 1)}{¦}$"),
            Strokes("$¦$", "//", "$\\frac{¦}{}$"),
            Strokes("$e^{x¦}$", "/", "$e^{x/¦}$"),
            Strokes("$e^{2}x¦$", "/", "$\\frac{e^{2}x}{¦}$"),
            Strokes("$\\text{a¦}$", "/", "$\\text{a/¦}$"),
            Strokes("$⟦a + b⟧$", "/", "$\\frac{a + b}{¦}$"),
            Strokes("$()¦$", "/", "$\\frac{¦}{}$"),
            Strokes("$x¦$", "/↶", "$x/¦$")
        ])
    }

    func testTabstops() {
        check([
            Strokes("$¦$", "sum⇥", "$\\sum_{⟦i⟧=1}^{N}$"),
            Strokes("$¦$", "sum⇥⇥", "$\\sum_{i=⟦1⟧}^{N}$"),
            Strokes("$¦$", "sum⇥k⇥0⇥n⇥", "$\\sum_{k=0}^{n}¦$"),
            Strokes("$¦$", "sum⇥k⇥0⇤", "$\\sum_{⟦k⟧=0}^{N}$"),
            Strokes("$¦$", "dint", "$\\int_{⟦0⟧}^{1}  \\, dx$"),
            Strokes("$¦$", "dint⇥⇥x/2⇥⇥t", "$\\int_{0}^{1} \\frac{x}{2} \\, dt¦$"),
            Strokes("$¦$", "par⇥", "$\\frac{ \\partial ⟦y⟧ }{ \\partial x }$"),
            // The same stop at several places.
            Strokes("$¦$", "outer", "$\\ket{⟦\\psi⟧} \\bra{\\psi}$"),
            Strokes("$¦$", "outer@a", "$\\ket{\\alpha¦} \\bra{\\alpha}$"),
            Strokes("$¦$", "tayl", "$⟦f⟧(x + h) = f(x) + f'(x)h + f''(x) \\frac{h^{2}}{2!} + \\dots$"),
            Strokes("$¦$", "taylg⇥a", "$g(a¦ + h) = g(a) + g'(a)h + g''(a) \\frac{h^{2}}{2!} + \\dots$"),
            Strokes("$$\n¦\n$$", "begalign⇥x", "$$\n\\begin{align}\nx¦\n\\end{align}\n$$")
        ])
    }

    /// The default ended at its first `}`, which left the last one in the note after the stop was typed over.
    func testATabstopsDefaultCanHoldBraces() {
        let snippets = #"""
        [{trigger: "vv", replacement: "${0:\\mathbf{x}} + ${1:\\frac{a}{b}}$2", options: "mA"}, {trigger: "ww", replacement: "${0:\\{} x $1", options: "mA"},
         {trigger: "zz", replacement: "${0:open", options: "mA"}, {trigger: "uu", replacement: "$0 + ${1:a $2 b}", options: "mA"}]
        """#
        check([
            Strokes("$¦$", "vv", "$⟦\\mathbf{x}⟧ + \\frac{a}{b}$"),
            Strokes("$¦$", "vvy⇥z", "$y + z¦$"),
            Strokes("$¦$", "ww", "$⟦\\{⟧ x$"),
            Strokes("$¦$", "zz", "$${0:open¦$"),
            Strokes("$¦$", "uu⇥", "$ + ⟦a $2 b⟧$")
        ], snippets: snippets)
    }

    /// The same strokes with Windows line endings: what a snippet writes has the note's own.
    func testANoteWithWindowsLineEndingsKeepsThem() {
        let rows = [
            Strokes("a line\n¦\nafter", "dm", "a line\n$$\n¦\n$$\nafter"),
            Strokes("a line\n> ¦", "dm", "a line\n> $$\n> ¦\n> $$"),
            Strokes("> $$\n> ⟦a\n> b⟧\n> $$", "U", "> $$\n> \\underbrace{ a\n> b }_{ ¦ }\n> $$"),
            Strokes("> $$\n⟦> a\n> b⟧\n> $$", "U", "> $$\n> \\underbrace{ a\n> b }_{ ¦ }\n> $$"),
            Strokes("$$\n\t⟦a\n\tb⟧\n$$", "U", "$$\n\t\\underbrace{ a\n\tb }_{ ¦ }\n$$"),
            Strokes("$$\n\\begin{matrix}\na¦\n\\end{matrix}\n$$", "↵", "$$\n\\begin{matrix}\na \\\\\n¦\n\\end{matrix}\n$$"),
            Strokes("$$\nx¦\n$$", "⇥", "$$\nx\n$$\n¦")
        ]
        check(rows)
        func withWindowsLineEndings(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: "\r\n") }
        check(rows.map { row in Strokes(withWindowsLineEndings(row.start), row.typed, withWindowsLineEndings(row.result)) })
    }

    func testVisualSnippets() {
        check([
            Strokes("$⟦x+y⟧$", "U", "$\\underbrace{ x+y }_{ ¦ }$"),
            Strokes("$⟦x+y⟧$", "S", "$⟦\\sqrt{ x+y }⟧$"),
            Strokes("$⟦x+y⟧$", "(", "$⟦(x+y)⟧$"),
            Strokes("⟦x+y⟧", "U", "U¦"),
            Strokes("$⟦x+y⟧$", "U↶", "$⟦x+y⟧$")
        ])
    }

    func testFunctionSnippets() {
        check([
            Strokes("$$\n¦\n$$", "iden2", "$$\n\\begin{pmatrix}\n1 & 0 \\\\\n0 & 1\n\\end{pmatrix}¦\n$$"),
            Strokes("$$\n¦\n$$", "iden3",
                    "$$\n\\begin{pmatrix}\n1 & 0 & 0 \\\\\n0 & 1 & 0 \\\\\n0 & 0 & 1\n\\end{pmatrix}¦\n$$")
        ])
    }

    /// The kinds of functions people write: the captures of a match, loops, strings built up, tabstops written out.
    func testMadeUpFunctionSnippetsOfSixKinds() {
        let snippets = #"""
        [
            {trigger: /diag(\d)/, replacement: (match) => {
                const size = Number(match[1]);
                const rows = [];
                for (let row = 0; row < size; row++) {
                    rows.push(Array.from({ length: size }, (_, column) => row === column ? "${" + row + ":d}" : "0").join(" & "));
                }
                return "\\begin{bmatrix}" + rows.join(" \\\\ ") + "\\end{bmatrix}";
            }, options: "mA", priority: 2},
            {trigger: /mat(\d)x(\d)/, replacement: function (match) {
                const [rows, columns] = [parseInt(match[1]), parseInt(match[2])];
                let written = "";
                for (let row = 1; row <= rows; row++) {
                    written += [...Array(columns).keys()].map((column) => `a_{${row}${column + 1}}`).join(" & ") + (row < rows ? " \\\\ " : "");
                }
                return `\\begin{pmatrix}${written}\\end{pmatrix}`;
            }, options: "mA"},
            {trigger: "count", replacement: (trigger) => trigger.length + "", options: "mA"},
            {trigger: /([a-z])bold/, replacement: ([, letter]) => "\\mathbf{" + letter.toUpperCase() + "}", options: "mA"},
            {trigger: /(\d+)!!/, replacement: (match) => { let product = 1; for (let factor = 2; factor <= +match[1]; factor++) product *= factor; return String(product); }, options: "mA"},
            {trigger: "B", replacement: (selected) => selected.includes("=") ? false : "\\boxed{" + selected + "}$0", options: "mv"},
        ]
        """#
        check([
            Strokes("$¦$", "diag2", "$\\begin{bmatrix}⟦d⟧ & 0 \\\\ 0 & d\\end{bmatrix}$"),
            Strokes("$¦$", "mat2x2", "$\\begin{pmatrix}a_{11} & a_{12} \\\\ a_{21} & a_{22}\\end{pmatrix}¦$"),
            Strokes("$¦$", "count", "$5¦$"),
            Strokes("$¦$", "xbold", "$\\mathbf{X}¦$"),
            Strokes("$¦$", "5!!", "$120¦$"),
            Strokes("$⟦a+b⟧$", "B", "$\\boxed{a+b}¦$"),
            // A function that answers `false` leaves the key alone.
            Strokes("$⟦a=b⟧$", "B", "$B¦$")
        ], snippets: snippets)
    }

    /// JavaScript counts a list that is spread, and an empty place, unlike the reader: the function of one snippet
    /// answered for another.
    func testAFunctionIsItsOwnSnippetsAfterASpreadOrAnEmptyPlace() {
        let power = #"{trigger: /([a-z])2/, replacement: (match) => match[1] + "^{2}", options: "mA"}"#
        let greek = #"const greek = [{trigger: "aa", replacement: "\\alpha", options: "mA"}, {trigger: "bb", replacement: "\\beta", options: "mA"}];"#
        let other = #"{trigger: "cc", replacement: "\\gamma", options: "mA"}"#
        for list in ["[...greek, \(power), \(other)]", "[[...greek], [...greek, \(power)], \(other)]", "[\(other), , \(power)]"] {
            XCTAssertEqual(MathSnippetTypist("$¦$", snippets: greek + "\nexport default " + list).type("x2"), "$x^{2}¦$", list)
        }
    }

    /// Such a pattern tries a word's letters in every grouping, nearly three times as long with each letter: 14 letters took
    /// 0.06 seconds for each key, 20 take about twenty seconds, and the app answered nothing meanwhile.
    func testASnippetWhosePatternWouldTakeForEverLeavesTheKeysToTheKeyboard() {
        let snippets = #"""
        [{trigger: /((?:[A-Za-z]+|\\[a-z]+)+)bar/, replacement: "\\bar{[[0]]}", options: "mA"}, {trigger: "@a", replacement: "\\alpha", options: "mA"}]
        """#
        let word = "differentiation"
        let startTime = ContinuousClock.now
        check([Strokes("$x¦$", "bar", "$\\bar{x}¦$"), Strokes("$\(word)bab¦$", "r@a", "$\(word)babr\\alpha¦$")], snippets: snippets)
        XCTAssertLessThan(ContinuousClock.now - startTime, .seconds(5), "Each key gives a pattern a tenth of a second.")
    }

    func testTextAndChemistryInsideFormulas() {
        check([
            Strokes("$¦$", "\"if ⇥x", "$\\text{if }x¦$"),
            Strokes("$\\text{¦}$", "sum @a", "$\\text{sum @a¦}$"),
            Strokes("$\\text{for ¦}$", "mk@a", "$\\text{for \\(\\alpha¦\\)}$"),
            Strokes("$¦$", "ceeH2", "$\\ce{ H2¦ }$"),
            Strokes("$\\ce{ A ¦ }$", "-> B", "$\\ce{ A -> B¦ }$"),
            Strokes("$\\color{r¦}$", "@a", "$\\color{r@a¦}$")
        ])
    }

    func testUndoGivesBackTheTrigger() {
        check([
            Strokes("$¦$", "@a↶", "$@a¦$"),
            Strokes("$¦$", "@a↶↶", "$@¦$"),
            Strokes("Let ¦", "mk↶", "Let mk¦"),
            // Tab out of a block whose next line is there already changes nothing, so Undo takes the letter back.
            Strokes("$$\nx¦\n$$\n\nmore", "+⇥↶", "$$\nx¦\n$$\n\nmore"),
            Strokes("$\\sum¦$", "⇥↶", "$\\sum¦$")
        ])
    }

    func testMatrices() {
        check([
            Strokes("$$\n¦\n$$", "pmat1⇥0↵0⇥1⇧", "$$\n\\begin{pmatrix}\n1 & 0 \\\\\n0 & 1\n\\end{pmatrix}¦\n$$"),
            Strokes("$¦$", "pmat1⇥0↵0⇥1⇧", "$\\begin{pmatrix}1 & 0 \\\\  0 & 1\\end{pmatrix}¦$"),
            Strokes("> $$\n> \\begin{align}\n> &=1¦\n> \\end{align}\n> $$", "↵", "> $$\n> \\begin{align}\n> &=1 \\\\\n> &¦\n> \\end{align}\n> $$"),
            Strokes("$$\n\\begin{split}\n1¦\n\\end{split}\n$$", "↵", "$$\n\\begin{split}\n1\n¦\n\\end{split}\n$$"),
            // LaTeX Suite's tests.
            Strokes("$$\\begin{align} ¦\\end{align}$$", "⇥", "$$\\begin{align}  & ¦\\end{align}$$"),
            Strokes("$$\\begin{align}\n1¦\n\\end{align}$$", "⇥", "$$\\begin{align}\n1 & ¦\n\\end{align}$$"),
            Strokes("$$\\begin{align}1¦\\end{align}$$", "↵", "$$\\begin{align}1 \\\\  ¦\\end{align}$$"),
            Strokes("$$\\begin{align}\n1¦\n\\end{align}$$", "↵", "$$\\begin{align}\n1 \\\\\n¦\n\\end{align}$$"),
            Strokes("$$\\begin{align}\n&=20¦\n\\end{align}$$", "↵", "$$\\begin{align}\n&=20 \\\\\n&¦\n\\end{align}$$"),
            Strokes("$$\\begin{align}\n&=20¦\n\\end{align}$$", "⇧", "$$\\begin{align}\n&=20\n\\end{align}¦$$"),
            Strokes("$$\\begin{align}\n&=20¦\\\\\n&=10+10\n\\end{align}$$", "⇧", "$$\\begin{align}\n&=20\\\\\n&=10+10¦\n\\end{align}$$")
        ])
    }

    func testTabout() {
        check([
            // LaTeX Suite's tests.
            Strokes("$(¦)$", "⇥", "$()¦$"),
            Strokes("$E_{filler}=mc^2¦$", "⇥", "$E_{filler}=mc^2$¦"),
            Strokes("$E_{filler}¦=mc^2$", "⇥", "$E_{filler}\t¦=mc^2$"),
            Strokes("$$E_{filler}=mc^2¦$$", "⇥", "$$E_{filler}=mc^2$$¦"),
            Strokes("$$1_{[0,1¦)}$$", "⇥", "$$1_{[0,1)¦}$$"),
            Strokes("$$\\left| ¦\\right.$$", "⇥", "$$\\left| \\right.¦$$"),
            Strokes("$$ ¦\\right.$$", "⇥", "$$ \\right.¦$$"),
            Strokes("$$\\begin{matrix}\n\\text{test¦}\n\\end{matrix}$$", "⇥", "$$\\begin{matrix}\n\\text{test}¦\n\\end{matrix}$$"),
            // Out of a display formula, to the line after it.
            Strokes("$$\nx¦\n$$", "⇥", "$$\nx\n$$\n¦"),
            Strokes("$$\nx  ¦\n$$\n\nmore", "⇥", "$$\nx\n$$\n¦\nmore"),
            Strokes("$$\nx¦\n$$\nmore", "⇥", "$$\nx\n$$\n¦more"),
            Strokes("> $$\n> x¦\n> $$", "⇥", "> $$\n> x\n> $$\n> ¦"),
            Strokes("$¦$", "(a)b", "$(a)b¦$"),
            Strokes("text ¦", "⇥", "text \t¦")
        ])
    }

    func testBracketsGrow() {
        let snippets = #"[{trigger: "sum", replacement: "\\sum", options: "mA"}, {trigger: "int", replacement: "\\int", options: "mA"}, "#
            + #"{trigger: "rum", replacement: "\\rum", options: "mA"}]"#
        // LaTeX Suite's tests.
        check([
            Strokes("$$(su¦)$$", "m", "$$\\left( \\sum¦ \\right)$$"),
            Strokes("$$(\\sum ru¦)$$", "m", "$$(\\sum \\rum¦)$$"),
            Strokes("$$((a+b)su¦)$$", "m", "$$\\left( (a+b)\\sum¦ \\right)$$"),
            Strokes("$$(in¦)$$", "t", "$$\\left( \\int¦ \\right)$$"),
            Strokes("$$\\left( \\big(in¦) ) \\right.$$", "t", "$$\\left( \\big(\\int¦) ) \\right.$$")
        ], snippets: snippets) { settings in settings[.enlargingCommands] = "sum,int" }
        check([Strokes("$$(su¦)$$", "m", "$$\\left(\\sum¦\\right)$$")], snippets: snippets) { settings in settings[.spacesEnlargedBrackets] = false }
        check([
            // Tab leaves the grown brackets. A typed one is added, as in Obsidian, where the cursor is not right before it.
            Strokes("$¦$", "(x/y⇥⇥+1", "$\\left( \\frac{x}{y} \\right)+1¦$"),
            Strokes("$[a + ¦] b$", "sum", "$\\left[ a + \\sum¦ \\right] b$"),
            Strokes("$f(¦)$", "sum↶", "$f(sum¦)$")
        ])
        check([Strokes("$(¦)$", "sum", "$(\\sum¦)$")]) { settings in settings[.enlargesBrackets] = false }
    }

    /// No `\left…\right` reaches from one cell or row to another: the formula was refused once a sum was typed in it.
    func testBracketsOverTwoRowsOrCellsStayAsTheyAre() {
        check([
            Strokes("$$\\begin{align}\nf &= (a \\\\\n&\\quad + ¦ b)\n\\end{align}$$", "sum",
                    "$$\\begin{align}\nf &= (a \\\\\n&\\quad + \\sum¦ b)\n\\end{align}$$"),
            Strokes("$$\\begin{aligned}(a &= ¦)\\end{aligned}$$", "sum", "$$\\begin{aligned}(a &= \\sum¦)\\end{aligned}$$"),
            // The cells and rows of a matrix between the brackets are its own.
            Strokes("$$(¦ \\begin{pmatrix}a & b \\\\ c & d\\end{pmatrix})$$", "sum",
                    "$$\\left( \\sum¦ \\begin{pmatrix}a & b \\\\ c & d\\end{pmatrix} \\right)$$")
        ])
    }

    /// A selection that begins before the formula it ends in holds the formula's `$`: a command around it broke the formula.
    func testASelectionThatBeginsBeforeTheFormulaIsReplacedByTheKey() {
        check([
            Strokes("⟦word $x⟧+y$", "U", "U¦+y$"),
            Strokes("⟦word $x⟧+y$", "/", "/¦+y$"),
            Strokes("$a$ and ⟦$b$ then $c⟧$", "B", "$a$ and B¦$"),
            Strokes("a ⟦$$\nx⟧\n$$", "C", "a C¦\n$$"),
            Strokes("$⟦x⟧+y$", "U", "$\\underbrace{ x }_{ ¦ }+y$")
        ])
    }

    func testBackspaceInAnEmptyFormula() {
        check([
            // LaTeX Suite's tests.
            Strokes("$¦$", "⌫", "¦"),
            Strokes("${}¦{}$", "⌫", "¦"),
            Strokes("some *text* $¦$", "⌫", "some *text* ¦"),
            Strokes("$¦$  some text", "⌫", "¦  some text"),
            Strokes("$¦{}{}$", "⌫", "¦{}{}$"),
            Strokes("${}{¦}$", "⌫", "${}¦}$"),
            // The `$` before the cursor ends a formula of its own.
            Strokes("$a$¦$", "⌫", "$a¦$"),
            Strokes("$x¦$", "⌫", "$¦$")
        ])
        check([Strokes("$¦$", "⌫", "¦$")]) { settings in settings[.deletesEmptyMath] = false }
    }

    func testTypingGoesOnAfterASpaceInAFormula() {
        check([
            Strokes("$a ¦$", "@b", "$a \\beta¦$"),
            Strokes("$a ¦$", "(", "$a (¦)$"),
            Strokes("It costs $5 ¦and $10", "(", "It costs $5 (¦and $10")
        ])
    }

    func testSwitchesTurnTheHelpersOff() {
        check([Strokes("$x¦$", "/", "$x/¦$")]) { settings in settings[.makesFractions] = false }
        check([Strokes("$(¦)$", "⇥", "$(\t¦)$")]) { settings in settings[.tabsOut] = false }
        check([Strokes("$$\n\\begin{align}\n1¦\n\\end{align}\n$$", "↵", "$$\n\\begin{align}\n1\n¦\n\\end{align}\n$$")]) { settings in settings[.hasMatrixShortcuts] = false }
        check([Strokes("$¦$", "@a", "$@a¦$")]) { settings in settings[.expandsSnippets] = false }
    }
}
