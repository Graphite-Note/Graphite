# How the Mac looks and feels: implementation TODO

Created: 2026-12-07.

Status: 2026-12-07, review done (a Debug copy of main 945ecad6 under its own bundle identifier, a made-up vault of seven notes, a PDF, a base, a canvas and a picture, driven with the mouse and the keyboard, plus a read of the Mac code). Sections 1 and 2 built 2026-12-07, section 3 on 2026-12-09. The sections are ordered by how often each fault is met and how much it costs, the most annoying first.

## Request

Requested 2026-12-07: a look-and-feel pass on the Mac app, its UX and its interface, held to one rule: the Mac is driven by a pointer (mouse or trackpad) and a keyboard, not a finger. What the iPhone and iPad passes learnt applies only where it fits that ([iPhone-UX-todo.md](iPhone-UX-todo.md), [iPad-UX-todo.md](iPad-UX-todo.md)).

## Principles

- Every action has a menu-bar command, and the frequent ones have keyboard shortcuts, listed in Settings › Keyboard Shortcuts through `GraphiteCommand`.
- A right-click on any object (a file, a tag, a link, an embed, a PDF mark, a tab, a row of a panel) gives its menu.
- Hover answers the pointer: a highlight on hover, a tooltip on every icon-only control, the cursor that says what a drag does (resize, link, text, move).
- Mac density: standard AppKit and SwiftUI Mac controls, sizes and spacing. No 44 pt rows or touch-sized padding. Targets stay easy to hit.
- A drag starts at once with the mouse, without a long press, and every drop target shows where the item lands.
- Full keyboard use: Tab focus, arrow keys in lists and trees, Return to rename, ⌘↓ or a double-click to open, Escape to cancel, ⌘⌫ to move to the Trash with Undo.
- Windows resize cleanly down to small widths: the inspector, then the sidebar, give way before the note does. Several windows work, and the toolbar follows Mac conventions.
- No iOS patterns: no bottom bars, swipe actions, long presses, full-screen sheets for small tasks or floating buttons.
- Kept from the earlier passes: screen space goes to the note, so every row of chrome above the page counts as waste. Create and rename happen in the tree row. Library mode looks like Finder and has no sidebar beside it. Toolbar items keep a fixed width.

## Method

- The Mac app built from main 945ecad6 in Debug, copied and re-signed with the bundle identifier `com.graphite.study.macux`, so the installed Graphite and its data were untouched. The vault was made up for the review: `Welcome.md` (properties, tasks, a callout, a table, an embedded picture), a Signals course with `Fourier series.md` (math, code) and `Sampling theorem.md`, a Circuits course, a `Lecture 4 slides.pdf`, a base, a canvas, a daily note.
- Screens seen at the default window size (1,200 × 820 pt), at full screen, and at about 600 pt wide: a note in Live Preview, the links panel, a PDF, Settings, Library mode, the quick switcher, the Tags panel and a search. Hover was tested by resting the pointer for three seconds, right-click menus by right-clicking, the tree by the arrow keys, Return and ⌘⌫.
- A read of the Mac code for what the screens could not show (context menus of every object, `.help` coverage, cursors, fixed sizes, keyboard handlers, menu-bar coverage).

## What works

- The file tree's right-click menu is complete: Open in New Tab, Open to the Right, Open in New Window, Rename, Move to, Make a Copy, Share, Copy Vault Path, Reveal in Finder, Copy Graphite URL, Bookmark, Delete. Folders add New Note, Notebook, Base, Canvas and Folder.
- Rename and New Folder are typed in the tree row (`MacFileTreeNaming`), with Return and Escape.
- The quick switcher and the command palette are keyboard-first: arrows, Return, ⌘Return, ⌥⌘Return, Escape.
- Arrowing through the tree opens each note, as Notes does, and type-select finds a row by its first letters.
- Hovering a link in Live Preview shows the linked note's preview.
- Blocks and embeds move with a mouse drag on the block handle, with an insertion line and Escape to cancel. Tabs reorder by a plain drag. Library tiles, Kanban cards, calendar days and PDF pages highlight their drop targets.
- Settings is a window of its own (⌘,), with a sidebar of pages as System Settings has.
- Library mode looks like Finder: system folder icons, names under them, no sidebar.
- The PDF's markup row and its menus follow Preview ([Mac-PDF-markup-todo.md](Mac-PDF-markup-todo.md)).

