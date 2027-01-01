# Snappier on the Mac: TODO

Created: 2026-12-22.

Status: baseline measured 2026-12-22 on main 20deac15; the launch no longer waits for Photos and iCloud (section 1), a split keeps the side that was open (section 2), that side keeps its reading place (section 3), and the menus of the menu bar and of the toolbar are made later (sections 4 and 5), formulas need no graphics renderer (section 6), scrolling in Reading lays no text out again (section 7), the Files filter keeps its rows from letter to letter (section 8), a launch makes the toolbar's document buttons once (section 9), a window is resized over formulas without painting their empty places (section 10), a long table comes back into view with the rows it shows (section 11), views ask for their types directly (section 12), a start makes less of the sidebar and of the New button (section 13), and it draws the note's text before the toolbar's buttons (section 14). Each fix is a numbered section with its times before and after.

## Request

Requested 2026-12-22: make the app faster and snappier everywhere, and keep improving. This file covers the Mac. Each fix is measured before and after with the same build setup, and an idea that gains nothing is recorded under "Measured and dropped" instead of built.

Earlier work this builds on: `View-switching-speed-todo.md` (switching views, tabs and panels) and the memory and speed run of 2026-12-18 and 2026-12-19.

## Baseline

`MacSnappinessBenchmarks.swift` (`PerformanceBenchmarkTests/testMac…`), Release build of the package, the whole window (1,440 × 900) with a made-up vault of the shape of a large real one: 1,400 notes, 31,400 pictures, 1,000 subjects. Five rounds each, on 2026-12-22 at 03:25 with other builds running on the Mac (load average 9 to 19), so differences below about 10 ms are noise. Times are in milliseconds from the action:

- **shown**: until the window has drawn the change;
- **longest step**: the longest time the main thread was taken without a pause, which is how long a click or a key waits;
- **busy**: until the main thread is quiet, with work that follows the change.

`open:X` opens X in the same tab; `leave:X` opens the short lecture note again from X. In `launch-last-vault` the process already runs, so the system's own start of an app is not included, and its first round has cold caches.

| Scenario | Shown, first | Shown, median | Shown, worst | Longest step, median | Busy, median |
| --- | --- | --- | --- | --- | --- |
| launch-last-vault | 3035 | 521 | 3035 | 167 | 913 |
| graph-open | 100 | 61 | 100 | 61 | 92 |
| graph-leave | 141 | 110 | 141 | 109 | 151 |
| second-window-root-view | 295 | 289 | 295 | 289 | 478 |
| open:Start_here.md | 171 | 80 | 171 | 67 | 80 |
| leave:Start_here.md | 48 | 50 | 72 | 42 | 50 |
| open:README.md | 94 | 76 | 94 | 72 | 821 |
| leave:README.md | 51 | 61 | 68 | 53 | 61 |
| open:Tables.md | 145 | 113 | 145 | 103 | 468 |
| leave:Tables.md | 75 | 75 | 112 | 63 | 75 |
| open:Pictures.md | 58 | 65 | 74 | 58 | 81 |
| leave:Pictures.md | 71 | 55 | 71 | 45 | 55 |
| open:Math.md | 81 | 69 | 94 | 62 | 69 |
| leave:Math.md | 54 | 51 | 83 | 46 | 51 |
| open:Callouts.md | 115 | 81 | 115 | 75 | 81 |
| leave:Callouts.md | 59 | 53 | 59 | 45 | 53 |
| open:Diagrams/Flowcharts_and_sequences.md | 48 | 50 | 55 | 44 | 54 |
| leave:Diagrams/Flowcharts_and_sequences.md | 52 | 50 | 53 | 43 | 50 |
| open:Lectures/Long_lecture.md | 92 | 83 | 92 | 77 | 83 |
| leave:Lectures/Long_lecture.md | 58 | 61 | 64 | 50 | 61 |
| open:PDFs/PDF_embeds.md | 51 | 51 | 54 | 44 | 414 |
| leave:PDFs/PDF_embeds.md | 57 | 61 | 69 | 53 | 61 |
| open:PDFs/Lecture_slides.pdf | 194 | 132 | 194 | 132 | 172 |
| leave:PDFs/Lecture_slides.pdf | 102 | 99 | 102 | 93 | 99 |
| open:Notebooks/Lab_notebook.pdf | 166 | 131 | 178 | 131 | 172 |
| leave:Notebooks/Lab_notebook.pdf | 114 | 100 | 114 | 93 | 100 |
| open:Canvas/Course_map.canvas | 104 | 89 | 104 | 83 | 105 |
| leave:Canvas/Course_map.canvas | 104 | 103 | 105 | 94 | 103 |
| open:Tasks.base | 68 | 111 | 116 | 111 | 112 |
| leave:Tasks.base | 110 | 113 | 114 | 95 | 113 |
| open:Gallery.base | 65 | 97 | 104 | 97 | 98 |
| leave:Gallery.base | 106 | 108 | 124 | 93 | 108 |
| open:Places.base | 65 | 113 | 125 | 113 | 124 |
| leave:Places.base | 114 | 111 | 116 | 94 | 111 |
| split-open | 134 | 125 | 143 | 125 | 223 |
| split-close | 145 | 172 | 173 | 172 | 197 |
| panel:tags | 23 | 91 | 92 | 91 | 108 |
| panel-back-from:tags | 30 | 33 | 39 | 33 | 98 |
| panel:properties | 20 | 64 | 66 | 65 | 83 |
| panel-back-from:properties | 31 | 33 | 34 | 32 | 102 |
| panel:bookmarks | 18 | 18 | 19 | 18 | 31 |
| panel-back-from:bookmarks | 24 | 24 | 26 | 27 | 89 |
| panel:calendar | 46 | 37 | 46 | 37 | 50 |
| panel-back-from:calendar | 24 | 24 | 26 | 24 | 80 |
| folder-expand | 14 | 2 | 14 | 8 | 0 |
| folder-collapse | 2 | 2 | 2 | 8 | 0 |
| search-first | 115 | 96 | 118 | 52 | 96 |
| search-next | 49 | 45 | 58 | 26 | 45 |
| search-clear | 27 | 28 | 31 | 28 | 84 |

Making the launch window with the root view, before the vault: 446 ms the first time, then 130 to 165.

Typing and resizing, per step (one key, or one step of a window edge being dragged; a 60 Hz frame is 16.7 ms):

| Scenario | Median | 95th percentile | Worst | Steps over 16 ms |
| --- | --- | --- | --- | --- |
| Typing, short note, Live Preview | 6.7 | 11.3 | 20.9 | 1 of 85 |
| Typing, short note, Source | 6.0 | 7.8 | 9.5 | 0 of 85 |
| Typing, long lecture, Live Preview | 5.8 | 11.3 | 13.0 | 0 of 85 |
| Typing, long lecture, Source | 5.6 | 7.9 | 13.3 | 0 of 85 |
| Resizing, long lecture, Live Preview (median of 3 runs) | 18.3 | 21.7 | 23.7 | 42 of 60 |
| Resizing, long lecture, Reading (median of 3 runs) | 18.3 | 25.4 | 26.6 | 45 of 60 |

## 1. Launch without waiting for Photos and iCloud

