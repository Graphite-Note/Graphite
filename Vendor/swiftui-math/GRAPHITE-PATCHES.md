# Graphite changes to SwiftUIMath 0.1.0

Upstream: https://github.com/gonzalezreal/swiftui-math at tag 0.1.0 (commit 0b5c2cfaaec8d6193db206f675048eeb5ce95f71). License: MIT (see LICENSE); the math font in `Sources/SwiftUIMath/mathFonts.bundle` carries its own license (`GUST-FONT-LICENSE.txt`, and `LICENSE` for its table). Upstream tests, snapshots and the demo images are not vendored, so the manifest has no test target and no SnapshotTesting dependency. Graphite reaches this package only through its vendored Textual (`Vendor/textual/Package.swift`).

## 1. A formula is not broken into lines by its rounded frame

`Sources/SwiftUIMath/Internal/Display/DisplayProvider.swift`: `display(for:font:style:proposedWidth:)` typesets a formula on one line when it is wider than the proposed width by at most `lineBreakTolerance` (one point), and breaks it into lines only when it is wider than that.

`Math` measures its formula for the width it is offered, then draws it in a `Canvas` that typesets the formula again at the canvas's own width. That frame is rounded to whole pixels, so it can come out a fraction of a point narrower than the formula it was measured for. Upstream then broke the formula to fit: `g_m` became `g` over `m` (at 22 points, half a point too narrow is enough; `r_o`, `V_A` and `V_{ov}` break at a quarter of a point), and only one of the two lines showed where the formula belonged. In Graphite's reading view, inline formulas such as `$g_m$`, `$r_o$` and `$V_A$` showed only their subscripts, in some paragraphs and not others, since the rounding depends on where the formula lands. Rounding moves each edge of a frame by at most half a pixel, so a frame is at most one pixel (one point at 1x) narrower than asked, which the tolerance covers at every scale. Textual allows display math the same overhang (`MathAttachment.naturalWidthTolerance`).

Regression test: `AppProjectTextualPatchTests.testFormulaInAFrameNarrowerByAFractionOfAPointStaysOnOneLine` draws each formula in a frame 0.4 points narrower than it and checks that it stays on one line, and that a formula genuinely wider than its width still breaks.

## 2. A fraction late in a line breaks onto the next line

`Sources/SwiftUIMath/Internal/Display/Typesetter.swift`: `shouldBreakBeforeDisplay` measures the line from its start, `currentPosition.x` plus the text since the last display, as the interatom check already does, and treats a line that holds only earlier displays as not empty. Upstream measured only the text since the last fraction, radical or other display, so a fraction after earlier ones was never moved to a new line and was drawn past the width. In a callout, `\text{new time} = \frac{1-f}{s} + f, \qquad \text{memory share} = \frac{f}{…}, \qquad \text{overall speedup} = \frac{1}{\frac{1-f}{s} + f}` at 95 % of its width was not broken at all, and the last fraction was cut off at the callout's edge.

Regression test: `AppProjectTextualPatchTests.testFractionAfterEarlierFractionsBreaksOntoANewLine` measures that formula at 95, 80 and 60 % of its width and checks that it is broken into lines no wider than the width.

## 3. `\underbrace` and `\overbrace`

`Sources/SwiftUIMath/Internal/Syntax/Atoms/HorizontalBrace.swift` and `Internal/Display/DisplayHorizontalBrace.swift` (new), `Internal/Syntax/AtomList.swift`, `Internal/Syntax/Parser.swift`, `Internal/Display/Typesetter.swift`, `Internal/Display/CGContext+DisplayNode.swift`: `\underbrace{…}_{label}` and `\overbrace{…}^{label}` are typeset. Upstream did not know either command, so a formula using one could not be parsed and Graphite showed its LaTeX source (Textual patch 5).

The brace is drawn as a stroked path as wide as what it spans: the math fonts' brace glyphs come in a few fixed widths (Latin Modern's widest is 4 em) and the font tables carry no horizontal assembly to build a longer one. Its proportions follow Latin Modern's glyph, about 0.32 em tall and 0.06 em thick, and it stands 0.2 em from what it spans. The label is set in script style below an underbrace or above an overbrace, centred, with the gaps of an operator's limits (`DisplayLargeOperator`); the other script, if any, is an ordinary script at the right. A brace is an ordinary atom for spacing and line breaking.

