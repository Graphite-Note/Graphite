# Persona review fixes

Requested 2026-12-04: ten reviewers, each playing one kind of user (students, a researcher, a PhD student, an Obsidian
power user, a grandma, a busy parent, a high-schooler, an accessibility consultant, a designer), judged 45 screenshots of
the iPhone and the iPad with the Guide vault. The six problems below were shared by several of them and need no product
decision. The review's other findings (the first screens' wording, labelled view modes, Recent on the file list, where a
new note puts the cursor, templates and a simple mode) wait for a decision and are not part of this file.

Requested 2026-12-11: a second review, thirteen reviewers (a beginner, a grandma, a PhD student, an engineering
student, a first-year student, an office worker, everyday lists, family recipes, a Notion migrant, a Goodnotes migrant,
a dad with household papers, a nurse, a chemistry teacher) judged 93 screenshots of main b422cf82 on the iPhone and the
iPad. The report is `Docs/UX-persona-feedback-2026-12-11.md`. Sections 7 to 13 are its findings that need no product
decision. The others (the iPhone and the iPad making a new note differently, the writing bar on the iPad, drawings in
dark mode, the raw checklist line, labelled views, first-launch wording, Recent on Home, the Pencil palette over the
page, and requests outside the lean core) wait for a decision and are not part of this file.

## Decisions

- Decided 2026-12-05: the iPad lists notes without `.md` and starts the editing views' Properties folded, as the iPhone
  does. The Mac keeps both as they are, as Obsidian's desktop app shows them.
- Decided 2026-12-05: a phone opens a canvas whole only where its cards can show their text. A board too large for that
  opens at 0.6 from its top-left corner, and Zoom to Fit still shows all of it. The iPad and the Mac keep opening whole.
- Decided 2026-12-05: Delete stands alone at the end of the phone's note menu (•••), after Settings, in red. File ›
  joins Rename and Move in their row, so the menu keeps fitting one screen. Deleting itself is unchanged: it asks first
  only where Undo cannot bring the file back.

## 1. The phone's bottom bar over a note's text

Issue: [#338](https://github.com/Graphite-Note/Graphite/issues/338)

- [x] On the iPhone, the note's text fades out under Links, Find Note and New Note (the system's scroll edge effect)
  instead of showing through their glass, in Live Preview, Source and Reading, in light and dark and at the largest text
  size. Done 2026-12-05: on the iPhone the document's scroll views take the soft bottom edge effect themselves, the note's
  text view as the editor makes it (`MarkdownTextView.bottomEdgeStyle(on:)`) and the Reading view (`MarkdownPreview`).
  Their automatic style drew nothing, as no UIKit element stands over their bottom edge, and
  `UIScrollEdgeElementContainerInteraction` on a view behind the bar was never connected to the text view. Live
  Preview's rendered blocks (callouts, tables, code) are inserted under the scroll view's own views
  (`addRenderedBlockView`): added on top, they covered the effect until the first scroll. No room was added below the
  text: the editor keeps its own. Tested by `NoteTextUnderPhoneBarHostedTests` (the style per device). Checked on an
  iPhone 17 Pro simulator (iOS 27.2) from a fresh install, the Guide's Start here at rest and Tables: Live Preview,
  Reading and Source in light at the default text size and in dark at the largest. Reduce Transparency was not checked.

## 2. File names at the accessibility text sizes

