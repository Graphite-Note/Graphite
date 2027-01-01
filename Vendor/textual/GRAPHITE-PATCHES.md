# Graphite changes to Textual 0.5.0

Upstream: https://github.com/gonzalezreal/textual at tag 0.5.0 (commit 01b51875a5406eefc95f52a058cb059e7bc94dc4). License: MIT (see LICENSE); third-party notices in LICENSE-3rdparty.csv. Upstream tests, examples and documentation are not vendored. Textual's SwiftUIMath dependency is Graphite's vendored copy (`Vendor/swiftui-math`, with its own `GRAPHITE-PATCHES.md`), not the remote package.

## 1. Math keeps its natural width

`Sources/Textual/Internal/Attachment/MathAttachment.swift`: inline math is measured without a width limit and drawn at its natural width (`fixedSize`). Upstream fits it to the proposed width. When a formula is the whole content of a table cell, the frame it receives is a fraction of a point narrower than the formula, so formulas such as `$k_n$` or `$x_n$` (letters with subscript kerning) line-broke inside the formula and rendered as garbled glyphs. Display math had the same problem (`E = mc^2` drew its exponent on a second line), so it is also measured and drawn at its natural width, and fitted to the proposed width only when it is wider than that by more than one point (`MathAttachment.naturalWidthTolerance`), the same tolerance the view draws with, so the size reserved is the size drawn.

## 2. List item styles can see the item's content

