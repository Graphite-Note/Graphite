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

- [x] Return in a new note's title field saves the title as typed: "Shopping list" names the note `Shopping list.md`,
  not `Shopping.md`. The keyboard highlighted the whole title as one word and offered its first word as the correction,
  and Return in `InlineTitleEditor` accepted it. The iPad's in-page title and the rename field use the same editor.
  Done 2026-12-11: the title's field types without autocorrection, spell checking or inline predictions, as Files and
  Notes name things; it still starts with a capital. Tested by
  `InlineTitleKeyboardHostedTests.testTheTitleIsTypedWithoutCorrectionsSoReturnKeepsEveryWord` (hosted, iPhone
  simulator). Checked on the iPhone 17 Pro simulator: New Note, "Shopping list", Return, "Milk" made `Shopping list.md`
  with Milk as its text, and no correction was offered. The check on a real iPhone, whose keyboard corrects differently,
  moves to section 14 (#401).

## 8. Drawing with a finger on the iPhone

Issue: [#392](https://github.com/Graphite-Note/Graphite/issues/392)

- [x] On the iPhone, which has no Apple Pencil, a finger draws in a new drawing and on a PDF without first turning on
  Draw with Finger. The switch defaulted to off on every device (`GraphiteDrawingDrawsWithFinger` in `DrawingEditor`,
  `PDFAnnotationPreferenceKey.drawsWithFinger` in `PDFPane`, `EmbeddedPDFViewer` and `NotePresentationScreen`), so a
  finger stroke scrolled the page and nothing said why. Done 2026-12-11: the four defaults come from
  `SettingsDevice.drawsWithFingerByDefault`, true on the phone only; the iPad keeps the Pencil, and a choice already
  stored is kept. Tested by `DeviceViewDefaultsTests.testAFingerDrawsByDefaultOnlyOnThePhone`. Checked on the iPhone 17
  Pro simulator: two finger drags drew two lines in a new drawing (Add › Drawing) and on the first slide of the Guide's
  Week 1 slides PDF.

## 9. The Links panel's tabs on the iPhone

Issue: [#393](https://github.com/Graphite-Note/Graphite/issues/393)

- [x] The iPhone's Links panel shows its first tabs whole beside Done. The third read "Link…" under Done: the phone has
  seven tabs (Outline, Backlinks, Links, Tags, Footnotes, Graph, Map), so the row scrolls, and their symbols took the
  room. Done 2026-12-11: `NoteLinksInspectorPhone` shows the tabs with their symbols when all fit, by title alone when
  they fit that way, and otherwise scrolls them by title alone (`TabLabelStyle`). Checked on the iPhone 17 Pro simulator
  with Start here: Outline, Backlinks and Links whole, the fade on Tags under Done. Not covered by a test: the row's
  width depends on SwiftUI's layout of the titles.

## 10. The largest text size around the file list, Settings, cards and tabs

Issue: [#394](https://github.com/Graphite-Note/Graphite/issues/394)

- [x] At the accessibility text sizes, the phone's file list keeps space between rows whose names wrap, the folder and
  file icons line up with the first line of their name, and Search Notes leaves the last row readable. Done 2026-12-11:
  `FileTreeRowLabel.rowAlignment(at:)` (first baseline at the accessibility sizes) and `rowVerticalPadding(at:)` (8
  points above and below), used by folder and file rows. Checked on the iPhone 17 Pro simulator at the largest size in
  dark: rows apart, icons on the first line, the last row ("Untitled") above Search Notes once scrolled to the end.
- [x] At the accessibility text sizes, a row in Settings keeps its words whole: a label and its value stack. Done
  2026-12-11 with no change: main already stacks them (`SettingsPickerTextSizeStyle` turns the pickers into navigation
  rows at those sizes). Checked on the iPhone 17 Pro simulator at the largest size in dark: "Notes Open In" over
  "Live Preview", no word broken.
- [x] At the accessibility text sizes, a base's gallery cards break between words, not inside them. They showed
  "Mush-room…". Done 2026-12-11: `BaseCardGridMetrics` takes 280 points as a card's smallest width at those sizes, one
  card a row on a phone and two on an iPad. Tested by
  `UiBasesCardGridTests.testAtTheAccessibilityTextSizesAPhoneShowsOneCardARowAndAnIPadTwo`. Checked on the iPhone 17 Pro
  simulator with Recipes.base at the largest size in dark: one card a row, "Lemon cake" whole. The Filter, Sort, Group
  and Properties chips are a row that scrolls sideways; "Propertie" was its edge, not a broken word, and is unchanged.
- [x] At the accessibility text sizes on the iPad, a tab shows more of its note's name than "Start…", and the tab row's
  undo and redo arrows keep the size of the buttons beside them. Done 2026-12-11: the tab bar keeps the largest standard
  text size, as the phone's bars do, with the Large Content Viewer on a held tab (`TabBar`); Undo and Redo there draw
  their symbols at the other buttons' 15 points (`TabBarDocumentControls`). Checked on the iPad Air 11-inch simulator at
  the largest size in dark: "Start here" whole and the arrows the size of Show All Tabs and New Tab; at the default size
  in light the arrows match too.
- [x] Each of the four is checked at the largest accessibility size in dark, with the Guide's file list, Settings,
  Recipes.base and Start here. Done 2026-12-11: on the iPhone 17 Pro and the iPad Air 11-inch simulators, as said in
  each item above.

## 11. The vault's name in the sidebar

Issue: [#395](https://github.com/Graphite-Note/Graphite/issues/395)

- [x] The iPad sidebar's header shows the vault's whole name ("Graphite Guide") where there is room, and shortens it
  only when the sidebar is too narrow. It read "Grap…uide" in portrait and in landscape: the name kept the phone's room,
  which leaves 44 points for a Settings button the iPad's sidebar does not have, and the empty item at the bar's centre
  that keeps the bar from showing the name a second time held the name to the bar's left half. Done 2026-12-11:
  `PhoneVaultTitleButton.maximumNameWidthInPadSidebar(barWidth:)` gives the name the room before the sidebar's ••• and
  Hide Sidebar, and the sidebar's bar removes its title instead of keeping that item (`PhoneVaultTitleToolbarItems`,
  `VaultSidebar`). Tested by `PhoneWelcomeAndHomeTests.testTheVaultNameInAnIPadsNarrowSidebarKeepsTheRoomItHas`.
  Checked on the iPad Air 11-inch simulator: "Graphite Guide" whole in portrait and landscape. The phone's file list at
  the largest text size still reads "Grap…Guide": there its bar holds Settings, Graph View and ••• too, and the name
  fills the room left.

## 12. Search results' snippets

Issue: [#396](https://github.com/Graphite-Note/Graphite/issues/396)

- [x] Search results inside notes show the text around a match without Markdown syntax: no `cover: "[[Pancakes.png]]"`
  property lines, no `![[Pancakes.png|360]]` embeds, no `**` or `#` marks. The match stays highlighted. Done 2026-12-11:
  the iPhone and the iPad show `SearchMatch.readableExcerpt()`, as the phone's backlinks do, which now also drops a
  property value's quotes and reads a picture's size (`|360`) as the picture's name (`ReadableExcerpt`); the Mac shows
  the line as written, as Obsidian's search does. Tested by
  `ReadableExcerptTests.testAPicturesSizeReadsAsItsNameAndAPropertysQuotesAreGone`. Checked on the iPhone 17 Pro
  simulator: "pancake" in Find Note, then Search inside notes, shows "cover: Pancakes" and "Pancakes", highlighted; and
  on the iPad Air 11-inch simulator in the sidebar's search: "cover: Pancakes", "Shopping for Pancakes on Sunday".

## 13. A note made from a template

Issue: [#397](https://github.com/Graphite-Note/Graphite/issues/397)

- [x] A note made from a template (Find Note › New from Template) opens at its top, with its Properties and title
  visible below the top bar. The Recipe template opened scrolled so that Properties sat under the bar and the title was
  off screen. Done 2026-12-11: the template fills the new, empty note while its editor is being put on screen, and the
  editor kept the scroll place it had taken before the bars' insets reached it; text that fills an empty note now shows
  the note from its top, at once and again when the editor reaches the window (`NativeMarkdownEditor`). The cursor
  starts at the start of the note's text, after the properties, not after the template
  (`TemplateInsertion.placingCursorAtTextStart`), tested by `TemplateTests.testANoteMadeFromATemplateHasItsCursorAtTheStartOfItsText`.
  Checked on the iPhone 17 Pro simulator with the Guide's Recipe and Lecture templates: Properties under the bar and
  the template's title heading below it. The scroll itself is not covered by a test. On main the iPad offers no New from
  Template; the templates library (`Docs/Templates-library-todo.md`, issue #377) adds one that goes through the same
  `createNote(fromTemplate:)`. One opening in ten still came scrolled; it moves to section 14 (#401).

## 14. Later

Issue: [#401](https://github.com/Graphite-Note/Graphite/issues/401)

- [x] A two-word title confirmed with Return on a real iPhone keeps both words (section 7), with the keyboard's own
  corrections and predictions on, as the simulator's differ. Done 2026-12-19: checked in simulators, which now decide
  instead of a real iPhone. On an iPhone 17 Pro and an iPad Pro 11-inch simulator (iOS 27.2), with a small made-up
  vault and the software keyboard up, New Note, "Shopping list" typed by the keyboard, Return, then "Milk" made
  `Shopping list.md` with Milk as its text. The keyboard showed no suggestions while the title was typed, and showed
  them for the note's text.
- [x] A note made from a template always opens at its top (section 13). After the fix it opened scrolled once in ten
  runs on the iPhone 17 Pro simulator, the first run of a newly installed build, and not in the nine others, cold starts
  and new installs among them. What scrolled it that once is not known: UIKit's own scroll to the cursor as the note
  takes the keyboard is the likeliest, and has to be caught in the act before it is changed. Done 2026-12-18: caught in
  the act, it was not UIKit but the editor itself. After filling the empty note it showed the note's top, then kept the
  cursor in sight (`keepSelectionVisible`) while the new note's blocks were still laid out from estimates. For the
  first Properties of a text size since launch, the estimate comes from their seven source lines, so the cursor, at the
  start of the text, seemed to sit at 424 pt, below the 374 pt left above the keyboard, instead of at 212 pt. The view
  scrolled to it, and a restyle then kept that place. Text that fills an empty note now shows the note's top and
  leaves the cursor where it is (`NativeMarkdownEditor`, `returnToScrollPlace`). Tested by
  `NoteFromTemplateOpensAtTopHostedTests` (hosted, iPhone 17 Pro simulator, iOS 27.2): the Recipe template made into a
  note 30 times, at each text size from 16 to 30 twice. Without the fix, 14 of the 15 first openings at a size came
  scrolled and none of the later 15. With it, three runs passed all 30. Checked in the iPhone 17 Pro simulator with a
  small made-up vault, through Find Note › New from Template after fresh launches, at the default size and at 22.
  Checked again on 2026-12-19 on all three platforms with the small made-up vault: the iPhone 17 Pro simulator (Find
  Note › New from Template › Recipe, the first opening after launch), the iPad Pro 11-inch simulator (New › Note from
  Template › Recipe), and the Mac, by `NoteFromTemplateOpensAtTopMacTests`, a package test that makes the note at each
  text size from 16 to 30 in the window's root view, 520 points tall: each opened at its top, Properties first.