Issue: [#339](https://github.com/Graphite-Note/Graphite/issues/339)

- [x] At the accessibility text sizes, a file's or folder's name in the file list wraps to up to three lines instead of
  ending in "…" after a few letters. Up to the largest standard size a name keeps one line. Done 2026-12-05:
  `FileTreeRowLabel.nameLineLimit(at:)`, tested by
  `DeviceViewDefaultsTests.testFileListNamesWrapOnlyAtTheAccessibilityTextSizes`. Checked on the iPhone simulator at the
  largest text size in dark: "2 Coming from Obsidian" and "3 Handwriting and PDFs" wrap to three lines.

## 3. Delete in the phone's note menu

Issue: [#340](https://github.com/Graphite-Note/Graphite/issues/340)

- [x] The phone's note menu shows Delete alone at its end, in red, apart from Rename and Move. File › sits in their row.
  The menu still fits one screen with every plugin on, and deleting still asks first only where Undo cannot bring the
  file back. Done 2026-12-05: `PhoneNoteMenuLayout` and `PhoneNoteMoreMenu`, tested by
  `PhoneMenusAndSettingsTests.testFrequentActionsAreOneTapAwayAndDeleteStandsAloneAfterSettings` and its height budget
  test. Deleting still goes through `FileDeletionPolicy`, unchanged. Checked on the iPhone simulator with a daily note:
  Rename, Move and File in one row, Settings, then Delete in red. The hosted test of the menu
  (`BugHuntLooksHostedTests`) is updated but does not reach the menu in a hosted run on the iPad simulator, on main as
  well.

## 4. File extensions on the iPad

Issue: [#341](https://github.com/Graphite-Note/Graphite/issues/341)

- [x] The iPad lists notes without `.md` in the file list, the window bar and the tabs, unless Settings › Files and Links
  › Show File Extensions is on. Files other than notes keep their extension, and a choice already made in Settings is
  kept. Done 2026-12-05: `GraphitePreferences.showsFileExtensionsByDefault(on:)` is the default only when nothing is
  stored, tested by `DeviceViewDefaultsTests` and by the hosted `FileListPadUndoHostedTests` and
  `SidebarAndTitleBarHostedTests`, which find the iPad's rows by their names without `.md`. Checked on an iPad Air 11"
  simulator: "Week 1 - Voltage and curr…" in the tree, "Week 2 - Capacitors" in the window bar and its tab, and
  "Week 1 slides.pdf" with its extension.

## 5. A canvas opened on a phone

Issue: [#342](https://github.com/Graphite-Note/Graphite/issues/342)

- [x] On a phone, a canvas too large to read whole opens at a scale where its cards show their text, from the board's
  top-left corner. A board readable whole opens whole, and Zoom to Fit shows all of any board. Done 2026-12-05:
  `CanvasViewport.opening` and `CanvasSession.showOpeningView()`, tested by
  `CanvasGeometryTests.testABoardTooFarOutToReadOpensAtTheReadableScaleFromItsTopLeftCorner` and
  `DeviceViewDefaultsTests.testAPhoneOpensALargeBoardWhereItsCardsShowTheirText`. Nothing is written into the canvas
  file. Zoom to Fit is unchanged. Checked on the iPhone simulator: the Guide's Course map opens with Start here,
  Everyday Electronics and the two weeks' cards readable.

## 6. Properties folded on the iPad

Issue: [#343](https://github.com/Graphite-Note/Graphite/issues/343)

- [x] On the iPad, the Properties of a note in Live Preview start folded to their heading with a count and a chevron,
  as on the iPhone, and opening them once keeps them open for every note. The Mac shows them open. Done 2026-12-05:
  `PropertiesPanel.startsFoldedWhileEditing(on:)`, tested by
  `DeviceViewDefaultsTests.testPropertiesStartFoldedWhileEditingOnThePhoneAndTheIPadButNotOnTheMac`. Checked on the iPad
  simulator: "Properties 4 ›" on Week 2 - Capacitors in landscape and portrait, opened once, then open on Week 1 -
  Voltage and current and after the app was opened again.

## 7. A new note's title on Return

Issue: [#391](https://github.com/Graphite-Note/Graphite/issues/391)

- [ ] Return in a new note's title field saves the title as typed: "Shopping list" names the note `Shopping list.md`,
  not `Shopping.md`. Today the keyboard highlights the whole title as one word and offers its first word as the
  correction, and Return in `InlineTitleEditor` accepts it. Seen on the iPhone simulator with "Shopping list", "Doctor
  visit" and "Gift ideas" (typed by hand). The iPad's in-page title and the rename field use the same editor and get the
  same check. A test covers a two-word title confirmed with Return, and the fix is checked on a real iPhone, where the
  keyboard's corrections can differ from the simulator's.

## 8. Drawing with a finger on the iPhone

Issue: [#392](https://github.com/Graphite-Note/Graphite/issues/392)

- [ ] On the iPhone, which has no Apple Pencil, a finger draws in a new drawing and on a PDF without first turning on
  Draw with Finger. Today the switch defaults to off on every device (`GraphiteDrawingDrawsWithFinger` in
  `DrawingEditor`, `PDFAnnotationPreferenceKey.drawsWithFinger` in `PDFPane`, `EmbeddedPDFViewer` and
  `NotePresentationScreen`), so a finger stroke scrolls the page and nothing says why. The iPad keeps drawing with the
  Pencil only by default, and a choice already stored is kept on both. A test covers the default per device. The fix is
  checked on the iPhone simulator with the Guide's drawing and the slides PDF.

## 9. The Links panel's tabs on the iPhone

Issue: [#393](https://github.com/Graphite-Note/Graphite/issues/393)

- [ ] The iPhone's Links panel (Outline, Backlinks, Links) shows its three tabs whole beside Done, at the default and
  the largest text size. Today the third reads "Link…" under Done. Checked on the iPhone simulator in light and dark.

## 10. The largest text size around the file list, Settings, cards and tabs

Issue: [#394](https://github.com/Graphite-Note/Graphite/issues/394)

- [ ] At the accessibility text sizes, the phone's file list keeps space between rows whose names wrap, the folder and
  file icons line up with the first line of their name, and Search Notes leaves the last row readable. Today the rows run
  together and the icons sit between lines.
- [ ] At the accessibility text sizes, a row in Settings keeps its words whole: a label and its value stack instead of
  breaking "Notes Open In" and "Live Preview" over four lines.
- [ ] At the accessibility text sizes, a base's gallery cards and its Filter, Sort, Group and Properties chips break
  between words, not inside them. Today they show "Mush-room…" and "Propertie".
- [ ] At the accessibility text sizes on the iPad, a tab shows more of its note's name than "Start…", and the tab row's
  undo and redo arrows keep the size of the buttons beside them.
- [ ] Each of the four is checked on the iPhone and the iPad simulators at the largest accessibility size in light and
  dark, with the Guide's file list, Settings, Recipes.base and Start here.

## 11. The vault's name in the sidebar

Issue: [#395](https://github.com/Graphite-Note/Graphite/issues/395)

- [ ] The iPad sidebar's header shows the vault's whole name ("Graphite Guide") where there is room, and shortens it
  only when the sidebar is too narrow. Today it reads "Grap…uide" in portrait and in landscape. The phone's file list at
  the largest text size reads "Grap…Guide" and gets the same check. Checked on the iPad simulator in portrait and
  landscape.

## 12. Search results' snippets

Issue: [#396](https://github.com/Graphite-Note/Graphite/issues/396)

- [ ] Search results inside notes show the text around a match without Markdown syntax: no `cover: "[[Pancakes.png]]"`
  property lines, no `![[Pancakes.png|360]]` embeds, no `**` or `#` marks. The match stays highlighted, and a match
  inside a property or link still shows its readable part. A test covers the snippet text, and the fix is checked with
  "pancake" in the iPad sidebar's search and in the phone's Find Note.

## 13. A note made from a template

Issue: [#397](https://github.com/Graphite-Note/Graphite/issues/397)

- [ ] A note made from a template (Find Note › New from Template) opens at its top, with the title and Properties
  visible below the top bar. Today the Recipe template opens scrolled so that Properties sits under the bar and the title
  is off screen. Where the cursor goes is part of the open decision on new notes and is not changed here. Checked on the
  iPhone and the iPad simulators with the Guide's Recipe, Lecture and Daily note templates. The templates library
  (`Docs/Templates-library-todo.md`, issue #377) changes where note templates come from, not where the note opens.
