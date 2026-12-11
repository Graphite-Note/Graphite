# Any colour wherever a colour is chosen: TODO

Created: 2026-12-11.

Status: in progress: sections 1, 2, 3, 6 and 7 done; open are section 4 (the PDF text box controls on iOS and the Mac's fill menu are not yet tested or checked by hand), section 5's presentation ink (tested as a value, its menu not checked) and the Mac check of section 8.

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

- [ ] iPhone and iPad: the text box's colour on the compact bar and in the popover ends with the rainbow swatch (the popover's colour well, which changed the box at every position of the finger, is replaced), and its fill has one too. A selected shape's Border and Fill menus end with Other Color…. Picked text and border colours are kept with the favorite colours.
  Built 2026-12-11 (`PDFTextFormatControls`, `PDFShapeMenu`, `PDFShapeSelection.pickOtherColor`). The shape menu is tested (`PDFShapeEditingHostedTests.testOtherColorGivesTheBorderAnyColourAsOneStepAndKeepsIt`); the text box's swatches are neither tested nor checked by hand yet.
- [ ] Mac: the text box's fill menu has Other Fill Color…, a PDF note's menu has Other Color… (and ticks a colour that is none of Preview's five), and colours chosen in the panel for the Draw tool, shapes and text are kept with the favorite colours.
  Built 2026-12-11 (`PDFMarkupRowOptions`, `MacPDFNoteTool`, `PDFMarkupShapeAndSignControls`). Tested: the note's menu (`MacPDFNoteToolTests`) and keeping a panel's colour (`FullColourChoiceTests`); the fill menu and the panel in the running app are not checked yet.

## 5. Lasso and presentation ink

Issue: [#387](https://github.com/Graphite-Note/Graphite/issues/387)

- [x] The lasso's bar has Other Color… after its swatches (in "…" with the colours when the bar has no room for a swatch), which recolours the selected ink in the colour picked, as one step. On a narrow bar Other Color… goes into "…" before the last swatch does, so an iPhone's bar keeps one colour a tap away.
  Done 2026-12-11: `LassoSelectionToolbar.swift`. Tests: `InkSelectionTests.testOtherColorRecoloursTheSelectedInkAsOneStep` (recolour, one undo), `LassoSelectionToolbarHostedTests` (the bar at an iPad's, an iPhone's and narrower widths). Not checked by hand.
- [ ] A presentation's fading ink offers Other Color… after its four colours; the colour is kept on the device as its `#rrggbb`.
  Built 2026-12-11 (`PresentationInkColor.custom`, `PresentationPencilMenu`). Tested: a custom colour stored and read back as its hex (`NotePresentationTests`); the menu's Other Color… is not checked by hand yet.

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
- [ ] Checked by hand in a separate Debug copy of the Mac app. A re-signed copy with its own bundle identifier was built and opened on the made-up vault; the clicks through it wait for access to drive it.

## Decisions

- Folder colours stay Finder's seven tag colours: on 2026-10-21 it was ruled that Graphite and Finder or the Files app must never show a folder in different colours, and Finder can only show tag colours (Docs/Notebook-library-and-new-file-todo.md). Folder icons made with the icon maker take any background colour already.
- A drawing's background and its paper's line colour, and a notebook's line colour, stay named: they are stored by name in the drawing's embedded editing data and the notebook's template, which builds before this one read by name; a hex there needs a new version of that data. Left for later.
- The Pencil's squeeze palette has no picker: it closes as the Pencil lifts, and it shows the favorite colours, which every colour kept elsewhere joins.
- Settings' default paper colour for new notebooks stays one of the four; a notebook's own paper takes any colour in the New Notebook sheet.
- The text colour of a note is applied once and kept only with Add to Favorites, as asked from the iPhone on 2026-12-03 ("add new colors to our fav list … or just color a new random color once").
- A colour kept without a name of its own is shown under its hue's name (`PaletteColor.displayName`, since 2026-12-03), so a kept purple stands beside the favourite Purple as a second "Purple" in the notes' Color menus. Left as it is; naming or marking such colours apart is a later change.