## 4. A hyphen in `\text` is a hyphen

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift`: inside `\text{…}`, `-` is an ordinary hyphen. Upstream turned it into a minus sign with a binary operator's spaces, so `\text{wear-out}` read "wear − out". A `-` outside `\text` is still a minus.

Regression tests: `AppProjectTextualPatchTests.testUnderbraceAndOverbraceAreTypesetWithTheirLabels` and `testHyphenInsideTextIsAHyphen`.

## 5. A formula is drawn as shapes, not into a `Canvas`

`Sources/SwiftUIMath/Math.swift`, `Internal/Display/DisplayNode+Outlines.swift`: `Math` shows a formula as SwiftUI `Path` shapes, one per color, filled with the foreground style (or, in multicolor mode, the formula's own colors and the base color). `MathOutlines` walks the display tree as `CGContext.draw(_:foregroundColor:)` does, turning each glyph into its outline (`CTFontCreatePathForGlyph`, and Core Text's glyph runs for text) and each rule, radical bar and brace into the area its stroke covers. SwiftUI draws a `Canvas` through RenderBox, which starts a Metal device that held about 200 MB of graphics memory while a note with formulas scrolled. The outlines are vector, so a formula stays sharp in a PDF. On the Mac the outlines are also stroked by 1.4 % of the font size (`Math.glyphThickening`), because Core Text thickens glyphs as it draws them there (font smoothing) and a filled outline looked thinner: a purple formula on black at 1× had 25 and 35 fully colored pixels in its halves against 58 and 55 when Core Text drew it, and 42 to 78 with a stroke of 1.2 to 1.6 %. `CGContext+DisplayNode.swift` and `GraphicsContext+DisplayNode.swift` are no longer called; the outlines follow the first, and a change to how a node is drawn goes in both.

## 6. The TeX class of a symbol, for Textual

`Sources/SwiftUIMath/Math+SymbolClass.swift` (new): `Math.symbolClass(ofCommand:)` and `symbolClass(ofCharacter:)` (`@_spi(Textual)`) give the TeX class of a symbol (ordinary, large operator, binary operator, relation, open, close, punctuation) from the typesetter's own tables, its aliases included. Textual uses it to find where a line may break inside inline math (its patch 21) without a second list of operators. Test: `AppProjectTextualPatchTests.testInlineMathBreaksAfterOperatorsAndRelationsAtItsOuterLevelOnly`. Both are `nonisolated` (2026-11-04), though `Math` is a view and so the main actor's: they read only the typesetter's tables, which are constants or behind a lock, and Textual's line breaks (its patch 21, `InlineMathLineBreaks`) ask from any thread; as the main actor's they made Xcode warn of a main-actor call from a nonisolated context. No `assumeIsolated` or unchecked conformance is involved.

## 7. A space at the end of a formula counts in its width

`Sources/SwiftUIMath/Internal/Display/Typesetter.swift` (`createLineForMathList`): a list's width reaches the end of its last line, explicit spaces included, as a TeX box does. Upstream measured only its drawn parts, so `a +\>` was as wide as `a +`. Textual's pieces of inline math (its patch 21) end with their operator's space, and side by side were narrower than the formula drawn whole, the operators touching the next piece. Test: `AppProjectTextualPatchTests.testFormulaInPiecesCopiesOnceAndKeepsItsWidth`.

## 8. KaTeX's other arrows

`Sources/SwiftUIMath/Internal/Syntax/AtomFactory.swift`: the arrows KaTeX lists beyond the plain ones are relations, each drawn with its Unicode arrow, for every arrow Latin Modern Math has a glyph for: the squiggly arrows (`\rightsquigarrow`, `\leadsto`, `\leftrightsquigarrow`), hooks, tails, loops, curves and circles, harpoons and their pairs (`\rightleftharpoons`), doubled and tripled arrows, the struck-through arrows (`\nrightarrow`, `\nRightarrow`, …), `\Lsh`, `\Rsh`, `\multimap`, `\longmapsto`, and the aliases `\impliedby` and `\restriction`. Upstream knew only the plain arrows, so a formula with any of these could not be parsed and Graphite showed its LaTeX source: a figure caption's `$R_G \rightsquigarrow R_G/4$` read as source in the reading view. The dashed arrows (`\dashrightarrow`, `\dashleftarrow`) are left out: Latin Modern has no glyph for them.

Regression test: `AppProjectTextualPatchTests.testKaTeXArrowsAreTypesetAsOneRelation` typesets each arrow between two letters and checks it is about as wide as `\rightarrow`, and that the caption's formula becomes one attachment.

## 9. Row breaks inside braces do not crash a table

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift` (`buildTable`): the table gets a row for each row break a cell's list brings, not one. A `\\` inside braces in a cell, as in `\textcolor{red}{a &= 1 \\ …}`, counts a row and ends only the braces' list, so a cell whose braces hold two row breaks brought both at once; upstream added one row and then wrote past the end of its rows (index out of range), which ended Graphite, Release builds too. A note in the owner's vault wrote each row of an `aligned` formula inside its own `\textcolor` groups. Such a formula is still not one the parser can read, so Graphite shows its source, as for any formula the typesetter cannot read.

Regression test: `AppProjectTextualPatchTests.testRowBreaksInsideColorGroupsOfAnAlignedFormulaDoNotCrash` crashed the test process before the patch; it checks that formula and one with a break inside a single cell's braces are reported as not typeset, and that plain `aligned` rows and braces holding rows are drawn as before.

