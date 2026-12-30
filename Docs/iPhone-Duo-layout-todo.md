# iPhone Duo layout

Request (decided 2026-10-21): get the app ready, layout-wise, for iPhone Duo, which Xcode 27.1 supports (iOS 27.1 SDK and a simulator for its poses and orientations). Apple's guidance is "Designing for iPhone Duo" in the Human Interface Guidelines.

Decisions:

- Graphite keeps one layout per size class. The outer display is a compact width (the phone layout) and the inner display a regular one. The system stands toolbars and the bottom bar on the side, and Graphite does not override where it puts them.
- On iOS a document's More commands go into the system's overflow menu, so the bar never shows two "•••" buttons. The Mac keeps its More menu.
- Graphite's own views follow a partly folded display through the system's division regions (iOS 27.1). The deployment target is iOS 27.0 ([OS-26-support-todo.md](OS-26-support-todo.md)), and the fold code does nothing before 27.1.

## 1. Layout on the Duo's displays and around the fold

Issue: [#56](https://github.com/Graphite-Note/Graphite/issues/56)

- [x] Done 2026-10-21: the Tabs button is a numbered-square symbol titled "Tabs" (`TabCountLabel`), so the system moves it with the bar to the side instead of keeping it at the bottom of the outer display. Checked on the Duo simulator's outer display.
- [x] Done 2026-10-21: the phone's bottom bar is separate toolbar items and groups with flexible spacers. Finding a file, a new note and the tabs have a high visibility priority. Checked on the Duo simulator's outer display and on iPhone 17 Pro, where the bar looks as before.
- [x] Done 2026-10-21: on iOS, the note's, PDF's, canvas's and window's More commands are in the system's overflow menu (`ToolbarOverflowMenu`). Checked on the Duo simulator's outer display (one "•••" holding the Command Palette and the note's commands) and on iPad Pro 11-inch (the window's menu).
- [x] Done 2026-10-21: the policy for placing content around a fold (`DisplayFoldLayout` in Core: the largest region beside it, the split fraction on it, even columns over it), pinned by `DisplayFoldLayoutTests`.
- [x] Done 2026-10-21: in code, the two-sided workspace's divider is held on a fold, and the palettes, the notice banner and the Read Aloud floating player are placed beside it. Library mode's grid takes an even number of columns over a fold. Built for the Duo simulator; the folded behaviour is checked in section 2.
- [x] Done 2026-10-21: a phone's keyboard toolbar shows Undo and Redo only in a compact width, so the inner display, whose note toolbar has them, does not show two pairs. Built; checked in section 2.

## 2. Checks on the inner display and folded poses

Issue: [#63](https://github.com/Graphite-Note/Graphite/issues/63)

- [x] The inner display, open flat, in portrait and landscape: the sidebar and documents split, the tab bar and document controls, a note, a PDF with the Pencil palette, the library. Device Hub's pose buttons did not change the simulator's pose while section 1 was built.
  Checked 2026-11-19 in the iPhone Duo simulator (iOS 27.2, the Duo's own runtime, Debug of main 325d5437 plus the release-vault-checks changes) with the release vault; the simulator tool's posture actions did change the pose this time (flat gave a 951 by 669 point screen, rotated 669 by 951). Flat, landscape: the sidebar and the note side by side, the tab bar with its document controls, the note's toolbar as a column at the right edge (back and forward, dictation, drawing, reading panel, more), a PDF with the Pencil palette over its lower edge, and the Library with five even columns of folder tiles. Flat, portrait: the Library with four even columns and a PDF with its toolbar in the title row. Nothing was cut off at the fold's side of the screen. Left: a note with the sidebar beside it in portrait (the deep link to open one timed out in that run) and the Pencil palette in portrait; the item stays open.
  Tried again 2026-11-28 in a new iPhone Duo simulator (iOS 27.2, the Duo's own runtime) with the app and a copy of the release vault installed: the simulator starts closed, and nothing but the simulator panel's posture control opens it. `xcrun simctl io` can only power each display on or off, and powering the inner one on with the outer one off stopped the system shell, so the app could not launch until the simulator was restarted; XCTest in this SDK has no posture or hinge control. The item waits for the panel's access to that simulator (about 15 minutes of checks with it).
  Done 2026-11-28: the rest seen in the iPhone Duo simulator (iOS 27.2) with the simulator panel's posture control, a Debug build of main 3f2a41ba and a copy of the release vault. Flat, portrait (669 by 951 points): a note (Callouts.md) with its toolbar in the title row, the sidebar shown over it as on an upright iPad, and a PDF (Notebooks/Lab notebook.pdf) with the Pencil palette whole at the foot of the page. Flat, landscape: a PDF with the sidebar beside it and the Pencil palette, and a split of the PDF and the note. With the sidebar shown over a note in portrait, the note's text and headings vanish and only its callouts' backgrounds stay (HUNT-396 in [Bug-hunt-todo.md](Bug-hunt-todo.md)); the layout is otherwise as decided.
- [x] Partly folded like a book: the workspace's divider on the fold with two sides, the quick switcher, the command palette, a notice banner and the Read Aloud player beside the fold, and the library grid's even columns. The notice banner and the Read Aloud player moved to section 3.
  Checked 2026-11-19 in the iPhone Duo simulator (iOS 27.2, the Duo's own runtime, Debug of main 325d5437 plus the release-vault-checks changes) with the release vault; the simulator tool's posture actions did change the pose this time (flat gave a 951 by 669 point screen, rotated 669 by 951). Half open at 120 degrees with a PDF: the lit screen stays 669 by 951 points and the picture is the same as flat, with no divider drawn, so one document does not show a fold; this is the open decision below. Left: a split of two documents to see the divider on the fold, the quick switcher, the command palette, a notice banner, the Read Aloud player (not started: nothing may play sound) and the grid at that pose; the item stays open.
  Tried again 2026-11-28 in a new iPhone Duo simulator (iOS 27.2, the Duo's own runtime) with the app and a copy of the release vault installed: the simulator starts closed, and nothing but the simulator panel's posture control opens it. `xcrun simctl io` can only power each display on or off, and powering the inner one on with the outer one off stopped the system shell, so the app could not launch until the simulator was restarted; XCTest in this SDK has no posture or hinge control. The item waits for the panel's access to that simulator (about 15 minutes of checks with it).
  Done 2026-11-28: seen in the same run, half open at 120 degrees in landscape (the lit screen 951 by 669 points, the fold at 475). A split of the PDF and the note: flat, its divider at 434 points; half open, the divider moved to 475, on the fold, with one document on each side. The command palette and the quick switcher open in the left half and end 37 points before the fold, and the system splits the software keyboard at it. The library alone over the fold: four even columns, the fold in the gap between the second and third with no tile on it; the library in one side of a split: two even columns. With the sidebar shown at that pose it fills the left half up to the fold and the split shares the right half. Closed again, the app moves to the outer display (466 by 678 points) with the PDF, the Pencil palette and the toolbar fitted. PencilKit's own tool picker stays centered on the window across the fold; the system places it, not Graphite. A notice banner and the Read Aloud player beside the fold were not seen: a fresh install runs no community plugin until the vault's plugins are allowed, and the player would play sound. They moved to section 3.
- [x] The keyboard toolbar on the inner display: Undo and Redo only in the note's toolbar. Done 2026-11-19: seen in the Duo simulator, flat in landscape (below).
  Checked 2026-11-19 in the iPhone Duo simulator (iOS 27.2, the Duo's own runtime, Debug of main 325d5437 plus the release-vault-checks changes) with the release vault; the simulator tool's posture actions did change the pose this time (flat gave a 951 by 669 point screen, rotated 669 by 951). Flat, landscape, a note in edit mode with the software keyboard up: the toolbar above the keyboard shows text size, bold, italic, link, tag, lists, task, strikethrough, highlight, code, formula, indent, move, attach, drawing, find and hide keyboard, with no Undo or Redo; the note's own toolbar at the tab bar has them. Not tried in portrait.
- [x] Decide what a single document does across the fold with the sidebar hidden (a note's reading column and a PDF page run across it today).
  Decided 2026-11-28: a single document keeps the whole display and runs across the fold, as it does today; nothing of it moves when the device folds. Apple's guidance for iPhone Duo asks apps not to reinvent their layout when the device changes pose and to move only what must stay visible and easy to tap ("Avoid extreme layout changes as people fold the device"), and it keeps the folding region away from controls and system components, not from scrolling content. What Graphite moves for the fold stays what section 1 built: the split's divider held on the fold, the palettes, the notice banner and the Read Aloud player beside it, and the library grid's even columns. A two-page view of a PDF on a book fold would be a new feature, not part of this layout work, and is not planned here.

## 3. Later

Issue: [#284](https://github.com/Graphite-Note/Graphite/issues/284)

- [x] Partly folded like a book: a notice banner beside the fold, seen on the Duo's inner display. Their placement is built (section 1) and its policy pinned by `DisplayFoldLayoutTests`; seeing them needs a vault whose plugins are allowed (the release vault's test plugin has a "Say hello" command that shows a notice). The Read Aloud player was part of this item until it left the app on 2026-12-22.
  Done 2026-12-30: seen in the app on the iPhone Duo simulator (iOS 27.2), folded to 130 degrees, with a notice raised through a `graphite://new` link. With the sidebar open the banner stands on the trailing side, without it on the leading side, and never across the fold. The Read Aloud player left the app with Read Aloud on 2026-12-22, so only the banner was looked at.
  Checked 2026-12-19 with a made-up fold, not the real pose: the simulator panel, whose posture control is the only way to half-open the Duo simulator's hinge, could not be attached to a new Duo simulator, so the item stays open. On the Duo simulator (iOS 27.2, its own runtime), the hosted test `DisplayFoldOverlaysHostedTests` draws the real notice banner and Read Aloud floating player over a document of the inner display's size held like a book (951 by 669 points). A fold down its middle stands in for the system's division (`standInDisplayFoldDivisions`), and Read Aloud prepares a note without playing it, so nothing is spoken. Flat, the banner sits at the top centre and the player at the bottom centre, both across the middle. Folded, nothing is drawn on the fold's band, and both move to one side with the player at its full width (360 points). That check found a fault: a fold leaving 455 points before it and 456 after sent both overlays to the trailing side, so on a display an odd number of points wide, a point of rounding chose the side. `DisplayFoldLayout.largestUndividedRegion` now counts sides within two points of each other as equal and gives the leading one (`DisplayFoldLayoutTests.testSidesAPointApartGiveTheLeadingOne`). Left: the same look at the simulator's real half-open pose, through the simulator panel's posture control, with a notice raised (delete a file in a vault in the app's Documents, which has no system trash).

## 4. The welcome tour

Issue: [#539](https://github.com/Graphite-Note/Graphite/issues/539)

Request (2026-12-24): the welcome pages adapted to the Duo, one page seen at a time. In the Duo simulator the next page's first letters stood under the clock beside the page, and on the closed display each page was cut at the footer.

- [x] One page at a time: the pages end at the safe area, so nothing of the next page is drawn in the strip the system keeps at the side, at rest or during a swipe.
- [x] The closed display shows each of the four pages whole at the standard text size: the picture gives up the height the words need, and the last page has its symbol beside its title.
- [x] The open display shows a page in two columns, the picture beside the words and, on the last page, the words beside the three choices. Partly folded, the room between the columns is on the fold. Held upright it stays one column.
- [x] In the open display's sidebar the names under the panel icons stand apart: "Properties" and "Bookmarks" touched, since the five tabs were equally wide. Each tab is now at least as wide as its name and 2 points on each side, and the others share the rest (`FileListPhoneTabLayout.tabWidths`); a horizontal stack pushed "Calendar" over the row's end (seen in Graphite 2026-12-24). Found while reading the guide; the row was seen in the Duo simulator in the same small app, 288 points wide.
- [x] The tour started with Take the Tour stays open, on its page, when the device is unfolded. The welcome screen presented it and is made anew for the inner display, which closed it; the window presents it now, as it does on a first launch (`FirstLaunchWelcomeTour`, `WorkspaceModel.isWelcomeTourAskedFor`). The pages keep the page in view at their new width (`WelcomeTour.keepPageAcrossResize`): unfolded on the last page, the dots stood there and the picture at the page before.
- [x] With no vault open, the inner display shows the welcome screen alone, not beside a sidebar that says to open a vault; the sidebar comes with the vault (`GraphiteRootView.sidebarPresentation`). Seen 2026-12-24: the split view shows its sidebar again in the same update as the device is unfolded, so it is folded once more after it (`LibraryModeSidebarVisibility`), which also holds in Library mode. With the sidebar opened by hand, the welcome screen's cards keep 20 points from it (`centredInEmptyWindow`).

Done 2026-12-24: built as described above. Tests, all passing: `WelcomeTourPhoneLayoutTests`, `SidebarAcrossTurnTests.testAPhoneShowsItsWelcomeScreenWithoutTheSidebar`, `FileListPhoneTests.testTabsAreAsWideAsTheirNamesAndOtherwiseEven`, and hosted on an iPad simulator `WelcomeTourDuoLayoutHostedTests` (4) and `WelcomeTourPhoneLayoutHostedTests` (2). Seen in Graphite in the iPhone Duo simulator (iOS 27.2) as a first launch: the four pages closed; pages 2, 3 and 4 unfolded; page 4 half open and closed again; Take the Tour unfolded on page 3; the welcome screen alone on the open display and beside a sidebar opened by hand; the sidebar coming with a new vault. The device held upright was looked at only in a small app with the tour's own views, not in Graphite.

## 5. Bars on the side

Issue: [#541](https://github.com/Graphite-Note/Graphite/issues/541)

Request (2026-12-24): study and improve the look and the feel of Graphite on iPhone Duo, which is neither an iPhone nor an iPad. The study ran main 1bd16866 on the iPhone Duo simulator (iOS 27.2) closed, open in both orientations and half open.

What the study found: the closed display and the open one in landscape stand the system's bars in a column on the side, and Graphite kept laying out for bars at the top and the bottom. On the closed display, the note's bottom bar lay over the text while half of the side column was empty, and the three view icons, a wide item that cannot stand in the column, held a row of 58 points of their own. On the open display in landscape, the title row and a tab bar with one tab took 127 of 669 points; with the keyboard up the note kept about 220 points, and about 170 half open, where Undo and Redo took a third row.

Decisions:

- The system says where its bars stand (`EnvironmentValues.toolbarVerticalEdge` in SwiftUI, `UITraitCollection.verticalBarEdge` in UIKit, iOS 27.1). Views read it as `sideBarsEdge`; no rule asks for the device's name. In portrait on the open display, and on every other iPhone and iPad, the value is nil and nothing changes.
- With the bars on the side, a note's three views are one button showing the view in use, whose menu names all three. The three icons stay where bars are horizontal.
- With the bars on the side, a row of tabs shows from the second tab on, as on the Mac, and names the open files, so the bar has no title above it. A single note is named in its text. New Tab, Split Right and Show All Tabs are in ••• while the row is away.

- [x] The closed display: Links and Outline, Find Note, the open tabs (from two) and New Note stand in the system's side column, not in a bar over the text.
  Done 2026-12-24: `PhoneSideBar`. Seen in the iPhone Duo simulator (iOS 27.2), upright and sideways both ways. Where the column is short, Links and Outline is in •••.
- [x] A note's view button takes one place in the side column, on both displays, and the row above the note goes.
  Done 2026-12-24: `NoteViewModeMenu`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The open display in landscape: Undo and Redo in the side column, with no row of their own, also half open; no row for one tab; no second row for a title.
  Done 2026-12-24: `DocumentToolbarLayout.usesControlRow`, `TabBarVisibility`. Tests: `SideBarsLayoutTests`. Seen flat and half open, typing.
- [x] New Tab, Split Right and Show All Tabs in ••• while there is no row of tabs, and Rename while the bar has no title.
  Done 2026-12-24: `WorkspaceTabCommands`. Tests: `SideBarsLayoutTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The getting-started tour beside the column: a card without an arrow, as the system draws the column's buttons and gives no popover a place to point at (tried 2026-12-24 with the buttons, a menu and a wrapped view). Its steps are those of the screen in use. On the open display the tour waited for Find Note and New Note, which are not there, and never ended.
  Done 2026-12-24: `GettingStartedSideCard`, `GettingStartedScreen`. Seen from its first step on the closed display, opened during the tour, to Done on the open one.
- [x] The Duo's guide: Lesson 3 says where the three views are.
  Done 2026-12-24: the page is changed; the app downloads it once the guides are pinned to a commit that has it.

## 6. The sidebar on the open display

Issue: [#540](https://github.com/Graphite-Note/Graphite/issues/540)

What the study found: the sidebar beside the documents was the phone's whole-screen list squeezed into a column. The labelled tabs collided ("PropertiesBookmarks"), file rows showed through them, and the vault's name and Settings were folded into •••.

Decision: the phone's list is for a window as narrow as a phone. The open display is wide, so its sidebar is the iPad's.

- [x] The sidebar beside the documents has the iPad's panel switch, filter field and vault bar with Settings; the closed display keeps the phone's list.
  Done 2026-12-24: by the window's width, no longer by the device. Seen in the iPhone Duo simulator (iOS 27.2).

- [x] Two notes side by side on the flat open display have its whole width. Split Right left the files beside them, and each note was a column of 280 points (asked 2026-12-24: "can we have 2 notes side by side on the duo?").
  Done 2026-12-24: the sidebar makes way as it does on the fold and is back when one side is left (`SidebarMakesWayAtFold`). Shown by hand, it stays. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] Files, search results, bookmarks, pictures, Find and links in a note offer Open to the Right while the device is open. They left it out on every iPhone.
  Done 2026-12-24: by the window's width (`WorkspaceModel.offersOtherSide`). Hosted test: `DeviceOpenedWhileTypingHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A command keeps its name when the device is opened, and a note's ••• has Add Property on the open display too. By the window's width, the open display had the iPad's names ("Map view: Open map view" for "Map View"), and Add Property was left out.
  Done 2026-12-24: by the device, not the width (`CommandPalette.listed(_:on:isCompactWidth:)`, `SettingsDevice.noteMenuOffersAddProperty(isCompactWidth:)`). Tests: `PhoneBottomBarTests`. Seen in the iPhone Duo simulator (iOS 27.2), open: **Add Property…** in the menu and **Map View** in the Command Palette.

## 7. Opening and closing the device while typing

Issue: [#542](https://github.com/Graphite-Note/Graphite/issues/542)

What the study found: opening the device while typing in a note closed the keyboard and lost the cursor, and text typed in Find was gone. The note's title was set through two branches, one per width, so SwiftUI made the whole document again when the width changed; Find had one branch per width too.

- [x] The keyboard and the cursor stay in a note when the device opens or closes.
  Done 2026-12-24: `DocumentTitle` sets the title from behind the document. UIKit ends the typing as the note's view moves to the other display's column, before or after the view has its new width, and the note takes the keyboard back (`TypingBeforeAMove`). Hosted test: `DeviceOpenedWhileTypingHostedTests`, four times in a row on the Duo.
- [x] A note that was in front stays in front when the device is opened upright. The split view showed its sidebar by itself there, over the note.
  Done 2026-12-24: `GraphiteRootView.keepNoteInFrontOfFiles`. Hosted test: `DeviceOpenedWhileTypingHostedTests`. Not looked at in the simulator.
- [x] The text typed in Find stays when the device opens or closes, and `>` lists the commands on both displays.
  Done 2026-12-24: hosted test: `DeviceOpenedWhileTypingHostedTests`.
- [x] The device closed while a note beside Links and Outline is typed in: typing goes on in the note. The panel came over it as a sheet, the note's keyboard lay across that sheet, and the line typed in was out of sight.
  Done 2026-12-24: the panel that stood beside the note is put away on the closed display while the note is typed in (`GraphiteRootView`); asked for there, from the command list say, it still comes. Hosted test: `DeviceOpenedWhileTypingHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] Links and Outline chosen with Return in the command list shows. A phone's field reported the press twice, and the second one put the panel away again; every command that turns something on or off did the same.
  Done 2026-12-24: a palette runs one row for a press of Return (`QuickPalette`). Hosted test: `testReturnReportedTwiceRunsTheRowOnce` in `DeviceOpenedWhileTypingHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The writing panels fit the open display. Sideways, one page was stretched over 951 points: its keys stood far apart, and the other page was behind a swipe (reported 2026-12-24 with a picture).
  Done 2026-12-24: sideways the text's keys are on the left half and the blocks on the right, meeting at the fold, with every key there once and no dots; upright a page keeps to the middle, 480 points wide (`KeyboardPanelArrangement`). A phone held sideways has both pages too. Hosted tests: `PhoneKeyboardPanelLookHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2), flat, upright and half open at 120 degrees, where no key lies on the fold.

## 8. Apple Pencil on the Duo

Issue: [#543](https://github.com/Graphite-Note/Graphite/issues/543)

Apple Pencil (USB-C) writes on both displays of iPhone Duo (Apple's technical specifications of iPhone Duo, read 2026-12-24); it has no double tap and no squeeze, and the Duo does not support its hover. Graphite treated the Duo as a phone no Pencil writes on.

Decisions:

- What writes on a page (`PageWritingInput`) is separate from which device the settings are worded for (`SettingsDevice`).
- On the Duo a finger draws until "Only Draw with Apple Pencil" is on in the system's settings; from then on a finger scrolls, and a PDF opens ready to write on, as on the iPad. A choice made with Draw with Finger is kept.

- [x] Settings › Drawings lists the Pencil's settings on the Duo: tools, shapes, erasing, highlighter, palm rejection and the two-finger tap; not the double tap and the squeeze.
  Done 2026-12-24: `SettingsDevice`, `PageWritingInput`. Tests: `PageWritingInputTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A PDF and a drawing follow "Only Draw with Apple Pencil" on the Duo.
  Done 2026-12-24: `PageWritingInput`. Tests: `PageWritingInputTests`. The simulator has no Apple Pencil to try it with.

## 9. Every pose

Issue: [#545](https://github.com/Graphite-Note/Graphite/issues/545)

Request (2026-12-24): go through Apple's [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) and prepare Graphite for every pose of the device.

The poses, each looked at in the iPhone Duo simulator (iOS 27.2), and where the system stands the bars:

| Pose | Bars | What Graphite shows |
| --- | --- | --- |
| Closed, upright | right | One column: the file list or a document |
| Closed, sideways, camera on the left | left | The same, the column on the left |
| Closed, sideways, camera on the right (a tent stands this way) | right | The same |
| Open, sideways | right | The sidebar beside the document, or Links and Outline beside the note |
| Half open like a book | right | The same, the sidebar or the panel on its own side of the fold |
| Open, upright | top | The document, the sidebar over it, or Links and Outline beside the note |
| Half open like a laptop | top | The same; the keyboard fills the lower half |

What the walk found:

- **The app froze for good** when the half-open device was turned while the sidebar showed. A split view with an inspector column, shown or not, leaves UIKit solving the columns' layout without end (`-[_UISplitViewControllerAdaptiveImpl _solveLayout]`). An app of thirty lines without Graphite's code freezes the same way, whatever the columns' widths and the split view's style, so it is the system's fault; folding, unfolding and turning the flat device are fine. An iPhone cannot tell beforehand whether it folds.
- Turning or unfolding the device posts `keyboardWillShowNotification` with no keyboard, at times with a whole keyboard's frame, and no notice that it left. Graphite took its buttons away until something was typed. A notice now counts when something that takes text has the focus (`KeyboardNotice`), the system's find bar included.
- While typing on the closed display held sideways, the column with Home and ••• went, though the camera keeps its place empty anyway.
- The keyboard lay over the files when the sidebar was opened over a note being typed in.
- Two notes on the two halves: a drawing in a note stayed at its earlier place, over the text, after the device was folded. The drawings were placed by the lines laid out for the earlier width, and nothing placed them again.
- Two notes on the two halves with the sidebar shown: the sidebar took one half and both notes shared the other, 230 points each.
- Two tabs in a side as narrow as a half: the second title was cut off by the end of the row.
- The tab overview's cards and its search field, and the library's tiles when their number of columns was odd, lay across the fold.
- With the library shown, the window's bar went away. The column at the side stood empty, and a note open beside the library had no view button, no Links and no ••• (on an iPad too).
- Opening the device with the Links and Outline sheet up showed the panel for half a second and closed it: SwiftUI reports the sheet's end late, through the binding from before the device was open.
- Library mode, started on the closed display: opening the device showed the sidebar beside the library, as the system writes that every column shows.
- What's New, half open: the system draws that sheet in glass there, and the pinned version headers were white boxes on it.
- Opening and closing the device did not go on with what was in front. A note opened on the open display was behind the file list once the device was closed. In Library mode the library in front became the note once closed, and "No file is open" once open.
- At the largest text sizes, the names in Links and Outline were cut to "Ideas for…", all alike, and the Edit button covered half of a drawing on the closed display.

Decisions:

- No iPhone uses the system's inspector. Links and Outline is a sheet in a phone's width and a panel beside the note on the open display (`PhoneLinksPanel`): 300 points wide, or the whole side beyond the fold of a book. The sidebar and the panel take turns, as the display has no room for both beside a note. The Mac takes the inspector without a branch around it: with one, a sidebar that was hidden did not come back (found by `MacWindowToolbarAndSidebarTests`; the iPad, which has the branch, is checked by `SidebarAndTitleBarHostedTests`).
- A button keeps its name and its symbol on both displays: Links and Outline is a link closed and open, not Inspector.
- The column drops its lowest buttons into ••• first, so what a document is opened for stays: a note's view, a PDF's Write. Greyed Undo and Redo wait for a step to undo in a PDF.
- With two notes side by side, a book's fold is between them: the sidebar makes way, folded or flat, and is back when one side is left (`SidebarAtFold`). Shown by hand, it stays. After Focus, the library or Links and Outline was opened on the folded display, it stays away.
- A grid beside a fold has the same number of columns on each half, placed on its own half (`DisplayFoldLayout.gridColumns`), so a number of columns that is odd needs no exception.
- What is in front on one display is in front on the other: the note, or the library, which is the closed display's file list. A note that Home is still closing when the device opens stays in its tab.
- The library's New, Find a File, View Options and Settings stand in the column at the side while the library fills the window. With a note beside it, the bar is the note's and the library keeps them beside its folder's name. The iPad's bar stays for a note beside the library as well.

- [x] Turning the half-open device never freezes, with the sidebar shown and hidden, and with Links and Outline shown.
  Done 2026-12-24: no inspector on any iPhone. Turned in the simulator with the sidebar shown and hidden, with two notes and with Links and Outline.
- [x] Links and Outline beside the note, flat, like a book with the fold between them, and upright; closing the device makes it the sheet and opening it the panel again.
  Done 2026-12-24: `PhoneLinksPanel`. Hosted test: `PhoneLinksPanelHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2). The sheet swiped away on the closed display stays away.
- [x] The buttons stay after the device is turned or unfolded.
  Done 2026-12-24: `KeyboardNotice`. Tests: `KeyboardNoticeHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The column stays while typing on the closed display held sideways, and opening the sidebar over a note ends the typing.
  Done 2026-12-24: Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A PDF's Write stays in the column; Draw is in a note's ••• once, not twice.
  Done 2026-12-24: Seen in the iPhone Duo simulator (iOS 27.2).
- [x] Undo and Redo stay in the row of tabs on the upright display with the panel beside the note, or two sides, not in a third row.
  Done 2026-12-24: Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A note, and a canvas's board, reach the bottom of the open display, as on the closed one; the board's color goes on under the bars. Where a bar stands at the bottom, as on every other iPhone, the board ends above it.
  Done 2026-12-24: Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A note starts right below the closed display's status bar and stays where it is as the keyboard rises. The bar's 24 points and the home indicator's 34 counted twice: once from Graphite and once from UIKit, which also left 34 points too many below a note on every iPhone.
  Done 2026-12-24: `MarkdownTextView.insetAdjustment`. Hosted test, failing before on the Duo: `NoteMotionPhoneHostedTests.testAShortNoteStaysWhereItIsAsTheKeyboardRises`. Not looked at in the simulator.
- [x] A note begins below the sidebar button when the device opens with Links and Outline shown. The height the bars cover passes through zero as the device opens, and the copy of it kept that zero, so the note began under the button and could not be pulled clear of it.
  Done 2026-12-24: the heights are read in the layout that places the note (`PhoneDocumentUnderBars.swift`). `NoteTextUnderPhoneBarHostedTests` holds the rule without repeating the fault. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The words under the title of the upright display are whole ("201 words"), not cut short.
  Done 2026-12-24: Seen in the iPhone Duo simulator (iOS 27.2).
- [x] Two notes on the two halves: the divider on the fold and down to the bottom edge, no sidebar beside them, whole tab titles, and each drawing at its own line after folding.
  Done 2026-12-24: `SidebarAtFold`, `RenderedBlockPlacement.isOnOutdatedLines`. Tests: `SidebarAtFoldTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The tab overview's cards, its bar and the library's tiles stand beside the fold.
  Done 2026-12-24: `DisplayFoldLayout.gridColumns`. Tests: `DisplayFoldLayoutTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] Library mode: the library's controls in the column at the side, and a note's own while it is open beside the library, on the Duo and the iPad.
  Done 2026-12-24: `LibraryView.sideBarItems`. Hosted test: `PhoneAndLibraryLayoutHostedTests`. Seen on the Duo; the iPad by the test.
- [x] Library mode started on the closed display has no sidebar beside the library once the device is open.
  Done 2026-12-24: hosted test: `LibraryModeSidebarHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] What's New in one color on the half-open display.
  Done 2026-12-24: the page has a background of its own. Seen in the iPhone Duo simulator (iOS 27.2). Hosted test, that an update still counts as seen only once the page shows: `WhatsNewAfterUpdateHostedTests`.
- [x] Settings beside the fold: opened flat, the list is on one half and the page on the other once the device is folded like a book; opened half open, the system gives the sheet one half. Each page's title is in its bar.
  Done 2026-12-24: hosted test: `SettingsPagesHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] What was in front, a note or the library, is in front after the device is opened or closed.
  Done 2026-12-24: `GraphiteRootView.keepWhatIsInFront`. Hosted test: `PlaceKeptAcrossDisplaysHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The largest text sizes: whole names in Links and Outline, and a drawing not covered by its Edit button. Dark appearance and a right-to-left language in the same poses.
  Done 2026-12-24: `lineLimitForTextSize`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] A page of a PDF that filled the width fills it again after the device is closed or opened. The document takes a width while it is in no window as the device changes displays, and its zoom counted as the reader's own from then on: the page was half as wide as the closed display.
  Done 2026-12-24: `GraphitePDFDisplayView.rememberPlaceBeforeResizing`. Hosted test: `PDFResizeFittingHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The vault's name under the files makes way for the keyboard while the sidebar's search is used on the open display, which left two files in sight.
  Done 2026-12-24: `StandingAsideForKeyboard`. Hosted test: `VaultNameAtKeyboardHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).
- [x] The sidebar is as it was when the device is opened again: put away by hand, or by two notes side by side, it came back each time, as the closed display stands upright and opening the device read as a turn sideways. A file list that was in front still shows. A window launched with two notes starts without the sidebar and leaves it to its button.
  Done 2026-12-24: `GraphiteRootView.keepNoteInFrontOfFiles`, `SidebarMakesWayAtFold`. Hosted test: `PlaceKeptAcrossDisplaysHostedTests`. Seen in the iPhone Duo simulator (iOS 27.2).

Not explained: once, in the iPhone Duo simulator on 2026-12-24, a heading's fold arrow stood 200 points above its heading after the device was opened with a PDF in front of the note. It did not happen again. `EditorWidthChangeHostedTests` holds the arrows beside their headings after a width taken outside a window.

## 10. The search and the lists' bar on the closed display

Issue: [#575](https://github.com/Graphite-Note/Graphite/issues/575)

Found 2026-12-25 by `FileListPhoneAccessibilityHostedTests.testAListChosenInTheSearchEndsTheSearchAndHasItsBar`, which failed now and then on the iPhone Duo simulator (iOS 27.2) and never on the iPhone 17 Pro's: Back over Tags or Properties was a chevron alone.

- [x] Back keeps the name of the list it goes to, and the vault's name has the bar's room. Whether a name fits was decided by the width of the list. On the closed display the system's buttons stand in a column beside the list, which narrows the list (382 points) and not the bar above it (466), and a search field left open there narrows it again, to 294. The bar's own width is measured now. The same mistake had been excused in the test of the bar's widths as a lack of room at 320 points; that exception is gone.
  Done 2026-12-25: `FileListPhonePage.barWidth`, `onPhoneBarWidthChange`. Tests: `FileListPhoneNavigationTests.testTheBarIsAsWideOnIPhoneDuoWhateverStandsBesideTheList` holds the rule; hosted on iPhone Duo and iPhone 17 Pro simulators (iOS 27.2), `testAListChosenInTheSearchEndsTheSearchAndHasItsBar` passed 40 of 40 times on the Duo and 10 of 10 on the iPhone, and the whole class 3 times on the Duo and once on the iPhone. Before, the same test passed 19 of 20 times on the Duo, so 40 clean runs alone could be chance (one time in eight); that the width no longer comes from the list is what removes the fault. Repeated 150 times more on the Duo before landing, it passed every time. Pictures of each step in a window of the closed display's size show Back with its name. A first try, a Back button that is never narrower than its name, changed nothing (18 of 20) and was dropped.
- [x] The search field closes when Tags or Properties is chosen from it as soon as they appear. Chosen in that moment, the field stays half off the screen with the keyboard, without its ×, and the list beside it is 88 points narrower; later choices do not close it. The field takes some 0.6 seconds to come up there, and is up once the search leaves and returns by itself, a millisecond apart. In 18 timed rounds all 12 choices made up to 0.45 seconds after the field took the keyboard left it open, and all 6 made from 0.54 seconds on closed it. On the iPhone 17 Pro it closes at any pace. A choice made too soon now waits for the field, where the system's buttons stand beside the list; elsewhere nothing waits.
  Done 2026-12-25: `PhoneSearchOpening`. Tests: `FileListReviewTests` holds what waits, for how long and what does not; hosted on iPhone Duo and iPhone 17 Pro simulators (iOS 27.2), `testAListChosenTheMomentTheSearchOffersItClosesTheField` passed 20 of 20 times on the Duo and 5 of 5 on the iPhone, and failed 5 of 5 on the Duo with the wait taken out. The whole class passed on both. Pictures from the Duo show each list at its full width, with its title and Back.
- [x] A search asked for on the closed display stays open, and a list chosen while it is still coming up never leaves its field stuck. The 1.2 seconds a chosen list waited at most were too short on a busy device.
  Done 2026-12-27: HUNT-1196 in [Bug-hunt-todo.md](Bug-hunt-todo.md) section 24, with what is left of the system's own fault.
