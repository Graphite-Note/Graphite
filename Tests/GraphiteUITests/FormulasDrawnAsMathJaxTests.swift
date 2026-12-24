/**
 * File: FormulasDrawnAsMathJaxTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Formulas of lecture notes that were refused, drawn wrongly or drawn past their
 *              column, against the formula they mean (SwiftUIMath patches 27, 28 and 31, Textual patch 52).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import Textual
@testable import SwiftUIMath

@MainActor
final class FormulasDrawnAsMathJaxTests: XCTestCase {
    private static let fontSize: CGFloat = 20

    private func displayNode(_ latex: String, inline: Bool = false, width: CGFloat = 0) -> Math.DisplayNode? {
        Math.DisplayProvider.shared.display(for: LaTeXCompatibility.normalized(latex), font: Math.Font(name: .latinModern, size: Self.fontSize),
                                            style: inline ? .text : .display, proposedWidth: width)
    }

    private func metrics(_ latex: String, inline: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws -> (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        let node = try XCTUnwrap(displayNode(latex, inline: inline), "Refused: \(latex)", file: file, line: line)
        return (node.width, node.ascent, node.descent)
    }

    /// Both formulas take the same room, which they do when they are drawn from the same symbols with the same spaces.
    private func assertDrawnAlike(_ latex: String, _ equivalent: String, inline: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        let drawn = try metrics(latex, inline: inline, file: file, line: line)
        let expected = try metrics(equivalent, inline: inline, file: file, line: line)
        XCTAssertEqual(drawn.width, expected.width, accuracy: 0.05, "Width of \(latex)", file: file, line: line)
        XCTAssertEqual(drawn.ascent, expected.ascent, accuracy: 0.05, "Ascent of \(latex)", file: file, line: line)
        XCTAssertEqual(drawn.descent, expected.descent, accuracy: 0.05, "Descent of \(latex)", file: file, line: line)
    }

    private func assertDrawn(_ formulas: [String], file: StaticString = #filePath, line: UInt = #line) {
        for formula in formulas {
            XCTAssertTrue(MathAttachment.canTypeset(LaTeXCompatibility.normalized(formula)), "Refused: \(formula)", file: file, line: line)
        }
    }

    /// The gray values of a formula drawn in black on white at three times its size.
    private func pixels(_ latex: String) throws -> (values: [UInt8], width: Int, height: Int) {
        let renderer = ImageRenderer(content: Math(LaTeXCompatibility.normalized(latex)).mathFont(.init(name: .latinModern, size: Self.fontSize))
            .foregroundStyle(.black).padding(10).background(.white))
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage, latex)
        var values = [UInt8](repeating: 255, count: image.width * image.height)
        let context = try XCTUnwrap(CGContext(data: &values, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (values, image.width, image.height)
    }

    private func inkPixelCount(_ latex: String) throws -> Int {
        try pixels(latex).values.count { value in value < 128 }
    }

    // MARK: What was refused

    /// `\pi*r` was read as one command named `pi*r`.
    func testAStarAfterACommandIsAnOperator() throws {
        try assertDrawnAlike(#"2\pi*r"#, #"2\pi * r"#)
        try assertDrawnAlike(#"\alpha*\beta"#, #"\alpha * \beta"#)
        try assertDrawnAlike(#"\hspace*{1em}x"#, #"\hspace{1em}x"#)
        XCTAssertGreaterThan(try metrics(#"\operatorname*{argmax}_x"#).descent, try metrics(#"\operatorname{argmax}_x"#).descent)
    }

    /// A formula is read at every key while it is typed: `\cfrac[` at its end stopped the app.
    func testAnUnfinishedOptionalArgumentStopsNothing() {
        for unfinished in [#"\cfrac["#, #"\cfrac[l"#, #"x + \cfrac["#] { _ = MathAttachment.canTypeset(unfinished) }
        for unfinished in [#"\sqrt["#, #"\sqrt ["#, #"\begin{array}["#, #"\begin{pmatrix*}["#] {
            XCTAssertFalse(MathAttachment.canTypeset(unfinished), unfinished)
        }
    }

    func testEnvironmentsWithTheirOptionsAndOneColumnAreDrawn() throws {
        assertDrawn([#"\begin{split} a = b \\ c = d \end{split}"#, #"\begin{eqnarray} a \\ b \end{eqnarray}"#, #"\begin{eqnarray} a & b \\ c & d \end{eqnarray}"#])
        try assertDrawnAlike(#"\begin{array}{*{3}{c}} a & b & c \end{array}"#, #"\begin{array}{ccc} a & b & c \end{array}"#)
        try assertDrawnAlike(#"\begin{array}{>{\alpha}c<{x}} a \end{array}"#, #"\begin{array}{c} a \end{array}"#)
        try assertDrawnAlike(#"\begin{array}[t]{c} a \\ b \end{array}"#, #"\begin{array}{c} a \\ b \end{array}"#)
        try assertDrawnAlike(#"\begin{aligned}[t] a &= b \end{aligned}"#, #"\begin{aligned} a &= b \end{aligned}"#)
        for (option, column) in [("r", "r"), ("l", "l"), ("c", "c")] {
            try assertDrawnAlike(#"\begin{matrix*}[\#(option)] -1 \\ 10 \end{matrix*}"#, #"\begin{array}{\#(column)} -1 \\ 10 \end{array}"#)
        }
        try assertDrawnAlike(#"\sum_{\begin{subarray}{c} i<n \\ j \end{subarray}} x"#, #"\sum_{\substack{i<n \\ j}} x"#)
        try assertDrawnAlike(#"\sqrt [3]{x}"#, #"\sqrt[3]{x}"#)
        XCTAssertFalse(MathAttachment.canTypeset(#"\begin{array}{*{100000}{c}} a \end{array}"#), "No table of a hundred thousand columns.")
    }

    func testMathJaxSymbolsAreDrawnInTheirClasses() throws {
        assertDrawn([#"a \owns b"#, #"\ulcorner x \urcorner \llcorner x \lrcorner"#, #"\intop_a^b x"#, #"\injlim x + \projlim y"#, #"a \npreceq b \nsucceq c"#,
                     #"a \Join b"#, #"a \Doteq b"#, #"\hslash"#, #"\Diamond"#, #"a \thickapprox b"#, #"a \nleqslant b"#, #"\Bbb{R}"#, #"\bold{x}"#, #"\mathup{d}x"#,
                     #"a\negmedspace b"#, #"\varlimsup_n x_n"#, #"\varliminf_n x_n"#, #"\idotsint f"#])
        try assertDrawnAlike(#"a \propto b"#, #"a \varpropto b"#)
        XCTAssertGreaterThan(try metrics(#"a \Join b"#).width, try metrics(#"a \mathord{\Join} b"#).width, "A relation has its spaces.")
    }

    /// Only a few relations had a negated form of their own; MathJax strikes any symbol out.
    func testNotStrikesOutAnySymbol() throws {
        for symbol in [#"\perp"#, #"\propto"#, #"\models"#, " p", #"\mathcal{D}"#, #"\bowtie"#] {
            let plain = #"a \#(symbol) b"#
            let struckOut = #"a \not\#(symbol) b"#
            XCTAssertEqual(try metrics(struckOut).width, try metrics(plain).width, accuracy: 1, struckOut)
            XCTAssertGreaterThan(try inkPixelCount(struckOut), try inkPixelCount(plain) + 20, struckOut)
        }
    }

    func testCanceltoStrikesOutItsFormulaAndNamesItsValue() throws {
        XCTAssertGreaterThan(try metrics(#"\cancelto{0}{x + y}"#).width, try metrics(#"\cancel{x + y}"#).width + 0.3 * Self.fontSize)
        XCTAssertGreaterThan(try metrics(#"\cancelto{0}{x + y}"#).ascent, try metrics(#"\cancel{x + y}"#).ascent)
    }

    // MARK: What was drawn wrongly

    func testVarsigmaIsTheSmallFinalSigma() throws {
        XCTAssertTrue(try pixels(#"\varsigma"#).values == pixels("ς").values)
        XCTAssertFalse(try pixels(#"\varsigma"#).values == pixels(#"\rho"#).values, "It drew a rho.")
    }

    func testATildeIsASpace() throws {
        try assertDrawnAlike("a~b", #"a\ b"#)
        XCTAssertEqual(try inkPixelCount("a~b"), try inkPixelCount(#"a\ b"#), "Nothing is drawn for it.")
    }

    func testPrimesAndTypedScriptsAreScripts() throws {
        try assertDrawnAlike("f'(x)", #"f^\prime(x)"#)
        try assertDrawnAlike("f''", #"f^{\prime\prime}"#)
        try assertDrawnAlike("f’", "f'")
        try assertDrawnAlike("f'^2", #"f^{\prime 2}"#)
        try assertDrawnAlike("f'_n", #"f_n^\prime"#)
        try assertDrawnAlike("x²", "x^2")
        try assertDrawnAlike("α₁₂", #"\alpha_{12}"#)
        XCTAssertGreaterThan(try metrics("f'").ascent, try metrics("f").ascent - 0.05)
        // Each prime of two is as large as one alone: equal glyphs side by side were drawn as the small ones of a font without scripts.
        let letter = try inkPixelCount("f")
        XCTAssertEqual(try inkPixelCount("f''") - letter, 2 * (try inkPixelCount("f'") - letter), accuracy: 25)
    }

    /// A style ends with the braces it stands in.
    func testAStyleEndsWithItsGroup() throws {
        XCTAssertEqual(try metrics(#"{\scriptstyle a}\sum"#).ascent, try metrics(#"\sum"#).ascent, accuracy: 0.05)
        XCTAssertEqual(try metrics(#"{\displaystyle a}\sum"#, inline: true).ascent, try metrics(#"a\sum"#, inline: true).ascent, accuracy: 0.05)
        XCTAssertEqual(try metrics(#"{\scriptstyle ab}cd"#).width, try metrics(#"{\scriptstyle ab}"#).width + (try metrics("cd").width), accuracy: 0.05)
    }

    /// A color changes no space: `=` in red was drawn without its spaces.
    func testColorsLeaveTheSpacesOfTheFormula() throws {
        for (colored, plain) in [(#"x \textcolor{red}{=} 3"#, "x = 3"), (#"x \textcolor{red}{+ 3} = y"#, "x + 3 = y"), (#"(\textcolor{red}{-1})"#, "(-1)"),
                                 (#"x = \textcolor{red}{-1}"#, "x = -1"), (#"\textcolor{red}{a +} b"#, "a + b"), (#"a \textcolor{red}{\sin} x"#, #"a \sin x"#),
                                 (#"x\textcolor{red}{,} y"#, "x, y")] {
            try assertDrawnAlike(colored, plain)
        }
    }

    func testOperatorNamesHaveTheSpacesOfOperators() throws {
        try assertDrawnAlike(#"a \operatorname{sin} x"#, #"a \sin x"#)
        try assertDrawnAlike(#"\operatorname{E} x"#, #"\mathop{\mathrm{E}} x"#)
        XCTAssertGreaterThan(try metrics(#"a \operatorname{tr} b"#).width, try metrics(#"a \mathrm{tr} b"#).width + 0.3 * Self.fontSize)
    }

    func testOnlyWideAccentsStretch() throws {
        XCTAssertGreaterThan(try inkPixelCount(#"\widehat{ABC}"#), try inkPixelCount(#"\hat{ABC}"#) + 20)
        XCTAssertGreaterThan(try inkPixelCount(#"\widetilde{ABC}"#), try inkPixelCount(#"\tilde{ABC}"#) + 20)
        XCTAssertEqual(try inkPixelCount(#"\hat{ABC}"#) - (try inkPixelCount("ABC")), try inkPixelCount(#"\hat{x}"#) - (try inkPixelCount("x")), accuracy: 10, "The same hat over one letter and over three.")
    }

    func testAnAccentOverAnAccentKeepsItsLetterAndScript() throws {
        for accented in [#"\dot{\vec{v}}"#, #"\hat{\hat{x}}"#] {
            XCTAssertGreaterThan(try metrics(accented + "_{max}").width, try metrics(accented).width + 0.5 * Self.fontSize, accented)
            XCTAssertGreaterThan(try inkPixelCount(accented + "_1"), try inkPixelCount(accented) + 20, accented)
        }
    }

    func testTypedRootsAndBracketsAreDelimiters() throws {
        try assertDrawnAlike(#"\left⟨ \frac{a}{b} \right⟩"#, #"\left\langle \frac{a}{b} \right\rangle"#)
        try assertDrawnAlike(#"\left‖ x \right‖"#, #"\left\| x \right\|"#)
        try assertDrawnAlike(#"\left⌊ x \right⌋"#, #"\left\lfloor x \right\rfloor"#)
        XCTAssertLessThan(try metrics("√2").descent, 0.3 * Self.fontSize, "It hung below the line.")
    }

    // MARK: Formulas wider than their column

    private func inkOfWrappedFormula(_ latex: String, width: CGFloat) throws -> Int {
        let node = try XCTUnwrap(displayNode(latex, width: width), latex)
        let size = CGSize(width: node.width, height: node.ascent + node.descent)
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width * 3) + 1, height: Int(size.height * 3) + 1, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.setFillColor(gray: 0, alpha: 1)
        context.scaleBy(x: 3, y: 3)
        for part in MathOutlines(node, size: size, usesFormulaColors: false).parts {
            context.addPath(part.path)
            context.fillPath()
        }
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<context.height).reduce(0) { count, row in
            count + (0..<context.width).count { column in data[row * context.bytesPerRow + column] < 128 }
        }
    }

    /// Nothing is lost when a formula goes over several lines: accents lost their scripts, and an accented word showed its source.
    func testAWrappedFormulaDrawsWhatTheWholeOneDraws() throws {
        for formula in [#"\hat{x}_{k+1} = A\hat{x}_k + B u_k + K(y_k - C\hat{x}_k) + \vec{E}_1 + \hat{\mathbf{n}}^2"#,
                        #"\nabla\times\vec{B} = \mu_0\vec{J} + \mu_0\varepsilon_0 + \dot{\vec{v}}_{\text{max}} + \bar{x}^2 + \hat{y}_1"#,
                        #"\text{La réponse équivaut à la première donnée}"#] {
            let natural = try metrics(formula)
            let wrapped = try XCTUnwrap(displayNode(formula, width: natural.width * 0.55), formula)
            XCTAssertGreaterThan(wrapped.ascent + wrapped.descent, 1.5 * (natural.ascent + natural.descent), "It wraps: \(formula)")
            let ink = try inkOfWrappedFormula(formula, width: 0)
            XCTAssertEqual(try inkOfWrappedFormula(formula, width: natural.width * 0.55), ink, accuracy: ink / 25, formula)
        }
    }

    /// Letters with many scripts were guessed to fit and never measured.
    func testAWrappedFormulaStaysInItsColumn() throws {
        for formula in [#"f(x) = a_0 + a_1 x + a_2 x^2 + a_3 x^3 + a_4 x^4 + a_5 x^5 + a_6 x^6 + a_7 x^7"#, #"a = b_{max} + ab_{max} + d_{ijkl}"#,
                        #"a = b_{1} + c_{2} + d_{3} + e_{4}"#] {
            let naturalWidth = try metrics(formula).width
            for share in stride(from: 0.45, through: 0.95, by: 0.05) {
                let width = naturalWidth * share
                let wrapped = try XCTUnwrap(displayNode(formula, width: width), formula)
                // An operator may hang past the width.
                XCTAssertLessThanOrEqual(wrapped.width, width + 0.8 * Self.fontSize, "\(formula) in \(width)")
            }
        }
    }

    /// The parts of a broken formula, each in the room it takes. The y axis points up.
    private func partsOfWrappedFormula(_ latex: String, width: CGFloat) throws -> [(frame: CGRect, baseline: CGFloat)] {
        let list = try XCTUnwrap(displayNode(latex, width: width) as? Math.DisplayList, latex)
        return list.children.map { part in
            (CGRect(x: part.position.x, y: part.position.y - part.descent, width: part.width, height: part.ascent + part.descent), part.position.y)
        }
    }

    /// A sum with its limits, the rows of a `cases` and a bracket around a fraction were drawn over the line above them.
    func testTheLinesOfAWrappedFormulaStandClearOfOneAnother() throws {
        for formula in [#"H_{LP}(f) = \begin{cases} 1 & |f| \le B \\ 0 & \text{otherwise} \end{cases}"#, #"y[n] = x[n] * h[n] = \sum_{k=-\infty}^{\infty} x[k] h[n-k]"#,
                        #"P(A \mid B) = \frac{P(B \mid A) P(A)}{P(B)} = \left( \frac{\frac{a}{b}}{c} \right) + \sqrt{\frac{x}{y}}"#] {
            let naturalWidth = try metrics(formula).width
            for share in stride(from: 0.4, through: 0.95, by: 0.05) {
                let parts = try partsOfWrappedFormula(formula, width: naturalWidth * share)
                for upper in parts {
                    for lower in parts where lower.baseline < upper.baseline - 0.6 * Self.fontSize {
                        let common = upper.frame.insetBy(dx: 1, dy: 1).intersection(lower.frame.insetBy(dx: 1, dy: 1))
                        XCTAssertTrue(common.isNull || common.isEmpty, "\(formula) at \(share) of its width")
                    }
                }
            }
        }
    }

    /// `\cos`, `\sum` and a bracket that grows were never moved to the next line.
    func testOperatorsAndBracketsStayInTheColumn() throws {
        for formula in [#"x_c(t) = A_c[1+m(t)]\cos(2\pi f_c t)"#, #"\dim(V) = \operatorname{rank}(T) + \dim\ker(T)"#, #"y[n] = x[n] * h[n] = \sum_{k=-\infty}^{\infty} x[k] h[n-k]"#,
                        #"a + b = \left( \frac{x}{y} + z \right) + c"#, #"a + b + c = \underline{x + y} + \overline{x + y}"#] {
            let naturalWidth = try metrics(formula).width
            for share in stride(from: 0.5, through: 0.95, by: 0.05) {
                let width = naturalWidth * share
                let wrapped = try XCTUnwrap(displayNode(formula, width: width), formula)
                // An operator or a closing bracket may hang past the width.
                XCTAssertLessThanOrEqual(wrapped.width, width + 0.6 * Self.fontSize, "\(formula) in \(width)")
            }
        }
    }

    /// The space a `cases` begins with counted as a line: its rows went one line down inside their brace.
    func testANarrowCasesHasNoEmptyLineAboveItsRows() throws {
        let formula = #"\begin{cases} x+y=1 \\ x-y=3 \end{cases}"#
        let natural = try metrics(formula)
        let narrow = try XCTUnwrap(displayNode(formula, width: natural.width * 0.8))
        XCTAssertEqual(narrow.ascent + narrow.descent, natural.ascent + natural.descent, accuracy: 0.5)
    }

    /// A pair of brackets that has room on a line of its own goes there whole. In a column a little narrower it is broken inside:
    /// what it holds was given the whole column, and the brackets themselves ran past it.
    func testABracketIsBrokenOnlyWhenItFitsNoLine() throws {
        let bracket = #"\left( \frac{a}{b} + c + d \right)"#
        let bracketMetrics = try metrics(bracket)
        let parts = try partsOfWrappedFormula("x + y + z = " + bracket, width: bracketMetrics.width + 2)
        XCTAssertTrue(parts.contains { part in
            abs(part.frame.width - bracketMetrics.width) < 0.5 && abs(part.frame.height - bracketMetrics.ascent - bracketMetrics.descent) < 0.5
        })

        let narrowWidth = bracketMetrics.width - 0.5 * Self.fontSize
        let broken = try XCTUnwrap(displayNode(bracket, width: narrowWidth))
        XCTAssertLessThanOrEqual(broken.width, narrowWidth)
        // Around two lines: the brackets were as tall above the first line as below it, and half empty.
        XCTAssertLessThan(broken.ascent + broken.descent, bracketMetrics.ascent + bracketMetrics.descent + 1.3 * Self.fontSize)
    }

    /// The scripts of a pair of brackets, and of a pair inside it, were not counted in what it may take of the column, and three
    /// lines have wider brackets than two.
    func testABracketRaisedToAPowerStaysInItsColumn() throws {
        for (formula, widths) in [(#"\left( a + \left( b + \frac{c}{d} + e + f \right)^2 + g \right)"#, stride(from: CGFloat(100), through: 180, by: 10)),
                                  (#"\left( a + \left( b + c + d + e + f \right)^2 + g \right)^2"#, stride(from: CGFloat(120), through: 200, by: 10)),
                                  (#"\left( a + b + \frac{c}{d} + e + f \right)^{2}"#, stride(from: CGFloat(90), through: 180, by: 10))] {
            for width in widths {
                let wrapped = try XCTUnwrap(displayNode(formula, width: width), formula)
                XCTAssertLessThanOrEqual(wrapped.width, width, formula)
            }
        }
    }

    /// In a column narrower than the pair, `[x]` was cut at its brackets, which made the parentheses, and the pair, wider than whole.
    func testAPairThatIsWiderInLinesIsDrawnWhole() throws {
        let formula = #"\left( [x] \right)_a"#
        let wholeSize = try metrics(formula)
        for share in [0.9, 0.75, 0.6] {
            let wrapped = try XCTUnwrap(displayNode(formula, width: share * wholeSize.width))
            XCTAssertLessThanOrEqual(wrapped.width, wholeSize.width + 0.5, "At \(share) of its width")
        }
    }

    /// `a_3 x^3` was cut between its letters where the line could end at the plus before it.
    func testAProductIsNotCutWhereTheLineCanEndBeforeIt() throws {
        let formula = "f(x) = a_0 + a_1 x + a_2 x^2 + a_3 x^3"
        let productWidth = try metrics("a_3 x^3").width
        for width in stride(from: CGFloat(90), through: 150, by: 10) {
            let parts = try partsOfWrappedFormula(formula, width: width)
            let lowestBaseline = try XCTUnwrap(parts.map(\.baseline).min())
            // The letters and their scripts; the line above is more than that away.
            let lastLine = parts.filter { part in part.baseline < lowestBaseline + 0.7 * Self.fontSize }
            let lastLineStart = try XCTUnwrap(lastLine.map(\.frame.minX).min())
            let lastLineEnd = try XCTUnwrap(lastLine.map(\.frame.maxX).max())
            XCTAssertGreaterThanOrEqual(lastLineEnd - lastLineStart, productWidth - 0.1 * Self.fontSize, "In a column of \(width)")
        }
    }

    // MARK: Commands of MathJax

    func testArrowsUnderAFormulaAndTheirLimitsAreDrawn() throws {
        assertDrawn([#"\underrightarrow{AB}"#, #"\underleftarrow{AB}"#, #"\underleftrightarrow{AB}"#, #"\varinjlim_{n} A_n"#, #"\varprojlim A_i"#])
        let limit = try metrics(#"\lim"#)
        let arrowLimit = try metrics(#"\varinjlim"#)
        XCTAssertEqual(arrowLimit.width, limit.width, accuracy: 0.5)
        XCTAssertGreaterThan(arrowLimit.descent, limit.descent + 0.2 * Self.fontSize, "The arrow is under the word.")
        // What stands under the limit is under its arrow.
        XCTAssertGreaterThan(try metrics(#"\varprojlim_{i} A_i"#).descent, arrowLimit.descent + 0.3 * Self.fontSize)
    }

    func testAnOverlapTakesNoRoom() throws {
        for formula in [#"a\llap{xyz}b"#, #"a\rlap{xyz}b"#] {
            XCTAssertEqual(try metrics(formula).width, try metrics("ab").width, accuracy: 0.5, formula)
        }
        XCTAssertNotEqual(try pixels(#"abcd\llap{/}efgh"#).values, try pixels(#"abcd\rlap{/}efgh"#).values)
    }

    func testARuleHasItsWrittenSize() throws {
        let rule = try metrics(#"\rule[-0.5em]{2em}{1.5em}"#)
        XCTAssertEqual(rule.width, 2 * Self.fontSize, accuracy: 0.05)
        XCTAssertEqual(rule.ascent, Self.fontSize, accuracy: 0.05)
        XCTAssertEqual(rule.descent, 0.5 * Self.fontSize, accuracy: 0.05)
        // Without a width it is a strut: room, and no ink.
        try assertDrawnAlike(#"x\rule{0pt}{0.1em}"#, "x")
        XCTAssertGreaterThan(try metrics(#"x\rule{0pt}{3em}"#).ascent, 2.9 * Self.fontSize)
        for unfinished in [#"\rule"#, #"\rule{1em}"#, #"\rule[2pt{1em}{1em}"#, #"\rule{-1em}{1em}"#, #"a \raise"#, #"\raise{b}"#] {
            XCTAssertNil(displayNode(unfinished), unfinished)
        }
    }

    /// A number of hundreds of digits is infinite: SwiftUI stops an app that lays out such a view. A picture of a formula as large
    /// as lengths can make it would take gigabytes.
    func testHugeLengthsNeitherStopTheAppNorFillTheMemory() throws {
        let digits = String(repeating: "9", count: 400)
        for formula in [#"\rule{\#(digits)em}{1em}"#, #"\rule{1em}{\#(digits)em}"#, #"\raise \#(digits)em x"#, #"\hspace{\#(digits)em}x"#, #"\rule{2000em}{1em}"#] {
            XCTAssertNil(displayNode(formula), String(formula.prefix(20)))
        }
        XCTAssertNotNil(displayNode(#"\rule{1000em}{1000em}"#))
        XCTAssertNil(InlineMathRendering.metrics(for: #"\rule{1000em}{1000em}"#, fontSize: Self.fontSize), "The editor shows its source.")
        XCTAssertNotNil(InlineMathRendering.metrics(for: #"\rule{50em}{1em}"#, fontSize: Self.fontSize))
    }

    func testPodAndTheSmallIntegralAreDrawn() throws {
        try assertDrawnAlike(#"\pod{n}"#, #"\left(n\right)"#)
        XCTAssertLessThan(try metrics(#"\smallint f"#).ascent, try metrics(#"\int f"#).ascent - 0.2 * Self.fontSize)
        XCTAssertEqual(try metrics(#"\smallint_0^1 f"#, inline: true).width, try metrics(#"\int_0^1 f"#, inline: true).width, accuracy: 0.1 * Self.fontSize)
    }

    /// The font has no `\\lmoustache`, which showed the whole formula as source: it is built of the hooks of the braces.
    func testMoustachesGrowAsOtherDelimitersDo() throws {
        let formulas = [#"\left< x \right>"#, #"\left< \frac{a}{b} \right>"#, #"\left< \begin{matrix}a\\b\\c\\d\\e\end{matrix} \right>"#]
            + ["big", "Big", "bigg", "Bigg"].map { size in "\\\(size)l< x \\\(size)r>" }
        var heights: [CGFloat] = []
        for formula in formulas {
            let drawn = try metrics(formula.replacingOccurrences(of: "<", with: #"\lmoustache"#).replacingOccurrences(of: ">", with: #"\rmoustache"#))
            let braces = try metrics(formula.replacingOccurrences(of: "<", with: #"\{"#).replacingOccurrences(of: ">", with: #"\}"#))
            XCTAssertEqual(drawn.ascent, braces.ascent, accuracy: 0.05 * Self.fontSize, formula)
            XCTAssertEqual(drawn.descent, braces.descent, accuracy: 0.05 * Self.fontSize, formula)
            heights.append(drawn.ascent + drawn.descent)
        }
        XCTAssertEqual(heights.suffix(4), heights.suffix(4).sorted(), "Each size is taller than the one before it.")
        XCTAssertGreaterThan(heights[6], heights[3] * 2)
        try assertDrawnAlike("\\left\u{23B0} x \\right\u{23B1}", #"\left\lmoustache x \right\rmoustache"#)
        assertDrawn([#"a \lmoustache x \rmoustache b"#, #"\lmoustache_a^b"#, #"\left\rmoustache x \middle| y \right."#])
    }

    /// `⎰` leans to the right at its top and to the left at its bottom, and `⎱` the other way.
    func testAMoustacheHasTheUpperHookOfOneBraceAndTheLowerOfTheOther() throws {
        for (formula, leansRight) in [(#"\Bigg\lmoustache"#, true), (#"\Bigg\rmoustache"#, false)] {
            let picture = try pixels(formula)
            func middleOfInk(inRows rows: Range<Int>) -> Double {
                let columns = rows.flatMap { row in (0..<picture.width).filter { column in picture.values[row * picture.width + column] < 128 } }
                return Double(columns.reduce(0, +)) / Double(max(1, columns.count))
            }
            let top = middleOfInk(inRows: 0..<(picture.height / 4)), bottom = middleOfInk(inRows: (picture.height * 3 / 4)..<picture.height)
            XCTAssertGreaterThan(leansRight ? top - bottom : bottom - top, 3, formula)
        }
    }

    func testALengthWithoutBracesRaisesOrLowersWhatFollows() throws {
        try assertDrawnAlike(#"a \raise 5pt b c"#, #"a \raise{5pt}{b} c"#)
        XCTAssertGreaterThan(try metrics(#"\raise 5pt x"#).ascent, try metrics("x").ascent + 0.4 * Self.fontSize)
        XCTAssertGreaterThan(try metrics(#"\lower.5em\hbox{x}"#).descent, 0.45 * Self.fontSize)
        XCTAssertGreaterThan(try metrics(#"\TeX"#).descent, 0.1 * Self.fontSize, "The E is lowered.")
        assertDrawn([#"\LaTeX"#, #"x^{\TeX}"#])
    }

    // MARK: Letters, relations and spaces that a change beside them must leave alone

    func testAStruckOutSymbolKeepsItsFontAndItsSpaces() throws {
        XCTAssertNotEqual(try inkPixelCount(#"\not\mathcal{D}"#), try inkPixelCount(#"\not D"#), "The script letter was drawn as a plain one.")
        try assertDrawnAlike(#"x \not{=} y"#, #"x \neq y"#)
        try assertDrawnAlike(#"x \not< y"#, #"x \nless y"#)
    }

    func testAColoredSpaceKeepsItsRoom() throws {
        try assertDrawnAlike(#"a\textcolor{red}{\quad}b"#, #"a\quad b"#)
        let long = #"a + b + c + d\textcolor{red}{\quad}e"#
        XCTAssertEqual(try XCTUnwrap(displayNode(long, width: metrics(long).width + 1)).width, try metrics(long).width, accuracy: 0.05)
    }

    func testATypedScriptTakesTheFontOfItsLetter() throws {
        try assertDrawnAlike(#"\mathbf{x²}"#, #"\mathbf{x^2}"#)
    }

    /// Braces and brackets closed in the wrong order, as while a formula is typed, stopped a debug build.
    func testBracesClosedInsideAnOptionalArgumentStopNothing() {
        for unfinished in [#"\sqrt[ }"#, #"\sqrt [ \cfrac } x"#, #"\sqrt[ \frac{a} } ]{x}"#, #"{\sqrt[a } b"#] {
            XCTAssertFalse(MathAttachment.canTypeset(unfinished), unfinished)
            XCTAssertFalse(MathAttachment.canTypeset(LaTeXCompatibility.normalized(unfinished)), unfinished)
        }
    }

    // MARK: What a copy holds

    /// The reading view draws, and copies, a formula as it is after `LaTeXCompatibility`. `\boldsymbol` was copied as `\bm`, which
    /// Obsidian does not know.
    func testABoldSymbolIsCopiedAsItWasWritten() throws {
        for formula in [#"\boldsymbol{\nabla} \times \mathbf{E}"#, #"\pmb{x}"#] {
            XCTAssertEqual(MathAttachment(latex: LaTeXCompatibility.normalized(formula), style: .inline).description, "$\(formula)$")
            XCTAssertTrue(MathAttachment.canTypeset(LaTeXCompatibility.normalized(formula)), formula)
        }
        try assertDrawnAlike(#"\boldsymbol{\nabla x}"#, #"\bm{\nabla x}"#)
    }

    // MARK: Colors of a box

    func testABoxWithoutAColorCommandIsDrawnInItsColors() {
        XCTAssertTrue(MathAttachment.hasColors(#"\bbox[yellow]{x}"#))
        XCTAssertTrue(MathAttachment.hasColors(#"\textcolor{red}{x}"#))
        XCTAssertTrue(MathAttachment.hasColors(#"{\color{red} x}"#))
        XCTAssertFalse(MathAttachment.hasColors(#"\boxed{x}"#), "It follows the text around it.")
    }
}
