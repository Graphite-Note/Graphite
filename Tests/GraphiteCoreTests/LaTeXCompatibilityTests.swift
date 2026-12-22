/**
 * File: LaTeXCompatibilityTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What Graphite rewrites in a formula before the typesetter reads it: commands
 *              it knows under another name, and declarations that last to the end of a group.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/11/2026
 */

import XCTest
@testable import GraphiteCore

final class LaTeXCompatibilityTests: XCTestCase {
    private func assertRewrites(_ latex: String, to expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(LaTeXCompatibility.normalized(latex), expected, file: file, line: line)
    }

    func testCommandsKnownUnderAnotherNameAreRenamed() {
        assertRewrites(#"\boldsymbol{x} + \pmb{y}"#, to: #"\bm{x} + \bm{y}"#)
        assertRewrites(#"\lvert x \rvert \lVert y \rVert"#, to: #"\vert x \vert \Vert y \Vert"#)
        assertRewrites(#"\left\lvert x \right\rvert"#, to: #"\left\vert x \right\vert"#)
        assertRewrites(#"\mathscr{L}"#, to: #"\mathcal{L}"#)
        assertRewrites(#"a \bmod b"#, to: #"a \mathbin{\mathrm{mod}} b"#)
        assertRewrites(#"\varDelta"#, to: #"\mathit{\Delta}"#)
        assertRewrites(#"a \: b"#, to: #"a \> b"#)
        assertRewrites(#"\small x"#, to: " x")
        assertRewrites(#"a \lt b \gt c"#, to: "a < b > c")
        assertRewrites(#"\Box x"#, to: #"\square x"#)
    }

    func testMathInsideTextIsMath() {
        assertRewrites(#"\text{if $x_1 > 0$, else}"#, to: #"{\text{if }{x_1 > 0}\text{, else}}"#)
        assertRewrites(#"\mbox{$\boldsymbol{x}$ is {big}}"#, to: #"{{\bm{x}}\text{ is {big}}}"#)
        assertRewrites(#"\text{costs \$5}"#, to: #"\text{costs \$5}"#)
        // Without a second `$`, or with braces across one, it stays as written.
        assertRewrites(#"\text{a $ b}"#, to: #"\text{a $ b}"#)
        assertRewrites(#"\text{a {$ b} $}"#, to: #"\text{a {$ b} $}"#)
        assertRewrites(#"\text{a $b"#, to: #"\text{a $b"#)
    }

    func testNegationsAreOneRelation() {
        assertRewrites(#"a \not= b"#, to: #"a \neq b"#)
        assertRewrites(#"a \not=b"#, to: #"a \neq b"#)
        assertRewrites(#"a \not < b"#, to: "a \\mathrel{\u{226E}} b")
        assertRewrites(#"\not\exists x"#, to: #"\nexists x"#)
        assertRewrites(#"a \not\in b"#, to: #"a \not\in b"#)
        assertRewrites(#"a \not"#, to: #"a \not"#)
    }

    func testBraKetsAreDrawnWithTheirDelimiters() {
        assertRewrites(#"\bra{\psi} H \ket{\phi}"#, to: #"{\langle {\psi}\vert } H {\vert {\phi}\rangle }"#)
        assertRewrites(#"\braket{a|\color{red} b}^2"#, to: #"{\langle {a|\textcolor{red}{ b}}\rangle }^2"#)
    }

    func testSpacesOfALengthAreReadWithoutBraces() {
        assertRewrites(#"a \mkern-3mu b"#, to: #"a \hspace{-3mu} b"#)
        assertRewrites(#"a \kern 1.5 em b"#, to: #"a \hspace{1.5em} b"#)
        assertRewrites(#"a \mspace{3mu} b"#, to: #"a \hspace{3mu} b"#)
        assertRewrites(#"a \kern b"#, to: #"a \kern b"#)
    }

    func testCommandsWithLettersAfterThemAreNotJoined() {
        assertRewrites(#"\leqslant x"#, to: #"\leqslant x"#)
        assertRewrites(#"\boldsymbol x"#, to: #"\bm x"#)
    }

    func testDotsAreLowOrCenteredByWhatComesNext() {
        let low = #"{.\,.\,.}"#
        assertRewrites(#"1, \dots, n"#, to: "1, \(low), n")
        assertRewrites(#"a_1 \dots a_n"#, to: "a_1 \(low) a_n")
        assertRewrites(#"\dots"#, to: low)
        assertRewrites(#"\ldots"#, to: low)
        assertRewrites(#"a + \dots + b"#, to: #"a + \cdots + b"#)
        assertRewrites(#"a = \dots = b"#, to: #"a = \cdots = b"#)
        assertRewrites(#"a \cdot \dots \cdot b"#, to: #"a \cdot \cdots \cdot b"#)
        assertRewrites(#"\dots \leq b"#, to: #"\cdots \leq b"#)
        assertRewrites(#"\dotsc \dotsb \dotsm \dotsi \dotso"#, to: "\(low) \\cdots \\cdots \\cdots \(low)")
    }

    func testFontDeclarationsLastToTheEndOfTheirGroup() {
        assertRewrites(#"{\sf H}_2{\sf O}"#, to: #"{\mathsf{ H}}_2{\mathsf{ O}}"#)
        assertRewrites(#"{\bf x y} z"#, to: #"{\mathbf{ x y}} z"#)
        assertRewrites(#"\rm a b"#, to: #"\mathrm{ a b}"#)
        assertRewrites(#"{\rm a \bf b} c"#, to: #"{\mathrm{ a \mathbf{ b}}} c"#)
        assertRewrites(#"\begin{matrix} \it a & b \end{matrix}"#, to: #"\begin{matrix} \mathit{ a }& b \end{matrix}"#)
    }

    /// `\color` used to close only at a brace, so a colored cell swallowed the cell's end and
    /// the formula could not be typeset, or crashed the parser (SwiftUIMath patch 9).
    func testColorDeclarationsEndWithTheirCell() {
        assertRewrites(#"\begin{matrix} \color{red} a & b \end{matrix}"#, to: #"\begin{matrix} \textcolor{red}{ a }& b \end{matrix}"#)
        assertRewrites(#"\begin{matrix} \color{red} a \\ b \end{matrix}"#, to: #"\begin{matrix} \textcolor{red}{ a }\\ b \end{matrix}"#)
        assertRewrites(#"\begin{matrix} a \color{red} \end{matrix} b"#, to: #"\begin{matrix} a \textcolor{red}{ }\end{matrix} b"#)
        assertRewrites(#"\left( \color{red} x \right) y"#, to: #"\left( \textcolor{red}{ x }\right) y"#)
    }

    func testColorDeclarationsOutsideAnEnvironmentHoldAllOfIt() {
        assertRewrites(#"\color{red} \begin{matrix} a & b \\ c \end{matrix} d"#, to: #"\textcolor{red}{ \begin{matrix} a & b \\ c \end{matrix} d}"#)
        assertRewrites(#"\color{red} \left( a \right) b"#, to: #"\textcolor{red}{ \left( a \right) b}"#)
        assertRewrites(#"{\color{red} a} b"#, to: #"{\textcolor{red}{ a}} b"#)
        assertRewrites(#"\color{red} a \color{blue} b"#, to: #"\textcolor{red}{ a \textcolor{blue}{ b}}"#)
    }

    func testRowBreaksAndAmpersandsInBracesDoNotEndACell() {
        assertRewrites(#"\begin{matrix} \color{red} \substack{a \\ b} & c \end{matrix}"#, to: #"\begin{matrix} \textcolor{red}{ \substack{a \\ b} }& c \end{matrix}"#)
        assertRewrites(#"\begin{array}{l|c} \color{red} a & b \end{array}"#, to: #"\begin{array}{l|c} \textcolor{red}{ a }& b \end{array}"#)
    }

    func testEscapedSymbolsAreNotGroupsOrCellEnds() {
        assertRewrites(#"\begin{matrix} \color{red} a \& b \{ c \end{matrix}"#, to: #"\begin{matrix} \textcolor{red}{ a \& b \{ c }\end{matrix}"#)
    }

    func testMalformedGroupsAreLeftForTheTypesetterToReject() {
        assertRewrites(#"{\color{red} a"#, to: #"{\textcolor{red}{ a"#)
        assertRewrites(#"\left( \color{red} a"#, to: #"\left( \textcolor{red}{ a"#)
        assertRewrites(#"a \right) b"#, to: #"a \right) b"#)
        assertRewrites(#"a \end{matrix} b"#, to: #"a \end{matrix} b"#)
        assertRewrites(#"\begin{matrix"#, to: #"\begin{matrix"#)
    }

    // MARK: Macros of a formula (HUNT-891)

    func testMacrosAFormulaDefinesAreReplacedByWhatTheyStandFor() {
        assertRewrites(#"\newcommand{\R}{\mathbb{R}}\R^n \to \R"#, to: #"\mathbb{R}^n \to \mathbb{R}"#)
        assertRewrites(#"\newcommand\norm[1]{\lVert #1 \rVert}\norm{x+y}"#, to: #"\Vert x+y \Vert"#)
        assertRewrites(#"\newcommand{\power}[2][2]{#2^{#1}}\power{x} \power[3]y"#, to: #"x^{2} y^{3}"#)
        assertRewrites(#"\def\v#1{\mathbf{#1}}\v a \cdot \v{b}"#, to: #"\mathbf{a} \cdot \mathbf{b}"#)
        assertRewrites(#"\def\pair#1#2{(#1,#2)}\pair\alpha{b}"#, to: #"(\alpha,b)"#)
        // A macro may call another, and hold the beginning of an environment.
        assertRewrites(#"\def\a{\b}\def\b{x}\a"#, to: "x")
        assertRewrites(#"\def\be{\begin{equation}}\def\ee{\end{equation}}\be x \ee"#, to: " x ")
        assertRewrites(#"\DeclareMathOperator*{\best}{arg\,max}\best_x"#, to: #"\operatorname*{arg\,max}_x"#)
    }

    func testARedefinedCommandKeepsItsFirstMeaningUnderTheNameLetGaveIt() {
        assertRewrites(#"\let\oldvec=\vec\renewcommand{\vec}[1]{\oldvec{\mathbf{#1}}}\vec{x}"#, to: #"\vec{\mathbf{x}}"#)
        assertRewrites(#"\let\epsilon\varepsilon\epsilon x"#, to: #"\varepsilon x"#)
    }

    /// What a macro stands for is one argument, and does not join the letters around it.
    func testAMacroAsAnArgumentIsOneGroup() {
        assertRewrites(#"\def\ab{ab}x^\ab+\frac\ab{c}+\frac1\ab+\sqrt[3]\ab"#, to: #"x^{ab}+\frac{ab}{c}+\frac1{ab}+\sqrt[3]{ab}"#)
        assertRewrites(#"\def\ab{ab}\frac{\ab}{c}\ab"#, to: #"\frac{ab}{c}ab"#)
        assertRewrites(#"\def\s#1{#1\alpha}\s{x}y"#, to: #"x\alpha y"#)
    }

    func testMacrosThatCannotBeReadLeaveTheFormulaAsWritten() {
        for latex in [#"\def\x{\x}\x"#, #"\def\x{\x\x}\x"#, #"\def\pair(#1,#2){#1}\pair(a,b)"#, #"\newcommand{\f}[1]{#1} \f"#, #"\newcommand{\f}{x"#,
                      #"\newcommand"#, #"\newcommand{\R}{\mathbb{R}}"#] {
            assertRewrites(latex, to: latex)
        }
        XCTAssertFalse(LaTeXMacroExpansion.definesMacros(in: #"\left( \delta \right) \newline"#))
    }

    /// The backslash of `\#` was read apart from its sign, and a parameter the macro lacks was drawn as its digit (HUNT-907).
    func testTheNumberSignsOfAMacroAreReadAsTeXReadsThem() {
        assertRewrites(##"\def\a#1{\#1 = #1}\a{z}"##, to: ##"\#1 = z"##)
        assertRewrites(##"\def\a#1{x\\#1}\a{z}"##, to: #"x\\z"#)
        assertRewrites(#"\def\a{\def\b##1{[##1]}}\a\b{x}"#, to: "[x]")
        for latex in [#"\newcommand{\f}[1]{#1+#2}\f{x}"#, #"\newcommand{\f}{#1}\f{x}"#] { assertRewrites(latex, to: latex) }
    }

    /// A long argument put in many times was written out whole before its length was seen, which took minutes (HUNT-907).
    func testMacrosThatGrowStopAtTheLongestFormula() {
        let manyTimes = #"\def\a#1{"# + String(repeating: "#1", count: 4_000) + #"}\a{"# + String(repeating: "x", count: 10_000) + "}"
        assertRewrites(manyTimes, to: manyTimes)
        let names = "abcdefghijklmnopqrst"
        let doubling = zip(names, names.dropFirst()).map { name, next in #"\def\z\#(name){\z\#(next)\z\#(next)}"# }.joined() + #"\def\zt{x}\za"#
        assertRewrites(doubling, to: doubling)
    }

    func testANumberedRowHoldsTheMacrosDefinedBeforeIt() throws {
        let equation = try XCTUnwrap(LaTeXCompatibility.numberedEquation(#"\begin{align}\def\v{x} a &= \v \tag{1} \\ b &= \v \tag{2}\end{align}"#))
        XCTAssertEqual(equation.tags.map(\.content), ["1", "2"])
        XCTAssertFalse(equation.latex.contains(#"\v"#), equation.latex)
    }

    // MARK: Chemistry

    func testSimpleChemicalFormulasAreWrittenInLaTeX() {
        let base = #"{\vphantom{A}}"#
        assertRewrites(#"\ce{H2O}"#, to: "{\\mathrm{H}\(base)_{2}\\mathrm{O}}")
        for sulfate in ["SO4^2-", "SO4^{2-}", "SO_4^2-", "SO_{4}^{2-}"] {
            assertRewrites("\\ce{\(sulfate)}", to: "{\\mathrm{SO}\(base)_{4}\(base)^{2-}}")
        }
        assertRewrites(#"\ce{A + B -> C}"#, to: #"{\mathrm{A} + \mathrm{B} \longrightarrow \mathrm{C}}"#)
        assertRewrites(#"\ce{2Na+ + 1/2O2}"#, to: "{2\\,\\mathrm{Na}\(base)^{+} + \\tfrac{1}{2}\\,\\mathrm{O}\(base)_{2}}")
        assertRewrites(#"\ce{(NH4)2}"#, to: "{(\\mathrm{NH}\(base)_{4})\(base)_{2}}")
        assertRewrites(#"\ce{A ->[heat][\Delta] B}"#, to: #"{\mathrm{A} \xrightarrow[\Delta]{{\mathrm{heat}}} \mathrm{B}}"#)
        assertRewrites(#"\ce{OH-(aq)}"#, to: "{\\mathrm{OH}\(base)^{-}\\hspace{2mu}(\\mathrm{aq})}")
        assertRewrites(#"\ce{H-C#N}"#, to: #"{\mathrm{H}\mathord{-}\mathrm{C}\mathord{\equiv}\mathrm{N}}"#)
        assertRewrites(#"\ce{^{227}_{90}Th}"#, to: "{\(base)^{227}_{\\hphantom{0}90}\\hspace{-1.5mu}\\mathrm{Th}}")
        assertRewrites(#"\ce{CuSO4*5H2O}"#, to: "{\\mathrm{CuSO}\(base)_{4}\\,\\mathord{\\cdot}\\,5\\,\\mathrm{H}\(base)_{2}\\mathrm{O}}")
    }

    func testChemistryThatIsNotCertainStaysAsItIsWritten() {
        for formula in ["n H2O", "2nH2O", "Fe^{II}", "x-ray", "A <=>> B", "A <--> B", "A ->T[heat] B", "NO^*", "SO^{2-}4", "SO4^2-Na", "(NH4", "NH4)",
                        #"\mu-Cl"#, "NH4+,", "1s^2", "A...B", "$x$", "", "H_{n}", "A =B", "10^3 A"] {
            assertRewrites("\\ce{\(formula)}", to: "\\ce{\(formula)}")
        }
    }

    // MARK: Colors, links and `\smash`

    func testColorsOfAModelAreHexColors() {
        assertRewrites(#"\color[rgb]{1,0.5,0} x"#, to: #"\textcolor{#ff7f00}{ x}"#)
        assertRewrites(#"\textcolor[RGB]{0, 128, 55}{x} y"#, to: #"\textcolor{#008037}{x} y"#)
        assertRewrites(#"\textcolor[gray]{0.5}{x}"#, to: #"\textcolor{#7f7f7f}{x}"#)
        for latex in [#"\textcolor[rgb]{2,0,0}{x}"#, #"\textcolor[rgb]{1,0}{x}"#, #"\textcolor[HTML]{ff0000}{x}"#] { assertRewrites(latex, to: latex) }
    }

    func testALinkIsItsTextAndSmashHasNoText() {
        assertRewrites(#"\href{https://example.org/a_b?c={d}#e}{x^2}+1"#, to: "{x^2}+1")
        assertRewrites(#"\smash[b]{x_1}+\smash{y}+\smash[c]{z}"#, to: #"{x_1}+{y}+[c]{z}"#)
    }

    func testStarredOperatorNamesAreLeftForTheTypesetter() {
        assertRewrites(#"\operatorname*{max}_x"#, to: #"\operatorname*{max}_x"#)
        assertRewrites(#"\operatorname{tr}"#, to: #"\mathrm{tr}"#)
    }
}
