# Any colour wherever a colour is chosen: TODO

Created: 2026-12-11.

Status: sections 1 to 9 done. Section 9 held the checks in the running Mac app, made on 2026-12-19 in a separate Debug copy, which found that choosing a colour in the colour panel froze a note on the Mac (fixed). The text tool's buttons on the iPad's fixed Pencil bar, an older fault found while checking section 4, take taps again since 2026-12-11.

## Request

Reported 2026-12-11: Graphite offers "a bunch of colors, but we don't have the entire palette. Like we're limited to a bunch of palettes." Any colour must be choosable everywhere the app lets a colour be picked, on the iPhone, the iPad and the Mac. Where only presets exist, the system colour picker joins them (`UIColorPickerViewController` on iOS, `NSColorPanel` on the Mac). It is found at a glance: a visible rainbow swatch with a plus, or an Other Color… item, at the end of each row of presets, not only behind a second tap. A colour picked is kept as a swatch, shared across the app where that makes sense, and stored where today's colours are.

## Audit of 2026-12-11 (main b422cf82)

Places with a full picker already:

| Place | Platforms | Way in |
| --- | --- | --- |
| Pen and highlighter of the Pencil bar | iPhone, iPad | Other Color well (rainbow), the plus (saves the ink's colour, else opens the picker), a second tap on the chosen colour |
| PencilKit's floating tool picker | iPad | Apple's own picker |
| Settings › Colors (favorite and highlighter colours) | all | a colour well on each row |
| Accent colour, Settings › Appearance | all | Custom Color well |
| Note text colour | iPhone | Aa panel and Format › Color: Other Color…, Add to Favorites |
| PDF text marks (highlight, underline, strikethrough) | all | Other Color… in the mark menus, "+" beside the text highlighter, the Mac row's colour panel button; picks saved with the text-mark colours |
| PDF Draw tool, shapes, text box colour | Mac | colour panel button or Other Color… |
| PDF text box colour (popover) | iPhone, iPad | a colour well |
| Canvas cards, groups, connections | all | a Custom Color well with an Apply button |
| Graph colour groups | all | a colour well per group |
| Folder icon maker background | all | a colour well |

Places with presets only, or a weaker path than another platform:

| Place | Platforms | Presets |
| --- | --- | --- |
| Note text colour (Format › Color, right-click, iPad edit menu) | iPad, Mac | the favorite colours |
| Lasso selection recolour | iPhone, iPad | black and the favorite colours |
| Pencil squeeze palette | iPad | black and six favorites, or the highlighter's |
| PDF text box colour on the compact bar, text box fill | all | favorites; five light fills |
| Selected PDF shape's border and fill | iPhone, iPad | black and the favorite colours |
| PDF notes | Mac | Preview's five colours |
| Folder colour | all | Finder's seven tag colours |
| Property Select and Status choices | all | Notion's nine colours |
| Notebook cover | all | eight colours |
| Notebook paper colour | all | white, ivory, yellow, gray |
| Drawing background, paper line colour | all | named colours |
| Presentation fading ink | iPhone, iPad | red, blue, green, orange |

The pen bar's picker was easy to miss only on a folded bar, where Other Color sits behind More; its plus and rainbow well are visible on the full bar.

## 1. One way to any colour

Issue: [#383](https://github.com/Graphite-Note/Graphite/issues/383)

- [x] `OtherColorSwatch`: a rainbow ring with a plus, drawn as the system's colour well is, that ends a row of presets and opens the system colour picker: a popover pointing at it on iOS (a sheet in a compact width), the colour panel on the Mac. `OtherColorPicker` (iOS) hands back the last colour picked once, when it closes, so a choice is one change and one undo step; it replaces the iPhone's `TextColorPicker`. The Mac's panel hands back a colour when the pointer lets go (`MacMarkupColorPanel`).
  Done 2026-12-11: `OtherColorPicker.swift`. Where SwiftUI leaves the swatch's anchor out of the window (seen with the swatch as a hosting controller's whole view), the picker opens as a sheet over the key window. Tests: `OtherColorPickerHostedTests` (4: a popover hands back the last colour once on a tap outside, nothing when none was picked, a sheet's close button and dismissal hand it back once, the swatch opens the picker titled without its ellipsis). Checked with real taps on an own iPad Pro 11-inch (M5) simulator (popover pointing at the swatch) and iPhone 17 Pro simulator (sheet with its close button).
- [x] Colours picked are kept as swatches with the favorite colours of Settings › Colors where a row lists them (the canvas, the PDF Draw tool, shapes and text box colour, the iPad's shape menu), through `FavoriteColorEditing.adding` and `PDFMarkupRowColors.keeping`, so the Pencil bar, the notes' Color menus and the canvas offer them again. Note text keeps the iPhone's model asked for on 2026-12-03: Other Color… colours once, Add to Favorites keeps the colour.
  Done 2026-12-11: tests `FullColourChoiceTests` (the PDF rows keep a colour once, black and listed colours unchanged; the canvas offers favourites once), `PDFShapeEditingHostedTests.testOtherColorGivesTheBorderAnyColourAsOneStepAndKeepsIt`. Checked on both simulators: a colour picked on the canvas joined the favourites (`GraphiteColorPalette`).

## 2. Note text colour on the iPad and the Mac

Issue: [#384](https://github.com/Graphite-Note/Graphite/issues/384)

- [x] Format › Color (menu bar and toolbar), the right-click menu and the iPad's edit menu end with Other Color…, which opens the system colour picker on the text's colour and colours the selection, or the word at the cursor, in the colour chosen (`TextColorEditing.coloring`, one undo step per choice), as the iPhone's Aa panel does. The right-click and edit menus add Add to Favorites for a colour the text has that the list has not.
  Done 2026-12-11: `EditorContextMenu.colorMenu`, `MarkdownPane.pickOtherTextColor`, `TextColorEditing.colorHex(ofLinesAround:in:)` (reads the selection's lines only). Tests: `FullColourChoiceTests` (Other Color… ends Format › Color and opens the picker, none without a picker; Add to Favorites drawn with the text's colour, and not for a listed colour), `MacPDFNoteToolTests`, `ConsistencyBugHuntTests`. Checked on the iPad simulator: the edit menu's Format › Color ends with Other Color…, and a colour picked wrapped the word in `~={#450d59}…=~`. Not checked by hand on the Mac.

## 3. Canvas cards, groups and connections

Issue: [#385](https://github.com/Graphite-Note/Graphite/issues/385)

- [x] The Color popover lists JSON Canvas's six colours, then the favorite colours and the selection's own colour (`CanvasKeptColors`), then the rainbow swatch; a colour picked colours the selection at once, without the Apply step, and joins the favorite colours. Stored in the `.canvas` file as `#rrggbb`, as before. A favourite that is one of the six is left out (six of the eight favourites Graphite starts with are), and the rainbow swatch stays at the row's end while the kept colours scroll: on the iPad simulator it first sat off the popover's edge.
  Done 2026-12-11: `CanvasColorChooser.swift`. Tests: `FullColourChoiceTests.testTheCanvasOffersTheFavoriteColorsOnceAndTheSelectionsOwnColour`. Checked with real taps on both simulators: a colour picked coloured the card at once and was written to `Board.canvas` (`#982abc` on the iPad, `#7a219e` on the iPhone).

## 4. PDF markup

Issue: [#386](https://github.com/Graphite-Note/Graphite/issues/386)

- [x] iPhone and iPad: the text box's colour on the compact bar and in the popover ends with the rainbow swatch (the popover's colour well, which changed the box at every position of the finger, is replaced), and its fill has one too. A selected shape's Border and Fill menus end with Other Color…. Picked text and border colours are kept with the favorite colours.
  Done 2026-12-11: `PDFTextFormatControls`, `PDFShapeMenu`, `PDFShapeSelection.pickOtherColor`. Tests: `PDFShapeEditingHostedTests.testOtherColorGivesTheBorderAnyColourAsOneStepAndKeepsIt`, `OtherColorPickerHostedTests`. Checked with real taps on an iPad simulator (iOS 27.2) with a made-up PDF: the text box's Format popover ends its colour row with the rainbow swatch and has one beside No Fill; Other Color… opens the picker in a popover pointing at the swatch; the colour picked colours the text typed next (with no text selected, a colour is for the next text, as the preset swatches are), joins the row as the chosen colour and is kept with the favorite colours; Other Fill Color… fills the box. The compact controls of the fixed Pencil bar show the rainbow swatch too, but none of that bar's text buttons take a tap: moved to section 9. A phone's floating palette offers no text tool, so the iPhone shares the iPad's popover code but has no text box to check.
  Ticked 2026-12-21: left open by mistake when it was built and checked. The code is still there (`PDFTextFormatControls.otherColorSwatch`, its fill's `OtherColorSwatch`, `PDFShapeSelection.pickOtherColor`). A selected shape's Border and Fill menus are covered by the hosted test, not checked by hand.
- [x] ~~Mac: the text box's fill menu has Other Fill Color…, a PDF note's menu has Other Color… (and ticks a colour that is none of Preview's five), and colours chosen in the panel for the Draw tool, shapes and text are kept with the favorite colours.
  Built 2026-12-11 (`PDFMarkupRowOptions`, `MacPDFNoteTool`, `PDFMarkupShapeAndSignControls`). Tested: the note's menu (`MacPDFNoteToolTests`) and keeping a panel's colour (`FullColourChoiceTests`).~~ Moved to section 9 on 2026-12-11: the fill menu and the panel in the running Mac app wait for access to drive a Debug copy of it.

## 5. Lasso and presentation ink

Issue: [#387](https://github.com/Graphite-Note/Graphite/issues/387)

- [x] The lasso's bar has Other Color… after its swatches (in "…" with the colours when the bar has no room for a swatch), which recolours the selected ink in the colour picked, as one step. On a narrow bar Other Color… goes into "…" before the last swatch does, so an iPhone's bar keeps one colour a tap away.
  Done 2026-12-11: `LassoSelectionToolbar.swift`. Tests: `InkSelectionTests.testOtherColorRecoloursTheSelectedInkAsOneStep` (recolour, one undo), `LassoSelectionToolbarHostedTests` (the bar at an iPad's, an iPhone's and narrower widths). Not checked by hand.
- [x] A presentation's fading ink offers Other Color… after its four colours; the colour is kept on the device as its `#rrggbb`.
  Done 2026-12-11: `PresentationInkColor.custom`, `PresentationPencilMenu`. Tests: `NotePresentationTests.testThePencilsChoicesAreReadFromTheDevicesPreferences` (a custom colour stored and read back as its hex). Checked with real taps on an iPad simulator: with Fading Ink chosen, the Apple Pencil menu lists Red, Blue, Green, Orange and Other Color…; Other Color… opens the picker titled Ink Colour beside the menu's button; the colour picked is kept on the device as `#4d22b2` and listed and ticked in the menu as "Color #4d22b2".
  Ticked 2026-12-21: left open by mistake when it was built and checked. The code is still there (`PresentationPencilMenu.pickOtherInkColor`).
- [x] The presentation's Apple Pencil menu draws its tools as the Pencil bar does (asked 2026-12-11: the same icon for a tool everywhere, the laser pointer for one): the laser pointer is the laser's own glyph (`LaserPointerGlyph`), which the fixed bar, the floating palette and its menu draw, instead of the `rays` symbol; Fading Ink is the bar's ink symbol.
  Done 2026-12-11: `PresentationPencilTool.symbolName` and `image`. Tests: `NotePresentationTests.testThePresentationsToolsHaveTheSymbolsOfThePencilBarsTools`. Checked on an iPad simulator: the menu's button and its Laser Pointer entry show the laser's glyph. The other tools were compared too: the shapes, lasso, text box and eraser symbols are already the same on the bar, the palette and its menus.

## 6. Notebook cover and paper

Issue: [#388](https://github.com/Graphite-Note/Graphite/issues/388)

- [x] The New Notebook sheet's cover row ends with the rainbow swatch; a colour picked is drawn as the cover (`NotebookCoverColor.custom`), with its title in dark or light ink as the colour needs. The colours scroll and the rainbow swatch stays at the end, as ten swatches are wider than a phone's row.
  Done 2026-12-11: `NotebookCoverColor.custom`, `NotebookCoverSettings`. Tests: `NotebookCoverPageTests.testAPickedColorFillsTheCoverAndKeepsItsHex`, `FullColourChoiceTests.testANotebooksCoverRowShowsAPickedColourAfterTheOfferedOnes`. Checked on the iPad simulator: a picked teal drawn as the cover and shown as a ninth, chosen swatch.
- [x] The New Notebook sheet's paper colour has the rainbow swatch beside its menu; the notebook's pages are drawn on the colour picked (`PaperSpecification.paperColorHex`, written as it is today).
  Done 2026-12-11: `NotebookPaperColorMenu`, `DrawingBackground.notebookPaperColor(hex:)`, `storedNotebookPaperHex(of:)`, `notebookPaperColorTitle(hex:)`. Tests: `FullColourChoiceTests.testANotebooksPaperTakesAnyColourAndNamesTheOfferedOnes`. Checked on the iPad simulator: the menu reads Custom and every template's picture takes the colour.

## 7. Property choice colours

Issue: [#389](https://github.com/Graphite-Note/Graphite/issues/389)

- [x] A Select or Status choice's colour row ends with the rainbow swatch; the colour is written in `.obsidian/graphite-property-choices.json` as `#rrggbb` (`PropertyChoiceColor.custom`). A build that knows only the names keeps it as written and draws the chip gray.
  Done 2026-12-11: `PropertyChoiceColor.custom`, `PropertyChoicePicker`. Tests: `PropertyArrangementAndChoicesTests.testAChoiceTakesAnyColourWrittenAsItsHex`, `FullColourChoiceTests.testAPropertyChoicesColourRowShowsAPickedColourAfterNotionsNine`. Checked on the iPad simulator: the Draft choice's colour was written as `#b92d5d`.

## 8. Checked in the simulators and the Mac app

Issue: [#390](https://github.com/Graphite-Note/Graphite/issues/390)

- [x] Checked by hand on an own iPad simulator and an own iPhone simulator with a small made-up vault.
  Done 2026-12-11: real taps from a throwaway UI-test runner on an iPad Pro 11-inch (M5) and an iPhone 17 Pro simulator (iOS 27.2), with a made-up vault (a note, a canvas, a generated PDF): the canvas popover and picker on both, the New Notebook sheet's paper and cover, a property choice's colour and the note's Format › Color on the iPad. Not reached by hand: the PDF text box and shape controls, the lasso and the presentation's ink, which are covered by the tests named above.
- [x] ~~Checked by hand in a separate Debug copy of the Mac app.~~ Moved to section 9 on 2026-12-11: a re-signed copy with its own bundle identifier was built and opened on the made-up vault twice; access to drive it was asked for and not answered.

## 9. Later: the running Mac app and the fixed bar's text tool

Issue: [#400](https://github.com/Graphite-Note/Graphite/issues/400)

- [x] Mac, in the running app: the PDF text box's fill menu has Other Fill Color…, a PDF note's menu has Other Color… and ticks a colour that is none of Preview's five, and colours chosen in the colour panel for the Draw tool, shapes and text are kept with the favorite colors. Built and partly tested (section 4).
  Done 2026-12-19: checked in a separate Debug copy of the Mac app (own bundle ID, made-up vault with a generated PDF) driven with real clicks by a throwaway macOS UI-test bundle. The text box's Box Format menu lists Other Fill Color…; choosing a colour in the panel filled the box (stored `GraphitePDFTextBoxStyle`). With the Note tool, the markup row's Other Color… opened the panel and the colour chosen showed as a sixth swatch, ringed, after Preview's five, and was kept in the row's colours. A colour chosen for the Draw tool (`#00baff`), for a shape's border (`#e9ff00`) and for a text box's text (`#007eff`) was applied and joined the favorite colors of Settings › Colors (`GraphiteColorPalette`), and the shape's Border Color and Fill Color menus and the Ink Color menu then listed them. A fill chosen in the panel is not kept with the favorites, as before. Found while checking, and fixed: choosing any colour in the panel for a note's text (Format › Color › Other Color…) froze the Mac app, which grew to 12 GB. A text view that is the key view sets the colour panel's colour to the colour of its text whenever its typing attributes change, and AppKit then sent the panel's action as if a colour had been chosen; the note was coloured again by the colour its own edit had just set, without end. `MacMarkupColorPanel` now takes a colour only when it comes from an event of the panel and once for each event. Tests: `MacMarkupColorPanelTests` (a choice is reported once per event, a colour set while the note handles an event is not a choice). With the fix the same click wrote `~={#ffa400}text=~` into the note.
- [x] Checked by hand in a separate Debug copy of the Mac app: Format › Color › Other Color… with the colour panel, the canvas's colour popover, a PDF note's and a PDF shape's colour menus.
  Done 2026-12-19: Format › Color › Other Color… opened the panel on the selected word and a colour chosen in it coloured the word; a PDF note's and a PDF shape's colour menus are described in the item above. The canvas's colour popover is the iPad's view (`CanvasColorChooser`, seen on an iPad simulator on 2026-12-11) and was not reached in the Mac copy, where synthesized clicks do not select a card of the canvas; it is ticked on the strength of that simulator check. Found while checking, and fixed: the menu bar's Format menu had no Color or Paragraph menu while no note was being edited (a PDF or a canvas in front); it now lists them, dimmed, as it lists the other items. Test: `MenuBarPaletteItemsTests.testWithoutANoteTheFormatMenuKeepsItsColorMenuWhileTheColorsFeatureIsOn`, and the menu read in the running copy: Bold, Italic, Strikethrough, Highlight, Code, Inline Math, Comment, Color, Paragraph, with the colours and Other Color… under Color.
- [x] iPad, the fixed Pencil bar with the PDF text tool chosen: none of the text tool's buttons take a tap (Bold, Italic, Underline, Smaller, Larger and the rainbow swatch), while its Font, Size and Text Color menus open and the bar's tool buttons work. Found 2026-12-11 with real taps on an iPad simulator (iOS 27.2) on main 4dbe9996: a tap on Larger left the size of the next box at 14 pt in the stored defaults (`GraphitePDFTextBoxStyle`), and a breakpoint on `OtherColorSwatch.open` was never reached; the window's hit test at those points gives SwiftUI's hosting view, as it does for the Eraser, which works. Bold, Italic, Underline, Smaller and Larger are older than this work. Not yet checked on a physical iPad.
  Done 2026-12-11: the clear view behind the bar's row that receives Apple Pencil's double tap and squeeze (`PencilGestureReceiverView`) took the touches that landed between the visible parts of the text tool's controls. Its own hit test now answers no view, as the double tap and squeeze reach its `UIPencilInteraction` without a touch. The bar's tools, sizes and colours had their whole cell as a touch shape and were not affected, and the menus are UIKit buttons of their own. Test: `PencilBarTextToolTouchesHostedTests` (no point of the row lands on the receiver, upright at 834 points and sideways at 1,194, and the receiver's own hit test), which fails on the old code with 43 points upright and 115 sideways landing on the receiver. Checked with real taps on an iPad Pro 11-inch simulator (iOS 27.2) with a made-up vault and PDF: Larger made the next box 15 pt, Bold and Italic turned on, the rainbow swatch opened Other Color. Not checked: Apple Pencil's double tap and squeeze on a physical iPad, which a simulator has no Pencil for.

## Decisions

- Folder colours stay Finder's seven tag colours: on 2026-10-21 it was ruled that Graphite and Finder or the Files app must never show a folder in different colours, and Finder can only show tag colours (Docs/Notebook-library-and-new-file-todo.md). Folder icons made with the icon maker take any background colour already.
- A drawing's background and its paper's line colour, and a notebook's line colour, stay named: they are stored by name in the drawing's embedded editing data and the notebook's template, which builds before this one read by name; a hex there needs a new version of that data. Left for later.
- The Pencil's squeeze palette has no picker: it closes as the Pencil lifts, and it shows the favorite colours, which every colour kept elsewhere joins.
- Settings' default paper colour for new notebooks stays one of the four; a notebook's own paper takes any colour in the New Notebook sheet.
- The text colour of a note is applied once and kept only with Add to Favorites, as asked from the iPhone on 2026-12-03 ("add new colors to our fav list … or just color a new random color once").
- A colour kept without a name of its own is shown under its hue's name (`PaletteColor.displayName`, since 2026-12-03), so a kept purple stands beside the favourite Purple as a second "Purple" in the notes' Color menus. Left as it is; naming or marking such colours apart is a later change.