## 10. Characters typed in a formula

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift`, `AtomFactory.swift` (`atom(forTypedCharacter:)`): a character that is not ASCII is drawn as the command that has it as its symbol, with that command's class (`≤` is `\leq`, `δ` is `\delta`), and otherwise as an upright ordinary atom, which the font or a fallback font draws, as MathJax draws it. Upstream dropped such characters in math, so `$δ$` could not be typeset and `$κ(x)$` lost its `κ`. Spaces and invisible characters are still skipped. A command's name is ASCII letters, as in TeX, so `\cosθ` is `\cos` and `θ`; upstream read one unknown command. `\&` is an ampersand, and a backslash before a line break is a space.

Regression test: `AppProjectTextualPatchTests.testCharactersTypedInAFormulaAreDrawnAsTheirCommands`.

## 11. KaTeX's other symbols

`Sources/SwiftUIMath/Internal/Syntax/AtomFactory.swift`, `Parser.swift` (`notCombinations`): relations (`\leqslant`, `\geqslant`, `\lesssim`, `\gtrsim`, `\preceq`, `\succeq`, `\triangleq`, `\therefore`, `\vdash`, `\subsetneq`, `\nmid`, …), binary operators (`\diamond`, `\bigcirc`, `\circledast`, `\barwedge`, `\ltimes`, `\triangleleft`, …), ordinary symbols (`\blacksquare`, `\varnothing`, `\checkmark`, `\lozenge`, `\complement`, `\sharp`, `\S`, …), the delimiters `\llbracket` and `\rrbracket`, the operators `\oiint` and `\oiiint`, the accents `\mathring`, `\dddot` and `\ddddot`, and `\not` before `\leq`, `\geq`, `\prec`, `\succ` and `\mid`. Each glyph was checked to exist in Latin Modern Math, except `\bigstar` and `\blacklozenge`, which it lacks and Core Text draws with a fallback font.

Regression test: `AppProjectTextualPatchTests.testKaTeXSymbolsAreTypesetInTheirClasses`.

## 12. Decorated lists: frames, strike-outs, phantoms, labels, stretched arrows, sized delimiters

`Sources/SwiftUIMath/Internal/Syntax/Atoms/DecoratedList.swift`, `Internal/Syntax/Parser+GraphiteCommands.swift`, `Internal/Display/Typesetter+DecoratedList.swift`, `Internal/Display/DisplayStroke.swift` (new), `Internal/Syntax/AtomList.swift`, `Internal/Syntax/Parser.swift`, `Internal/Display/Typesetter.swift`, `Internal/Display/CGContext+DisplayNode.swift`, `Internal/Display/DisplayNode+Outlines.swift`. One atom, `DecoratedList`, stands for these commands; upstream knew none, so a formula using one showed as its source. Its type is the TeX class it spaces and breaks as, so the rules that read classes (a minus after a relation is a sign) need no change, and the typesetter recognizes it by its Swift class before it looks at the type.

- `\boxed` and `\fbox`: a rectangle 0.3 em from what it holds, its lines 0.04 em (`\fboxsep`, `\fboxrule`). `\boxed` sets its content in display style, as amsmath does; `\fbox` holds text. `\textcircled` draws a circle, at least 0.55 em in radius; MathJax lacks this command and KaTeX has it.
- `\cancel`, `\bcancel`, `\xcancel`: strokes reaching 0.1 em past the list, which keeps 0.1 em of room on each side.
- `\phantom`, `\hphantom`, `\vphantom`: the room of the list, and nothing drawn.
- `\overset`, `\underset`, `\stackrel`: labels placed as an operator's limits. The class comes from the list under the label (a relation over `=`, ordinary over a letter), and `\stackrel` is always a relation, as in KaTeX.
- `\xrightarrow`, `\xleftarrow`, `\xleftrightarrow`, with an optional label below: relations, an arrow 0.3 em wider than its widest label on each side and at least 1.47 em. The heads are the font's `→` and `←` glyphs, with their shafts; a rule as thick as a glyph's shaft (measured from its outline) continues it. The rule starts where the glyph ends, because a formula's outlines are filled as one path and an overlap of opposite winding would be a hole. `\xRightarrow` and the other shapes are not typeset.
- `\overrightarrow`, `\overleftarrow`, `\overleftrightarrow`: the same arrow 0.1 em above the list, never narrower than its heads.
- `\mathord`, `\mathbin`, `\mathrel`, `\mathopen`, `\mathclose`, `\mathpunct`: the list as one atom of the class.
- `\big`, `\Big`, `\bigg`, `\Bigg`, with `l` (opening), `r` (closing), `m` (relation) or nothing (ordinary): a delimiter at least 1.2, 1.8, 2.4 or 3 em tall, KaTeX's heights. `\middle` draws its delimiter as tall as the `\left…\right` pair around it, found by typesetting a copy of the list first, since typesetting changes a list.

Regression tests: `AppProjectTextualPatchTests.testFramesAndCirclesStandAroundWhatTheyHold`, `testStrikeOutsCrossWhatTheyHold`, `testPhantomsKeepTheRoomOfWhatTheyHideAndDrawNothing`, `testOversetUndersetAndStackrelKeepTheClassOfWhatTheyStandOver`, `testExtensibleArrowsAreRelationsAsWideAsTheirLabels`, `testArrowsOverAListSpanIt`, `testClassCommandsSpaceTheirArgumentAsTheClass`, `testSizedDelimitersGrowInKaTeXSteps`, `testMiddleDelimiterIsAsTallAsItsPair`, `testInlineFormulasWithTheNewCommandsStayOneFormula`. They count ink through `Math` itself, so they cover the outlines `Math` draws.

## 13. `array`, table rules, row heights

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift`, `Parser+GraphiteCommands.swift`, `AtomFactory.swift`, `Atoms/Table.swift`, `Internal/Display/Typesetter.swift`, `Typesetter+DecoratedList.swift`.