## 1. The window at ordinary sizes: sidebar, toolbar overflow, narrow windows

Issue: [#349](https://github.com/Graphite-Note/Graphite/issues/349)

- [x] The sidebar opens 165 pt wide in a new 1,200 pt window, although its column asks for 260 to 480 pt (`GraphiteRootView`, `.navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 480)`). Names one folder deep are cut ("Fourier serie…", "Lecture 4 sli…"). The sidebar's part of the toolbar (New Note, Files Options, Hide Sidebar) does not fit and moves into the » overflow, so New and the sidebar toggle are hidden at the default size, and still at full screen with the links panel open. Done when a new window shows a sidebar of at least 260 pt and New, the options and the sidebar toggle stay in the toolbar at 1,200 pt, checked in the running app.
  Done 2026-12-07: the sidebar column's width is its last modifier, so AppKit's split view gets 260 to 480 pt (it was set before `.toolbar(removing:)` and never reached the `NSSplitViewItem`). On the Mac the sidebar's part of the toolbar holds only Graph View; New Note is always in the documents' toolbar before Back (`DocumentsToolbarNewAndGraphButtons`), and the panel's Options menu is at the end of the row of panel buttons. Test: `MacWindowToolbarAndSidebarTests` (the split view item's 260 and 480 pt, the sidebar at least 260 pt wide, New Note after the sidebar's part, no » with the sidebar shown or hidden). Checked in a Debug copy of the Mac app with a made-up vault in a 1,200 pt window: sidebar 260 pt, names one folder deep whole, New Note, Files Options and the sidebar toggle in view, no ».
- [x] At about 600 pt the sidebar and the links panel keep their widths and the note gets about 120 pt (three words a line). Narrowing the window first closes the links panel, then the sidebar, so the note keeps a readable column, and the window has a minimum size. Done when, at every width down to the minimum, the note's text column is at least 400 pt wide or the panels are closed, checked in the running app.
  Done 2026-12-07: the documents area has a minimum width of 640 pt on the Mac (`DocumentToolbarLayout.minimumMacDetailWidthForToolbarControls`), so AppKit keeps the window at least as wide as the shown panels and the note: 900 pt with the sidebar, 920 pt with only the inspector, and opening the inspector in a 900 pt window widened it to 1,180 pt instead of squeezing the note. The panels are not closed one by one as the window narrows: the window stops first, as Xcode's does. Test: `MacWindowToolbarAndSidebarTests` (the window's minimum content width covers the sidebar and 640 pt). Checked in the Debug copy by setting the window to 600 and 700 pt, which AppKit held at 900 and 920 pt, with the note's text column 640 pt wide.
- [x] In a narrow window the view button (the pencil) leaves the toolbar for a row of its own above the note, one more row of chrome. It stays in the toolbar at a fixed width, or moves into the ••• menu.
  Done 2026-12-07: with the documents area never under 640 pt, the Mac never uses the document control row, and the view button stays in the toolbar. Checked in the Debug copy at the narrowest window, 920 pt with the inspector shown: Write, More and Inspector in the bar, no row above the note.
