# Persona review fixes

Requested 2026-12-04: ten reviewers, each playing one kind of user (students, a researcher, a PhD student, an Obsidian
power user, a grandma, a busy parent, a high-schooler, an accessibility consultant, a designer), judged 45 screenshots of
the iPhone and the iPad with the Guide vault. The six problems below were shared by several of them and need no product
decision. The review's other findings (the first screens' wording, labelled view modes, Recent on the file list, where a
new note puts the cursor, templates and a simple mode) wait for a decision and are not part of this file.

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