- `array` is typeset: cells in text style, columns 1 em apart (twice `\arraycolsep`) and aligned as the preamble says. `p{…}`, `m{…}` and `b{…}` columns are left-aligned, and `@{…}` and `!{…}` are skipped.
- `\hline` and a preamble's `|` are drawn, double rules too. `\hdashline` is drawn solid, and a preamble's dashed `:` is not drawn.
- A row break's length (`\\[2pt]`) adds that height above the next row. Upstream drew `[2pt]` as text in the cell.
- A row break at the end of a table, or one with only `\hline` after it, begins no row.
- `cases` takes any number of left-aligned columns, as in MathJax, and `gathered` is `gather`.
- `\substack` owns its row breaks. Inside an environment they ended the environment's row, and the formula could not be parsed.

Regression tests: `AppProjectTextualPatchTests.testArrayAlignsItsColumnsAsItsPreambleSays`, `testRowBreakLengthAddsHeightAndIsNotDrawn`, `testCasesGatheredAndSubstackInAnEnvironment`.

## 14. `\dbinom`, `\tbinom`, `\operatorname*`, `\hspace`

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift`, `Parser+GraphiteCommands.swift`: `\dbinom` and `\tbinom` are binomials in display and script size. `\operatorname*{name}` is an upright operator with limits, as `\lim` is, with small spaces in its name kept (`arg\,max`); a name that is not plain letters is drawn upright, without limits. `\hspace` and `\hspace*` are spaces of their length, in TeX's units at a 10 pt font.

Regression test: `AppProjectTextualPatchTests.testBinomialStylesStarredOperatorNamesAndHorizontalSpaces`.

## 15. Spaces and style changes have no class

`Sources/SwiftUIMath/Internal/Syntax/AtomList.swift` (`finalized`): whether a binary operator is a sign looks past spaces and style changes to the last atom with a class, as TeX does. Upstream looked only at the atom before it, so the minus of `\rightarrow \quad -\frac{1}{2}` stayed a binary operator after a relation, which stopped Debug builds on an `assert` in `Typesetter.getInterElementSpace`, and the minus at the start of a matrix's cell, after the cell's style change, had a binary operator's spaces (`− 1`). Numbers still merge only when they are neighbours, so `1\,000` keeps its space.

Regression test: `AppProjectTextualPatchTests.testSpacesAndStyleChangesHaveNoClass`.

## 16. Bold symbols

`Sources/SwiftUIMath/Internal/Display/Typesetter.swift` (`preprocessMathList`), `Typesetter+DecoratedList.swift` (`boldOrdinarySymbol`): `\nabla`, `\partial`, `\epsilon`, `\vartheta`, `\phi`, `\varrho` and `\varpi` take their bold forms under `\bm` and `\mathbf`. Upstream's bold alphabets skipped them, as they are not letters to it, and the owner's vault has `\boldsymbol{\nabla}` 844 times. `\nabla` is upright, as in MathJax. Symbols with no bold form in Latin Modern, such as `\times` and `\ell`, stay regular, where MathJax draws them bold.

Regression test: `AppProjectTextualPatchTests.testBoldSymbolsHaveTheirBoldForms`.

## 17. Named colors, as MathJax reads them

`Sources/SwiftUIMath/Internal/Helpers/FormulaColor.swift` (new, replacing `CGColor+HexString.swift`), `Internal/Display/DisplayNode.swift`, `DisplayNode+Outlines.swift`, `Typesetter.swift`: the argument of `\textcolor`, `\color` and `\colorbox` is read as MathJax 3.2.2 reads it. A name is looked up in its exact case among the 68 dvips names of MathJax's `color` package; anything else goes to CSS, so a name in any case or `#rgb` or `#rrggbb` is valid and anything else leaves the color around it. So `red` is CSS's `#FF0000` and `Red` is the package's `#ED1B23`. Upstream read only hex, so `\textcolor{red}{x}` drew in the text color; the owner's vault has red, blue, grey, orange, green, violet, magenta and brown about 190 times. The dvips table is generated from MathJax's `ColorConstants.ts`, and both tables were checked against what MathJax draws in a browser.

