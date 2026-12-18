# Text kept in place through a switch of view: TODO

Created: 2026-12-10.

Status: built and tested 2026-12-11 on the Mac, the iPad simulator and the iPhone simulator, and checked by hand on 2026-12-18 on the iPhone simulator, the iPad simulator and in a separate Debug copy of the Mac app (sections 1 and 2). A real iPad and iPhone are not needed: the simulators decide (owner, 2026-12-18).

## Request

Reported 2026-12-10, as extremely annoying, to be fixed as soon as possible: in a Markdown note, switching between Live Preview, Reading and Source moves the text up or down, on the Mac, the iPad and the iPhone. The text being read must stay exactly where it is on screen: the line at the top of the view, and how far into that line the view is scrolled, the same before and after, in both directions and on every platform. The views may differ in small interactive details, but nothing being looked at may jump.

## Why the text moved

Measured with a made-up note of twelve parts (headings, wrapped paragraphs, lists, a picture, formulas, a table, a callout, code and an embedded note, every line marked with a token found on screen), scrolled into a paragraph, under a picture, around a callout and code, a formula, a table, an embedded note, a list, a heading, and to the note's end:

- Each view started at the top of the line of the character at the other's top (`topOfCharacter`, the reading view's start location). The part of that line above the edge was lost, so a line half under the top edge came down whole, and the reading view, which knew only its blocks, put a whole paragraph's start at the top. Moves of 15 to 200 points, 475 at the note's end.
- The views draw a picture, a formula, a table, a callout, an embed and a heading at different heights (Source draws their source as lines), so text after them stood elsewhere.
- In Live Preview, pictures, callouts and other rendered blocks measure their height after the switch: the text placed before moved again by the difference.
- At the note's end the incoming view could not scroll as far down as the other had shown the note, and on the Mac the clip view was read before layout made the text shorter, which put the view 640 points off.
- On the iPhone, the bars' insets changed after the switch and UIKit pulled the offset back into the old content size.
- On the Mac, the editor scrolls under the window's bar without an inset and the reading view with one: the top edge each view measured from differed by the bar's height.

## 1. Keep the text read still through every switch

Issue: [#367](https://github.com/Graphite-Note/Graphite/issues/367)

- [x] Each view tells where runs of the note are drawn on screen and the incoming view keeps the first one read that is text in both views still: by its first baseline when it shows, else by the part of it above the top edge. Done 2026-12-11: `NoteViewSwitchPlacement` (Core), `EditorSwitchSpans`, the reading view's part frames from the vendored Textual (patch 41), `NoteViewStart.shownText` between the reading view and the editor, `keepingShownText` for Live Preview and Source. Tests: `NoteViewSwitchPlacementTests` (9).
- [x] The Mac: the editor measures from the bottom of the window's bar, lays out before it reads its top edge, adds room below the note's end when the other view showed the end higher, and holds the text for a second while rendered blocks measure their height (`EditorShownTextHold`). Done 2026-12-11. Tests: `ViewModeSwitchPlaceMacTests` (9: a paragraph partly under the top, a heading, a list, text under a picture, around a formula, a table, an embedded note, a callout and code, and the note scrolled to its end. Live Preview to Reading and back, to Source and back, Reading to Source and back, read from the window's pixels, 3 points allowed). All 9 fail on the old code (49 failures).
- [x] The iPad and the iPhone: the same placement in three passes of layout, room added below the note's end, the held text placed again when the phone's bars change the insets. Done 2026-12-11. Tests: hosted `ViewModeSwitchPlaceHostedTests` (4: a paragraph partly under the top, text under a picture, around a callout and code, the note's end), passed on iPad Pro 13-inch (M5) and iPhone 17 Pro simulators, iOS 27.2.
- [x] Checked by hand on an iPhone 17 Pro simulator (iOS 27.2) with the made-up vault, scrolled to the second part. Done 2026-12-11: Live Preview to Source and back moved nothing on screen, every line on the same pixel row. Live Preview to Reading and back kept the line read at the top on its row, and the lines below it moved by the views' different spacing, the next heading about 23 points (see Decisions).
- [x] Checked by hand in a separate Debug copy of the Mac app (own bundle ID, ad hoc signed, the made-up vault `SwitchPlace`, a long note of 12 parts with pictures, formulas, tables, callouts and code). Done 2026-12-18: Live Preview, Reading and Source switched by clicking the toolbar's buttons in every direction, with the note scrolled under a picture, into the middle (Part 05) and to its end; the line at the top stayed on the same row (Live Preview and Source to the pixel, Reading within 2 points; the lines below it moved by the views' spacing, as in Decisions). Pictures of the window before and after each switch were compared. At the note's end the first Live Preview picture was taken right after the scroll bar was set and differed by 6 points from the later ones, which were stable through Live Preview to Reading and back.

Decisions:

- One run is kept still, the first one read below the top edge. The views space paragraphs differently (Source shows the blank lines, the reading view its margins), so lines further down can stand a few points from where they were. Making every line stay would mean the views drawing the same spacing.
- A run of which less than 14 points shows under the top edge, or a single line more than a third of which is above it, is not the line read: the next one is kept.
- Text is kept rather than a picture, a formula or a table, which Source draws as its source and the reading view a few points smaller.
- The Mac test takes a line cut by the top edge and the line below it as the line read, one of which must stay. The line below is the next row of text, not the next token: a paragraph's last line holds several (K148g and K148z), and taking two tokens of one row failed `testTextAroundACalloutAndCodeAtTheTopStaysThrough` every run from 2026-12-14, while the view kept K149, the line below, within 3 points (`ViewModeSwitchPlaceMacTests.markersOfLinesRead`).
- A code block's fence, ``` or ~~~, is markup, not text kept still: Live Preview draws the opening fence 23 points tall with its baseline at 22 and the closing one 9 points, where Source draws a 17-point line, so keeping a fence still between Live Preview and Source moved the code line 4 points and the paragraph after the block 15.7 (`EditorSwitchSpans.isCodeFence`, 2026-12-14). It showed only when an earlier test of the class had filled the editor's measured block heights, which left the second callout's fence first on screen.

## 2. Check on a real iPad and iPhone

Issue: [#368](https://github.com/Graphite-Note/Graphite/issues/368)

- [x] Switch between the three views on an iPad and an iPhone, in a long note with pictures, formulas and tables, scrolled to its middle and to its end, and see that the line read stays. Done 2026-12-18 in simulators, not on a real device (the owner decided the simulators are enough): iPhone 17 Pro and iPad Pro 13-inch (M5), iOS 27.2, own simulators, the made-up vault, the three views tapped in the note's toolbar in every order, at the middle (Part 05), around a table and a callout (Part 06) and at the end. The line at the top stayed on its row (positions read from the screenshots by text recognition: iPad Reading 2 pixels off at 2.17 pixels per point, Live Preview and Source equal). At the iPad's end, Source to Live Preview kept the code line still (2 pixels) and the paragraph under the code block stood 11 points higher, because Live Preview draws a code block with other spacing than Source; one run is kept (Decisions). Screenshots of each step were sent to the owner.