`Sources/Textual/StructuredText/Style/ListItemStyle.swift`, `Internal/StructuredText/UnorderedList.swift`, `Internal/StructuredText/OrderedList.swift`: `ListItemStyleConfiguration` gains a public `content` (the item's `AttributedSubstring`). Graphite's list item style uses it to draw a task's checkbox in place of the bullet, as Obsidian does.

## 3. Inline math for other text views

`Sources/Textual/InlineMathRendering.swift` (new): public `InlineMathRendering.metrics(for:fontSize:)` and `image(for:fontSize:color:scale:)`, which measure and draw a formula with the same font and typesetting as inline math in `StructuredText`. Graphite's Live Preview editor uses them to draw `$…$` formulas among its own text. They wrap SwiftUIMath API that is only available to Textual (`@_spi(Textual)`).

## 4. Obsidian's inline math delimiters

`Sources/Textual/Internal/MarkdownParser/PatternTokenizer.swift`: `$…$` is inline math only when no space follows the opening `$` or precedes the closing one, and no digit follows the closing one, as in Obsidian. Upstream treats any pair of dollar signs as math, so "It costs $5 and $10" rendered "5 and " as a formula.

## 5. Formulas that cannot be typeset stay as text

`Sources/Textual/MarkdownParser/SyntaxExtension.swift`, `Internal/Attachment/MathAttachment.swift`: when SwiftUIMath cannot parse a formula (for example an unknown command or environment), the math extension leaves its `$…$` source as text. Upstream made an attachment that measured zero and showed only the object replacement glyph.

## 6. No isolated-conformance warnings from attachments

`Sources/Textual/Internal/Attachment/WithAttachments.swift`: the main-actor model that resolves attachments is a top-level type (`AttachmentResolutionModel`) instead of being nested in the generic `WithAttachments<Content>` view. Nested, it carried the view's `Content: View` conformance, and Swift 6.2 warned five times that the conformance "may be isolated and cannot be passed to main actor-isolated context". Behavior is unchanged.

## 7. Tables fit the width they are offered

`Sources/Textual/Internal/StructuredText/TableColumnsLayout.swift` and `TableCellWidthProbe.swift` (new), `Internal/StructuredText/Table.swift`, `Internal/StructuredText/TableCell.swift`, `Internal/TextFragment/TextFragment.swift`, `Internal/TextFragment/TextBuilder.swift`: a table is laid out by `TableColumnsLayout` in place of SwiftUI's `Grid`. Upstream's table never adapted to its width in a usable way. `Grid` gives a column the width its widest cell asks for, and a `Text` accepts any width down to one letter per line, so a table offered less width than its content either kept its full width or broke words apart. An image in a cell was sized to the whole text container, not to its column, so three images side by side made a table three containers wide.

The layout sizes columns as a web browser sizes a table:

- A column is at most as wide as its widest cell on one line, and at least as wide as the widest word, formula, or smallest image in it.
- A table offered a width between those limits gives each column the same share of the width it can give up. Widths are whole points.
- A table offered less than its narrowest width keeps that width, so the style's scroll container scrolls.

The limits are measured on hidden copies of a cell (`TableCellWidthProbe`), because the visible cell cannot report them: the narrowest on a copy with each word on its own line and each attachment at its smallest, the widest on a copy on one line with each attachment at its full size. A cell of one word or formula needs no copy, and only a cell whose attachments shrink has the second one. The copies are plain `Text`, hidden from hit testing, accessibility and the text layout preference, so they take no part in selection or links.

A cell's content now fills its column (the column's alignment is applied inside the cell, where `Grid` aligned a cell of its content's width). A cell whose attachments fit the width they are offered passes its content width, in whole points, to its `TextFragment` through the `attachmentContainerWidth` environment value, and the fragment sizes attachments for that width in place of the text container's. `TextBuilder` accepts the proposal when it is created, so a fragment built again when an image loads starts at the column's size. That content width is the width the column offers (`StructuredText.ColumnWidthFrame`, in `TableCell.swift`), never the content's own: a flexible frame takes the width of content wider than offered, so a picture a point wider than the space its column left made the width it was fitted to its own, the picture was fitted again a point narrower, and the two took turns at every layout pass, which kept the main thread busy for good when a note's reading view started at such a table (HUNT-360, 2026-11-16). Tests: `AppProjectTextualPatchTests.testAColumnOffersItsPicturesItsOwnWidthEvenWhenAPictureIsWider` and `TableReadingSwitchHostedTests` (iPad simulator).

A table style decides the width to offer. Upstream's `Overflow` scroll container offers none along its scrolling direction, so a style that wants fitting tables offers the container's width itself, as Graphite's `ObsidianTableStyle` does.

## 8. Empty table cells keep their place

`Sources/Textual/Internal/StructuredText/Table.swift`: `Table.cellContents(in:tableIntent:columnCount:)` gives every row every column. A cell with nothing in it has no text, so the attributed string has no run for it, and a row of such cells has none either. Upstream laid out the cells that have runs one after another, so the header `| | Cutoff | Linear |` put "Cutoff" over the first column, and an empty header row (a common way to write a table without headings) made the first row of data the header. A cell now goes to the row and column its presentation intent names, and a place without a run gets an empty cell. `TableLayout` still receives bounds for every row and column, so the dividers a style draws stay in place.

## 9. Preserve explicit formula colors

`Sources/Textual/Internal/Attachment/MathAttachment.swift` and `Sources/Textual/InlineMathRendering.swift`: use SwiftUIMath's multicolor rendering for explicit LaTeX colors rather than discarding them in monochrome mode. Uncolored attachments keep the inherited foreground style; inline images use their supplied text color as the base. Graphite's `LaTeXCompatibility` separately converts scoped MathJax color declarations before these renderers receive them. A regression test parses and renders the reported purple rank equation and checks colored pixels in both halves.

## 10. Controls inside selectable text receive touches

`Sources/Textual/TextInteractionExclusion.swift` (new): public `textual.excludedFromTextInteraction()` reports a view's frame to the text selection overlay, which leaves it out of hit testing, as the overlay already does for the scrollable regions of `Overflow` (`OverflowFrameKey`). With text selection on, the overlay covers the whole text and takes every touch and click, so a control a style draws inside `StructuredText` was never reached. Graphite's list item style draws a task's checkbox as a button in place of the bullet and uses it.

## 11. Display math for views that lay out a formula themselves

`Sources/Textual/DisplayMathRendering.swift` (new), `Internal/Attachment/MathAttachment.swift`: public `DisplayMathRendering.metrics(for:fontSize:fittingWidth:)` measures a formula as block math is typeset, on one line or broken to a width, and `DisplayMathView` draws it at that size. Graphite lays out a formula with its equation numbers with them. The view draws the formula as a canvas symbol, as an attachment is drawn: a view's frame is rounded to whole pixels, and in a frame a fraction of a point narrower than the formula the typesetter broke `E = mc^2` into two lines, of which only the exponent showed. `NaturalWidthWhenItFits` is no longer private to `MathAttachment.swift`, so the view shares it.

## 12. Temporary reading highlights with exact source locations

Removed 2026-12-22 with Read Aloud, which it was made for: `ReadingHighlight.swift`, the source range `TextBuilder` gave each word and the public `AnyAttachment.isMathematics`, which patch 63 has inside Textual. Graphite 7a521bec is the last commit with it.

## 13. Rounded backgrounds for runs

`Sources/Textual/RoundedRunBackground.swift` (new), `Internal/TextFragment/TextBuilder.swift`, `Internal/TextFragment/TextFragment.swift`: a host can attach a public `RoundedRunBackgroundAttribute` (a color, a corner radius, a padding and an optional border) to runs of its attributed string. `TextBuilder` carries it into `Text.Layout` runs as it carries the reading-highlight ranges, and the fragment draws one rounded shape per line behind the marked runs, joining neighbouring runs with the same background. The radius is limited to half the shape's height and width, so a large radius gives round ends. SwiftUI's own run background is a plain rectangle; Graphite uses this for an Obsidian theme's tag pills and rounded highlights.

## 14. A host tokenizer for code blocks

`Sources/Textual/CodeSegmenter.swift` (new), `Internal/Highlighter/HighlightedTextFragment.swift`: public `StructuredText.CodeSegment` and `textual.codeSegmenter(_:)`, a closure that splits a code block's text into segments with token types, or returns nil for a language it does not know. When it answers, the block is highlighted with those segments synchronously, kept while the block's text, language, highlighter theme and text environment stay the same; otherwise Textual's own Prism tokenizer runs, asynchronously, as upstream. Graphite's tokenizer is pure Swift and covers languages Prism's bundle lacks (C++, VHDL, Verilog, assembly, MATLAB, LaTeX, …), and colors code the same way as Graphite's editor. Upstream tokenized every block asynchronously in JavaScriptCore, so a block first showed uncolored.

## 15. Math patterns compiled once per thread

`Sources/Textual/Internal/MarkdownParser/PatternTokenizer.swift`: `Pattern.mathBlock` and `Pattern.mathInline` return patterns made once per thread (`CompiledMathPatterns`), with the same regular expressions. Upstream made a new value for every access, and a Swift regular expression literal is parsed and compiled again for each new value; the math syntax extension asks for both for every text it parses, which was about a third of the time spent parsing a rendered block's Markdown (Time Profiler, Live Preview scrolling, 2026-10-17). A `Regex` is not `Sendable` and Markdown is also parsed off the main thread, so each thread keeps its own copy in its thread dictionary.


## 16. Tables scroll only when wider than the column

`Sources/Textual/StructuredText/Style/Overflow.swift`: `Overflow(scrollsOnlyWhenWider:content:)` shows its content without a scroll view while the content fits the width it is offered, and moves it into the horizontal scroll view only when it is wider (by more than half a point); content in the scroll view leaves it once the scroll view is wider than the width the content was found wider than, as when the window grows (comparing the content's own widths in the scroll view switched a table in and out without end, since it passes through other widths there as it is laid out again). The space is measured with a layout that takes exactly the width offered: a flexible frame grew to wider content, which then never measured wider and was centered over the column's edges. Graphite's `ObsidianTableStyle` uses it: every table was in a scroll view, which cost layout and scrolling work for tables that never scroll, and took swipes meant for the note. Code block styles keep the plain initializer, since code wraps instead of growing wider and would never be measured wider. The horizontal scroll view also no longer moves vertically (`scrollBounceBehavior(.basedOnSize, axes: .vertical)`): its content's height, rounded to pixels, could exceed its frame by a fraction, and a swipe moved the table up and down.

Content measured wider moves into the scroll view only if its latest measurement is still wider 300 ms later (`widerCheck`); a measurement that fits again in the meantime cancels the move. After a command from a Live Preview table's menu, its cells drawn again measured wider for one pass, and since only a wider column takes content out of the scroll view again, the table stayed in it for good: the scroll view clipped the table's "+" strips and grips, which sit outside its edges, on the Mac and the iPad alike (2026-11-27).

## 17. Table overlays that take touches

`Sources/Textual/View+Textual.swift`, `InteractiveTableOverlay.swift` (new): `textual.interactiveTableOverlay(content:)` is `tableOverlay(content:)` without `allowsHitTesting(false)`. Graphite's Live Preview places a cell editor and its tap target over a table's cells with it, as Obsidian edits a table's cells in place. Because the overlay keeps the table's taps from the text selection overlay, which follows links, it is also given the cells' links: `content` receives a `StructuredText.TableLinks` next to the `TableLayout`, whose `url(at:)` finds the link under a point in the same coordinates, looked up from the cells' `Text.Layout`s only when asked. The two are read from their own preferences and met in one (`InteractiveTableOverlayKey`), since an overlay reads one preference. A tap on a wikilink in a Live Preview table opened the cell's editor instead of the note. Test: `AppProjectTextualPatchTests.testInteractiveTableOverlayFindsTheLinkUnderAPointOfACell`.

## 18. Attachments at hand are drawn at once

`Sources/Textual/Attachment/AttachmentLoader.swift`, `Internal/Attachment/WithAttachments.swift`: `AttachmentLoader` gains `readyAttachment(for:text:environment:)`, the attachment for a URL when the loader has it without loading (nil by default, as upstream). `WithAttachments` draws a text with those attachments until its asynchronous resolution finishes. Graphite's vault image loader answers from the reading view's image cache, so an image the cache holds shows in the first drawing of its text: a note exported to PDF draws each block a few times in quick succession, which do not wait for the asynchronous load, and a text scrolled back into view no longer shows without its images for a moment.

## 19. No `Canvas` in text: backgrounds, attachments and display math are views

`Sources/Textual/RoundedRunBackground.swift`, `Internal/Attachment/AttachmentView.swift`, `DisplayMathRendering.swift`: a run's rounded background is a `RoundedRectangle` per line, an attachment (an inline formula, an emoji) is its own view framed to its run's typographic bounds, and `DisplayMathView` shows SwiftUIMath's `Math` directly instead of drawing it as a canvas symbol. SwiftUI draws a `Canvas` through RenderBox, which starts a Metal device: a note's rendered blocks then held about 200 MB of graphics memory while the note scrolled on the Mac (twelve canvases in a window peak at 245 MB, the same rows drawn as shapes at 18 MB; measured 2026-10-21). The canvas symbol kept a display formula on one line in a frame a fraction of a point narrower than it; SwiftUIMath's typesetter keeps it on one line within a point of its natural width itself (`DisplayProvider.lineBreakTolerance`). Rendered beside the canvas versions, a formula, a table with inline math and code, and a callout match within anti-aliasing at glyph edges.

## 20. The selection model takes every layout of the text

`Sources/Textual/Internal/TextInteraction/Shared/TextSelectionInteraction.swift`, `TextSelectionModel.swift`, `TextSelectionCoordinator.swift`, `UIKit/UIKitTextLayoutModelUpdater.swift` and `AppKit/AppKitTextLayoutModelUpdater.swift` (new; on iOS the overlay does it since patch 42): the text's layouts reach the `TextSelectionModel` through a hidden platform view's `updateUIView` / `updateNSView`, which SwiftUI calls at every update with the latest values. Upstream passed them with `onChange`, and SwiftUI runs an `onChange` action at most once per frame ("onChange(of: AnyTextLayoutCollection) action tried to update multiple times per frame"). A text's layouts change several times in the frame it first appears in: each fragment is first an empty `Text` until its `TextBuilder` exists. The model kept the first, empty, layouts (no lines, so no fragment), and found no link and no text under a tap until some later change laid the text out again, such as opening and closing Settings. In Graphite's reading view on the iPad, a tap on a link right after switching from Live Preview, or after opening a note in the reading view, followed nothing. `.task(id:)` has the same limit (it is built on `onChange`), so it is not an alternative. The same change is proposed upstream in [gonzalezreal/textual#71](https://github.com/gonzalezreal/textual/pull/71).

A view update must not change observed state, so carrying a selection over to new layouts updates the stored range without notifying observers: it is the same text, the views that draw the selection read it again with their new layouts, and the platform view is told through `selectionWillChange` and `selectionDidChange`. The coordinator's list of registered models is not observed, since a model registers during an update and no view reads the list. Test: the hosted iPad `ReadingLinkFollowingTests.testTapOnALinkRightAfterSwitchingFromLivePreviewFollowsIt` (a tap delivered through UIKit's event path on a link of the reading view, right after the switch from Live Preview), which fails without the patch, and `PagePreviewCardHostedTests.testATapOnALinkInsideTheCardOpensItsNote` (a tap on a link inside Page Preview's card, whose text is the reading view's), which fails without it too (checked 2026-11-12). A package test cannot show the defect: on the Mac, a selectable text hosted in a window, alone or as the reading view's text, with one paragraph or forty, has its layouts in one update, so `onChange` passed them too.

## 21. Inline math breaks after its operators

`Sources/Textual/Internal/Attachment/InlineMathLineBreaks.swift` (new), `Internal/Attachment/MathAttachment.swift`, `MarkdownParser/SyntaxExtension.swift`, `Internal/StructuredText/TableCellWidthProbe.swift`: inline math is drawn in pieces where a line may break, as TeX and MathJax break it: after a binary operator or a relation at the formula's outer level, never inside a group, a `\left…\right` pair, an environment, a script, a root's index or the options of a `\bbox`, never after a sign (`-x`) or between two relations (`:=`). Each piece ends with the space TeX puts after its operator (`\>` after a binary operator, `\;` after a relation), so the pieces side by side are as wide as the formula drawn whole. The class of a symbol comes from SwiftUIMath's own tables (its patch 6). A formula with a style switch or an infix fraction (`\over`) at its outer level, or a piece that cannot be typeset, stays whole. The first piece copies the whole formula (`$…$`) and the others nothing; `AnyAttachment.continuesFormula` tells that a piece continues the formula before it. A table cell's narrowest width probe puts a line break before each later piece, so a column of long formulas shrinks to its widest piece. Upstream draws a formula as one attachment, which a line cannot break: a table of the owner's ("Capacitances by region", whose cells hold formulas such as `(C_{jb} \cdot L_A + C_{jsw})W + C_j \cdot W \cdot L/2`) was twice the note's width and scrolled, where Obsidian wraps it and it fits. Tests: `AppProjectTextualPatchTests.testInlineMathBreaksAfterOperatorsAndRelationsAtItsOuterLevelOnly`, `testFormulaInPiecesCopiesOnceAndKeepsItsWidth`, `testTableColumnOfLongFormulasShrinksToItsWidestPiece`, `testEveryWordGetsALineOfItsOwnExceptAcrossNonBreakingSpacesAndAttachments`.

## 22. A line grows only by what its attachment needs

`Sources/Textual/Internal/Attachment/HangingAttachmentPlacement.swift` (new), `Internal/Attachment/AttachmentAttribute.swift`, `AttachmentView.swift`, `Internal/TextFragment/TextBuilder.swift`, `ReadingHighlight.swift`, `RoundedRunBackground.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`, `TextLayout/LiveTextLayoutCollection.swift`: an attachment that hangs below the baseline, as a formula does, is set on a placeholder made of its part above the baseline, moved down only by the part of its descent the font's line does not already hold. Upstream sets the attachment's whole height with a baseline offset of its whole descent, and SwiftUI measures that line with an ascent of the image's whole height, as if the offset had not moved it up, and a descent of the font's descent plus the offset, even when the font's descent had room (measured on macOS 27 at 17 points: an image of height 21.6 with offset -7 gives ascent 22 and descent 11, where the image needs 15 and 7; height 10 with offset -2 gives descent 6, where the font's 4 was enough). So every formula with any descent pushed its line apart, by up to its descent twice over. The placeholder is no longer where the attachment is, so `Text.Layout.Run.contentBounds` says where it is, for the attachment's view, the reading highlight, rounded backgrounds, links and selection's hit testing. That frame has the attachment's exact size and baseline, where the placeholder's bounds were rounded up to a whole pixel. Display math (`MathAttachment.DisplayStyle.block`) keeps the room it had, since it is a block of its own and that room is part of how far it stands from the text around it. A smaller font on the placeholder would have made the font's descent irrelevant without asking for it (`fontLineDescent`, from `Font.resolve(in:)`), and a line holding only a small formula would then have lost the height of a line of text. An image of height 0 is drawn by SwiftUI at 32 points, so a placeholder is at least 1 point tall. On systems without `Font.resolve(in:)` the font's descent counts as 0; Graphite does not run on them. Tests: `HangingAttachmentPlacementTests` and `AppProjectTextualPatchTests.testInlineFractionsAndLimitsKeepTheirLineLowInTheReadingView`.

## 23. A run's rounded background is as tall as its text

`Sources/Textual/RoundedRunBackground.swift`, `Internal/TextFragment/TextBuilder.swift`, `Internal/Attachment/HangingAttachmentPlacement.swift`: behind an attachment, a `RoundedRunBackground` covers the attachment's width and its font's height around the baseline (`FontVerticalExtent`), not the attachment's own height. A web page draws the background of an inline element the same way: in Chromium, a `<mark>` holding an inline block 37 points tall at 17-point text has a box 20 points tall. Upstream has no such background; patch 19's took the union of its runs' bounds, so one `\dfrac` in a themed highlight made the highlight 37 points tall along its whole line (measured). The font's ascent and descent, unrounded, are what `Text.Layout.Run.typographicBounds` reports for a run of text in that font, so a line with words and formulas has one straight edge. The font lookup runs only for an attachment inside such a background. Graphite's parser now draws its own highlight this way too, since SwiftUI's `backgroundColor` draws for a run's text and a placeholder image is not text; a shape over the placeholder alone would meet SwiftUI's rectangles, which end on whole points, with seams in a translucent color. Tests: `HighlightBehindFormulaTests`, reading the pixels.

## 26. Inline math pieces for other text views

`Sources/Textual/InlineMathPieces.swift` (new), `Internal/Attachment/InlineMathLineBreaks.swift`: public `InlineMathPieces.pieces(of:)` cuts a formula where patch 21 cuts it, and gives each piece as the range of its characters in the formula with the space TeX puts after the operator that ends it (`spaceAfterOperator`, `\>` or `\;`, empty for the last piece); nil where patch 21 keeps the formula whole. `InlineMathLineBreaks.cuts(of:)` gives the places to cut, which `pieces(of:)` now builds its strings from. Graphite's Live Preview editor draws a long `$…$` of its own text in these pieces, each over its part of the hidden source, so a paragraph's formula wraps after its operators as the reading view's and tables' do; upstream has no inline math outside `StructuredText`, and patch 3 drew such a formula as one image whose room a line could not break. Test: `AppProjectTextualPatchTests.testInlineMathPiecesGiveTheReadingViewsPiecesAsRangesOfTheFormula` (the pieces are the reading view's, cover the formula once, Unicode outside the Basic Multilingual Plane included).

## 27. Selection gestures made on first touch

`Internal/TextInteraction/UIKit/UITextInteractionView.swift`: the selection's `UITextInteraction`, the tap that follows links and the link gestures of patches 12 and 24 are made and added the first time a touch, the pointer or Apple Pencil's hover lands on the view (`hitTest(_:with:)`, which UIKit calls before it gathers the recognizers that may take that touch), not when the view is made. Upstream made a dozen gesture recognizers for every text as it came on screen, about a third of the main thread's work of making a text in Graphite's reading view (`ReadingTextBlockCostHostedTests`: 2.1 to 1.8 ms a heading or paragraph in the iPad simulator), although few texts a scroll brings in are ever touched. Selection begins only by those gestures, so a text that is never touched never needs them. Tests: `ReadingLinkFollowingTests`, `PagePreviewCardHostedTests` and `ReadingTasksAndEquationsTests` tap, hold and select text through synthesized touches.

## 28. A fragment's text is built in the update that shows it, and its overlays read geometry only where needed

`Internal/TextFragment/TextFragment.swift`, `RoundedRunBackground.swift`, `Internal/Attachment/AttachmentOverlay.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`: `TextFragment` builds its `TextBuilder` in the view update that first shows it, kept in a holder its state does not observe (`TextBuilderHolder`, made again only when the content changes), where upstream built it in `onChange`, so that every fragment was laid out once empty and again with its text. The rounded backgrounds of patch 13, the attachment overlay and the link tap make their geometry readers only for a fragment that has a run with a rounded background, an attachment or a link.

## 29. One block is shown without the block stack

`Internal/StructuredText/BlockContent.swift`: content of one block (a heading, a paragraph) is shown as that block, without `BlockVStack`, whose layout and spacing preferences place a block beside another; the reading view's texts are one block each.

## 30. Structured text is parsed in the update that shows it

`StructuredText/StructuredText.swift`: `StructuredText` parses its markup in the view update that first shows it, kept in a holder its state does not observe (`ParsedMarkup`, parsed again only when the markup changes). Upstream parsed it in `onChange(of:initial:)`, which runs after that update, so every structured text was first laid out empty (a table or a formula at 0 points) and then again with its blocks. As upstream, a new parser alone does not parse again.

## 31. A fragment's text is styled in the update that shows it

`Internal/InlineText/WithInlineStyle.swift`: the inline style (code, emphasis, strong, strikethrough, links) is applied in the update that first shows the text, kept in a holder its state does not observe (`StyledText`, made again only when the input, the style or the text environment changes). Upstream applied it in `onChange`, so every `TextFragment` was first laid out with no text at all, and the block around it a second time.

## 32. Text and measurements that did not change change no view state

`Internal/TextFragment/TextBuilder.swift`: `proposalChanged` keeps the text when the attachment sizes are the ones it was built with; the container's size reported again set the observed `text` to the same text and drew it again. `StructuredText/Style/Overflow.swift`: the widths that decide whether the content needs the scroll view (`OverflowWidths`) are kept where no view observes them; as state, the first measurements of a table that fits laid it out a second time. `Internal/StructuredText/Table.swift`: the cell spacing preference is set as state only when it differs.

Measured on the iPad simulator (iOS 27.2, Release, `PerformanceBenchmarkTests.testOpeningScrollingAndTypingInALongNote`): with patches 30 to 32 and Graphite's own reading at hand (`LivePreviewNoteReadingModifier.readingAtHand`), a table, a callout or a display formula scrolling in is laid out once in its first frame, where it was laid out four times. Found on the way, and left as it was: `ObsidianTableStyle`'s `tableCellSpacing(horizontal: 1, vertical: 1)` never reaches the table (the preference arrives empty), so tables are spaced by `TableColumnsLayout.defaultCellSpacing` (8 points); making it arrive would change how every table looks.

## 33. A list is laid out at its final height the first time

`Internal/StructuredText/BlockVStack.swift`, `Internal/StructuredText/OrderedList.swift`: a list's items are spaced by the list item spacing read from the environment, where the list puts it (`resolvedListItemSpacing`), instead of from the block spacing preference; upstream read it in `onPreferenceChange`, so the first pass spaced the items by their views' own spacing and a second by the list's (a three-item list 60 points tall, then 68.5). A numbered list's markers are each laid out as wide as the list's largest ordinal's, kept hidden behind the marker, which for the decimal marker (monospaced digits) is the widest: upstream laid each marker out at its own width and lined them up in a second pass, which laid every item's text out again at its new width (twelve wrapped items 528 points tall, then 574.75). The second pass still comes when the markers come out of different widths, as other ordinal markers can. Text of several blocks that is not a list, such as a paragraph followed by a list, took a second pass for the spacing between its blocks until patch 36. Pictures of nine lists (bulleted, numbered to 12, numbered from 8, nested, numbered nested, loose, tasks, after a paragraph) drawn with the old and the new code are the same pixels. Test: `TextualFirstLayoutTests.testAListIsLaidOutAtItsFinalHeightTheFirstTime`, failing for all five of its lists without the patch.

## 34. The reading highlight's frames reported to a receiver, not through a preference

Removed 2026-12-22 with patch 12.

## 41. Each block tells a host where it is drawn

`Sources/Textual/TextBlockFrames.swift` (new), `Internal/StructuredText/BlockContent.swift`, `MarkdownParser/AttributedStringMarkdownParser.swift`: asked to (`marksBlockStartLines`), the parser marks each run with the source line its innermost block starts at (`TextBlockStartLineAttribute`), from the positions Foundation's parser gives the runs, which it then removes, so the runs a text is drawn from stay as they were. A host that puts a `TextBlockFrameReceiver` around the text (`textual.blockFrameReceiver(_:)`) is told, for each block (a paragraph, a heading, a list and each of its items, a quote, a code block, a table, its rows and cells, a rule), its frame in the host's named coordinate space, whether it draws lines of text (not a code block, a table or a rule), and the y of its first baseline, nil when the block goes away. Without a receiver no block measures anything. Graphite keeps the text read on screen where it was when a note switches between Live Preview, the reading view and Source with it (`ReadingPartFrame` in `MarkdownPreview.swift`, `NoteViewSwitchPlacement`): a reading view block of several paragraphs is placed by the paragraph read, and a heading by its baseline, as the views draw a heading's line at different heights. Upstream tells a host nothing of where a block is drawn. Tests: `ViewModeSwitchPlaceMacTests`, `NoteViewModeSwitchTests`.

Remove this vendored copy and return to the upstream package once an upstream release contains equivalents of these changes.

## 35. Attachments zoomed with the host's text

`Sources/Textual/TextEnvironmentValues.swift`, `Sources/Textual/View+Textual.swift`: `TextEnvironmentValues.attachmentScale`, set with `.textual.attachmentScale(_:)` (1 by default), reaches an attachment's `sizeThatFits(_:in:)`, so a host that zooms its text can zoom the pictures inside it without building its text again. Being part of the hashed environment, a new scale lays the text out again. Graphite zooms its notes' pictures inside text with it (HUNT-388).

## 36. Text of several blocks is laid out at its final height the first time

`View+Textual.swift`, `Internal/StructuredText/BlockSpacingKey.swift`, `BlockVStack.swift`, `BlockQuote.swift`, `UnorderedList.swift`, `OrderedList.swift`: `textual.blockSpacing` also sets the spacing as a container value (`textualRequestedBlockSpacing`), which the block stack reads from its subviews in the update that makes them, so each block is spaced from the first pass. A block that requests none gives the union of the spacing its blocks request, as the preference does (`textualContainedBlockSpacing`): the block stack sets it on itself, and a block quote and a list item, whose styles hold their blocks inside views of their own, read their blocks as subviews (`Group(subviews:)`) and set it around the style's view. Upstream spaced the blocks by the `BlockSpacingKey` preference alone, read in `onPreferenceChange`, so text of several blocks that is not a list (a paragraph and a list, a quote of two paragraphs, a heading and its paragraph) was first spaced by its views' own spacing and moved in a second pass (a paragraph and a list in a callout 140.25 points tall, then 153.85). The preference is still read and wins when it differs, as for a style that requests its spacing inside a view of its own, out of the container values' reach. Pictures of 17 texts (quotes, lists, tables, headings, rules, code, formulas and tasks beside paragraphs, alone and in a callout) drawn with the old and the new code are the same pixels. Test: `TextualFirstLayoutTests.testTextOfSeveralBlocksIsLaidOutAtItsFinalHeightTheFirstTime`, failing for seven of its eight texts without the patch (the eighth, a callout of one paragraph, has no block stack).

## 37. Each text's highlight frames kept apart in the receiver

Removed 2026-12-22 with patch 12.

## 38. Lines of a paragraph kept on one line each

`Sources/Textual/TruncatedLines.swift` (new), `Internal/StructuredText/Paragraph.swift`: a paragraph whose runs carry the public `TruncatedLinesAttribute` draws each of its lines (the text between its hard line breaks) as a text fragment of its own, limited to one line and cut with an ellipsis at its end when wider than the paragraph. The fragments stand in a stack spaced by the paragraph's line spacing, so lines that fit take the height one text of those lines takes, each line within a pixel of its place there (a line between others can be rounded to the pixel above, half a point at a scale of 2). Graphite marks the paragraphs whose every line is a note's icon and one link (`ReadingIconLinkLines` in `ReadingLinkIcons.swift`), as Notion keeps its links to pages on one line: in a narrow column, a long link's second line started under the icon. Upstream wraps every paragraph. Tests: `ReadingCoverTests.testAMarkedParagraphKeepsEachLineOnOneLineAndDrawsShortLinesAsOneTextDoes` and `testLinesOfAnIconAndALinkStayOnOneLineAndOtherTextWraps`.

## 39. Runs drawn in a font scaled from their block's

`Sources/Textual/FontScaleAttribute.swift` (new), `Internal/InlineText/WithInlineStyle.swift`: a run carrying the public `FontScaleAttribute` (a factor) is drawn in its own font, or the environment's, scaled by that factor before the inline style is applied, so code or bold text in it builds on the scaled font. Graphite's parser marks text in `<small>`, `<big>`, `<font size>` or a `font-size` style with it (HUNT-399): a parser does not know the font the block is drawn in (a heading, a table cell, the theme's text font), so it cannot set an absolute size, and an absolute system font would drop the vault's text font. The table width probe goes through `WithInlineStyle` too, so a column of small text is measured small. Upstream has no way to scale one run. Tests: `ReadingHTMLTextSizeTests.testSmallCellsDrawATableShorterThanPlainCells`.

## 40. Attachments with controls take their own clicks

`Sources/Textual/Attachment/Attachment.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`: `Attachment` gains `takesItsOwnTouches` (false by default, as upstream), which `AnyAttachment` forwards. Where a text has a link, link tapping covers its fragment with a clear shape and a tap gesture, above the attachments' views, so no view in an attachment of that fragment received a tap or a click. The shape now leaves out the frame of each attachment that takes its own touches (`LinkTapArea`, filled even-odd); a tap on any other attachment, such as an image with its zoom link, still follows its link. The text selection overlays leave such a view out through `textual.excludedFromTextInteraction()`, as for a task's checkbox. Graphite draws an audio file embedded inside text (`![[recording.mp3]]` in a table cell) as a player with this, as Obsidian does. Tests: `UiReadingViewTests.testAClickOnThePlayButtonOfAnAudioPlayerBesideALinkReachesIt`, which fails without the patch.

Remove this vendored copy and return to the upstream package once an upstream release contains equivalents of these changes.

## 42. Less work for each text that appears, and code of plain tokens laid out once

`Internal/TextInteraction/Shared/TextSelectionInteraction.swift`, `TextSelectionModel.swift`, `UIKit/UIKitTextInteractionOverlay.swift`, `UIKit/UITextInteractionView.swift` (`UIKit/UIKitTextLayoutModelUpdater.swift` and `UIKit/UIKitTextSelectionInteraction.swift` removed), `Internal/Highlighter/HighlightedTextFragment.swift`, `Internal/Attachment/WithAttachments.swift`, `Internal/TextFragment/TextFragment.swift`, `Internal/TextFragment/TextBuilder.swift`:

- On iOS a selectable text makes one UIKit view instead of two: the selection overlay (`UIKitTextInteractionOverlay`) also hands the text's layouts to the model from its `updateUIView`, which the hidden `UIKitTextLayoutModelUpdater` did beside it (patch 20). The frames the overlay leaves to scrollable regions and controls (`OverflowFrameKey`) reach the model through `onPreferenceChange` (`TextSelectionModel.exclusionRects`) and are read when a touch comes, where the overlay was made inside a reader of that preference. The Mac keeps both views.
- Code whose tokens are all plain, as a language Prism does not know gives (a fence of `text`), keeps the text it was first shown with: colored with plain tokens only, the same text in the theme's color, every such code block was built and laid out a second time a frame after it scrolled in.
- A text with no picture or custom emoji starts no task to resolve them (`WithAttachments`); a fragment follows the container's size, which sizes attachments, only when it has attachments (`TextFragmentAttachmentSizing`); the builder's cache of texts by attachment sizes is made the first time the sizes change.

Measured on an iPad Pro 11-inch (M5) simulator (Docs/Reading-view-speed-todo.md, section 2), the old and the new code switched run after run in one build, the Mac's load average 6 to 44: the note of code blocks scrolled with 1 and 7 frames late from the main thread's work before (longest work in a frame 19.3 and 21.5 ms), 0 and 0 after (12.0 and 12.8 ms); a reading view heading or paragraph took 2.34 to 2.48 ms of the main thread before, 1.93 to 1.99 ms after, of which the second UIKit view was about 0.2 ms. Three more runs of the new code at load 13 to 45: the code note 0, 0 and 1 of 739 frames late on the iPad and 0 of 777 in each on an iPhone 17 Pro simulator; a block 1.60 to 1.83 ms on the iPad and 1.54 to 1.75 ms on the iPhone. Tests: `AppProjectTextualPatchTests.testCodeOfPlainTokensOnlyIsNotColoredAgain`; the selection's, links', checkboxes', pictures' and code's hosted tests (`ReadingLinkFollowingTests`, `ReadingTasksAndEquationsTests`, `PagePreviewCardHostedTests`, `PictureZoomAndTabHostedTests`, `LivePreviewTableStripsHostedTests`, `CodeHighlightingTests`) and `ReadingSelectionOverlayHostedTests` (one selection view for a text, and a touch on a wide code block reaching its own scroll view).

## 43. Replaced by 45

The selection overlay read a text's layout once more after it changed (HUNT-451). Patch 45 does so for every reading; the test, `CanvasTests.testAPictureOnASelectedCardZoomsByFingerAndTheCardStillMoves`, stays.

## 45. A text that only moves is not laid out again for its selection

`Internal/TextInteraction/UIKit/TextLayoutReader.swift` (new), `Internal/TextInteraction/Shared/TextSelectionInteraction.swift`, `Internal/TextInteraction/Shared/TextSelectionModel.swift`, `Internal/TextInteraction/Shared/TextLayout/LiveTextLayoutCollection.swift`, `Internal/TextInteraction/UIKit/UIKitTextInteractionOverlay.swift`, `Internal/TextInteraction/UIKit/UITextInteractionView.swift`, `StructuredText/StructuredText.swift`, `InlineText/InlineText.swift`, `StructuredText/Style/Overflow.swift`: on iOS. SwiftUI gives a text's layouts (`Text.LayoutKey`) with an anchor for the place of each, so a view that reads them is given new ones in every frame the text moves in: while a note scrolled in the reading view, SwiftUI made the layout of every text on screen again for each frame, a table's once per cell, two thirds of the frame's main-thread time. The layouts are now read when the text appears, when its size or its content changes (`contentMark`) and when a touch, a pointer or Apple Pencil comes onto it, and the reading then ends (`TextSelectionModel.readsLayouts`): with nothing asking for the preference, SwiftUI makes none. In its own coordinates a text is laid out the same wherever it is, so the places are worked out as the layouts are taken (`resolvePlaces()`). `Text.LayoutKey._delay` hands over the preference unread and `_force` reads it, so the text keeps its identity whether it is read or not. A text laid out differently than at the reading before is read once more on the next turn, as patch 43 did: when a picture inside a text arrives, SwiftUI may hand over the layout of a measuring pass last. macOS reads the layouts as before. Numbers: `Docs/Snappiness-iPhone-and-iPad-todo.md`. Tests: `ReadingSelectionOverlayHostedTests`.

## 46. A text without links, attachments or chips reads no layout for them

`Internal/Attachment/AttachmentOverlay.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`, `RoundedRunBackground.swift`: each of the three made a reader of the text's layout and drew nothing where the text has nothing of its kind. The reader alone costs: SwiftUI makes the layout of the text again for it in every frame the text moves in (patch 45). A text without a link, an attachment or a rounded background now gets none of the three. On macOS too, where the selection still reads each text's layout. Tests: `ReadingLinkFollowingTests`, `ReadingTasksAndEquationsTests` and `PictureZoomAndTabHostedTests` for what the three still draw and follow.

## 48. A table that fits measures no hidden copies of its cells

`Internal/StructuredText/TableColumnsLayout.swift`: patch 7 tells how narrow a column can be from a hidden copy of each cell that can wrap, and measured every copy whenever SwiftUI asked for the table's size. The copies are now measured only once a table is offered less width than its widest cells take together, and the layout keeps what it measured (`Cache`): the columns' limits, and the last four arrangements by column widths and spacing. SwiftUI makes a new cache when a cell changes. Tests: `TableLayoutCacheTests`; patch 7's own.

## 12. Links tell a host when the pointer rests on them

`Sources/Textual/TextLinkHovering.swift` (new), `Internal/TextInteraction/Shared/TextLayout/TextLayoutCollection+Geometry.swift`, `Internal/TextInteraction/Shared/TextSelectionModel.swift`, `Internal/TextInteraction/AppKit/AppKitTextInteractionOverlay.swift`, `Internal/TextInteraction/AppKit/NSTextInteractionView.swift`, `Internal/TextInteraction/UIKit/UIKitTextInteractionOverlay.swift`, `Internal/TextInteraction/UIKit/UITextInteractionView.swift`: public `textual.linkHoverAction(_:)` gives selectable text a `TextLinkHoverAction`, told `TextLinkHover.entered(URL, frame:)` when the pointer comes onto a link (the frame of the link's text under the pointer, in the window's own coordinates), `.exited(URL)` when it leaves, and `.pressed(URL, frame:)` when a link is held. Graphite shows its link preview cards with it (Page Preview). `TextLayoutCollection.link(for:)` finds the link under a point and the frame of its run, as `url(for:)` finds the link a click opens. On the Mac, `NSTextInteractionView` follows the pointer with a tracking area while an action is set, and only then; moving between the lines of one link is staying on it. On the iPad, `UITextInteractionView` adds a hover recognizer (a trackpad's or mouse's pointer, and Apple Pencil hovering) and a long press that begins only on a link, while an action is set: the selection's own gestures wait for that press, which receives only touches that start on a link, so holding a link shows its preview instead of selecting its word, and holding other text still selects it. Upstream has no way for a host to know which link the pointer is on.

## 24. Links with a host's own menu and modifier clicks

`Sources/Textual/TextLinkInteractions.swift` (new), `Internal/TextInteraction/AppKit/AppKitTextInteractionOverlay.swift`, `Internal/TextInteraction/AppKit/NSTextInteractionView.swift`, `Internal/TextInteraction/UIKit/UIKitTextInteractionOverlay.swift`, `Internal/TextInteraction/UIKit/UITextInteractionView.swift`: public `textual.linkInteractions(_:)` gives selectable text a `TextLinkInteractions`: the menu items a host gives a link (`TextLinkMenuItem`, a title, an SF Symbol and an action; none for a link the text's own menu serves), and what a tap or click on a link with modifier keys held does (true when the host handled it, so the link is not followed). Graphite gives a picture drawn in text, whose run links to its zoom, "Zoom In", "Open in New Tab" and "Open to the Right", and opens it in a new tab on a Command-click. On the Mac, a secondary click on such a link puts the host's items first in `NSTextInteractionView`'s menu without selecting the word under the pointer; a click passes `event.modifierFlags`. On the iPad, a long press on such a link (the same press that shows a link's preview) and a secondary click of a trackpad or mouse show the host's items as the system's edit menu (`UIEditMenuInteraction`, made the first time it is shown), and a tap passes its recognizer's `modifierFlags`. Upstream has no menu or modifier keys for links.

On the Mac each host item is an `NSMenuItem` whose target runs its action (`TextLinkMenuItemTarget.performLinkMenuItem(_:)`). Until 2026-12-09 that method was `perform(_:)`, and `#selector(perform(_:))` named NSObject's `performSelector:`: AppKit sent the menu item to it as a selector, and none of the host's items did anything when chosen (found while checking HUNT-410 in the Mac app). Tests: `ReadingNoteLinkOpeningTests.testAMacMenuItemOfTheTextRunsItsActionWhenChosen`.

The secondary-click recognizer takes only a pointer's touches (`touch.type == .indirectPointer`): UIKit gives a finger's tap to a tap recognizer whatever its `buttonMaskRequired`, so on the iPad a tap on a picture inside text, whose link has the host's menu, showed that menu instead of zooming (HUNT-382, `PictureZoomAndTabHostedTests.testAFingersTapOnAPictureInsideASentenceZoomsIt`).

## 25. Wide display math scaled to its column on paper

`Sources/Textual/MathProperties.swift`, `Internal/Attachment/MathAttachment.swift`: `MathProperties.wideDisplayMath` says what block math wider than its column does: `.brokenIntoLines` (the default, as before) or `.scaledToFit`, which keeps the formula on one line and scales it down uniformly to the column's width, as a printed page shows a wide picture. The attachment measures as its natural size scaled to the proposed width, and its view draws the formula at its natural size under a scale transform (`ScaledDownToItsFrame`), so its outlines stay vectors. Graphite's PDF export sets it (`ReadingTextPrinting` in `MarkdownPreview.swift`). Broken into lines on paper, a long derivation came apart at odd places (a `\text{using …}` split inside its word, a line overhanging the column's right edge), and a centered formula measured again at the width it had been broken to narrowed, drawing after drawing, into a column of fragments a few symbols wide. Upstream has no such choice. Test: `NotePDFFormulasAndEmbedsTests.testAWideDisplayFormulaIsScaledOntoOneLineInsideTheColumn`, reading the printed page's pixels.

## 44. Copied text keeps its line breaks, and a host says what its links are in a copy

`Sources/Textual/TextCopiedLink.swift` (new), `Internal/Formatting/Formatter.swift`, `Formatter+HTML.swift`, `Formatter+PlainText.swift`, `TransferableText.swift`, `Internal/TextInteraction/AppKit/AppKitTextInteractionOverlay.swift`, `AppKit/NSTextInteractionView.swift`, `UIKit/UIKitTextInteractionOverlay.swift`, `UIKit/UITextInteractionView.swift`, `UIKit/TextActivityItemSource.swift`:

- A line break inside a paragraph is a line break in the plain text of a copy; upstream writes a space, so the lines of a poem or an address ran together (the HTML had them right).
- Public `textual.copiedLinks(_:)` gives selectable text a `TextCopiedLink.Resolver`, asked for each link of a copy or a share: its address, the name of a note (`<a class="internal-link" data-href="…">`, as Obsidian writes one), no link, or another text. Without one, links are copied with their addresses, as upstream. Graphite's links to notes, tags, footnotes and zoomed pictures have `graphite://open?…` addresses that mean nothing elsewhere (`GraphiteOpenLink.copiedLink(for:)`).

Tests: `ReadingNoteLinkOpeningTests.testACopyNamesNotesAndKeepsTheLinesOfAParagraph`.

## 47. The links of a formula

`Sources/Textual/Attachment/Attachment.swift` (`AttachmentLink`, `hasLinks`, `links(in:environment:)`), `Internal/Attachment/AttachmentAttribute.swift`, `MathAttachment.swift`, `Internal/TextFragment/TextBuilder.swift`, `TextFragment.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`, `TextLayout/TextLayoutCollection.swift`, `TextLayoutCollection+Geometry.swift`, `LiveTextLayoutCollection.swift`, `DisplayMathRendering.swift`, `InlineMathRendering.swift`: an attachment may have links over parts of itself, and a formula has those of its `\href` commands (patch 26 of SwiftUIMath). A click, a hover and a menu find them as they find the links of text, and following one goes through `openURL`. As in Obsidian, only `http`, `https` and `file` addresses are links. `DisplayMathView`, which is no attachment, lays buttons over its links. For VoiceOver, `Internal/Attachment/AttachmentView.swift` puts an element with the address as its label over each link of an attachment, and `DisplayMathRendering.linkAddresses(in:fontSize:)` names the addresses to a host whose formula is one element, as a numbered equation is. Upstream's attachments are pictures with one link at most, that of the text around them.

Tests: `AppProjectTextualPatchTests.testAnHrefIsALinkOverThePartOfTheFormulaItIs`, `testOnlyWebPagesAndFilesAreLinksOfAFormula`, `testTheLinkOfAFormulaScaledToItsColumnIsScaledWithIt`, `testTheAddressesOfAFormulaAreNamedInOrder`.

## 49. Several texts that Select All takes as one

`Sources/Textual/TextGroupSelection.swift` (new), `Internal/TextInteraction/AppKit/AppKitTextGroupSelection.swift` (new), `AppKit/AppKitTextSelectionView.swift`, `AppKit/NSTextInteractionView.swift`, `Internal/TextInteraction/Shared/TextSelectionCoordinator.swift`, `TextSelectionModel.swift`, `Internal/Attachment/AttachmentView.swift`: a host that shows a document as many texts puts `textual.selectsAllTexts(copying:)` around them. On the Mac, Select All in one of them then selects them all, those a lazy stack has not made yet too: the group's coordinator knows it, and each text draws all its lines as selected. The keyboard goes to a view of the group's own, as the text it was in may be scrolled away, and a copy asks the host for the whole text (`CopiedText`). A click in a text, a new selection or the keyboard given to anything else ends it. `textual.excludedFromSelectAll()` leaves texts out, and `textual.selectedWithAllTexts()` dims a view that is no such text but is copied with them, as a numbered equation. The menu offers Copy alone while the group is selected. A copy clears the pasteboard at once and writes the text when the host has made it, so a paste that comes too soon does not paste what was copied before. Upstream's Select All ends at the text it was chosen in. On iOS these texts offer no Select All, and the texts of a group only share their coordinator (since patch 59; the other modifiers do nothing there).

The texts of a group share one coordinator, so selecting in one ends the selection in another, which was still drawn though only the last one was copied. The menu's Share and Copy have the text clicked as their target: a right click does not move the keyboard, and the items went to the text that has it, whose selection had just ended. The coordinator leaves models without a selection alone, and takes out those that are gone only once their number has doubled.

Tests: `ReadingSelectAllTests`.

## 50. The keys that scroll, from a text

`Sources/Textual/Internal/TextInteraction/AppKit/AppKitKeyboardScrolling.swift` (new), `NSTextInteractionView.swift`, `AppKitTextGroupSelection.swift`: on the Mac, the up and down arrows, Space, Page Up, Page Down, Home, End and their Command forms scroll the nearest scroll view around the text that has the keyboard, or around the group of patch 49. SwiftUI's scroll view answers none of AppKit's scrolling commands, so after a click in a text these keys only sounded an alert. A lazy stack takes a text away once it is scrolled out of sight, and the keyboard was left with nobody: the group's view takes it then, unless something else has it. The keys that extend a selection are as they were.

SwiftUI sets the offset it was last asked for once more, over the first scroll that code makes in the scroll view after it: Home did nothing after a link to a heading. A key lays the window out and scrolls again when its scroll was undone so. It also tells of a live scroll, so that SwiftUI's scroll phase becomes `interacting` as for a wheel, and a host's jump that still makes sure of its heading gives way.

Tests: `ReadingSelectAllTests.testTheKeysThatScrollDoSoFromATextAndFromTheWholeNote`, `ReadingViewStartingPlaceTests.testTheKeysThatScrollWorkAtAnyTimeAfterALinkToAHeading`.

## 51. The text of a code block

`Sources/Textual/StructuredText/Style/CodeBlockProxy.swift`: public `text` gives a code block style the code as it is written, without the fences. Upstream's `copyToPasteboard()` writes the pasteboard itself, and a block inside a list with the list's marker and indentation. Graphite's Copy button uses it (`ReadingCodeCopyButton`).

Tests: `ReadingCodeCopyButtonTests`.

## 52. A box in its own colors

`Sources/Textual/Internal/Attachment/MathAttachment.swift` (`hasColors(_:)`), `DisplayMathRendering.swift`: a formula with a `\bbox` is drawn with the formula's own colors, as one with `\color` or `\textcolor` is. `\bbox[yellow]{x}` alone was drawn without its background, and the border of `\bbox[border: 1px solid red]{x}` in the text color.

Tests: `FormulasDrawnAsMathJaxTests.testABoxWithoutAColorCommandIsDrawnInItsColors`.

## 53. A selection follows the text

`Sources/Textual/Internal/TextInteraction/Shared/TextLayout/LiveTextLayoutCollection.swift`, `TextLayoutCollection+Positioning.swift`, `Internal/TextFragment/TextFragment.swift`:

- A line's runs, and the slices of a run, are in the order of the text. SwiftUI gives them from left to right, while positions, ranges and the drawing of a selection take a later one for later text, so a selection in Arabic or Hebrew was drawn with no width and copied nothing, and double-clicking a word stopped Debug builds on the assert of `TextRange`. Lines without such text are not sorted.
- A text is a fragment when its first line *with text* says so. Code that begins with an empty line could not be selected, and a copy left it out.
- The empty line after a last line break has the place its line fragment names. It had the place of the first character of the line before it, so a copy of the whole block ended there.
- The word before the start of a block is looked for from the end of the block before it; a last word of one letter was passed over.

Tests: `ReadingSelectionTextTests.testTextFromRightToLeftIsSelectedAndCopied`, `testEmptyLinesAtTheEdgesKeepTheTextWhole`, `testTheWordBeforeAParagraphMayBeOneLetter`.

## 54. A copy keeps empty cells, and a formula it begins in

`Sources/Textual/Internal/Formatting/Formatter.swift` and `Internal/Attachment/MathAttachment.swift` (`wholeFormula`):

- A copied table has every cell in the column its presentation intent names. An empty cell has no run (patch 8), so the values after it were copied under the heading to their left, in the HTML and in the plain text. A selection within one row has only the columns it goes over.
- A formula drawn in pieces (patch 21) is copied by its first piece. A selection that begins at a later piece now copies the formula too; it was left out.

Tests: `ReadingSelectionTextTests.testACopiedTableKeepsItsEmptyCells`, `testASelectionThatBeginsInsideAFormulaCopiesIt`.

## 55. A copy has a link in one piece, and a formula as it is written

`Sources/Textual/Internal/Formatting/Formatter.swift` (`StyledInlineNode`): the runs of one link, or of one style, are written inside it once, the style that goes over the most runs outermost. Each run was written by itself, so a link that holds code or a formula was copied as several links side by side. Runs of code side by side are one piece of code: text read aloud has attributes of its own for each word.

`Sources/Textual/MarkdownParser/SyntaxExtension.swift` (`math(drawnAs:)`), `Internal/Attachment/MathAttachment.swift` (`writtenFormula`): a host that draws a formula from other LaTeX than was written gives the function that makes it. The text keeps what was written, and a copy has that. Upstream has one LaTeX for both.

Tests: `ReadingSelectionTextTests.testALinkOrBoldTextIsCopiedInOnePiece`, `testCodeWithAttributesInItIsCopiedInOnePiece`, `testAFormulaIsCopiedAsItIsWritten`.

## 56. A line may end at a star after a command

`Sources/Textual/Internal/Attachment/InlineMathLineBreaks.swift` (`commandsWithAStar`): the star of `2\pi*r` is an operator a line may end after. It was read as part of the command's name, as the star of `\operatorname*` is.

Tests: `AppProjectTextualPatchTests.testInlineMathBreaksAfterOperatorsAndRelationsAtItsOuterLevelOnly`.

## 57. Formulas that end in a line break, and formulas too large for a picture

`Sources/Textual/Internal/MarkdownParser/PatternTokenizer.swift` (`mathInline`): a backslash takes the character after it, so `$a\\$` is a formula that ends in `\\`. It was shown as source, as the last backslash was taken for one that escapes the dollar.

`Sources/Textual/InlineMathRendering.swift` (`maximumPictureArea`): `metrics(for:fontSize:)` is nil for a formula of more than four million square points, which only a `\rule`, a `\raise` or a `\hspace` of hundreds of em makes. Its picture would take gigabytes.

Tests: `AppProjectTextualPatchTests.testInlineMathNeedsNoSpaceInsideTheDollarsAndNoDigitAfterTheClosingOne`, `FormulasDrawnAsMathJaxTests.testHugeLengthsNeitherStopTheAppNorFillTheMemory`.

## 58. A text that only moves is not laid out again for its links and backgrounds

`Sources/Textual/Internal/TextFragment/KeptTextLayout.swift` (new), `TextFragment.swift`, `TextBuilder.swift` (`buildCount`), `RoundedRunBackground.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift`: patch 45 for a text with a link, a tag or inline code, on macOS too. The area that takes taps on links and the rounded backgrounds each read the text's layout through `Text.LayoutKey`, whose anchor changes in every frame the text moves in, so the layout was made again, and what is drawn from it, in every frame of a scroll and of a canvas being moved. `KeptTextLayoutReader` draws from the layout as it is read, and from the kept one once two readings agree, or after the third. The first reading ends when the text's size and type have rested for 150 ms: ending it at once drew a text twice at each width of a resize, which took up to twice as long on the iPhone. It reads again when the text's builder, its size, its font, its alignment or the screen's scale changes (`KeptTextLayout.State`). A text with an attachment, as a formula or a picture, still reads its layout for `AttachmentOverlay`.

Numbers: `Docs/Snappiness-iPhone-and-iPad-todo.md`. Tests: `KeptTextLayoutHostedTests`.

## 59. A host's items in the menu of selected text

`Sources/Textual/TextSelectionMenu.swift` (new; `selectionMenu(_:)`), `Internal/TextInteraction/UIKit/UITextInteractionView+UITextInput.swift` (`editMenu(for:suggestedActions:)`), `Internal/TextInteraction/AppKit/NSTextInteractionView.swift` (`makeContextMenu`) and the two overlays: a host is told of the selection with the text before and after it as the menu opens, and its items stand after Copy. Without a host's menu, or with no items from it, both menus are as before. Graphite highlights and formats the note from there, and ends the selection then (`TextSelectionInText.endSelection`).

On iOS each text also kept its own selection: two paragraphs could be selected at once, and a tap beside the texts ended neither. The texts of a group now share one coordinator there too (`SharedTextSelection` in `TextGroupSelection.swift`), and `UIKit/SelectionEndingTap.swift` (new) ends a selection at a tap elsewhere in the document.

Tests: `ReadingTasksAndEquationsTests.testSelectedTextIsHighlightedAndFormattedFromItsMenu`.

## 60. On the Mac too, a text that only moves is not laid out again for its selection

`Internal/TextInteraction/Shared/TextLayoutReader.swift` (from `UIKit`), `Internal/TextInteraction/Shared/TextSelectionInteraction.swift`, `Internal/TextInteraction/Shared/TextSelectionBackground.swift`, `Internal/TextInteraction/AppKit/AppKitTextSelectionInteraction.swift`, `Internal/TextInteraction/AppKit/AppKitTextInteractionOverlay.swift`, `Internal/TextInteraction/AppKit/NSTextInteractionView.swift`, `Internal/StructuredText/TableRowsOnDemand.swift`; `AppKitTextLayoutModelUpdater.swift` is gone, and `View+TextLayoutCollection.swift` is used by Graphite's tests alone: patch 45 for macOS. Two views read each text's layouts in every frame the text moved in: the hidden view that handed them to the selection model, and the background of every fragment, which draws the selection, with nothing selected too. The model now reads the layouts through `TextLayoutReader`, as on iOS: when the text appears, once it has rested for a tenth of a second after its size or content changed (`readLayoutsOnceAtRest()`: while a window is resized every text changes its size in each frame), when the pointer comes onto it and when it is clicked. A text with a selection reads them at once. A fragment reads its own layout only while text of its model, or every text of its group (patch 49), is selected. The frames of scrollable regions reach the model as they change, as in patch 42. Tests: `ReadingSelectionMacTests`; for iOS, `ReadingSelectionOverlayHostedTests`.

## 61. A text's inline formulas are one shape

`Sources/Textual/Internal/Attachment/PlainInlineFormulas.swift` (new), `AttachmentOverlay.swift`, `MathAttachment.swift` (`font(in:)`), `Internal/TextFragment/TextFragment.swift`: the formulas in a text's lines that set no color and have no link are drawn as one shape in the text's color, from the layout patch 58 keeps. As attachments each was a view with about six more in it, and SwiftUI placed all of them again in every frame the text moved in. Block formulas, which scale or wrap, colored formulas, formulas with links and other attachments stay views (patch 19). Each formula is in the middle of its room in the line, as its view was.

Numbers: `Docs/Snappiness-iPhone-and-iPad-todo.md`. Tests: `KeptTextLayoutHostedTests.testPlainFormulasAreDrawnTogetherAsTheyWereAlone`, `AppProjectTextualPatchTests.testOnlyPlainFormulasInALineAreDrawnTogether`.

## 62. Formulas and attachments start no graphics renderer

`Sources/Textual/InlineMathRendering.swift`, `Internal/TextFragment/TextBuilder.swift`: SwiftUI resolves `ImageRenderer` and `Image(size:renderer:)` through RenderBox, which starts a Metal device for the first of them: on the Mac about 200 MB for a second when a note with one formula opened, and part of it stayed. `InlineMathRendering.image(for:fontSize:color:scale:)` draws with `Math.image` (patch 29 of SwiftUIMath) and takes a `CGColor`. The empty picture that keeps an attachment's room in its line is, on the Mac, a template picture without pixels (`Image.emptyPlaceholder(size:)`), of the same size to the half point. It was a clear mask of one bit for each pixel, which Core Graphics read and painted whenever the text was drawn, and which gave the text a layer of two bytes a pixel instead of one.

Tests: `AppProjectTextualPatchTests.testAFormulaDrawnOnTheProcessorIsThePictureSwiftUIMade`, `testTheRoomOfAnAttachmentIsTheSameWithoutTheRenderer`.

## 63. A formula keeps its order in text from right to left

`Sources/Textual/Internal/TextFragment/FormulaDirectionIsolate.swift` (new), `TextBuilder.swift`, `Internal/Attachment/MathAttachment.swift` (`AnyAttachment.isMathematics`), `Internal/TextInteraction/Shared/TextLayout/TextLayoutCollection+AttributedStringAccess.swift`: the pieces of a formula (patch 21) are placeholders without a direction, so among Arabic or Hebrew words they were laid out from right to left, and `$x^2 + 1$` read "1 x² +". Unicode's isolates (U+2066 and U+2069) around the pieces keep them from left to right, over a line's end too. They are written only into text that has letters from right to left and a formula in pieces, and a selection's text leaves them out.

Test: `ReadingSelectionTextTests.testAFormulaAmongWordsFromRightToLeftIsDrawnFromLeftToRight`.

## 64. Each block stands on the side its first letter is read from

`Sources/Textual/Internal/StructuredText/BlockDirection.swift` (new), `BlockContent.swift`, `BlockQuote.swift`, `Paragraph.swift`, `OrderedList.swift`, `UnorderedList.swift`, `Table.swift`, `TableCell.swift` beside it, `StructuredText/StructuredText.swift`: a paragraph, a heading, a list item, a quote, a table and a cell are laid out in the direction of their first letter, as a Web page does with `dir="auto"`, so an Arabic or Hebrew block has its marker, bar and indentation at the right, and a table its first column. Each line of a paragraph takes its own side. A block without a letter keeps the side of the block around it; code and formulas run from left to right. Upstream lays everything out in the direction of the app. A text without a byte that such letters are written with, in a view that runs from left to right, is given no direction and laid out as before.

`Sources/Textual/View+Textual.swift`, `RoundedRunBackground.swift`, `Internal/Attachment/AttachmentOverlay.swift`, `Internal/TextInteraction/Shared/TextLinkInteraction.swift` and `TextSelectionBackground.swift`: what is drawn or hit at the places a text's layout names is laid out from the left (`placedFromTheLeft`), as those places are told from the left also in a block that runs from the right.

`Sources/Textual/StructuredText/Style/TableLayout.swift`: `runsRightToLeft`, and the lines between columns whose first is the rightmost. `Internal/TextInteraction/Shared/TextLayout/TextLayoutCollection+Geometry.swift`: a selection extended up or down keeps its place in a text that begins further in.

`Internal/StructuredText/TableCell.swift` (`FiniteTextWidth`), `TableCellWidthProbe.swift`: SwiftUI tells an infinite width for a text from right to left with an empty line, such as a cell with `<br>` alone, and the table ended the app. Such a text is asked again with a width, and several spaces between words are one break in the copy that tells how narrow a cell can be.

`Internal/TextFragment/KeptTextLayout.swift`: what patches 58 and 61 draw from a kept layout is placed from the left too.

Tests: `ReadingTextDirectionTests`, `KeptTextLayoutHostedTests.testPlainFormulasStandInTheirRoomInTextFromRightToLeft`, `LivePreviewTableInWindowTests.testATableFromRightToLeftIsEditedWhereItsCellsAreDrawn`.

## 65. A list inside many others keeps room for its words

`Sources/Textual/Internal/StructuredText/BlockVStack.swift` (`minimumWidth`), `OrderedList.swift`, `UnorderedList.swift`: a list inside an item of another is laid out at least eight ems wide. Where the indentation of the lists around it leaves less, it reaches back over that indentation and still ends where they end, so its words stay whole and inside the text. Upstream wrapped them letter by letter, and gave a list with no width left no size, which threw the lists around it out of place: on an iPhone from about the twelfth level, on a Mac from about the twentieth. A list with room is laid out as before, and so is one measured without a width to fit, as in a footnote's row.

Tests: `ReadingDeepListTests`.

## 66. The menu of a text ends with what the view around it offers

`Sources/Textual/TextLinkInteractions.swift` (`textMenuItems`), `Internal/TextInteraction/AppKit/NSTextInteractionView.swift`: the text answers a secondary click on the Mac, so a view around it cannot offer its own menu there. A callout of Live Preview had Edit Source on its title and around its text, and not on the text.

Test: `RenderedBlockTextMenuTests.testTheTextOfACalloutOffersItsSourceAsTheRestOfItDoes`.

## 67. A big table makes only the rows near the visible part

`Sources/Textual/Internal/StructuredText/Table.swift`, `TableCell.swift`, `TableRows.swift`, `TableRowsOnDemand.swift`, `TableCellMeasurement.swift`, `TableVisibleArea.swift`, `TableTexts.swift` (the last five are new), `StructuredText/Style/TableLayout.swift`: a table of more than 60 rows, in a view that asks for it with `.textual.tableRowsOnDemand()`, makes the views of the rows near the visible part and lets go of those far from it. Upstream makes a view for every cell at once: 1,000 rows of four cells stopped the main thread for several seconds and kept about 0.9 GB. The widths of the columns and the heights of the rows are measured first, from the cells' texts and without views, and `TableColumnsLayout` shares the width out from them as it does from views. The table's frame is as large as the whole table, and the rows are laid over it, so that a row made or let go never lays out what is around the table. A row that comes out with another height than was measured corrects it. `StructuredText.tablesMoved(in:)` tells the tables that a host moved them without scrolling. The row of the cell being edited keeps its views.

`Internal/TextInteraction/Shared/TextLayout/BigTableTextLayouts.swift` (new), `TextLayoutCollection.swift`, `TextLayoutCollection+Geometry.swift`, `LiveTextLayoutCollection.swift`, `TextSelectionInteraction.swift`, `Internal/TextFragment/TextFragment.swift`, `Internal/InlineText/WithInlineStyle.swift`: a selection and a copy include the texts of rows without views, at the places the rows have. These texts have the isolates of patch 63 too, so that a selection is at the same letters in both.

`Internal/TextInteraction/Shared/HeldTextPosition.swift` (new), `TextSelectionModel.swift`, `TextLayoutCollection+Positioning.swift`, `NSTextInteractionView.swift`, and on iPhone and iPad `TextPositionBox.swift`, `TextRangeBox.swift`, `UITextInteractionView+UITextInput.swift`, `UITextInteractionView+UITextInputTokenizer.swift`: a selection, a drag and UIKit keep a place by its character, as a cell that loses its views has other lines and runs than before; a place kept by line and run ended the app.

`Internal/MarkdownParser/PatternProcessor.swift`, `PatternTokenizer.swift`: a text without the character a pattern begins with is not searched for the pattern, and what no pattern matched is copied in one piece. Each cell's text went through this in small steps, which was most of the time left once the views were gone.

`TableCell.swift` (`FiniteTextWidth`), `TableCellWidthProbe.swift`: for tables of any size, a cell with an empty line in a table from right to left has a width, where SwiftUI told an infinite one and the app ended, and several breaks in a row count as one when the narrowest width of a cell is looked for, or such a column never wrapped.

Tables of 60 rows or fewer, and every table of a view that does not ask for it, are made as before otherwise.

Tests: `BigTableRowsTests`, `BigTableInNoteTests`.

## 68. A big table that comes back into view makes the rows it shows

`Sources/Textual/Internal/StructuredText/TableRows.swift`, `TableRowsOnDemand.swift`: over patch 67. SwiftUI lets a table go that is scrolled well out of view, and makes it again, at times twice, as it comes back. Each time all its cells were measured and its first 30 rows made in one frame. A table now begins with 8 rows and makes those the scroll view shows in the same update (`makeFirstRows(in:)`). Where SwiftUI does not know the scroll view, it makes 30 as before. Where SwiftUI says that all of the table shows, as it does of one made again while the text scrolls, it makes the rows of the table it takes the place of, or 30 where there is none, until the platform view behind the table tells which part does. The cells measured for the last table of 4,000 different cells or fewer are remembered, and a table with the same cells in the same surroundings does not measure them again.

Tests: `BigTableRowsTests`.

## 69. A formula is copied as it was written, not as it was prepared

`Sources/Textual/MarkdownParser/SyntaxExtension.swift` (`math(drawnAs:writtenAs:)`): over patch 55. A formula that uses a macro defined in an earlier formula of its note reaches the parser with what the macro stands for beside what the note writes, and `writtenAs` tells which of the two a copy of the text has. Without it a formula is copied as the text has it, as before.

Test: `FormulaDefinitionsReadingViewTests.testACopyHasTheFormulaAsItIsWritten`.

## 70. A small table is measured without hidden copies of its cells

`Sources/Textual/Internal/StructuredText/TableNarrowestWidths.swift` (new), `Table.swift`, `TableColumnsLayout.swift`, `TableRows.swift`, `TableRowsOnDemand.swift`: over patches 7, 48 and 67. A table learned how narrow its columns can be from a hidden copy of every cell that can wrap. Patch 48 stopped measuring the copies of a table that fits, but SwiftUI still made them, a second set of views for the table. A table of 60 rows or fewer now measures the texts without views, as patch 67 does for a big one, and only when it is offered less width than its cells take on one line. It does so where the host asks for `tableRowsOnDemand`, so not in print, and not in a table with a picture that fits its column, whose cells need copies in any case. Where the cells cannot be measured, the hidden copies are made as before.

Tests: `SmallTableWidthsTests`, `TableLayoutCacheTests`, `BigTableRowsTests`.

## 71. The attachments of a text have their column's width the first time

`Internal/TextFragment/ExpectedTextWidth.swift` (new), `Internal/TextFragment/TextFragment.swift`: a text's attachments were first given no width to fit, so a picture was as wide as it is decoded, and were sized for the container only after that layout had told its width. Two photos on a line of the reading view were 2,754 points tall and then 1,161, and again when the photos took the places of their placeholders, as new content made a new builder without a width. A host now tells the width of its column (`textual.expectedWidth(of:)`, a `TextColumnWidth` that is not observed, so a window being resized updates no text through it) and what the views between take of it (`textual.expectedWidthInset(by:)`, as a callout's padding). A fragment also keeps the container's width it was last told for content that replaces its own. The container's size still corrects both. Without a host's width the first sizing is as before.

Test: `TextualFirstLayoutTests.testPicturesInALineAreLaidOutAtTheirFinalHeightTheFirstTime`.

## 72. A block that tells where it is drawn is spaced the first time

`Sources/Textual/TextBlockFrames.swift`: over patches 36 and 41. SwiftUI's `onGeometryChange` hides the container values of the view it is on (measured on macOS 27 with a view that sets one). `BlockFrameReporter` had it on each block of the reading view, so the block stack did not see the spacing the block asks for, spaced the blocks by their views and moved them in a second pass, as before patch 36: a paragraph over a line of pictures was 271 points tall and then 283.8. The frame is now read by a clear view in the block's background, which has the block's size and hides nothing.

Test: `TextualFirstLayoutTests.testTextThatTellsWhereItsBlocksAreIsLaidOutAtItsFinalHeightTheFirstTime`.