Black and white are Graphite's own decision: by any name (`black`, `Black`, `white`) or as pure hex (`#000000`, `#000`, `#fff`), `\textcolor` and `\color` mean the formula's text color, where MathJax draws them literally. The vault has `\color{black}` 2,042 times and `\color{#000000}` 103 times, ending a colored passage, and `\color{white}` 3 times, for the formula inside a colored `\boxed`: each was written against one background, and the literal color would disappear on the other. Since `LaTeXCommandRewriting` nests what follows a `\color` in its group, this has to end the color around it, not inherit it: `DisplayNode.resetsToTextColor`, read by `MathOutlines`. `\colorbox{black}` stays black, as it is a background. `CGContext+DisplayNode.swift` is not called and does not read the reset (patch 5).

Not read: CSS's `rgb(…)` and `\definecolor`. A model, `\textcolor[rgb]{…}`, never arrives here: `LaTeXCommandRewriting` writes the color as `#rrggbb` first. `\colorbox`'s background is parsed and has never been drawn, in upstream or here (the vault has none).

Regression tests: `AppProjectTextualPatchTests.testNamedColorsAreReadAsMathJaxReadsThem`, `testBlackAndWhiteAreTheTextColorEvenInsideAColor`. They read the pixels `Math` draws.

## 18. `\dfrac`, `\tfrac`, `\dbinom`, `\tbinom` set the whole fraction in their style

`Sources/SwiftUIMath/Internal/Syntax/Atoms/Fraction.swift` (`wholeStyle`), `Internal/Syntax/Parser.swift`, `Internal/Display/Typesetter.swift` (`makeFraction`): as in amsmath and MathJax (`AmsMethods.Genfrac`), these commands set the whole fraction in display or text style, whatever is around it: its shifts, gaps and delimiters are that style's, and its parts one style smaller. So `\tfrac{a}{b}` has script-size parts, and is the same fraction in display and inline math, in an exponent too. Upstream put `\textstyle` or `\displaystyle` in the numerator and denominator of a fraction in the surrounding style, so `\tfrac` in display math was as large as `\frac` (the vault has it 2,754 times), and inline `\dfrac` kept inline's tighter shifts. Patch 14's `\tbinom` put `\scriptstyle` in its parts, in the surrounding style's parentheses.

`\frac` itself follows the same rule since patch 19.

Regression test: `AppProjectTextualPatchTests.testFractionStylesSetTheWholeFractionInTheirStyle`.

## 19. A fraction's parts are one style smaller than the fraction

`Sources/SwiftUIMath/Internal/Display/Typesetter.swift` (`fractionStyle`, `makeFraction`), `Internal/Syntax/AtomFactory.swift` (`setCellsInDisplayStyle`), `Internal/Syntax/Parser.swift`: as in TeX and MathJax, `\frac`, `\binom`, `\over`, `\atop` and `\choose` set their parts one style smaller than the style around them: display to text, text to script, script to script of script. Upstream kept them in the surrounding style, on purpose, so inline `\frac{a}{b}` (about 7,600 times in the owner's vault) was at full size, and a `\frac` nested in a fraction (more than 240 times in display math) did not shrink. An inline formula's fraction is now as tall as MathJax's (0.71 em above the baseline, 0.35 em below), which lowers the lines around it in the reading view and Live Preview.

Two things leaned on upstream's choice and now do what MathJax does:

- `\cfrac` has `\strut\textstyle` in each part (`AmsMethods.CFrac`), where upstream had display style and no strut. MathJax's `\strut` (0.86 em above the baseline, 0.3 em below) stands before the `\textstyle`, so it has the size of a plain fraction's part: full in display math, script size inline. `\cfrac[l]` still centers its parts, as upstream never read the alignment.
- `aligned`, `split`, `gathered`, `gather`, `displaylines` and `eqnarray` (with `align`, which `LaTeXCompatibility` rewrites to `aligned`) set their cells in display style, inline too. Upstream's cells took the style around them, which inline had hidden only because a fraction's parts stayed full size.

Regression test: `AppProjectTextualPatchTests.testAFractionsPartsAreOneStyleSmallerThanTheFraction`.

## 20. Limits stack in display style, or after `\limits`

`Sources/SwiftUIMath/Internal/Display/Typesetter.swift` (`stacksLimits`), `Internal/Syntax/Atoms/LargeOperator.swift` (`stacksLimitsInEveryStyle`), `Internal/Syntax/Parser.swift` (`applyModifier`, `atomListToString`): as in TeX and MathJax, the limits of `\sum`, `\lim`, `\max` and `\operatorname*` stack in display style and stand at the side in every other. Upstream stacked them in text style too, so inline `\sum_{i}` stacked, and `\dfrac{\sum_{i=1}^n x_i}{n}` was 3.25 em tall against MathJax's 2.29. `\limits` stacks them in every style, in an exponent too, where upstream set them at the side; `\nolimits` keeps them at the side; the last of the two counts. `\overset`, `\underset`, `\stackrel`, `\underbrace` and `\overbrace` are not limits and stay above and below.

Regression test: `AppProjectTextualPatchTests.testLimitsStackInDisplayStyleOrAfterTheLimitsCommand`.

## 21. Room at a fraction's sides, and how it is spaced

`Sources/SwiftUIMath/Internal/Display/DisplayFraction.swift` (`nullDelimiterSpace`, `ruleOverhang`), `Typesetter.swift` (`makeFraction`, `interElementSpaceArray`), `DisplayNode+Outlines.swift`, `CGContext+DisplayNode.swift`: the amounts are MathJax's, read from `CommonMfrac` and measured from its output. Each side of a fraction has `\nulldelimiterspace` (0.12 em, in em of the fraction's own style) left empty, and its rule reaches 0.1 em past the wider part, 0.22 em in all. A fraction without a rule (`\atop`) has only the 0.12 em, and one with delimiters (`\binom`, `\choose`) has none, as they stand there instead. So `a+\tfrac{b}{c}+d` is 4.24 em wide, as in MathJax, against upstream's 3.80. Upstream's rule stopped at the wider part.