Issue: [#487](https://github.com/Graphite-Note/Graphite/issues/487)

- [x] A window opens without the main thread waiting for system services nobody asked for. Done 2026-12-22: the three changes and the times below. Tests: `PhotoPickerWhenAskedTests` (Mac: no picker is made when a page opens, and it opens each time it is asked for), `PhotoPickerWhenAskedHostedTests` (iPad simulator, iOS 27.2: the system's own photo picker opens, closes and opens again), and `VideoDownloadsTests`, `MenuItemLabelTests` and the other tests of the changed views still pass. Not checked: a vault in iCloud, which no test can make, and choosing a photo by hand in the Mac app.

A `sample` of a launch (2026-12-22, a Release copy of the app over the made-up vault) showed three things in the window's opening that no one had asked for:

- The New button, every note, every PDF and every cover had SwiftUI's `photosPicker`, which connects to the system's Photos service as soon as it is part of a view, shown or not; the main thread waits for the answer. In a window of its own with nothing else in it, the picker took 80 ms (98 ms against 16 ms, five runs each). It is now made the first time it is asked for (`photoPickerWhenAsked`), for the New menu, a note's Photos, a PDF's pictures, a drawing's pictures, a note's cover and a folder's picture.
- `VideoDownloads.useVault` asked on the main thread whether a cloud keeps the vault's folder, for which the system first loads a framework: 8 to 10 ms, once. It is now asked away from the main thread.
- The New button's menu named its symbols, which SwiftUI looks up while the toolbar is laid out although the menu is closed. It now hands them over as made images, as the other toolbar menus do (`MenuItemLabel`).

Measured with `testMacLaunchingWithTheLastVault`, four runs of each build in turns (load average 59 to 414 from other builds, so the times are longer than on a quiet Mac), medians in milliseconds:

| Step | Before | After |
| --- | --- | --- |
| First launch of the process: the window with the root view | 411 | 373 |
| First launch: from there until the last note is shown | 701 | 536 |
| Later launches: until the last note is shown | 465 | 398 |

## 2. A split keeps the side that was open

Issue: [#503](https://github.com/Graphite-Note/Graphite/issues/503)

- [x] Opening or closing the other side of a split keeps this side's views. Done 2026-12-22: `WorkspacePanes` lays out one side or two with the same `SplitSidesLayout` and knows each side by its group. Tests: `SplitSidesLayoutTests` (Mac: the row of tabs stays the same view when the other side opens and when it closes, which fails on the code before; and the lengths of a split), and `SplitDownTests` and the hosted split tests still pass.

With one side open the documents area was a pane, and with two a geometry reader around a stack, so SwiftUI took down the side that stayed, its tab bar and its toolbar included, and made them again. The scroll position of its row of tabs went with them.

Measured with `testMacSplitsAndPanels` on main 2b07d631, three runs of each build in turns, 15 openings and 15 closings each (load average 18 to 133 from other builds), medians in milliseconds:

| Step | Before | After |
| --- | --- | --- |
| Opening a split, until it is shown | 142 | 99 |
| Closing it, until the other side is alone | 186 | 122 |
| Closing it, work on the main thread | 209 | 171 |

The work on the main thread for an opening is the same within the noise (246 and 267 ms). Steps of 12 to 16 ms in the 0.4 seconds after an opening are waits of the measurement: they take 1 to 2 ms of processor time, and no layer of the window changes.

## 3. The reading place stays when a split opens or closes

Issue: [#504](https://github.com/Graphite-Note/Graphite/issues/504)

- [x] The line at the top of a long note stays there from the first picture on when a split opens or closes. Done 2026-12-22: the editor goes back to its line in the layout of the first new width, before anything is drawn, and once more when the width has settled. Tests: `MacMarkdownEditorWidthChangeTests.testANewWidthKeepsTheLineAtTheTop` (now at once), `.testTheLinesAboveAreLaidOutOnceTheWidthHasSettled` and `.testALinePartlyScrolledOffStaysWhereItIs`, which fail on the code before. Checked in a whole window with a made-up long lecture, eight openings and closings: the same line at the top in every frame.

Four faults:

- The editor waited 0.35 seconds for the width to settle and showed another passage until then. Only the steps of a live resize (the window's edge, a panel sliding) wait now.
- With the line still found at the top, the editor took the lines above it for laid out. They were laid out about a second later, and the view stood several sections further on (seen in a 40 KB lecture read in its middle).
- In a wider column a note becomes shorter, and AppKit scrolls up to its new end. The editor took that for the person's own scrolling and gave the line up. A scroll while the text view changes its size or lays itself out is now AppKit's.
- After the whole note had been laid out in the narrow column, TextKit kept those heights for the lines above in the wide one, so the view stopped at the note's end, 19 paragraphs from its line in the test. That layout is discarded when the line does not land in its place.

## 4. The menus get their items after the window

Issue: [#533](https://github.com/Graphite-Note/Graphite/issues/533)

- [x] The first window no longer waits for the menu bar's items. Done 2026-12-23: `MacMenuBarItems`. Tests: `MacMenuBarItemsTests`. Checked in a re-signed copy of the app with a generated vault: ⌥⌘N opens a second window before any menu was opened, and after ⌘ goes down File, Edit, Format, View, Insert, Tools and Go hold all their items.

SwiftUI makes every item of the menu bar, with its picture, its shortcut and its submenus, before the first window. It hands a menu its items again each time the menu opens, so nobody sees the ones made at launch, and only a shortcut needs them. File, Edit, View, Format, Insert, Tools and Go now start with one dimmed item each, which keeps them in the menu bar, and offer the rest when the application has finished launching: the window is on screen then, and no click or key has been handled. The items are made when a menu opens, or all at once when ⌘ or ⌃ first goes down, before the key held with it is looked up (about 40 ms of work on the main thread, once in a launch). Settings asks for them too, as its Keyboard Shortcuts page shows the keys they hold.

Measured with Release copies on main e02b9112, started in turns, medians with the range (load average about 32 with the note, 21 to 68, and about 17 without a vault):

| Launch | Before | After |
| --- | --- | --- |
| First window, a vault and a note open (12 starts each) | 666 ms (473 to 1,879) | 635 ms (458 to 719) |
| Memory once settled, the same | 104.0 MB | 95.6 MB |
| First window, no vault (8 starts each) | 527 ms (437 to 729) | 497 ms (394 to 700) |
| Memory once settled, the same | 55.3 MB | 48.6 MB |

The ranges of the times overlap, so the gain in time is a tendency and the gain in memory is the certain part. These copies also held section 5.

## 5. The menus in the bar of a PDF, a canvas and other documents are made on a click

Issue: [#534](https://github.com/Graphite-Note/Graphite/issues/534)

- [x] Add Page and More of a PDF, More of a canvas and the More of other documents make their entries when they are opened. Done 2026-12-23: `ToolbarMenuMadeOnClick`, which Format, Insert and More of a note already used. Tests: `MacDocumentToolbarMenusTests`, `MacNoteMoreMenuCoverTests`, and on iOS `PDFAddPageMenuHostedTests`, as Add Page has its entries in a view of its own now. 

A SwiftUI menu in the Mac's toolbar made every entry as an AppKit menu item each time AppKit laid the toolbar out: when a document came to the front, and for a PDF at each page scrolled to, as Add Page names the page.

Measured with `testMacOpeningEachKindOfFile` on main ca07e706, four runs of each build in turns, 16 openings each (load average 15 to 33), medians with the range. The instructions are those of the whole process, which vary far less with the load than times do:

| Step | Before | After | Instructions, in millions |
| --- | --- | --- | --- |
| Opening a PDF of slides, until it is shown | 257 ms (213 to 362) | 112 ms (99 to 188) | 2,334 to 1,033 |
| Going back from it to a note | 176 ms (149 to 225) | 139 ms (105 to 202) | 1,066 to 1,028 |
| Opening a canvas | 163 ms (131 to 203) | 107 ms (78 to 123) | 1,164 to 845 |
| Going back from it to a note | 183 ms (153 to 272) | 140 ms (118 to 220) | 1,096 to 1,077 |
| Opening a note with formulas | 118 ms (101 to 153) | 91 ms (82 to 109) | 953 to 819 |

An earlier comparison on main b1618432 under a load average of 60 to 118 had shown the way back to a note slower (117 to 182 ms from the PDF). That was not seen again, and the instructions show no added work.

## 6. Formulas without the graphics renderer

Issue: [#550](https://github.com/Graphite-Note/Graphite/issues/550)

- [x] A note with formulas no longer starts a graphics renderer (a Metal device) for them. Done 2026-12-24: `Math.image` (SwiftUIMath patch 29) and the empty mask behind an attachment (Textual patch 62). Tests: `AppProjectTextualPatchTests.testAFormulaDrawnOnTheProcessorIsThePictureSwiftUIMade` and `testTheRoomOfAnAttachmentIsTheSameWithoutTheRenderer`. Checked: the package tests of formulas and of the reading view, the Mac and iOS builds, and `MathSnippetHostedTests`, `LivePreviewCalloutTableHostedTests` and `KeptTextLayoutHostedTests` on the iPad simulator (15 tests).

SwiftUI resolves `ImageRenderer` and `Image(size:renderer:)` through its renderer for the graphics processor. The first one of a launch took about 200 MB for a second, and part of it stayed. A formula in a line of Live Preview was drawn with the first, and every attachment held its place in the line with the second. A formula's picture is now filled from its outlines on the processor, with the same size and place, and on the Mac an attachment's place is a mask of one bit for each pixel with nothing painted.

Release copies of main 1bd16866 without and with the change, started ten times each in turns with a 28-file vault and a note with formulas and a drawing (load average 58 to 122), medians with the range:

| Start with the last note | Before | After |
| --- | --- | --- |
| Peak memory | 295.0 MB (293.5 to 297.8) | 83.9 MB (83.1 to 84.5) |
| Memory once settled | 92.8 MB (92.5 to 93.3) | 79.5 MB (78.7 to 81.3) |
| First window | 508 ms (364 to 868) | 511 ms (364 to 884) |
| Processor time until settled | 1,330 ms (1,067 to 2,113) | 1,557 ms (1,050 to 2,039) |

The processor time is higher in the median, with ranges that lie over each other at that load. The instructions of opening notes, which the load hardly changes, show no added work. `testMacOpeningEachKindOfFile`, five runs of each build in turns, 20 openings each (load average 10 to 29):

| Opening | Before | After | Instructions, in millions |
| --- | --- | --- | --- |
| A note with formulas | 60.5 ms (55 to 77) | 57.5 ms (55 to 61) | 684 to 675 |
| A long lecture | 77.5 ms (68 to 94) | 74.5 ms (72 to 159) | 927 to 928 |
| A note with callouts | 74.5 ms (67 to 85) | 73.5 ms (72 to 124) | 809 to 809 |
| A note with text | 54.5 ms (51 to 67) | 56 ms (45 to 63) | 668 to 670 |

The slowest openings of the lecture and of the callouts (159 and 140 ms) were from one run with the change. Ten more runs of each build in turns, 40 openings each (load average 9 to 182), show that they come without it too:

| Opening | Before | After | Instructions, in millions |
| --- | --- | --- | --- |
| A long lecture | 87.5 ms (71 to 159) | 81 ms (69 to 163) | 929 to 930 |
| A note with callouts | 91 ms (71 to 166) | 82.5 ms (71 to 193) | 810 to 809 |

The first opening of a run is not among these. It took 128 to 246 ms before and 127 to 242 ms after for the lecture.

## 7. Scrolling in Reading without laying the text out again

Issue: [#560](https://github.com/Graphite-Note/Graphite/issues/560)

- [x] A text in the reading view that only moves is no longer laid out for its selection. Done 2026-12-25: Textual patch 60, the Mac's half of patch 45. Tests: `ReadingSelectionMacTests` (a scrolled text is not read again; the selection follows a text whose content or width changes; a double click after a scroll marks the word under the pointer; Select All marks a text scrolled to later), and `ReadingSelectionOverlayHostedTests` for iOS. Checked with 1,158 package tests of the reading view, selection, tables, file tree, toolbar and windows, 21 hosted tests on the iPad simulator (selection, kept layouts, bases, several windows), the Mac and iOS builds, and the rule and size checks; not looked at by hand in the app, nor on a device.

Two views read the layouts of each text in every frame it moved in, with nothing selected: the one that hands them to the selection, and the background that draws it. The selection now reads them when the text appears, once it has rested for a tenth of a second after its size or content changed, and when the pointer comes onto it.

Measured with `testMacScrollingTheReadingView`, main 5738db74 without and with the change, three runs of each in turns (load average 9 to 60), medians with the range. The instructions are those of the whole process for one scroll through the note, the second time:

| Scrolling down through | Longest frame, before | after | 95th percentile, before | after | Instructions, in millions |
| --- | --- | --- | --- | --- | --- |
| A long lecture | 30.8 ms (30 to 112) | 27.2 ms (26 to 30) | 23.7 ms | 20.4 ms | 16,135 to 4,838 |
| Graphite's README | 277 ms (158 to 294) | 167 ms (151 to 175) | 23.7 ms | 12.7 ms | 18,870 to 7,219 |
| A note of tables | 15.9 ms (14 to 19) | 10.2 ms (10 to 11) | 14.2 ms | 8.1 ms | 798 to 205 |

The main thread's processor time fell from 1,650 to 811 ms in the lecture, from 2,388 to 782 ms in the README and from 133 to 42 ms in the tables. One of the three first scrolls through the lecture had a frame of 224 ms with the change; it was not seen again. The README's longest frame, 0.17 seconds, is where its big table comes in.

Scrolling a note full of formulas (`testMacANoteFullOfFormulas`, same builds, load average 7 to 15) laid out every formula near the window in each frame:

| The second scroll through it | Before | After |
| --- | --- | --- |
| A frame, median | 35.6 ms (35 to 44) | 6.1 ms (6 to 6) |
| The longest frame | 65.5 ms (60 to 84) | 11.0 ms (10 to 12) |
| Instructions, in millions | 171,459 | 1,969 |

The first scroll down still has its longest frame where the formulas come in: 90.7 ms before, 96.6 after.

Resizing the window over a note in Reading takes 6 % fewer instructions, and its frames as long as before (`testMacResizingTheWindow`: median 20.6 to 21.0 ms before, 19.6 to 22.2 ms after). The same over the note full of formulas, 65 ms a frame before and 64 after.

## 8. The Files filter keeps its rows from letter to letter

Issue: [#561](https://github.com/Graphite-Note/Graphite/issues/561)

- [x] A letter that leaves the same files draws only their marked letters again, and an open folder stays open from one letter to the next. Done 2026-12-25: `MacFileTreeFiltering.swift`. Tests: `FileTreeFilterMacTests.testEachLetterShowsItsRowsAndKeepsTheFoldersOpen` and `testALetterThatKeepsTheRowsMarksMoreOfTheirNames`. Checked in the same runs as section 7, the Mac tests of the file tree among them; not looked at by hand in the app.

Each letter gave the outline view new rows for every folder and file, so it opened each folder anew. Most letters after the first few leave the rows as they are.

Measured with `testMacFilteringTheFileTree` over 30,000 files in 300 folders, the whole window, main 5738db74 without and with the change, three runs of each in turns (load average 12 to 29), medians with the range until the rows are shown:

| Step | Before | After | Instructions, in millions |
| --- | --- | --- | --- |
| A letter that leaves the same rows | 62.5 ms (56 to 95) | 5 ms (5 to 6) | 1,320 to 153 |
| A letter that leaves fewer | 35.5 ms (29 to 42) | 28.5 ms (27 to 32) | 711 to 666 |
| A letter taken back | 63.5 ms (54 to 83) | 53 ms (49 to 62) | 1,285 to 1,207 |
| A name that nothing has | 14.5 ms (10 to 22) | 10 ms (9 to 11) | 299 to 286 |
| Clearing the field after it | 17 ms (12 to 21) | 13 ms (13 to 15) | 306 to 319 |
| Clearing the field after a letter | 25.5 ms (20 to 31) | 20 ms (19 to 26) | 502 to 505 |
| The first letter | 63 ms (51 to 73) | 60 ms (54 to 75) | 1,202 to 1,267 |

The first letter and clearing the field gain nothing certain: their ranges lie over each other, and they take 4 to 5 % more instructions, clearing after a letter 1 %.

## 9. A launch makes the toolbar's document buttons once

Issue: [#569](https://github.com/Graphite-Note/Graphite/issues/569)

- [x] The document buttons of a window's toolbar come once in a launch, together with the first file's own. Done 2026-12-25: `DocumentsOnTheirWay.isFirstFileAwaited`, which `GraphiteRootView` asks on the Mac. Tests: `MacWindowToolbarAndSidebarTests.testALaunchMakesTheDocumentControlsOnce`, `DocumentsOnTheirWayTests.testTheFirstFileIsAwaitedUntilItIsThereAndOnlyOnce` and `testTheWaitForAFirstFileThatDoesNotComeEnds`. Checked in the same runs as section 7, and in a copy of the app with its files held from outside: the wheel shows under the note's name, and the buttons come before the file.

A launch made New Note, Back, Forward and More as its vault opened, took all four out and made them again, and then exchanged More for the note's own buttons. Each time AppKit laid the whole toolbar out, before the note's text could show. The buttons now wait for the window's first file, or for half a second when it does not come.

Measured in one build of main 5738db74 in which the change is switched on by an argument, 16 starts of each kind in turns with a generated vault of 28 files (load average 6 to 37; the service that reports changed files, `fseventsd`, took a whole core all along), medians with the range, from the start of the process:

| Start with the last note | Before | After | Better in |
| --- | --- | --- | --- |
| The window | 354 ms (328 to 373) | 353 ms (337 to 403) | 8 of 16 |
| The note's text, and a key can be typed | 779 ms (710 to 2,232) | 683 ms (634 to 1,497) | 13 of 16 |
| Processor time until settled | 1,103 ms (1,048 to 1,163) | 990 ms (951 to 1,277) | 15 of 16 |
| Instructions until settled, in millions | 11,918 | 10,938 | 16 of 16 |
| Highest memory | 82.5 MB | 83.7 MB | 1 of 16 |

These hold every start. In 5 of the 16 before and 3 of the 16 after, macOS handed out the vault's files late ("Known and not repaired"): their text came at 690 to 2,111 ms before and at 669 to 1,485 after. The measured build waited up to a second for the file; the half second came after pictures of such a late start, in which the toolbar stood without its buttons.

## 10. A window is resized over formulas without painting their empty places

Issue: [#571](https://github.com/Graphite-Note/Graphite/issues/571)

- [x] The empty picture that keeps a formula's room in its line is not read and painted when the text is drawn. Done 2026-12-25: Textual patch 62, `Image.emptyPlaceholder(size:)`. Test: `AppProjectTextualPatchTests.testTheRoomOfAnAttachmentIsTheSameWithoutTheRenderer`.
- [x] The line around a formula is found once, not in every frame. Done 2026-12-25: SwiftUIMath patch 32, `Math.outline(of:font:style:)`. Test: `AppProjectTextualPatchTests.testAFormulasOutlineIsMadeOnce`.

Checked: 480 package tests of formulas, tables, callouts, selection and the reading view, `KeptTextLayoutHostedTests` and `MathSnippetHostedTests` (17 tests on the iPad simulator), the Mac build and the iOS build with the hosted tests. In pictures of a note full of formulas at one and two pixels a point, before and after, the words and the places of the formulas are the same. The edges of the formulas are smoothed a little differently, as the line's area is filled, not stroked: drawn by Core Graphics it has the same ink, and drawn by Core Animation, as on the screen, 4 % more, in a test drawing of one line. VoiceOver reads the same text with the new room as with the old one (a test program). A window on a Mac's own screen was not looked at.

A profile of a window resized in Reading over a note with eight formulas a paragraph gave a fifth of the main thread's time to the empty pictures: masks of one bit a pixel (section 6), which Core Graphics unpacked, turned over and painted for each formula in each frame, to show nothing. A tenth went to the area of the thin line around each formula, which SwiftUI finds again whenever the shape changes. The room is now kept by a template picture without pixels, and the line's area is kept with the formula's outline, for the last 500 formulas or so. A text with formulas is also drawn in a layer of one byte a pixel, as a text without them is, where it took two.

Measured on b13d3ead without and with the change, six runs of each in turns, load average 6 to 40, medians with the range:

| A window resized over a note full of formulas, 60 steps | Before | After | Better in |
| --- | --- | --- | --- |
| A frame, median | 66 ms (59 to 125) | 23.5 ms (21 to 57) | 6 of 6 |
| 95 % of the frames within | 80 ms (64 to 142) | 28 ms (26 to 92) | |
| The longest frame | 112 ms (90 to 196) | 62 ms (58 to 135) | 5 of 6 |
| Main thread, processor time | 4,813 ms | 2,318 ms | 6 of 6 |
| Instructions, in millions | 86,060 | 34,971 | 6 of 6 |

Scrolling down that note for the first time takes 3,869 million instructions instead of 6,173, and its longest frame 46 ms instead of 88 (five of six runs). Scrolling it again, and opening three ordinary notes with formulas (five runs of four openings each), stay as they were.

## 11. A long table comes back into view with the rows it shows

Issue: [#581](https://github.com/Graphite-Note/Graphite/issues/581)

- [x] A long table makes the rows that can be seen when it comes into view, not its first 30. Done 2026-12-26: Textual patch 68, `TableRows.makeFirstRows(in:)`. Tests: `BigTableRowsTests.testTheFirstPictureHasEveryRowThatCanBeSeenAndFewOthers`, `testATableWhosePartOnScreenIsNotToldMakesAScreenful`, `testATableToldThatAllOfItShowsMakesAScreenful` and `testATableInThePlaceOfOneStillThereMakesTheRowsThatOneHas`.
- [x] A table that SwiftUI makes again is not measured again. Done 2026-12-26: Textual patch 68, the cells of the last table are remembered, up to 4,000 different ones. Test: `BigTableRowsTests.testATableMadeAgainIsNotMeasuredAgain`.

Checked: 410 package tests of tables, callouts, selection and the reading view, the Mac build and the iOS build with the hosted tests, which were built and not run. In the Mac app's window over the README no row in view was without its views, when a step was drawn or a turn of the main thread later: 132 passes down and up in steps of 32, 120 and 400 points and jumps into the table. Not checked then: the full package suite and a window on a Mac's own screen.

On the iPhone and iPad simulators, 2026-12-26, fcb8e17b and 479559a1 with the same hosted probe, tables of 90 and 260 rows with 30 headings above and below, load 5 to 54: each frame was judged by the picture of the screen (a stretch of more than 150 points with nothing drawn) and by the table's own rows in view without views. A plain patch laid over the text was told of each time. The whole note from end to end and back by 32, 120 and 400 points, three rounds: no blank frame of 26,308, and none of 26,204 before. 26 jumps into each table: none of 1,456 on both. Into each end of the table: none of 8,304, where fcb8e17b had 3, all on the iPad going up fast, with the table's last rows empty for a frame. In a shorter test of jumps one frame of 760 looked empty before and two now, with no row missing from the table; what was empty in them is not known. The probe moves the text frame by frame; a finger, a device and the iPhone Duo were not tried.

Scrolling back to a long table in Reading stopped the scroll twice. SwiftUI lets a table go that is well out of view and makes it twice as it comes back, once as it comes in and once some 400 points further, and each time all its cells were measured and 30 rows made. The second table is told that all of it can be seen. A first trial believed that and made all 83 rows, and the longest frame rose from 137 to 227 ms. A second kept 8 rows, and a row in view was blank for a moment in each slow pass down. The second table now begins with the rows of the one whose place it takes. Reading the text's layouts for a selection was looked at as a cause and is not one.

Measured on fcb8e17b without and with the change, on `Tests/ReleaseVault/README.md` and its table of 83 rows: its first 2,700 points in steps of 32, six runs of each in turns with seven passes each way, load average 5 to 11, medians with the range:

| Scrolling a long table in Reading | Before | After |
| --- | --- | --- |
| Down to it again, the longest frame | 145 ms (117 to 210) | 47 ms (37 to 66) |
| Main thread, processor time | 542 ms (353 to 661) | 243 ms (177 to 473) |
| Instructions, in millions | 5,486 (5,424 to 5,737) | 2,382 (2,339 to 2,733) |
| Frames over 16 ms | 3 (2 to 5) | 3 (2 to 6) |
| Up from it, the longest frame | 17.5 ms (10 to 28) | 16.6 ms (11 to 28) |
| Instructions, in millions | 1,156 (1,130 to 1,373) | 1,187 (1,145 to 1,388) |

The longest frame going down and up by 32 points on the iPhone and the iPad, medians of eight passes, before and after:

| Table | iPhone | iPad |
| --- | --- | --- |
| 90 rows | 183 and 150 ms; now 50 and 50 | 167 and 150 ms; now 50 and 67 |
| 260 rows | 283 and 385 ms; now 83 and 150 | 283 and 300 ms; now 83 and 100 |

The number of late frames stays on the Mac: the two stops are shorter and still there. Scrolling up takes 3 % more instructions, in no more time.

## 12. Views ask for their types directly

Issue: [#611](https://github.com/Graphite-Note/Graphite/issues/611)

- [x] The interface code asks the Swift runtime for the types of its views directly, not by a name the runtime looks up. Done 2026-12-28: the compiler option `-disable-concrete-type-metadata-mangled-name-accessors` for GraphiteUI in Release, beside `-Osize` in `Package.swift`. Checked on main dea2f614: 5,603 of 5,604 interface tests in Release (those with sound left out), the last one repaired below, the build of the iOS app with its hosted tests, and the iOS Release app, which started three times out of three in the iPad simulator. Not checked: a device.
- [x] A library switch is judged by how long it held the main thread, not by when the Mac fell quiet ("Known and not repaired"). Done 2026-12-28: `MainThreadQuietWatch.Measurement.heldMainThread`, in `ViewSwitchingMacTests` and `ViewSwitchingHostedTests`. The Mac's three tests pass; the hosted ones were built, not run.
- [x] The test of the icon and cover chips under Add Property reads the finished field. Done 2026-12-29: `MacPropertyAddPageLookTests` failed in the full run and in one of five runs alone. Text recognition reads the two chips of the finished field as one line, "• Icon • Cover", of which the test looked at the last word, so it passed only while the field faded in: on the finished field it failed six times out of six, with the option and without. It now reads word by word, once the field stands still, and passes ten times out of ten. The app was right throughout.

About 30 % of the work of a start on the Mac is the Swift runtime preparing the types of the views: each SwiftUI modifier makes a type of its own, and a long chain of them one deeply nested type. By default the compiled code keeps the name of such a type and has the runtime take it apart when it is first used. With the option it calls the runtime for the type itself. The code grows by about as much as the names shrink. What SwiftUI looks up on its own, most of the 30 %, stays.

The option belongs to the compiler's inner part (`-Xfrontend`) and is not documented. An Xcode that no longer knows it stops the build with "unknown argument": it is then taken out of `Package.swift`, and nothing else depends on it.

Measured on the Mac on main a28cee2f, Release, without and with the option in turns, cold starts with a small generated vault, medians of 28 pairs in two rounds (load average 11 to 41 and 52 to 406):

| Start with the last note | Without | With | Difference, 95 % range | Lower in |
| --- | --- | --- | --- | --- |
| Instructions until the window, in millions | 5,192 | 4,825 | 351 to 383 fewer | 26 of 28 |
| Instructions until settled | 11,172 | 10,620 | 534 to 616 fewer | 27 of 28 |
| Main thread, processor time until settled | 803 ms | 757 ms | 8 to 54 ms less | 19 of 28 |
| The window | 440 ms | 420 ms | 86 ms sooner to 7 later | 19 of 28 |
| The note's text | 763 ms | 728 ms | 88 ms sooner to 18 later | 16 of 28 |

The times on the clock are not proven on the Mac. With a large vault (5 pairs) a start takes 25,766 million instructions instead of 26,408, and about 1 MB more memory once settled (86 MB, before 85). The program of the Mac app is 50.52 MB instead of 50.55, stripped as an archive is, and that of the iPhone and iPad app 53.37 MB instead of 53.26.

On the iPhone and iPad simulators, main 1827b806, Release, 18 cold starts of each kind in turns with a vault of 1,000 notes, load average 6 to 15, medians with the 95 % range of the difference:

| | Without | With | Difference |
| --- | --- | --- | --- |
| iPhone, the first frame | 444 ms | 377 ms | 14 to 108 ms sooner |
| iPhone, the note is there | 690 ms | 640 ms | 18 to 112 ms sooner |
| iPhone, instructions until settled, in millions | 32,363 | 31,832 | 283 to 824 fewer |
| iPad, the first frame, with the note | 707 ms | 680 ms | 105 ms sooner to 41 later |
| iPad, instructions until settled, in millions | 33,126 | 32,720 | 848 fewer to 2,207 more |

The iPad's gain is not proven. Memory once settled is the same on both (59 and 62 MB). A first round at a load average of 129 was left out, and the first start after each installation. Going back to the list or the library after a start is level (-2.4 to +1.7 %).

Once the app runs, nothing measured is slower on the Mac. Main dea2f614, Release, without and with the option in turns, instructions of whole benchmark runs, medians of 4 pairs (load average 7 to 29), in thousand millions:

| | Without | With | Change in each pair |
| --- | --- | --- | --- |
| Typing in the whole window | 181.3 | 180.7 | +1.4, -0.4, -0.3, +0.7 % |
| Scrolling the reading view | 219.6 | 212.5 | -0.4, -2.9, -3.6, -1.1 % |
| Resizing the window | 213.9 | 209.5 | -0.2, -2.8, -1.3, -1.3 % |

Opening and leaving a note, a PDF, a canvas and a base take the same instructions (within 0.3 %) or fewer (medians of 15, load average 8 to 40), tables aside, whose runs lie too far apart, and a second window 5,127 million against 5,109. The graph's opening varied too much to compare. A frame of resizing took 14.7 and 15.6 ms with the option against 14.2 and 14.8 in one round, and 16.8 and 18.8 against 16.7 and 18.6 in the other (Live Preview and Reading); typing and scrolling moved both ways. The same was not measured on the iPhone and the iPad.

## 13. A start makes less of the sidebar and of the New button

Issue: [#614](https://github.com/Graphite-Note/Graphite/issues/614)

- [x] The sidebar shows its waiting wheel alone until the vault's files are there. Done 2026-12-29: `SidebarWaitingForFiles`, chosen by `WorkspaceModel.isFileTreeOnItsWay(in:isReopening:)` in the Mac's part of `VaultSidebar`. `SidebarWaitingForFilesMacTests` (4): a vault being reopened shows the wheel and then its files; a second vault opened in the same window shows its rows and no wheel; a vault that cannot be opened leaves no wheel; letters typed in the search field while the vault opens stay there with the focus; the wheel is a busy indicator to VoiceOver, and files can be dropped on the sidebar while it turns. A film of a start in a copy of the app: the wheel gives way to the files without a jump, and the folder that was open comes back open and scrolled to the note, as before.
- [x] The New button makes its menu once, when it is opened. Done 2026-12-29: `.menuStyle(.button)` on `NewDocumentMenuButton`. It looks the same as before. `MacNewMenuImportTests` and `MacWindowToolbarAndSidebarTests` read its entries and its place in the toolbar.
- [x] The benchmark of the sidebar's panels shows the panels again. Done 2026-12-29: `testMacSplitsAndPanels` set a preference that has not chosen the panel since the panel belongs to its window, so it measured nothing and gave times near 0 ms. It now asks the window for the panel.
- [x] The test of black and white inside a coloured formula allows for a pixel. Done 2026-12-29: `testBlackAndWhiteAreTheTextColorEvenInsideAColor` failed in two full runs, and in 3 of 130 runs alone or six at a time of one build, always with 466 pixels of about 467. Two drawings of the same formula now and then differ by a pixel at an edge; a colour that shows through changes hundreds. With the change it passes 150 times out of 150.

Until the files are read, the sidebar showed a wheel, written as one of the cases of the file list. SwiftUI prepares the type of a whole list before it shows any part of it, so the wheel cost as much as the search results, the library's drop places and everything else that list can hold. The Mac draws its file tree without SwiftUI, so with the wheel on its own a start needs none of it. The list's type is now prepared when it is first shown, by a search or by a panel such as Tags.

The New button is a menu with an action of its own. In the automatic style SwiftUI makes all its entries at once and a second time for the toolbar's » menu, in which this button never is.

Measured on the Mac on main 317a96a5, Release, without and with both changes in turns, cold starts with a small generated vault and a note in front:

Medians of 16 starts of each kind, load average 20 to 59:

| Start with a small vault | Before | After | Difference in the same round | Lower in |
| --- | --- | --- | --- | --- |
| The note's text | 714 ms (642 to 1,234) | 661 ms (577 to 1,190) | 52 ms sooner | 11 of 16 |
| The window | 430 ms (340 to 719) | 406 ms (338 to 602) | 24 ms sooner | 8 of 16 |
| Main thread, processor time until settled | 746 ms | 693 ms | 7 ms less | 10 of 16 |
| Instructions until the text, in millions | 9,356 | 8,540 | 894 fewer | 15 of 16 |
| Instructions until settled | 10,844 | 10,334 | 520 fewer | 15 of 16 |
| Memory once settled | 83 MB | 80 MB | 3 MB less | 16 of 16 |

And of 6 starts of each kind with a large vault, load average 10 to 17:

| Start with a large vault | Before | After | Difference in the same round | Lower in |
| --- | --- | --- | --- | --- |
| The note's text | 708 ms (659 to 774) | 640 ms (558 to 678) | 58 ms sooner | 5 of 6 |
| The window | 460 ms (398 to 515) | 414 ms (332 to 441) | 44 ms sooner | 3 of 6 |
| Main thread, processor time until settled | 643 ms | 589 ms | 61 ms less | 6 of 6 |
| Instructions until the text, in millions | 11,659 | 10,720 | 926 fewer | 5 of 6 |
| Instructions until settled | 25,976 | 25,361 | 533 fewer | 6 of 6 |
| Memory once settled | 86 MB | 82 MB | 3 MB less | 6 of 6 |

No start is left out but one of each app to warm up. That the text comes sooner agrees with a trial of the same two changes on a quieter Mac (10 starts of each kind, load average 5 to 16): 70 ms sooner, in all 10 rounds. The time of the window is not proven, and neither is a comparison with the README's 0.35 s, which was measured with other work at rest.

What it costs: the first search after a start and the first panel other than Files take longer, once, because the list is prepared then. Ten starts of each kind, load average 6 to 9: the longest stop of the first search is 72 ms (42 to 88), before 62 (39 to 85), its work on the main thread 159 ms, before 155, and 1,322 million instructions, before 1,222. The longest stop of the first Tags panel is 58 ms (27 to 67), before 52 (26 to 63), its main thread 62 ms, before 56, and 459 million instructions, before 354. The second time a panel is shown, the work is the same (228 and 226 million).

Checked on main 317a96a5: `SidebarWaitingForFilesMacTests`, `MacNewMenuImportTests`, `MacWindowToolbarAndSidebarTests`, `ControlExplanationTests`, `ViewSwitchingMacTests` and `AppProjectTextualPatchTests` in Release; 5,621 of 5,622 interface tests in Release (those with sound left out), the last one the formula test repaired above; the iOS app and its hosted tests build, but were not run.

Not checked: a drop on the sidebar and VoiceOver by hand, and a vault in iCloud.

## 14. A start draws the note's text before the toolbar's buttons

Issue: [#617](https://github.com/Graphite-Note/Graphite/issues/617)

- [x] The buttons of the toolbar that belong to a document are made once the first document of a start has been drawn. Done 2026-12-29: `DocumentsOnTheirWay.documentShown(inTab:)`, called by the first tab's `TabDocumentView` when its file is there or cannot be opened. It ends the wait (`isFirstFileAwaited`) as the last thing the main run loop does before it rests, so after the text's layout and drawing. `MacWindowToolbarAndSidebarTests` (no document button is added before the note is drawn, and each is made once; a start on a canvas and on a note that cannot be read has its buttons), `DocumentsOnTheirWayTests` (the wait ends once, by the document or after half a second at the latest) and `LastVaultReadingTests` (a note already in the first frame is not waited for).

Section 9 made the buttons once, together with the first file. They were then part of the same update as the note, and making them is about a sixth of a start's work until the text, so the text waited for its own buttons. Now the text is drawn first and the buttons follow. In a film of a start the text does not move when they come; they appear in one piece, and the search field folds into its button as before.

A first version ended the wait in a task of its own and gained nothing (729 ms against 711): the task ran before the window was laid out and drawn. The test therefore asks whether the note was drawn, not only which change came first.

Measured on the Mac on main 30797b29, Release, without and with the change in turns, cold starts with a small generated vault and a note in front. Medians of 16 starts of each kind, load average 18 to 22, so every time is longer than on a quiet Mac:

| Start with a small vault | Before | After | Difference in the same round | Lower in |
| --- | --- | --- | --- | --- |
| The note's text | 993 ms (717 to 1,240) | 812 ms (510 to 1,057) | 128 ms sooner | 15 of 16 |
| The document's buttons | 1,006 ms | 999 ms | 43 ms sooner | 9 of 16 |
| The window | 549 ms | 528 ms | not established | 9 of 16 |
| Main thread, processor time until the text | 840 ms | 655 ms | 168 ms less | 15 of 16 |
| Instructions until the text, in millions | 9,140 | 7,311 | 1,695 fewer | 15 of 16 |
| Instructions until settled | 10,438 | 10,400 | the same | |
| Memory once settled | 81 MB | 81 MB | the same | |

And of 8 starts of each kind with a large vault, load average 17 to 77:

| Start with a large vault | Before | After | Difference in the same round | Lower in |
| --- | --- | --- | --- | --- |
| The note's text | 1,190 ms | 1,019 ms | 122 ms sooner | 6 of 8 |
| The document's buttons | 1,190 ms | 1,176 ms | not established | 4 of 8 |
| The window | 743 ms | 725 ms | not established | 4 of 8 |
| Instructions until the text, in millions | 8,622 | 5,796 | 2,714 fewer | 6 of 8 |
| Instructions until settled | 15,823 | 15,518 | not established | 4 of 8 |
| Memory once settled | 80 MB | 80 MB | the same | |

No start is left out but one of each app to warm up. A trial of the same order, one build with a switch and 14 rounds in random order at a load average of 14 to 86, agrees: the text 171 ms sooner, in 13 of 14 rounds, with 1,594 million fewer instructions, in all 14. The work of a start is not less, only in another order. These times cannot be set beside the README's 0.35 s, which was measured with other work at rest.

What it costs: for a moment the note is there without its buttons, about 190 ms in these runs. Before, neither was there.

Checked on main b58d4f77: `DocumentsOnTheirWayTests`, `MacWindowToolbarAndSidebarTests`, `LastVaultReadingTests`, `SidebarWaitingForFilesMacTests` and `MacDocumentToolbarMenusTests` in Release; 5,705 of 5,707 interface tests in Release (those with sound left out), at a load average of 8 to 244. The other two, `ReadingBelowTheTextTests.testAJumpToTheEndShowsTheLastWords` and `PageLookMacWindowTests.testTheReadingViewDrawsTheCoverAndTheFileListTheIconsWhileThePluginIsOn`, ran into their time limits in that parallel run and pass alone, three times out of three, as did two others in the same run on main d16c17ec. The iOS app and its hosted tests build, but were not run. With the branch `split-vault-indexing` merged in, the package and the iOS app build and the five classes pass.

Not checked: VoiceOver by hand, and a vault in iCloud.

## 15. A file to put on a canvas is looked for at the first letter

Issue: [#647](https://github.com/Graphite-Note/Graphite/issues/647)

- [x] The window that adds a note or a picture to a canvas searches at each letter, and says "No Results" only when the search has found nothing. Done 2026-12-31: `CanvasFileSearch` keeps the words the list answers, and `CanvasFilePicker` shows the message for those words alone. `CanvasFilePickerTests`: the first letter of an existing name never says that it is missing, a name nobody has does, an answer for older words does not replace the newer one, and a search that fails says nothing is missing.

Each letter waited 150 ms before its search began. Without files opened lately, the window said "No Results" during that wait, for a file that is there. The window is the same on iPhone, iPad and Mac.

The wait was meant to save searches while someone types. Measured on the Mac with an index of 100,000 generated files, 15 searches for each word, load average 21 to 25: finding a note takes 8 to 26 ms and a picture 6 to 38 ms (the medians of the words); the slowest, the single letter "s" among pictures, 69 ms (63 to 74). A new letter ends the search before it. So the wait took longer than the search, and it is gone. These are the times of the search in the index; the window itself was not timed.

Words typed while the vault still opens are looked for once its index is there; before, they stayed without an answer until the next letter.

Checked on 46b29891 (the branch `landing-pdfs-and-plugins-ready-sooner`): `CanvasFilePickerTests` among 243 tests of the workspace, its windows and its tabs, in Release; the changed files type-check for iOS. Not run: the hosted tests, and the window by hand on a device.

## 16. Files and Tags change places without either being made in full

Issue: [#648](https://github.com/Graphite-Note/Graphite/issues/648)

- [x] Tags and Properties in the Mac's sidebar are rows in a lazy stack with the look of the system's sidebar list at each of its three sizes. Done 2026-12-31: `MacSidebarRows`. `MacSidebarRowsTests`: symbols, names and numbers stand where the list puts them, of 3,000 rows only those on screen are made, neither panel makes a table and a search still does. `TagsViewLayoutMacTests` lays out 3,000 nested tags in it.
- [x] The file tree is kept while Tags, Properties, a search or another panel takes its place, and comes back with its rows and its place in the list. Done 2026-12-31: `KeptFileTree`. What changed meanwhile shows as it does while the tree is there. The sidebar owns the tree, so it goes with the window; another vault has a tree of its own, and so has a sidebar whose tree left while a name was typed. `MacFileTreeKeptTests`.

Measured on the Mac with `PerformanceBenchmarkTests.testSwitchingViewsInAVaultOfTheOwnersSize`: one Release build with a switch for the old way, a generated vault of 32,800 files with 3,174 tags and three open folders, eight runs in turns of 12 switches each way, load average 53 to 299. Medians of 48 switches, with the lowest and the highest:

| Switch | Before | After |
| --- | --- | --- |
| Files to Tags, until the tags show | 243 ms (56 to 580) | 84 ms (25 to 224) |
| The same, the main thread's processor time until it is quiet | 239 ms (121 to 352) | 86 ms (29 to 1,332) |
| Tags to Files, until the open folders show | 261 ms (131 to 655) | 50 ms (18 to 87) |
| The same, the main thread's processor time until it is quiet | 221 ms (120 to 743) | 56 ms (17 to 201) |

The medians of the four runs with the change are all below those of the four without it: 35 to 130 ms against 174 to 315 to the tags, 23 to 61 against 191 to 362 back. The Mac was busy, so the times on a quiet Mac are shorter. After a few switches of either kind the main thread took from 2 to 46 seconds to count as quiet, during which it worked little; the highest times of the processor are from those.

A SwiftUI list on the Mac makes only the rows on screen, but works for each of the others too. In a small program with a row like the panel's, processor instructions each time the panel appears:

| Rows | Sidebar list | Lazy stack, the same 25 rows on screen | AppKit's table, 33 rows on screen |
| --- | --- | --- | --- |
| 40 | 334 million | | |
| 1,000 | 522 million | 190 million | 249 million |
| 3,000 | 902 million | not measured | 249 million |

A stack of 34 rows took the same 250 million at 40, 1,000 and 3,000 rows. So AppKit's table would gain nothing over it.

The look was compared in pictures of real windows, light and dark: the symbols are those of the list to the pixel at the middle size, in the Mac's accent colour, and grey in a window behind others. One thing is new: "Still reading the vault; more tags may appear." shows under the rows, where the list leaves it out.

What it costs: the views of the file tree's rows on screen stay in memory while another panel shows; how much was not measured.

Checked on 46b29891 (the branch `landing-pdfs-and-plugins-ready-sooner`): 156 tests of the sidebar and the file tree in Release, and 374 of the workspace, its windows and its toolbar. The colour and the weight of the symbols were set after that run and are only type-checked and seen in pictures of a copy of their style. Not checked: VoiceOver, for which the rows are buttons in no table any more, and the switch by hand in the app.

## 17. A note opened in a new window or on a new side is read at once

Issue: [#655](https://github.com/Graphite-Note/Graphite/issues/655)

- [x] A window opened to show a file has that file in its tab from the start. Done 2026-12-31: `WindowTabsToRestore.file`. `OpenInNewWindowTests` and `MacWindowToolbarAndSidebarTests`: the file is in its tab before the vault's settings and index are read, the document's buttons are made once and after the text, and a window for a file that is gone says so over an empty tab. A window opened at a heading, a block or a page still opens the file after the vault, and so does one for a file that a plugin may show in its own view.
- [x] A file opened on a new side of the window names the new tab at once, as Split Right does. Done 2026-12-31: `openOnNewSide`. `WorkspaceModelOpeningTests`: the file is in the tab when the side appears, and a side for a file that cannot be opened goes away again. The buttons of the note beside it stay in the toolbar meanwhile. This changes the iPad too, where it was not timed.

Before, both began with an empty tab. The new window read the vault's settings, index and list of files before it began to read its note, so a large vault made it wait longest. The new side showed the page of an empty tab and took the document's buttons out of the toolbar, and put both back when the note came.

Measured 2026-12-31 in a Release build with its own bundle identifier and generated vaults, before (142c5d99) and after in turns; the large vault has 26,943 notes. Medians, with the lowest and the highest:

| From asking until the note's text is there | Before | After | Sooner in | Load average |
| --- | --- | --- | --- | --- |
| First new window, small vault | 369 ms (344 to 427) | 282 ms (230 to 333) | 8 of 8 | 10 to 14 |
| First new window, large vault | 674 ms (535 to 1,064) | 219 ms (204 to 242) | 4 of 4 | 13 to 29 |
| First new side, small vault | 264 ms (215 to 487) | 184 ms (148 to 313) | 8 of 8 | 24 to 649 |
| Later new sides, small vault | 203 ms (185 to 465) | 171 ms (135 to 275) | 14 of 16 | 24 to 649 |
| First new side, large vault | 394 ms (221 to 521) | 247 ms (219 to 404) | 2 of 4 | 370 to 641 |
| Later new sides, large vault | 307 ms (223 to 452) | 224 ms (196 to 234) | 7 of 8 | 370 to 641 |

A first new window takes 2.50 billion processor instructions until its text, before 3.47, and with the large vault 1.83 billion, before 7.56. Its document buttons come after the text, at 330 and 304 ms; before, they came with it. The window itself appears no sooner (94 and 97 ms), and closing a side takes as long as before.

A second run of the new window, on 3b2f14d9 with the small vault and a load average of 14 to 19, was slower both before and after: 609 ms (394 to 626) before and 372 ms (263 to 477) after, sooner in 6 of 6. Only the first new window after a start was timed.

The rows of the new side in the large vault were measured while other work loaded the Mac heavily. The first of them says little.

Pictures of the window as it opens show the note without the page "No file is open" before it, which came with a second set of buttons in the toolbar for a moment. A picture in the note fades into its place after the text. On a new side the tab with the file's name comes first and the text after it.

Checked on 3b2f14d9: 386 tests of the workspace, its windows, its tabs and its toolbar in Release. Joined with 04d64b3a, the changed files and tests type-check for the Mac and for iOS. Not run: the hosted tests, and the iPad by hand.

## 18. A start shows the last note with its vault and its index at once

Issue: [#656](https://github.com/Graphite-Note/Graphite/issues/656)

- [x] The Mac reads the vault used last, its note and its index as soon as the window is made, and shows the three together right after the window's first frame. Done 2026-12-31: `LastVaultReading.beginWaitingReading`, `IndexOpeningAhead`, `MainRunLoopRest`. `IndexOpeningAheadTests`: the index is there in the turn the tabs appear, a late one is waited for 150 ms in all and then taken behind the note, one that cannot be opened is told while the note stays open, and a window that closes or takes another vault meanwhile lets go of it. `LastVaultReadingTests`: nothing is read before the window asks. A window opened on another vault, for a file or on an empty tab reads as before, and so do the iPhone and the iPad.

Before, the vault, the note and the index came one after the other. For a moment the sidebar said "Still reading the vault; more tags may appear.", and a note with a picture said that the picture "is not in this vault yet"; its text then moved down as the picture was found. Pictures of a start show neither any more.

Measured 2026-12-31 against 5d6a8f66, Release, a copy with its own bundle identifier, generated vaults (the large one has 26,943 notes), load average 7 to 11, every start after one of the other build. Medians from the start of the process, with the lowest and the highest:

| Start with a note in front | Before | After | Lower in |
| --- | --- | --- | --- |
| The window, small vault | 431 ms (417 to 446) | 434 ms (417 to 448) | 11 of 20 |
| The note's text, small vault | 600 ms (580 to 719) | 584 ms (554 to 608) | 16 of 20 |
| The document's buttons, small vault | 711 ms (693 to 726) | 694 ms (671 to 711) | 18 of 20 |
| The window, large vault | 446 ms (408 to 483) | 449 ms (420 to 461) | 6 of 12 |
| The note's text, large vault | 581 ms (546 to 634) | 576 ms (543 to 590) | 8 of 12 |
| The document's buttons, large vault | 691 ms (663 to 736) | 675 ms (652 to 695) | 9 of 12 |

From the window to the text it takes 151 ms, before 164 (18 of 20), and in the large vault 127, before 148 (10 of 12). Until the text a start takes 7.33 billion processor instructions, before 7.46, and in the large vault 7.06, before 8.18 (12 of 12). Memory at rest is the same in the small vault and 2 MB lower in the large one. The index was ready in all 32 starts, after a wait of 3 ms (at most 6); the 150 ms never ran out. In an earlier run of 32 starts, with the reading begun at the launch, it was late once: the text then came after 802 ms.

The gain in time is small: the window alone takes about 430 ms, most of it in the system's frameworks. What is gone is the message and the jump of the text.

Three other moments to begin the reading were tried first (20 pairs each, load average 13 to 239): with the launch, the same at a lower priority, and as the window's workspace is made. The last made the window 13 ms later; the text came 22 to 47 ms sooner, less evenly than with this one (41 ms, 15 of 20).

Checked on 5d6a8f66: 398 tests of the workspace, its windows, its tabs and its toolbar in Release; the changed files type-check for iOS. Not checked: a vault in iCloud, VoiceOver, and the hosted tests.

## 19. The buttons after the note's text come with less work

Issue: [#663](https://github.com/Graphite-Note/Graphite/issues/663)

- [x] The buttons of the window's toolbar on the Mac are given their symbols as images. Done 2026-12-31: `ToolbarSymbolLabel` in New Note, Back, Forward, Exit Focus, Inspector, the menus made on click, a canvas's Write, and a PDF's Pages, Markup and Find; `NoteViewModeSymbol` in the view control. `ToolbarSymbolLabelTests`: the buttons are as large, their symbols as large and in the same place, the overflow menu's symbols of the menus' size, and the work at least a tenth less. The iPhone and the iPad draw theirs by name as before.

At a launch the buttons come right after the text (section 14), when a person starts to type or scroll, and held the main thread for about 120 ms. SwiftUI looked each symbol's name up in the system's catalog, once for each button and again at each of AppKit's questions, and worked out the preferred language at every lookup: about 26 ms of the 130 in five sampled starts.

Measured 2026-12-31 on 9466f83e's code, Release, one build with a switch, a copy with its own bundle identifier and a small generated vault with a note in front, 14 starts of each kind in random order within each round, load average 18 to 209. Medians with the lowest and the highest:

| After the note's text | Before | After | Lower in |
| --- | --- | --- | --- |
| Until the document's buttons are drawn | 171 ms | 128 ms | |
| The longest stop of the main thread | 151 ms (111 to 223) | 117 ms (64 to 199) | 13 of 14 |
| What a key press waits for the main thread, on average over 200 ms | 61 ms (32 to 126) | 38 ms (12 to 101) | 13 of 14 |
| Processor instructions of the start until then | 8,886 million | 8,526 million | 12 of 14 |

The wait was read by handing the main thread an empty piece of work every 4 ms from another thread. The window (491 and 483 ms) and the text (710 and 680) came at the same time, sooner in 7 of 14 each. In an earlier run of 10 rounds in a fixed order, load average 41 to 219, the longest stop was 194 ms before and 164 after and the wait 96 and 69, both lower in 9 of 10. The times would be shorter on a quiet Mac. Of the 11 to 12 lookups after the text, one is left in three sampled starts.

Tried in a window of its own with ten buttons and dropped, in million instructions, three runs each at a load average of 337 to 455: the buttons in two parts, one turn of the main thread after the other, take 956 to 1,094 instead of 697, as AppKit lays the whole bar out for each part; in three, 983 to 1,605. With the symbols looked up beforehand on another thread the bar took as long as without.

## 20. The library's tiles come at once and scroll without a late frame

Issue: [#671](https://github.com/Graphite-Note/Graphite/issues/671)

- [x] The library's grid on the Mac is an AppKit scroll view that gives its tiles to other files as the folder scrolls. Done 2027-01-01: `MacLibraryGrid`, `MacLibraryGridView`, `MacLibraryTile` with its caption and artwork, menus, and dragging and dropping; the pages of notes are drawn off the main thread (`LibraryNotePageDrawing`). `MacLibraryGridTests`, `LibraryTileClickMacTests`. The iPhone and the iPad keep their collection view.

SwiftUI's lazy grid made every tile it scrolled to, with its menu, its gestures, its drop target and its picture, and let go of it again: a late frame in about half of the frames of a large folder. Each picture that came laid its tile out once more, and the page of a note was drawn on the main thread.

Measured 2027-01-01 on d9046581's code, Release, one build with a switch, a generated vault, a window of 1,440 by 860 points, both grids in turns, load average 47 to 66. Five openings of each folder with each grid, medians with the lowest and the highest:

| | Before | After | Lower in |
| --- | --- | --- | --- |
| A folder of 900 files until its tiles are there | 134 ms (122 to 139) | 34 ms (28 to 39) | 5 of 5 |
| The same until every picture on screen is there | 626 ms (600 to 697) | 121 ms (101 to 133) | 5 of 5 |
| The same, the longest stop of the main thread | 123 ms (110 to 129) | 24 ms (19 to 27) | 5 of 5 |
| A folder of 14 files until its tiles are there | 70 ms (52 to 72) | 20 ms (17 to 22) | 5 of 5 |
| The same until every picture is there | 159 ms (116 to 213) | 48 ms (40 to 51) | 5 of 5 |
| The same, the longest stop of the main thread | 48 ms (27 to 65) | 13 ms (11 to 16) | 5 of 5 |

Scrolling 7,200 points of the 900 files down and up again, 60 points a frame, two rounds of each grid, every run given (down, up, down, up):

| | Before | After |
| --- | --- | --- |
| The longest frame | 58, 99, 50 and 69 ms | 12, 9, 12 and 9 ms |
| Frames over 16 ms, of 120 | 79, 50, 58 and 47 | none |
| The median frame | 21, 6, 16 and 4 ms | 4, 6, 5 and 4 ms |
| Processor instructions, both ways | 42,541 and 42,574 million | 23,006 and 23,022 million |
| Opening and leaving the folder three times | 18,262 and 18,824 million | 4,470 and 4,390 million |

Two earlier runs, load average 13 to 22 and 21 to 95, had the same order of gain. Memory did not rise: with 5,000 notes scrolled to the end and back twice, three runs each, it was 131 MB before and 121 after once the folder was open, at most 148 to 153 and 134 to 140, and 122 to 134 and 120 to 140 at rest afterwards.

Both grids were given the same 43 steps of clicks, keys, menus, renaming and dropped files, with the same outcome, and the same pictures in light and dark, while choosing, from right to left, with larger text, in a narrow window and in one resized while scrolled down. What differs: a plain click highlights as the button goes down, as in the Finder; with Full Keyboard Access the grid is one stop the arrows move in, where each tile was one; rows are 2 points lower at a larger text size; a name cut off may show a letter more. Not checked: VoiceOver speaking, Full Keyboard Access in use, and a tile really dropped on the sidebar.

Two faults found before it was handed over: a tile's reading of the library while SwiftUI updated the grid made one change update it without end, so the tiles read as the scroll view is laid out; and SwiftUI offers Escape to the view with the grid's keys alone, not to a field in an AppKit tile, so the name field takes the command instead.

## Known and not repaired

- **A start's window comes as early as that of a plain SwiftUI app.** 2026-12-31 at 09:22, the code of version 70 (16260734), Release, a small generated vault with a note in front, nine starts each, the first of each row of four left out, load average 12 to 23, medians with the range from the start of the process: main at 43 ms (34 to 50), the end of launching at 364 (320 to 629), the first frame at 420 (374 to 703), the text at 588 (524 to 923). A plain SwiftUI app with a split view, a list, a text view and seven toolbar buttons had its first frame at 539 ms (364 to 621), one with a line of text at 286 (218 to 445), and an AppKit app with a table, a text view and a toolbar at 303 (238 to 394). Five sampled starts each at a load of 11 to 13: Graphite 407 ms (395 to 447), the plain SwiftUI window 435 (374 to 466). Until the first frame Graphite's own functions take about 15 ms, about 60 ms are waits for the window server, and the rest is SwiftUI's and AppKit's work on the window, its toolbar and the menu bar. Before main Graphite needs 140 million instructions more than the plain app; the frameworks it links explain 24 million, the rest is probably the 7,343 names and 158,000 pointers the loader fixes (not proven).
- **A note can come late while macOS hands out no files.** Every file is read under file coordination, which one system process grants to all programs. On 2026-12-25 at 04:10 it granted nothing to any program for 26 seconds, `xcodebuild` among those waiting. Between 01:00 and 04:16 that night 6,324 of 370,786 grants took over 100 ms; nearly all were asked for by Graphite's own test runs. With other work on the Mac a grant took 34 to 38 ms, with little about 1 ms, and the read itself 0.05 ms. Meanwhile the window shows the wheel under the note's name (seen in a copy of the app with its files held from outside: empty at 0.45 s, the wheel at 0.7 s). Reading a file without the grant would end the wait, and was not built: the files are to be read under coordination (`OBJECTIVE.md`, "Safety and interoperability"). At 07:46 the same day, with the load average at up to 75, a note of one line in a test's vault came after 17.8 seconds. To be opened again when such a wait is seen on a Mac that runs none of these tests.
- **What the window was left with changes a start little.** 2026-12-25 at 09:33, 7 starts of each kind in turns, load average 10 to 39, build of e9000e5c's launch code. Until the window takes keys, against a start on one note in the same round (note: 789 ms, 661 to 955): eight tabs +1 ms, a note with community plugins on -4 ms, a note beside a PDF +87 ms (later in 5 of 6). A PDF, a canvas and a base have no mark for "shown", so only the vault's opening was read: 80 ms sooner, 11 ms later, 63 ms sooner. In 5 of the 35 starts whose file was timed, macOS handed the files over late (0.33, 0.44, 0.44, 2.6 and 3.5 s): the wait for file coordination above. One start on a note had shown no text when it was ended after 3.5 s; why was not found.
- **`ReadingSelectionMacTests.testATextThatIsScrolledIsNotLaidOutAgainForItsSelection` fails at times in a full run** (4 readings of a text's layouts where 3 were expected): three times on 2026-12-25, each in a full Mac run with eight workers. After two of them it passed 3 of 3 alone, and 225 scrolls of the same text, alone and in eight processes at once, read none more. The cause is not known. A reading still due when the scroll begins was looked for and never found; the pointer coming onto the text, which also asks for one, was not tried.
- **A window's edge over ordinary documents is held up by the window, not by the document.** 2026-12-25 at 10:24, 6b17bba8, three resizes of 60 steps each, load average 51 to 71, the middle run's median step: long lecture in Live Preview 20.2 ms (18.2 to 25.8), in Reading 19.9 (19.0 to 20.2), a note of tables 22.0 (20.7 to 24.0), a note of pictures 16.2 (15.2 to 17.1), a PDF 16.7 (16.4 to 17.2), a base 17.4 (17.2 to 19.4). In a `sample` of 25 resizes in each view the toolbar took 21 % (Live Preview) and 16 % (Reading) and the layout of the root and the sidebar 47 and 46 %, in the system's frameworks; Graphite's own functions took about 5 %. No single one is left to take away. The steps were not timed on a quiet Mac.
- **The change of the Mac's view switches in c17a44dc made them neither slower nor faster.** 2026-12-25, 12 runs before and after it in turns: instructions within 0.3 %. The few milliseconds between the two followed the build folder, not the code.
- **Back from a canvas, a PDF or a base, a note comes later than from another note.** 2026-12-28, main 924001e6, medians of 20: 1,268 to 1,387 million instructions against 770. The toolbar takes the other document's buttons out and makes the note's own anew, about 20 ms of each switch. Keeping one More button for all of them would save about 5 ms by the profile, and was not built.
- **The library's view switch did not stall when its test failed.** 2026-12-28, 180 switches of 924001e6 at a load average of 10 to 43: the slowest took 1.06 s, 0.65 s of it processor time. In the failed run on the iPhone simulator the test had read 4,955 ms until the main thread was quiet, while the view was shown after 102 ms and no step held the main thread longer than 101 ms. The time until quiet also counts what other programs take from the Mac, so the 3,000 ms limits now judge how long the main thread was held (`Measurement.heldMainThread`, in `ViewSwitchingMacTests` and `ViewSwitchingHostedTests`).
- **From a start's window to its text there is no single large cost of Graphite's left.** 2026-12-31, five sampled starts of version 70's code, small vault, load average 11 to 13: 158 to 184 ms, nearly all of it work of the main thread. SwiftUI makes the views of the vault and the note (about 47 ms) and lays them out (45, of it 17 for the note's text view), lays them out again with the views that were added (40) and draws (10); macOS prepares the text input for the note's language in about 5 ms. A quarter of the samples are Swift making the views' types for the first time, spread over hundreds of them. Holding the file tree back, asking for the types earlier and reading the formulas' font earlier were tried (below) and brought no clear gain.

## Measured and dropped

- **Three smaller changes to a start, each with a switch in section 19's build**, 2026-12-31, 24 starts of each kind against section 19's change, load average 18 to 219. The menu bar's items offered a second after the launch: the window 23 ms sooner in the median (16 of 24), the text 14 (15 of 24), with 331 million fewer instructions until the buttons (19 of 24); too uneven for what it asks for, the items at the first shortcut and the first opened menu. The search's suggestions made only while its field is in use: 7 and 9 ms sooner (14 and 13 of 24), as many instructions. The formulas' font read on another thread beside the note: the text 20 ms sooner, but in only 14 of 24, and 7 ms is all it takes in a sampled start.
- **A closed window let go of from memory**, 2026-12-31, main 04d64b3a, two runs of eight windows opened and closed one after the other: the app holds 72 MB with one window and 92 MB after the first closed one, and stays there through the eighth. SwiftUI keeps the one window and gives it to the next, which is not Graphite's to change; no more than one closed workspace was ever alive.
- **The file tree held back until the note is drawn, as the buttons are in section 14**, 2026-12-29, main 30797b29, one build with switches, 14 rounds in random order, load average 14 to 86: with the buttons already held back it brought the text no sooner.
- **Two view modifiers without effect on the Mac left out there** (`accessibilityShowsLargeContentViewer` and `sensoryFeedback`), same runs: no fewer instructions and no time gained.
- **The anchors of the tips left out**: 80 MB instead of 90 at rest, but only while the tour of a new user is unfinished. A tour that was finished began anew once no anchor was on the screen, so it stays as it is.
- **The vault read before the first window is made** (as on the iPhone and iPad), 2026-12-25, main 5738db74, 12 starts of each kind in turns, load average about 8: the window came 168 ms later (353.5 ms on main) and the text 18 ms later (741 ms).
- **The document's buttons shown before the vault is open**, same runs: the window 60 ms and the text 75 ms later. Both together: 156 ms later and 12 ms sooner. The vault opened only after the window is on the screen: 47 and 422 ms later.
- **Fewer updates of a base's bar, and no picture of a tab that is not looked at**, 2026-12-25, three runs of each build in turns, load average 10 to 20: opening a base takes 0 to 4 % fewer instructions, and its times lie over each other.
- **The front note asked for beside the settings files**, instead of after them, so that a wait for macOS's file coordination is had once, 2026-12-25, 16 starts of each kind in turns, load average 6 to 37: the text 4 ms sooner in the median (775 ms on main), in 9 of 16 rounds, with the same instructions; with section 9's change 8 ms later than that alone. It can save at most the 150 ms the settings may take.
- **The last note in the first frame of a start** (as on the iPad), 2026-12-28, main a28cee2f, Release, 12 starts of each kind in turns with a generated vault, load average 4 to 8: the text came 43 ms sooner (597 ms, 565 to 643, against 640 ms, 597 to 656), in all 12 rounds, and the window 186 ms later (564 ms against 378). In a first round at a load average of 9 to 56 (16 starts of each kind) the text came at 666 ms against 703 and the window at 632 against 390. With a large vault, 6 starts of each kind at a load average of 4 to 32: the text 12 ms sooner, the window 201 ms later.
- **The types of the first window's views asked for on another thread**, while AppKit starts, 2026-12-28, main a28cee2f with section 12's setting, Release, 14 starts of each kind in turns with a small generated vault, load average 4 to 39: the window at 371 ms against 380 and the text at 668 against 657, with the same instructions (10,588 and 10,594 million). Asking for them is over 53 ms after the process starts; what SwiftUI looks up later is mostly something else.
- **The Writing Tools library loaded on another thread at the start** (AppKit loads it for the Edit menu before the first window, about 7 ms), same build: none of 19 starts showed a window. The process stood still without a crash report, which points to a deadlock with AppKit's own loading; the cause was not looked for. Libraries are not to be loaded beside AppKit's start. In a `sample` that load looks like 80 ms: the profiler is told of each library and the app waits for its answer.
- **The welcome tour's tips started only while the tour is unfinished** (TipKit is otherwise started at every launch), 2026-12-29, main c5fdc1c4 with section 13's changes, load average 24 to 60: 280 million fewer instructions of 10,256 (12 of 12 starts), 1 MB less memory, and the text 16 ms sooner in the median but in only 6 of 12. Not kept: a tour asked for again in Settings did not show, on the iPad at the first request and on the Mac in none of 8 tries, because TipKit shows no tip that is asked for right after it starts. Started at launch it showed both times.
- **The views a start does not show wrapped so that SwiftUI does not prepare them** (PDF, canvas, base, graph and sheets, in `AnyView`), 2026-12-29, main 5bd78cdc, load average 5 to 52: 106 million fewer instructions (1 %, 8 of 10 starts), with no less time or memory. The first search and the first panel were no faster.