- [x] The links panel's toolbar button is named "Sidebar", and the View menu says "Show or Hide Files" and "Show or Hide Links". The Mac names them View › Show Sidebar / Hide Sidebar (⌃⌘S) and Show Inspector / Hide Inspector, the title following the state, and the button's name and tooltip say the same.
  Done 2026-12-07: View › Hide Sidebar / Show Sidebar (⌃⌘S) and Show Inspector / Hide Inspector (⌥⌘I, as in Pages), titled after what the window shows (`WindowActions.isSidebarShown`, `isLinksInspectorShown`). The two defaults are the Mac's only: ⌃⌘S is iPadOS's own Show Sidebar, and the iPad keeps its titles. The note's toolbar button is Inspector on the Mac with the tooltip Show Inspector or Hide Inspector (`LinksInspectorToolbarButton`). Tests: `GraphiteCommandTests.testTheMacShowsAndHidesTheSidebarAndInspectorAsItsOwnAppsDo`, `ViewSwitchingMacTests` (finds the button by its new name). Checked in the Debug copy: the View menu read Hide Sidebar and Show Inspector, then Show Sidebar and Hide Inspector after both were chosen, and the toolbar button reads Inspector.

## 2. Files from the keyboard and the menu bar

Issue: [#350](https://github.com/Graphite-Note/Graphite/issues/350)

- [x] Return on a selected row of the tree does nothing. In Finder, Return renames. Return starts the inline rename that the context menu's Rename starts (`FileTreeOutlineView` has no `keyDown`). Done 2026-12-07: `FileTreeOutlineView.keyDown` and `FileTreeKey` (Return and the keypad's Enter with no modifier) start the row's inline rename, as its menu's Rename does. Tests: `FileTreeKeysMacTests` (keys, Return opens the field). Checked in a Debug copy of the Mac app: Return on a note's row opened its name field, Escape left it.
- [x] ⌘⌫ on a selected row does nothing, and Delete always asks first in a dialog (`FileSheets`). When the vault deletes to the system Trash or to `.trash` (Files and Links › Deleted Files), ⌘⌫ moves the file there at once and Edit › Undo (⌘Z) puts it back, as in Finder. Only a permanent deletion asks. The Mac's window undo history is wired only on the iPad today (`FileUndoWindowHistory`). The menus say "Move to Trash" where the file goes to a trash. Done 2026-12-07: ⌘⌫ deletes as the row's menu does. The Mac now records file actions in the window's history (`SettingsDevice.takesBackFileActionsInWindowHistory`), so `FileDeletionPolicy` no longer asks on the Mac before deleting into a trash from the tree. It asks before deleting for good. The menus say Move to Trash, or Delete Immediately… (`VaultEntryAction.macDeletionTitle`). Tests: `FileTreeKeysMacTests` (deleted at once with Undo named "Delete “Lecture”" putting it back. Permanent deletion asks), `FileUndoOnPadTests`, `FileListPhoneTests`, `UiFileTreeNativeMacTests`. Checked in the Mac copy: ⌘⌫ removed a note with no dialog, Edit › Undo read Undo Delete “Sampling theorem” and ⌘Z brought it back, the row's menu said Move to Trash.
- [x] The File menu has New Note, New Tab, Quick Switcher, Import, Close Tab, Reopen Closed Tab, Save, Export as PDF and Print, but none of the file commands that exist only in the command palette (`GraphiteCommand` binding `.commandsMenu`): New Folder (⇧⌘N), Rename, Move To…, Duplicate (⌘D), Move to Trash (⌘⌫), Show in Finder, Copy Graphite URL, Bookmark, and New Notebook, Base and Canvas while their core plugins are on. They act on the file in front, or on the selected row while the tree has the keyboard. Done 2026-12-07: `FileMenuFileItems` (New Folder beside New Note, then Rename…, Move to…, Duplicate, Move to Trash, Reveal in Finder, Copy Graphite URL, Bookmark) act on `WorkspaceModel.fileMenuTarget`: the tree's selected row while it has the keyboard (`fileTreeKeyboardSelection`), or else the file in front. The commands are menu-bar commands of Settings › Keyboard Shortcuts (Reveal in Finder is the new Mac-only `open-with-default-app:show`), New Folder is ⇧⌘N, and Duplicate and Move to Trash show ⌘D and ⌘⌫ only while the tree has the keyboard, since a canvas keeps ⌘D and text keeps ⌘⌫. New Notebook, Base and Canvas were already there. Tests: `FileTreeKeysMacTests.testTheFileMenuActsOnTheTreesRowOnlyWhileTheTreeHasTheKeyboard`, `GraphiteCommandTests`. Checked in the Mac copy: the menu with a folder row selected (Copy Graphite URL dimmed for a folder), New Folder's field in that folder, ⌘D copying a PDF from its row, and with the note's text holding the keyboard no ⌘D or ⌘⌫ in the menu while ⌘⌫ deleted to the line's start. Open: Duplicate is not in the undo history (it was not before either).
- [x] The tree selects one row at a time (`allowsMultipleSelection = false`). ⌘-click and ⇧-click select several, and Move To, Move to Trash, a drag and Copy act on all of them. Done 2026-12-07: `allowsMultipleSelection`, and choosing several rows opens none and keeps them chosen while the vault changes (`selectOpenFile`). Their right-click menu (`FileTreeChosenItemsMenu`: Move to…, Make a Copy, Copy n Items, Reveal in Finder, Move to Trash), ⌘⌫ and the File menu act on all of them through the batch move, copy and deletion with one Undo (`WorkspaceModel.performOnChosenItems`), and an item inside a chosen folder goes with its folder (`outermost`). Deleting several asks once where deleting one would ask (`pendingDeletionOfItems`). Edit › Copy (⌘C) puts the chosen files on the pasteboard as a drag carries them. Tests: `FileTreeKeysMacTests` (rows chosen together open none, ⌘⌫ deletes both with one Undo, deleting for good asks once, the menu's titles, Copy gives Finder both files and a note two links, a folder's items go with it). Checked in the Mac copy: two notes chosen with ⌘-click kept the open note, their menu, Copy 2 Items pasted into a Finder folder as two files, ⌘⌫ removed both and one Edit › Undo brought both back.
- [x] A file dragged from the tree carries only Graphite's own type, so it cannot be dropped into Finder, Mail or another app. The drag also carries the file's URL, so another app receives the file. Done 2026-12-07: the drag also carries the file's address (`.fileURL`), and other apps may only copy it (`setDraggingSourceOperationMask([.copy], forLocal: false)`). Graphite's own drops still read the vault item first. Test: `UiFileTreeNativeMacTests.testARowDraggedFromTheTreeIsAVaultItemForTheEditor` reads the file's address from the drag. Checked in the Mac copy: a PDF dragged from the tree was received as a file by another app's window, and the vault kept its copy. A drop into Finder itself was not made. Edit › Copy, then Paste in Finder, gave the files.
- [x] A name cut off by the sidebar's width shows nowhere in full on hover. The row shows its full name in a tooltip (an expansion tooltip, as Finder's sidebar has). Done 2026-12-07: `FileTreeCellView.layout` sets the name as the title's tooltip while the row's width cuts it off (the text field's own expansion tooltip did not appear in these cells). Test: `UiFileTreeNativeMacTests.testAFilesExtensionIsMutedAfterItsName` (a tooltip at 40 pt, none at 400 pt). Checked in the Mac copy: hovering a cut-off note showed its full name.

## 3. Tooltips, hover and cursors

Issue: [#351](https://github.com/Graphite-Note/Graphite/issues/351)

- [x] No icon-only control seen showed a tooltip after three seconds under the pointer: Back and Forward, Record, Format (Aa), Insert, the view button, More, the links panel's button, search, the PDF toolbar's buttons, the tab's ×, the tab bar's Show All Tabs, New Tab and Split Right. The code has 68 `.help` against about 80 `.labelStyle(.iconOnly)` sites and more than 100 icon buttons, with none in `MarkdownPane`, `PDFPane`, `CanvasPane` and `VaultSidebar`. Every icon-only control on the Mac gets a `.help` with its name and, where it has one, its shortcut (as the PDF markup row does), including the sidebar's five panel icons and the inspector's seven. Done 2026-12-09: every icon-only control the Mac shows has a tooltip with its name, and the vault's shortcut where it runs a command (`View.help(_:command:)`, `CommandHelp.swift`, which reads `VaultKeyboardShortcuts` from the window's environment, so a changed shortcut shows): Back, Forward, Record Lecture, Format, Insert, More (note, PDF, canvas and the empty tab), the PDF's Show Pages and Add Page, the tab's × (Close Tab ⌘W), the tab bar's buttons, the sidebar's panel icons, the inspector's panel icons, the canvas's zoom, add and selection bars, the undo history, the base, calendar, map, Settings and presentation buttons. The tab bar's Show All Tabs, New Tab and Split Right had tooltips already: they show once the app is in front, so the first check missed them, and their written shortcuts now follow the vault's. Tests: `PointerFeedbackMacTests.testTheTooltipNamesTheControlWithTheVaultsShortcut`. Checked by hand in a Debug copy of the Mac app with a demo vault: Back (⌘[), New Tab (⌘T), Show All Tabs, Split Right, Close Tab (⌘W), Record Lecture, Format, Graph View and a sidebar panel icon.
- [x] Nothing Graphite draws itself highlights under the pointer: `pointerHoverHighlight()` does nothing on the Mac, so the tab bar's buttons, the view control, quiet icon buttons and the rows of the Tags, search, bookmarks and links panels stay still. They highlight on hover as AppKit's own controls and Finder's rows do. Done 2026-12-09: on the Mac `pointerHoverHighlight` lays a quiet fill (`GraphiteChrome.hoverFill`, lighter than the selection's) under the control while the pointer is over it, so the tab bar's buttons, the view control, Write and the quiet icon buttons light, and a tab not in use lights too. `rowHoverHighlight` lights the rows of Tags, search (files and folders), bookmarks and the inspector's lists in the place and shape of the list's selection. Tests: `PointerFeedbackMacTests` (the fill is lighter than the selection, both modifiers lay out as before). Checked by hand: New Tab, a Tags row, a search result beside the selected one, with the selection kept.
- [x] Cursors: the split divider between two panes shows no resize cursor (`SplitDivider`), nor do the canvas's resize handles, the table grips, the property drag grip and the recording preview's handle. Each shows the cursor of its drag (left-right or up-down resize, open and closed hand). Done 2026-12-09: `View.dragCursor` (`DragCursor.swift`) shows AppKit's cursor of the drag: the split divider left-right or up-down, the table grips an open hand and a closed one while dragged, the recording preview an open hand and its handle the corner resize. A table's grips sit under the note's text view, whose I-beam covered SwiftUI's pointer style, so the text view shows the grip's open hand itself (`MarkdownMacTextView.showBlockDragCursor`, `RenderedBlockDragCursor.swift`, `LivePreviewTableEditor.dragCursor(atPointInBlock:)`). The canvas has no resize handles on the Mac, where the board is only panned and zoomed, and the property drag grip is the phone's only. Tests: `PointerFeedbackMacTests.testEachDragShowsAppKitsCursor`, `LivePreviewTableInWindowTests.testTheOpenHandShowsOverTheGripsOfThePointersCellOnly`. Checked by hand, reading the app's current cursor: the divider's left-right resize, a column grip's open hand and the I-beam over a cell. Not checked: the recording preview, which needs a camera.

## 4. Right-click menus on every object

Issue: [#352](https://github.com/Graphite-Note/Graphite/issues/352)

- [ ] A right-click on a `[[link]]` in a note offers Add Link and Add External Link, as for plain text, but nothing to do with the link: no Open Link, Open in New Tab, Open to the Right, Open in New Window or Copy Link. The Mac follows a link with a click only, and the follow-link commands exist on the iPad only (`GraphiteCommand.iPadOnlyCommands`). A link's menu starts with its own items, and Add Link is not offered on text that is already a link.
- [ ] Objects with no right-click menu: a tag chip in a note's properties, the rows of Backlinks and Outgoing Links in the links panel, and canvas nodes (their actions live only in the floating selection bar).
- [ ] Thin menus: a tag in the Tags panel has only Search for Tag and Show in Graph (it gains Copy Tag and Open in a New Search). A picture in a note has no Copy Image on the Mac (iOS only, `EmbeddedImageView`). A search result has only the Open items (it gains Reveal in Sidebar, Copy Graphite URL and Bookmark).

## 5. Chrome above the page and a name shown four times

Issue: [#353](https://github.com/Graphite-Note/Graphite/issues/353)

- [ ] A note with one tab open has a tab bar row (44 pt, `GraphiteChrome.barHeight`) holding that one tab and three buttons, under a toolbar that already names the note. The tab row appears from the second tab, as Safari's does, and its three buttons live in the toolbar and the View and File menus. The iPad proposal of 2026-12-03 draws the same Safari-style tab row from the second tab.
- [ ] The open note's name shows four times: in the toolbar with its extension ("Fourier series.md"), in the tab, as the inline title and as the note's own first heading. The name shows once. The inline title is left out when the note opens with a heading that is its name (as the phone does, `InlineTitleVisibility.openingHeadingRepeats`), and the toolbar's title drops `.md` unless Files and Links › Show File Extensions is on.
- [ ] The Mac's own window tabs sit beside Graphite's tabs: View › Show Tab Bar and Show All Tabs (twice, the system's and Graphite's), and Window › Show Previous Tab, Move Tab to New Window and Merge All Windows. Graphite's windows turn the system's window tabs off (`NSWindow.tabbingMode = .disallowed`), as Obsidian does, so there is one tab system and one Show All Tabs.
- [ ] The Window menu lists the window as "Welcome.md (70 words · 464 characters)": the word count is part of the window's title. The window's title is the note's name, and the count stays the toolbar's subtitle only.

## 6. Mac density: rows, bars and controls sized for a pointer

Issue: [#354](https://github.com/Graphite-Note/Graphite/issues/354)

- [ ] The file tree's rows are 32 pt tall and the Tags panel's about the same. Finder's sidebar rows are 24 to 28 pt and follow System Settings › Appearance › Sidebar icon size. Graphite's sidebar rows follow that setting.
- [ ] About 90 fixed heights of 44 pt reach the Mac with no Mac size (`minHeight: 44` and `height: 44`), among them the tab bar (`GraphiteChrome.barHeight`), the calendar's day cells (`CalendarMonthGrid.touchTargetSide`), the canvas bar, the Library's header and rows, Add Property (`NoteTitleAddProperty.buttonHeight`), the file Undo bar and message alerts. Each takes the Mac's control size, as `PropertySuggestionList` already does (26 pt on the Mac).
- [ ] Every tag chip in a note's properties shows its × all the time, and every heading shows its fold chevron all the time. On the Mac the × and the chevron appear when the pointer is over the chip or the heading's line, as in Obsidian.

## 7. The menu bar beyond files

Issue: [#355](https://github.com/Graphite-Note/Graphite/issues/355)

- [ ] Edit has Find in Note and Find and Replace in Note but no Find Next (⌘G), Find Previous (⇧⌘G) or Use Selection for Find (⌘E) for notes, which every Mac text editor has under Edit › Find.
- [ ] Commands that exist only in the command palette and belong in the menu bar: View › Focus Mode, Show Bookmarks, Fold All and Unfold All, Show Calendar, and for tabs Close Other Tabs (⌥⌘W), Pin Tab and Move Tab to Other Side.
- [ ] The Insert menu, while no note is being edited, holds a single disabled item, "Available While Editing a Note". A Mac menu keeps its items and dims them, so the menu shows what Insert offers before a note is opened.

## 8. Library mode with a pointer and a keyboard

Issue: [#356](https://github.com/Graphite-Note/Graphite/issues/356)

- [ ] A single click on a folder or a file opens it. In Finder a click selects, a double-click or ⌘↓ opens, and ⌘↑ goes up. The Library selects on a click (⌘-click and ⇧-click for several), opens on a double-click, and answers the arrow keys, Return (rename), ⌘↓, ⌘↑, ⌘⌫ (Move to Trash with Undo) and type-select.
- [ ] Three rows sit above the tiles: the toolbar, the tab row (the home button and one tab), and the Library's own header with the folder's name, Back, and four buttons (a gear, a search, a sort menu and +). Finder puts these in its toolbar: the folder's name as the window's title, Back in the toolbar's Back, sort and New in toolbar items, and no second search where the toolbar already has one.

## 9. Small dialogs and the quick switcher

Issue: [#357](https://github.com/Graphite-Note/Graphite/issues/357)

- [ ] With the quick switcher open, opening Settings (⌘,) and coming back leaves the switcher on screen with no keyboard focus: Escape no longer closes it, only a click outside does. The switcher closes when its window stops being key, or gets its field's focus back when the window becomes key again.
- [ ] Renaming a bookmark, a canvas label or a template opens an alert with a text field (`VaultSidebarPanels`, `CanvasPane`, `MyTemplatesEditSheet`). Each is renamed in place, in its row or on the canvas, as files are.

## 10. iOS patterns left on the Mac

Issue: [#358](https://github.com/Graphite-Note/Graphite/issues/358)

- [ ] The Read Aloud floating player is on by default on the Mac, and skipping a section in it needs a long press (`ReadAloudFloatingPlayer`). On the Mac skipping is a click on its own button, with menu-bar commands for play, pause and skip.
- [ ] The tab overview (Show All Tabs) has a glass bottom bar with 44 pt round buttons (`TabOverview`), an iPad layout. On the Mac its controls go in the window's toolbar, as Safari's tab overview has them, at the Mac's control size.

## 11. The same controls on every platform

Requested 2026-12-07: controls that do the same thing look and work the same on the Mac, the iPad and the iPhone, starting with the choice of a note's view (Reading, Live Preview, Source). Each keeps its platform's size: a toolbar button's height on the Mac, a finger's 44 pt on the iPad and the iPhone.

Issue: [#363](https://github.com/Graphite-Note/Graphite/issues/363)

- [x] The Mac chooses a note's view with a pencil (Write) that flips between Live Preview and Reading, and Source only from the More menu or View › Use Source Mode, while the iPad and the iPhone show the three views as one control in the window's bar (book, eye, `</>`, `NoteViewModeControl`). Every platform shows the three-way control in the note's toolbar, in every view, with a tooltip naming each view on the Mac. A phone held sideways at a regular width shows it too, in place of its Write toggle.
  Done 2026-12-07: `NoteViewModeControl` is the note's view control on every platform and at every width, kept in view when the bar is narrow; the Write toggle, the More menu's view picker and `NoteViewModeControlPlacement` are gone from notes (PDFs and canvases keep their Write toggles). On the Mac its segments are 30 pt with 13 pt symbols and each has a tooltip (Reading, Live Preview, Source); elsewhere 44 pt as before. Tests: `NoteViewModeControlTests` (the three choices, the Mac's toolbar size and the finger's 44 pt), `ViewSwitchingMacTests` (the view control, More and Inspector stay the same toolbar items through the reading view and the inspector). Checked in a Debug copy of the Mac app: the control in the toolbar beside Inspector, Reading, Source and Live Preview chosen from it with the pill following, and at 900 pt the control kept in view while Insert, More and Inspector went into ». Not checked: a phone held sideways (Plus and Max phones), which now shows the control and the phone's Add menu.
- [ ] The other controls are checked side by side on the three platforms and listed here where they differ without a platform reason: the PDF's and canvas's Write toggles, Undo and Redo, the tab bar's buttons, the sidebar's panel buttons, the inspector's panel buttons, the search field.

## Not changed, with reasons

- Arrowing through the tree opens each note as it is reached. Notes and Mail do the same, and the review found it quick.
- The toolbar's round glass buttons are macOS 26's own toolbar style, not a Graphite size.
