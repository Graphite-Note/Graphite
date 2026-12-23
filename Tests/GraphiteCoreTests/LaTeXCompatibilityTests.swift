/**
 * File: LaTeXCompatibilityTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What Graphite rewrites in a formula before the typesetter reads it: commands
 *              it knows under another name, and declarations that last to the end of a group.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class LaTeXCompatibilityTests: XCTestCase {
    private func assertRewrites(_ latex: String, to expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(LaTeXCompatibility.normalized(latex), expected, file: file, line: line)
    }

    func testCommandsKnownUnderAnotherNameAreRenamed() {
        assertRewrites(#"\boldsymbol{x} + \pmb{y}"#, to: #"\boldsymbol{x} + \pmb{y}"#)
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
        assertRewrites(#"\mbox{$\boldsymbol{x}$ is {big}}"#, to: #"{{\boldsymbol{x}}\text{ is {big}}}"#)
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
        assertRewrites(#"\boldsymbol x"#, to: #"\boldsymbol x"#)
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
        // Only the first letter was linked or colored.
        assertRewrites(#"\def\ab{ab}\href{https://a.example}\ab"#, to: #"\href{https://a.example}{ab}"#)
        assertRewrites(#"\def\ab{ab}\textcolor{red}\ab+\colorbox{red}\ab"#, to: #"\textcolor{red}{ab}+\colorbox{red}{ab}"#)
    }

    /// `\alpha\x` became `\alphab`, a command that does not exist, and the formula stayed its source.
    func testAMacroDoesNotJoinTheCommandBeforeIt() {
        assertRewrites(#"\def\x{b}\alpha\x"#, to: #"\alpha b"#)
        assertRewrites(#"\newcommand{\d}{d}\int\d x"#, to: #"\int d x"#)
        assertRewrites(#"\def\x{2}\alpha\x"#, to: #"\alpha2"#)
    }

    func testMacrosThatCannotBeReadLeaveTheFormulaAsWritten() {
        for latex in [#"\def\x{\x}\x"#, #"\def\x{\x\x}\x"#, #"\def\pair(#1,#2){#1}\pair(a;b)"#, #"\newcommand{\f}[1]{#1} \f"#, #"\newcommand{\f}{x"#,
                      #"\newcommand"#, #"\newcommand{\R}{\mathbb{R}}"#] {
            assertRewrites(latex, to: latex)
        }
        XCTAssertFalse(LaTeXMacroExpansion.definesMacros(in: #"\left( \delta \right) \newline"#))
    }

    /// Such a definition left the whole formula as its source.
    func testTheSignsAroundTheParametersOfADefAreReadWithACall() {
        assertRewrites(#"\def\pair(#1,#2){\langle #1|#2\rangle}\pair(f(x),{b,c})"#, to: #"\langle f(x)|b,c\rangle"#)
        assertRewrites(#"\def\norm|#1|{\lVert #1\rVert}\norm|x|y"#, to: #"\Vert x\Vert y"#)
        assertRewrites(#"\def\upto#1\end{#1!}\upto x+\alpha\end"#, to: #"x+\alpha!"#)
        assertRewrites(#"\def\half #1 {#1/2}\half x"#, to: "x/2")
        for latex in [#"\def\pair(#1,#2){#1}\pair(a,b"#, #"\def\upto#1\end{#1}\upto x\endless"#, #"\def\swap#2#1{#1}\swap ab"#,
                      #"\def\x(#1){\x(#1)}\x(a)"#, #"\def\x(#1){\x(#1#1)}\x(a)"#] { assertRewrites(latex, to: latex) }
    }

    func testAnEnvironmentAFormulaDefinesIsWhatItStandsFor() {
        assertRewrites(#"\newenvironment{pmat}{\left(\begin{matrix}}{\end{matrix}\right)}\begin{pmat}a&b\end{pmat}^2"#,
                       to: #"{\left(\begin{matrix}a&b\end{matrix}\right)}^2"#)
        assertRewrites(#"\newenvironment{rows}[1][l]{\begin{array}{#1}}{\end{array}}\begin{rows}[cc]a&b\end{rows}\begin{rows}c\end{rows}"#,
                       to: #"\begin{array}{cc}a&b\end{array}\begin{array}{l}c\end{array}"#)
        // A declaration ends with its environment, and the whole is one exponent.
        assertRewrites(#"\newenvironment{red}{\color{red}}{}\begin{red}x\end{red}+y"#, to: #"{\textcolor{red}{x}}+y"#)
        assertRewrites(#"\renewenvironment{inner}{(}{)}x^\begin{inner}a\end{inner}"#, to: "x^{(a)}")
        // An environment may be made of another one the formula defines.
        assertRewrites(#"\newenvironment{y}{\begin{pmatrix}}{\end{pmatrix}}\newenvironment{x}{\begin{y}}{\end{y}}\begin{x}1&2\\3&4\end{x}"#,
                       to: #"\begin{pmatrix}1&2\\3&4\end{pmatrix}"#)
        for latex in [#"\newenvironment{x}{(}{)}\begin{x}a"#, #"\newenvironment{x}{(}{)}a\end{x}"#, #"\newenvironment{x}{\begin{x}}{\end{x}}\begin{x}a\end{x}"#,
                      #"\newenvironment{x}{(}{)}\newenvironment{y}{[}{]}\begin{x}\begin{y}a\end{x}\end{y}"#] { assertRewrites(latex, to: latex) }
    }

    func testAnEnvironmentOfNumberedRowsKeepsItsNumbers() throws {
        let latex = #"\newenvironment{steps}{\begin{align}}{\end{align}}\begin{steps}a &= b \tag{1} \\ c &= d \tag{2}\end{steps}"#
        XCTAssertEqual(try XCTUnwrap(LaTeXCompatibility.numberedEquation(latex)).tags.map(\.rowIndex), [0, 1])
    }

    func testProvideCommandDefinesOnlyWhatIsNotDefined() {
        assertRewrites(#"\providecommand{\R}{\mathbb{R}}\R"#, to: #"\mathbb{R}"#)
        assertRewrites(#"\newcommand{\R}{R}\providecommand{\R}{\mathbb{R}}\R"#, to: "R")
        assertRewrites(#"\providecommand{\vec}[1]{\mathbf{#1}}\vec{x}"#, to: #"\vec{x}"#)
    }

    func testAColorAFormulaDefinesIsPutInWhereItIsNamed() {
        assertRewrites(#"\definecolor{mine}{rgb}{1,0.5,0}{\color{mine} x}+\textcolor{ mine }{y}+\colorbox{mine}{z}+\textcolor{red}{w}"#,
                       to: #"{\textcolor{#ff7f00}{ x}}+\textcolor{#ff7f00}{y}+\colorbox{#ff7f00}{z}+\textcolor{red}{w}"#)
        assertRewrites(#"\definecolor{mine}{gray}{0.5}\newcommand{\dim}[1]{\textcolor{mine}{#1}}\dim{x}"#, to: #"\textcolor{#7f7f7f}{x}"#)
        // MathJax knows no such model.
        assertRewrites(#"\definecolor{mine}{HTML}{FF0000}\textcolor{mine}{y}"#, to: #"\definecolor{mine}{HTML}{FF0000}\textcolor{mine}{y}"#)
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

    /// What a count and a charge stand beside (`LaTeXChemistry.scriptBase`).
    private let base = #"{\vphantom{A}}"#

    func testSimpleChemicalFormulasAreWrittenInLaTeX() {
        assertRewrites(#"\ce{H2O}"#, to: "{\\mathrm{H}\(base)_{2}\\mathrm{O}}")
        for sulfate in ["SO4^2-", "SO4^{2-}", "SO_4^2-", "SO_{4}^{2-}"] {
            assertRewrites("\\ce{\(sulfate)}", to: "{\\mathrm{SO}\(base)_{4}\(base)^{2-}}")
        }
        assertRewrites(#"\ce{A + B -> C}"#, to: #"{\mathrm{A} + \mathrm{B} \longrightarrow \mathrm{C}}"#)
        assertRewrites(#"\ce{2Na+ + 1/2O2}"#, to: "{2\\,\\mathrm{Na}\(base)^{+} + \\tfrac{1}{2}\\,\\mathrm{O}\(base)_{2}}")
        assertRewrites(#"\ce{(NH4)2}"#, to: "{(\\mathrm{NH}\(base)_{4})\(base)_{2}}")
        assertRewrites(#"\ce{A ->[heat][\Delta] B}"#, to: #"{\mathrm{A} \xrightarrow[{\mathrm{\Delta}}]{{\mathrm{heat}}} \mathrm{B}}"#)
        assertRewrites(#"\ce{OH-(aq)}"#, to: "{\\mathrm{OH}\(base)^{-}\\hspace{2mu}(\\mathrm{aq})}")
        assertRewrites(#"\ce{H2O_{(l)}}"#, to: "{\\mathrm{H}\(base)_{2}\\mathrm{O}\(base)_{\\hspace{1mu}(\\mathrm{l})}}")
        assertRewrites(#"\ce{H-C#N}"#, to: #"{\mathrm{H}\mathord{-}\mathrm{C}\mathord{\equiv}\mathrm{N}}"#)
        assertRewrites(#"\ce{^{227}_{90}Th}"#, to: "{\(base)^{227}_{\\hphantom{0}90}\\hspace{-1.5mu}\\mathrm{Th}}")
        assertRewrites(#"\ce{CuSO4*5H2O}"#, to: "{\\mathrm{CuSO}\(base)_{4}\\,\\mathord{\\cdot}\\,5\\,\\mathrm{H}\(base)_{2}\\mathrm{O}}")
    }

    func testSmallLettersOfChemistryAreVariablesAmountsOrNames() {
        assertRewrites(#"\ce{n H2O}"#, to: "{n\\,\\mathrm{H}\(base)_{2}\\mathrm{O}}")
        assertRewrites(#"\ce{2nH2O}"#, to: "{2n\\,\\mathrm{H}\(base)_{2}\\mathrm{O}}")
        assertRewrites(#"\ce{n/2 H2O}"#, to: "{\\tfrac{n}{2}\\,\\mathrm{H}\(base)_{2}\\mathrm{O}}")
        assertRewrites(#"\ce{C_nH_{2n+2}}"#, to: "{\\mathrm{C}\(base)_{n}\\mathrm{H}\(base)_{2n+2}}")
        assertRewrites(#"\ce{M^{n+}}"#, to: "{\\mathrm{M}\(base)^{n+}}")
        // More than one letter is a word, and the hyphen of a name is no bond.
        assertRewrites(#"\ce{K_{eq}}"#, to: "{\\mathrm{K}\(base)_{\\mathrm{eq}}}")
        assertRewrites(#"\ce{n-Butane}"#, to: #"{n\text{-}\mathrm{Butane}}"#)
        assertRewrites(#"\ce{D-glucose}"#, to: #"{\mathrm{D}\mathord{-}\mathrm{glucose}}"#)
        assertRewrites(#"\ce{2e-}"#, to: "{2\\,\\mathrm{e}\(base)^{-}}")
        assertRewrites(#"\ce{1s^2}"#, to: "{1\\mathrm{s}\(base)^{2}}")
    }

    func testAnOxidationNumberIsUprightWithItsCountBesideIt() {
        assertRewrites(#"\ce{Fe^{II}Fe^{III}2O4}"#,
                       to: "{\\mathrm{Fe}\(base)^{\\mathrm{II}}\\mathrm{Fe}\(base)^{\\mathrm{III}}\(base)_{2}\\mathrm{O}\(base)_{4}}")
        assertRewrites(#"\ce{Mn^{+VII}}"#, to: "{\\mathrm{Mn}\(base)^{+\\mathrm{VII}}}")
        assertRewrites(#"\ce{Fe^{\pm 0}}"#, to: "{\\mathrm{Fe}\(base)^{\\pm 0}}")
    }

    func testGreekLettersAndCommasOfChemistry() {
        assertRewrites(#"\ce{\mu-Cl}"#, to: #"{\mathrm{\mu}\text{-}\mathrm{Cl}}"#)
        assertRewrites(#"\ce{\eta^5-C5H5}"#, to: "{\\mathrm{\\eta}\(base)^{5}\\text{-}\\mathrm{C}\(base)_{5}\\mathrm{H}\(base)_{5}}")
        assertRewrites(#"\ce{\Delta H}"#, to: #"{\mathrm{\Delta H}}"#)
        // More room after a comma with a space after it, less inside brackets and without the space.
        assertRewrites(#"\ce{NH4+, Cl-}"#, to: "{\\mathrm{NH}\(base)_{4}\(base)^{+}\\mathord{,}\\hspace{6mu}\\mathrm{Cl}\(base)^{-}}")
        assertRewrites(#"\ce{A,B}"#, to: #"{\mathrm{A}\mathord{,}\hspace{3mu}\mathrm{B}}"#)
        assertRewrites(#"\ce{(A, B)}"#, to: #"{(\mathrm{A}\mathord{,}\hspace{3mu}\mathrm{B})}"#)
        assertRewrites(#"\ce{1,2-Dichloroethane}"#, to: #"{1,2\text{-}\mathrm{Dichloroethane}}"#)
        assertRewrites(#"\ce{0,5 O2}"#, to: "{0\\mathord{,}5\\,\\mathrm{O}\(base)_{2}}")
    }

    func testChemistryThatIsNotCertainStaysAsItIsWritten() {
        for formula in ["Fe^II", "A <=>> B", "A <--> B", "A ->T[heat] B", "NO^*", "SO^{2-}4", "SO4^2-Na", "(NH4", "NH4)", "(NH4+, Cl-)", "A...B", "$x$", "",
                        #"\frac{1}{2}O2"#, "X^{x}", "(n+1) H2O", "pH7", "A =B", "10^3 A"] {
            assertRewrites("\\ce{\(formula)}", to: "\\ce{\(formula)}")
        }
    }

    // MARK: Numbers with units

    func testANumberWithUnitsIsWrittenAsMhchemSetsIt() {
        assertRewrites(#"\pu{123 kJ mol-1}"#, to: #"{123\ \mathrm{kJ}\hspace{3mu}\mathrm{mol}^{-1}}"#)
        assertRewrites(#"\pu{9,81 m/s^2}"#, to: #"{9\mathord{,}81\ \mathrm{m}/\mathrm{s}^{2}}"#)
        assertRewrites(#"\pu{1.2e3 kJ//mol}"#, to: #"{1.2\cdot 10^{3}\ \tfrac{\mathrm{kJ}}{\mathrm{mol}}}"#)
        assertRewrites(#"\pu{1.2 x 10^-3 m}"#, to: #"{1.2\times 10^{-3}\ \mathrm{m}}"#)
        assertRewrites(#"\pu{12345.67891 m}"#, to: #"{12\hspace{2mu}345.678\hspace{2mu}91\ \mathrm{m}}"#)
        assertRewrites(#"\pu{5 +- 2 °C}"#, to: #"{5\pm 2\ {}^{\circ}\mathrm{C}}"#)
        assertRewrites(#"\pu{25 J/(mol K)}"#, to: #"{25\ \mathrm{J}\,/\,(\mathrm{mol}\hspace{3mu}\mathrm{K})}"#)
        assertRewrites(#"\pu{3 N*\mu m}"#, to: #"{3\ \mathrm{N}\hspace{1mu}\mathord{\cdot}\hspace{1mu}\mathrm{\mu m}}"#)
        assertRewrites(#"\pu{cm-1}"#, to: #"{\mathrm{cm}^{-1}}"#)
        for quantity in ["", "5 $m$", "5 m = 3", "5 m//s//s", "5 (m", "5 m)", "+ m", "5 +- m", #"5 \frac{m}{s}"#, "5 m^", "5 m^{2"] {
            assertRewrites("\\pu{\(quantity)}", to: "\\pu{\(quantity)}")
        }
    }

    /// The typesetter puts the room of a list after a comma in braces too, so `0{,}5` read as two numbers.
    func testTheCommaOfANumberHasNoRoomAfterIt() {
        assertRewrites("0{,}5 + x_{1{,}000{,}000}", to: #"0\mathord{,}5 + x_{1\mathord{,}000\mathord{,}000}"#)
        assertRewrites(#"\frac{,}{2} a{,}5"#, to: #"\frac{,}{2} a{,}5"#)
    }

    // MARK: Colors, links and `\smash`

    func testColorsOfAModelAreHexColors() {
        assertRewrites(#"\color[rgb]{1,0.5,0} x"#, to: #"\textcolor{#ff7f00}{ x}"#)
        assertRewrites(#"\textcolor[RGB]{0, 128, 55}{x} y"#, to: #"\textcolor{#008037}{x} y"#)
        assertRewrites(#"\textcolor[gray]{0.5}{x}"#, to: #"\textcolor{#7f7f7f}{x}"#)
        for latex in [#"\textcolor[rgb]{2,0,0}{x}"#, #"\textcolor[rgb]{1,0}{x}"#, #"\textcolor[HTML]{ff0000}{x}"#] { assertRewrites(latex, to: latex) }
    }

    func testALinkKeepsItsAddressAndSmashHasNoText() {
        assertRewrites(#"\href{https://example.org/a_b?c={d}#e}{x^2}+1"#, to: #"\href{https://example.org/a_b?c={d}#e}{x^2}+1"#)
        // The address is no formula: what looks like a command in it stays, and the backslash before a sign is only for TeX.
        assertRewrites(#"\href{https://example.org/\%20\&\le}{\le}"#, to: #"\href{https://example.org/%20&\le}{\le}"#)
        assertRewrites(#"\href{https://example.org}"#, to: #"\href{https://example.org}"#)
        // An address that opens nothing leaves plain text, as it did before, and none in the color of links.
        assertRewrites(#"\href{javascript:alert(1)}{x_{1}}+\href{ obsidian://open}{y}"#, to: "{x_{1}}+{y}")
        assertRewrites(#"\href{HTTPS://example.org}{x}"#, to: #"\href{HTTPS://example.org}{x}"#)
        assertRewrites(#"\smash[b]{x_1}+\smash{y}+\smash[c]{z}"#, to: #"{x_1}+{y}+[c]{z}"#)
    }

    func testOperatorNamesAreLeftForTheTypesetter() {
        assertRewrites(#"\operatorname*{max}_x"#, to: #"\operatorname*{max}_x"#)
        assertRewrites(#"\operatorname{tr}"#, to: #"\operatorname{tr}"#)
    }
}