A fraction has its own row and column in the spacing table. Upstream spaced it as `\left…\right`, with thin spaces beside ordinary symbols, which with the new room would stand 0.39 em from a letter where MathJax has 0.22 em. MathJax spaces it as an ordinary symbol, and with no space beside `\left…\right`, so `x\frac{a}{b}y` is 2.03 em wide and `\frac{1}{2}\left(x\right)` has no extra gap. One place keeps TeX's rule against MathJax's: `\frac{a}{b}\sin x` has a thin space before the `\sin`, where MathJax has none because its `\sin` is an identifier and its `\lim` an operator; both are one class here.

Regression test: `AppProjectTextualPatchTests.testAFractionHasRoomAtItsSidesAsInMathJax`.

## 22. Text commands draw their text as written

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift` (`textCommands`, `buildInternal`): `\textbf`, `\textit`, `\textrm`, `\textsf` and `\texttt` keep the spaces of their argument, as only `\text` did, so `\textbf{hit rate}` no longer reads "hitrate". In all of them every ASCII sign is the character itself, as MathJax draws it: `_` and `^` start no subscript or exponent, `&` no column, and `:`, `=` or `,` have no spaces of a relation or a punctuation mark (this takes in patch 4's hyphen). The letter under an accent (`é`) is in the command's font, where it was a math italic. A space between the command and its argument is skipped.

Regression test: `AppProjectTextualPatchTests.testTextCommandsDrawTheirTextAsWritten`.

## 23. A root's degree stands at its root

`Sources/SwiftUIMath/Internal/Display/DisplayRadical.swift` (`degreeOffset`): the degree of `\sqrt[3]{b}` follows the root when it is given its place in the formula. Upstream placed it once, from where the root stood before that, so in `a + \sqrt[3]{b}` the 3 was drawn over the `a`. A root at the start of a formula was right.

Regression test: `AppProjectTextualPatchTests.testTheDegreeOfARootStandsAtTheRoot`.

## 24. `\genfrac`, `\mathop`, `\bbox`, and the cases with full-size rows

`Sources/SwiftUIMath/Internal/Syntax/Parser.swift`, `Parser+GraphiteCommands.swift`, `AtomFactory.swift`, `Syntax/Atoms/Fraction.swift` (`ruleThicknessInEm`), `LargeOperator.swift` (`base`), `DecoratedList.swift` (`box`), `Internal/Display/Typesetter.swift`, `Typesetter+DecoratedList.swift`, `DisplayStroke.swift` (`DisplayBackground`), `DisplayNode+Outlines.swift`, `CGContext+DisplayNode.swift`: upstream knew none of these, so the formula showed as its source.

- `\genfrac{(}{)}{0pt}{1}{n}{k}`: its delimiters, the thickness of its rule and its style, as in amsmath. The delimiters may be bare signs. A delimiter or a style that does not exist is an error, and the formula stays source.
- `\mathop{…}` makes an operator of any list, with limits as patch 20 sets them.
- `\bbox[5px, yellow, border: 2px solid red]{…}`: room, a background and one `border`, as MathJax's `bbox` package reads them. Any other CSS is an error. `px` is a sixteenth of an em. Backgrounds are drawn before all glyphs, so none hides the text before it.
- `dcases` and `drcases` set their cells in display style with a third of a `\jot` more between rows; `rcases` has its brace at the right.

Regression tests: `AppProjectTextualPatchTests.testGeneralFractionsOperatorsAndCasesAreDrawnAsWhatTheyStandFor`, `testABoxHasItsRoomItsLineAndItsBackground`.

## 25. Only Latin Modern is bundled

`Sources/SwiftUIMath/mathFonts.bundle`, `Font.swift`, the previews in `Math.swift`: the other eleven fonts (Asana, Euler, Fira, Garamond, KpMath Light and Sans, Lete Sans, Libertinus, Noto Sans, TeX Gyre Termes, XITS), their tables, their names in `Math.Font.Name` and the STIX font license are left out, 6.55 MB. Graphite draws every formula in Latin Modern. To bring one back, copy its `.otf` and `.plist` from upstream with its license and add its name to `Math.Font.Name` and to Textual's `MathProperties.FontName`.

## 26. `\href`

`Sources/SwiftUIMath/Math+Links.swift` (new), `Math.swift`, `Internal/Syntax/Parser+GraphiteCommands.swift`, `Syntax/Atoms/DecoratedList.swift` (`link`), `Internal/Display/DisplayList.swift` (`linkAddress`), `Typesetter+DecoratedList.swift`, `DisplayNode+Outlines.swift` (`links`, `Part.isLink`): `\href{address}{text}` draws its text in the tint, the color of links, unless the formula gives it a color of its own. `Math.links(for:fitting:font:style:)` says where each link is drawn, in the same layout as `typographicBounds`, for the host to follow a click; the address is given as written, and the host checks it. Upstream did not know the command.

Regression tests: `AppProjectTextualPatchTests.testAnHrefIsALinkOverThePartOfTheFormulaItIs`, `testOnlyWebPagesAndFilesAreLinksOfAFormula`.

## 27. Formulas of lecture notes that were refused, drawn wrongly or drawn past their column

`Internal/Syntax/Parser.swift`, `Parser+GraphiteCommands.swift`, `AtomFactory.swift`, `AtomList.swift`, `Atoms/Accent.swift`, `Atoms/Style.swift`, `Internal/Display/Typesetter.swift`. What MathJax 3.2.2 takes and upstream (or an earlier patch) refused or drew as something else:

- `*` ends a command's name (`2\pi*r`), except after `\operatorname` and `\hspace`. `\cfrac[` at the end of a formula read past its last character and stopped the app. A `}` before the `]` of `\sqrt[…]` is an error, where debug builds stopped on an assert.
- Primes (`'`, `’`) and typed scripts (`x²`, `α₁`) are scripts, and join the `^` or `_` after them (`f'^2`). They were ordinary characters on the line. A prime takes the glyph the font has for scripts (`setGlyphsOfPrimesAndSlashes`), each with its own attribute range, or Core Text draws two primes as one replaced glyph.
- `~` is a space. A style (`\scriptstyle`) ends with the braces it stands in (`endStyle(of:in:)`, `Style.level` is nil for the style the list began in).
- A colored part is finalized with what stands beside it (`AtomList.finalized(after:endsFormula:)`), so `\textcolor{red}{=}` has the spaces of a relation. Debug builds also stopped on an assert at some of these.
- `split` and `aligned` with one column, `eqnarray` with fewer than three, `subarray` (as `\substack`, whose rows are centered), the position `[t]`, `[c]`, `[b]` of an array or an aligned block, the alignment of `matrix*` and its kin, `*{3}{c}`, `>{…}` and `<{…}` in a preamble (the last two are read and not applied; at most 100 columns), `\sqrt [3]{x}`.
- `\not` over a symbol without a negated form draws a slash over it; the symbol keeps its font (`\not\mathcal{D}`). `\cancelto` draws its line and its value, without an arrow head.
- `\operatorname` is an operator with an operator's spaces; it was rewritten to `\mathrm` before it came here.
- `\boldsymbol` and `\pmb` are read as `\bm` is. They were rewritten to `\bm`, which a copy from the reading view then held and MathJax does not know.
- `\varsigma` is ς (it was ρ), about 90 more symbols and names stand in `AtomFactory`, `√`, `⟨`, `‖`, `⌊` and their like are read as their commands.
- Only `\wide…` accents stretch. An accent keeps its scripts when it stands under another one.

Formulas broken into lines: accents are drawn by `makeAccent` there too (their scripts were lost, and an accented letter in `\text` drew its source), every part is measured before it joins a line (a guess let lines with many scripts run past the column), a letter is not cut from its script, and a line no longer loses the spaces of its operators or begins with one.

Where the lines stand: a line is moved clear of everything above it when it has ended (`moveEndedLineClearOfPreviousLines`, in place of `adjustPositionToAvoidOverlap`, which moved nested lists twice and knew only some displays), and the next baseline is the line's descent, 0.2 em and 0.75 em below it, where the line's whole ascent was counted as well. Large operators, `\underline` and `\overline` go to the next line when they do not fit, and scripts count in the width of what carries them. A `\left … \right` pair that fits a line of its own is not broken, and one that does not leaves an em and a half for its delimiters and has its lines around the axis, as an array has (they hung below it in delimiters twice too tall). A line that holds only a space is empty (`currentLineHoldsAnything`): a narrow `cases` had an empty line above its rows.

Latin Modern Math has no glyph for `\lmoustache` and `\rmoustache`; patch 31 builds them.

Regression tests: `FormulasDrawnAsMathJaxTests`, `LaTeXCompatibilityTests.testOperatorNamesAreLeftForTheTypesetter`, `testCommandsKnownUnderAnotherNameAreRenamed`.

## 28. Products and brackets in a narrow column, and more commands of MathJax

`Internal/Display/Typesetter+ProductLineBreaks.swift` (new), `Typesetter.swift` (`createDisplayAtoms`, `makeLeftRight`), `Internal/Syntax/Atoms/Inner.swift` (`pairDepth(upTo:)`), for a formula wider than its column; one that fits is laid out as before:

- A line ends before a product when the product fits the next line and not this one (`beginLineForProduct`): `a_3 x^3` was cut between its letters, though the line could end at the plus before it. Letters after a written multiplication sign may still stand on the next line.
- A `\left … \right` pair leaves room in its column for its own scripts, and is typeset a second time with the real width of its delimiters when it ran past the column: around three lines they are wider than the em and a half of patch 27. A pair more than three deep is typeset once, or the work would double at each level. A single term that is wider than the column with its brackets still runs past it. A pair that would be wider in lines than whole is drawn whole.

`Internal/Syntax/Parser.swift`, `Parser+GraphiteCommands.swift`, `Atoms/DecoratedList.swift`, `Typesetter+DecoratedList.swift`:

- `\underrightarrow`, `\underleftarrow`, `\underleftrightarrow` (`arrowBelow`), which also make `\varinjlim` and `\varprojlim` (GraphiteCore's `LaTeXCommandRewriting`).
- `\llap`, `\rlap` (`overlap`): the list takes no width.
- `\raise 2pt x`, `\lower{2pt}{x}` (`raised`), and `\TeX` and `\LaTeX` set with them, by MathJax's lengths.
- `\rule[raise]{width}{height}` (`rule`): a filled rectangle in the color of the text; without a width or a height it is room alone. A negative size is an error.
- A length longer than TeX's longest, 16383 pt, is an error, in every command that has one (`lengthInMu`): a number of hundreds of digits is infinite, and SwiftUI stops an app that lays out a view of that size.
- `\pod{n}` is `\pmod{n}` without the word. `\smallint` is the integral sign in the size it has in running text, its limits at its side.

Regression tests: `FormulasDrawnAsMathJaxTests` (`testAProductIsNotCutWhereTheLineCanEndBeforeIt`, `testABracketRaisedToAPowerStaysInItsColumn`, `testAPairThatIsWiderInLinesIsDrawnWhole`, `testHugeLengthsNeitherStopTheAppNorFillTheMemory`, and those under "Commands of MathJax").

## 29. A formula as a picture, drawn on the processor

`Sources/SwiftUIMath/Math+Image.swift` (new): `Math.image(for:font:style:color:scale:)` fills the outlines of patch 5 into a bitmap, for a text view outside SwiftUI. `ImageRenderer` made the same picture through RenderBox, which starts a Metal device: a program that draws nine formulas peaked at 219 MB, and at 8 MB with this. The pictures have the same size and place; only the smoothing of the edges differs.

Regression test: `AppProjectTextualPatchTests.testAFormulaDrawnOnTheProcessorIsThePictureSwiftUIMade`.

## 30. A formula's outline for a host that draws several as one shape

`Sources/SwiftUIMath/Math+Outline.swift` (new): `Math.outline(of:font:style:)` (`@_spi(Textual)`) gives the outline `Math` fills for a formula at its natural size, all in one color, and the area of the line it strokes around it on the Mac. Textual draws a text's inline formulas with them (its patch 61).

## 31. `\lmoustache` and `\rmoustache`

`Internal/Display/Typesetter+Moustaches.swift` (new), `Internal/Display/Typesetter.swift` (`findGlyphForBoundary`), `Internal/Syntax/AtomFactory.swift`. The font has no glyph for either and MathJax has both. Each is built as TeX's own fonts build it: the lower hook of one brace, the straight piece that lengthens braces, and the upper hook of the other brace, joined by `constructGlyphWithParts` as a tall brace is. They grow with `\left`, `\right`, `\middle` and `\big` to `\Bigg`. The hooks are made for the tallest braces, so a moustache shorter than the two hooks together takes them from a smaller size of the font, and its line is thinner. Without one of those commands it is one em tall, and an opening or a closing bracket. `⎰` and `⎱` are read as the commands.

Regression tests: `FormulasDrawnAsMathJaxTests.testMoustachesGrowAsOtherDelimitersDo`, `testAMoustacheHasTheUpperHookOfOneBraceAndTheLowerOfTheOther`.

## 32. A formula's outline is made once

`Sources/SwiftUIMath/Math+Outline.swift`, `Internal/Display/DisplayProvider.swift` (`outline(for:font:style:)`): the outlines of patch 30 are kept with the typeset formulas, for each formula, font and style, and with them the area of the line around a formula, which SwiftUI found again for every stroked shape it drew. The last 500 or so are kept.

Regression test: `AppProjectTextualPatchTests.testAFormulasOutlineIsMadeOnce`.
