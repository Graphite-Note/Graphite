# Snappiness on the iPhone and the iPad

Request (2026-12-22): make the app faster and snappier everywhere, and keep improving. This file covers the iPhone and the iPad; the Mac and the shared engine (Core, Index) are measured and recorded on their own.

## How it is measured

- `App/Tests/SnappinessBenchmarkHostedTests.swift`, run with `TEST_RUNNER_GRAPHITE_BENCHMARKS=1`, in the whole window over a made-up vault of 1,400 notes, 3,000 pictures and 300 subjects (`OwnerShapedVault`) with one sample note of each kind. Without that variable it measures nothing. Release configuration, simulators of an iPhone 17 Pro and an iPad Pro 11-inch (M5), iOS 27.2.
- Every number is milliseconds, median/worst of the repetitions. *Settled*: until the last frame that came late or had more than 6 ms of main-thread work. *In place*: until the note's text is on screen and still. *Longest*: the longest wait between two frames. *Late*: frames more than half a refresh late. *Main*: the main thread's own processor time until settled, which other work on the Mac moves least.
- The simulator's times are not a device's. Before and after are always the same build with the change switched, run one after the other in turns, as the Mac's load moves the numbers by up to a factor of two.

## Baseline (2026-12-22, main 9adc0267 and the batch that became b951f2e3)

Load average between 40 and 110, so these are the worst case. The first number of each cell is *settled* unless named.

| Interaction | iPhone | iPad |
| --- | --- | --- |
| open-long-note | in place 732/1306, 1081/1600, longest 332/581, late 5/8, main 495/654 | in place 350/983, 733/1900, longest 185/867, late 3/5, main 354/637 |
| open-tables | in place 717/800, 1083/1100, longest 267/327, late 5/7, main 433/549 | in place 318/334, 783/816, longest 168/274, late 7/8, main 431/494 |
| open-pictures | in place 731/732, 1115/1165, longest 214/415, late 3/3, main 525/547 | in place 285/401, 600/733, longest 161/350, late 3/3, main 261/369 |
| open-math | in place 667/700, 1083/1083, longest 300/333, late 5/5, main 470/595 | in place 217/300, 617/704, longest 93/233, late 3/3, main 220/357 |
| open-diagrams | in place 566/683, 966/1100, longest 138/341, late 3/3, main 327/517 | in place 201/283, 502/551, longest 79/217, late 3/4, main 173/227 |
| open-pdf-embed | in place 567/616, 933/1733, longest 156/306, late 4/9, main 368/614 | in place 268/451, 400/483, longest 100/251, late 4/4, main 207/386 |
| open-base | loaded 109/350, 250/800, longest 109/350, late 3/3, main 199/463 | loaded 142/142, 450/650, longest 142/142, late 3/5, main 234/389 |
| open-canvas | loaded 222/226, 982/1100, longest 226/281, late 3/4, main 305/435 | loaded 69/108, 650/650, longest 214/375, late 3/4, main 275/410 |
| open-pdf | loaded 266/280, 300/1014, longest 266/280, late 3/3, main 248/343 | loaded 205/294, 383/681, longest 183/370, late 3/4, main 365/626 |
| open-short-note-first-time | in place 550/615, 933/998, longest 113/124, late 3/4, main 283/371 | in place 167/215, 267/467, longest 54/98, late 3/3, main 100/137 |
| search | shown 19/117, 100/333, longest 33/66, late 2/3, main 50/105 | shown 33/33, 33/33, longest 33/33, late 1/1, main 14/27 |
| search-cleared | 267/283, longest 33/49, late 2/2, main 40/61 | 33/257, longest 33/40, late 1/2, main 14/51 |
| panel-tags | 116/367, longest 49/76, late 1/2, main 44/100 | 33/35, longest 33/35, late 1/1, main 15/29 |
| panel-files-from-tags | 33/33, longest 32/33, late 1/1, main 29/32 | 33/33, longest 33/33, late 1/1, main 18/20 |
| panel-properties | 33/132, longest 18/33, late 0/3, main 32/47 | 33/33, longest 33/33, late 1/1, main 14/18 |
| panel-files-from-properties | 35/117, longest 32/32, late 1/1, main 27/29 | 33/33, longest 33/33, late 1/1, main 18/20 |
| panel-bookmarks | 33/33, longest 32/33, late 1/1, main 21/23 | 33/33, longest 33/33, late 1/1, main 13/14 |
| panel-files-from-bookmarks | 33/48, longest 18/48, late 0/1, main 31/32 | 33/33, longest 33/33, late 1/1, main 17/17 |
| panel-calendar | 35/55, longest 18/55, late 0/1, main 28/53 | 33/33, longest 33/33, late 1/1, main 13/24 |
| panel-files-from-calendar | 33/50, longest 32/50, late 1/1, main 30/35 | 33/33, longest 33/33, late 1/1, main 18/19 |
| library | 516/517, longest 83/107, late 3/3, main 103/175 | 652/671, longest 146/146, late 2/2, main 182/245 |
| list-from-library | 117/117, longest 84/85, late 2/2, main 91/92 | 753/833, longest 234/283, late 3/3, main 385/440 |
| view-reading-to-live-preview | 50/117, longest 50/50, late 1/2, main 41/46 | 115/233, longest 99/115, late 1/2, main 97/98 |
| view-source-to-live-preview | 435/438, longest 33/33, late 3/4, main 87/89 | 533/540, longest 67/83, late 3/3, main 150/159 |
| view-to-reading | 117/733, longest 100/182, late 2/4, main 86/235 | 617/735, longest 217/323, late 2/5, main 209/396 |
| view-to-source | 32/33, longest 32/33, late 1/1, main 22/25 | 116/133, longest 50/50, late 2/2, main 46/48 |
| tab-to-long-note | 83/105, longest 83/105, late 1/2, main 82/101 | 532/550, longest 117/132, late 2/2, main 122/128 |
| tab-to-short-note | 116/116, longest 82/82, late 2/2, main 71/73 | 533/533, longest 98/100, late 2/2, main 108/110 |
| tab-picture-long-note | 50/230, longest 33/50, late 1/2, main 22/42 | 100/200, longest 51/52, late 2/2, main 37/77 |
| tab-picture-tables | 32/200, longest 32/50, late 1/2, main 26/55 | 82/83, longest 52/82, late 1/2, main 31/54 |
| tab-picture-pictures | 33/387, longest 33/50, late 1/2, main 26/55 | 167/183, longest 51/65, late 2/2, main 30/68 |
| tab-picture-math | 50/62, longest 50/62, late 1/1, main 26/47 | 51/198, longest 50/51, late 1/2, main 32/61 |
| tab-picture-diagrams | 48/371, longest 48/50, late 1/2, main 28/60 | 166/167, longest 51/51, late 2/3, main 29/55 |
| tab-picture-pdf-embed | 49/434, longest 49/50, late 1/2, main 28/61 | 50/400, longest 50/50, late 1/2, main 29/59 |
| tab-picture-base | 50/67, longest 48/50, late 1/2, main 28/53 | 66/86, longest 50/66, late 1/2, main 31/54 |
| tab-picture-canvas | 48/368, longest 48/50, late 1/2, main 28/60 | 50/133, longest 50/50, late 1/2, main 31/55 |
| tab-picture-pdf | 50/311, longest 50/50, late 1/2, main 28/59 | 66/165, longest 49/50, late 2/2, main 35/73 |

Steady work, frame by frame (measured 2026-12-22 at load 17 to 39; *main* is a frame's own main-thread time as median/95th percentile/longest; scrolled 30 points a frame, a letter typed every fourth frame into the middle of the long lecture):

| Steady work | iPhone | iPad |
| --- | --- | --- |
| scroll-long-note-live-preview | main 5.2/7.3/20.7, late 6/300 | main 8.7/11.1/33.0, late 12/300 |
| scroll-long-note-reading | main 12.8/25.2/57.7, late 44/300 | main 12.6/35.0/87.4, late 37/300 |
| scroll-tables-live-preview | main 7.7/16.7/135.2, late 20/300 | main 9.4/13.9/65.7, late 14/300 |
| scroll-tables-reading | main 24.2/33.2/69.1, late 191/300 | main 26.0/38.5/67.1, late 230/300 |
| scroll-pictures-live-preview | main 2.1/5.2/36.0, late 3/300 | main 2.2/4.9/33.3, late 2/300 |
| scroll-pictures-reading | main 2.7/6.5/7.8, late 0/300 | main 2.6/6.1/7.9, late 1/300 |
| scroll-math-live-preview | main 6.8/15.2/31.1, late 22/300 | main 3.8/8.5/29.0, late 4/300 |
| scroll-math-reading | main 11.0/16.2/17.1, late 39/300 | main 4.8/8.2/9.2, late 1/300 |
| scroll-diagrams-live-preview | main 1.9/4.8/9.1, late 1/300 | main 1.7/5.7/33.9, late 3/300 |
| scroll-diagrams-reading | main 1.9/4.7/8.4, late 0/300 | main 1.8/4.1/7.0, late 1/300 |
| scroll-pdf-pages | main 1.0/4.4/9.7, late 0/300 | main 0.8/1.9/42.4, late 2/300 |
| typing-live-preview | main 0.3/15.1/18.6, late 8/240 | main 0.3/17.6/22.2, late 40/240 |
| typing-source | main 0.3/13.1/16.2, late 3/240 | main 0.6/11.4/13.2, late 1/240 |

Over the open long lecture, *settled* the first time, then the median (main in brackets), two rounds at load 9 to 18:

| Shown | iPhone | iPad |
| --- | --- | --- |
| Quick switcher | 833 (430), 33 (28); 933 (548), 349 (239) | 749 (353), 249 (42); 497 (377), 497 (219) |
| Command palette | 133 (124), 217 (188); 140 (129), 141 (50) | 133 (124), 617 (223); 131 (124), 616 (219) |
| Settings | 299 (276), 533 (137); 515 (364), 515 (170) | 881 (394), 232 (205); 915 (429), 227 (227) |
| New note's sheet | 616 (237), 617 (249); 348 (268), 484 (319) | 749 (303), 749 (278); 731 (315), 700 (291) |

This table replaces the first one, whose numbers were too high: a hosted run has the app's own empty window behind the one that is measured, and the measuring hook opened every sheet in both.

Cold launch to the last note, the long lecture, in its window (load 10 to 15, process start to the editor in the window, median of six): iPhone 2,220 ms, iPad 2,265 ms, most of it the simulator's loading of the system's libraries (`Docs/Memory-and-speed-iPhone-todo.md`, Baseline).

The ways back to the list are left out: this first round cut the opening slide short by going back while it was still ending, which alone cost about 250 ms of the main thread. Section 1 has them measured properly.

A second round after section 3, with the Mac calm (load 6 to 27), longest wait between two frames and main-thread time in brackets, medians:

| Interaction | iPhone | iPad |
| --- | --- | --- |
| Open a short note, the long note | 115 (293), 89 (219) | 54 (100), 79 (197) |
| Open tables, formulas, pictures | 206 (541), 166 (428), 152 (444) | 132 (337), 75 (191), 138 (228) |
| Open a base, a canvas, a PDF | 187 (412), 161 (389), 264 (368) | 142 (232), 212 (276), 184 (368) |
| To Reading, back to Live Preview | 104 (103), 50 (43) | 150 to 233 (143 to 225), 65 to 100 (66 to 98) |
| Show, hide the sidebar | | 284 (330), 95 (150) |
| Library to list, list to Library | 108 (111), 83 (89) | 183 to 366 (251 to 523), 113 to 200 (160 to 232) |
| Links panel shown, hidden | 235 (232), 156 (214) | 150 (180), 144 (180) |
| Tab overview shown, hidden | 79 (137), 17 (11) | 67 (112), 31 (12) |

Lists, bases and the Library scrolled with 0 to 2 of 300 frames late, a PDF zoomed with 1 of 240, a canvas moved with 16 of 300 on the iPhone, typing 3 of 240.

## 1. Opening a note on the iPhone: the list no longer scrolls ten times during the slide

Issue: [#481](https://github.com/Graphite-Note/Graphite/issues/481)

A note is usually opened from an open folder. The list then scrolled to the note's row ten times, 100 ms apart, though the row was already on screen, and each time the list was laid out again while the note slid in. The same happened as the list came back (PAD-06).

- [x] Wait for the row, scroll to it once, and on an iPhone once more when the slide to the list has ended.
  Done 2026-12-22: `FileListReveal` scrolls once when the list has the file's row, and on an iPhone once more when the list has come to
  rest in front, its bars over it. A folder closed meanwhile ends the wait (`FileTreeContents.hasRow`). Tests:
  `WorkspaceListingWorkTests.testARevealWaitsForItsRowAndGivesUpWhenAFolderAboveItIsClosed` and `FileListRevealHostedTests` (a row far
  down the list, twice, on an iPhone and an iPad simulator).
- [x] Reach a file in a folder far down the list, which Reveal in Sidebar did not: a folder's row lists the folder once it has been on
  screen, and a row below the screen had not, so the file had no row to scroll to and the ten tries ended without one.
  Done 2026-12-22: the folders above the file are listed for it (`WorkspaceModel.listFoldersInFileTree`). Tests:
  `WorkspaceListingWorkTests.testTheFoldersAboveARevealedFileAreListedWithoutTheirRowsOnScreen` and `FileListRevealHostedTests`.

Before and after, iPhone, opening a short note from its open folder and going back, five times each, three turns (medians; load 20 to 60):

| | Settled | Main |
| --- | --- | --- |
| Opening, before | 867, 1,043, 950 | 268, 432, 333 |
| Opening, after | 342, 311, 340 | 297, 266, 293 |
| Back, before | 171, 236, 229 | 132, 197, 195 |
| Back, after | 221, 213, 218 | 178, 174, 175 |

The note is still and the phone idle about 600 ms sooner after a tap; going back is as before. In calmer runs (load 8 to 20) opening took 274 to 289 ms of the main thread before and 165 to 174 ms with no scrolling at all. The iPad's list keeps its place beside the note and was never scrolled at an opening; there only Reveal in Sidebar changes.

## 2. The picture of a tab waits while the screen is touched

Issue: [#482](https://github.com/Graphite-Note/Graphite/issues/482)

A second and a half after a tab is shown, its picture for the tab overview is taken, which holds the main thread for 22 to 37 ms (table above, `tab-picture`), one or two late frames: under a finger that already scrolls the note, or under the Pencil, a stutter.

- [x] Take the picture only once the side is neither touched nor scrolling.
  Done 2026-12-22: `TabOverviewModel.captureWhenSettled` asks every half second whether a finger or the Pencil is on that side or it still
  scrolls (`TabThumbnails.isTouched`) and takes the picture once neither is so. Test:
  `TabOverviewTests.testATabBeingTouchedIsCapturedOnlyOnceItIsLetGo`. Nothing to compare in numbers: the same work, never under a finger.

## 3. Scrolling the reading view: a text that only moves is no longer laid out in every frame

Issue: [#485](https://github.com/Graphite-Note/Graphite/issues/485)

To select text and to follow links, the reading view asks SwiftUI where each line of a text lies. SwiftUI answers with places on screen, so it made the layout of every text on screen again in every frame of a scroll, a table's once per cell: two thirds of a frame's work.

- [x] Read a text's layouts for the selection only when the text or its size changes and when a finger, a pointer or the Pencil comes onto it.
  Done 2026-12-22: Textual patch 45 (`TextLayoutReader`, `TextSelectionModel.readsLayouts`). Tests:
  `ReadingSelectionOverlayHostedTests.testATextThatIsScrolledIsNotLaidOutAgainForItsSelection` and
  `testTheSelectionFollowsATextWhoseContentOrWidthChanges`.
- [x] Make no reader of the layout for links, attachments and chips a text does not have.
  Done 2026-12-22: Textual patch 46, on the Mac too. Tests: `ReadingLinkFollowingTests`, `ReadingTasksAndEquationsTests` and
  `PictureZoomAndTabHostedTests` pass as before.

Before and after, the main thread's time per frame over 300 frames of 30 points each, median/95th percentile, in turns (load 10 to 280 on the iPhone, 11 to 28 on the iPad):

| | Before | After |
| --- | --- | --- |
| Tables, iPhone | 19.2/27.5, 15.2/21.9, 13.6/20.4 | 2.5/10.4, 2.2/9.1, 2.3/8.9 |
| Tables, iPad | 16.9/26.0, 20.2/30.0 | 2.4/12.2, 2.5/14.0 |
| Long note, iPhone | 6.1/15.0, 7.8/17.7, 6.4/14.5 | 2.2/13.2, 2.1/11.7, 2.1/12.0 |
| Long note, iPad | 7.4/18.5, 7.7/18.1 | 2.4/14.0, 2.7/16.7 |
| Formulas, iPhone and iPad | 5.6/9.0, 5.8/9.6 | 2.2/6.4, 2.2/6.3 |

Tables on the iPad came late in 43 and 83 of the 300 frames before and in 29 and 26 after. The long note's late frames stay (about 25 of 300): they are the frames in which new texts are made as they come on screen. At 12 points a frame, a slower scroll, 6 to 8 of 300 frames are left.

## 4. Notes with tables: a table that fits is no longer measured twice

Issue: [#502](https://github.com/Graphite-Note/Graphite/issues/502)

A table finds how narrow each column can be from a hidden copy of every cell that can wrap, a second text for the cell. It measured all copies each time, also when the table had all the width it wanted and the answer was not used.

- [x] Measure the hidden copies only for a table offered less width than its content takes, and keep what the cells answered while SwiftUI asks for the same table again.
  Done 2026-12-22: Textual patch 48 (`TableColumnsLayout.Cache`), on the Mac too. Tests: `TableLayoutCacheTests` (a cell that grows by itself, a row
  added, other spacing, seven widths against a table shown for the first time), the package's table and reading view classes, and the hosted
  table classes on the iPhone and the iPad simulator. `TableReadingSwitchHostedTests` passes on the iPad; on the iPhone it failed the same way
  without this change (two runs of two): the note it opened was taken away again by a late request for the file list (HUNT-1190, fixed the
  same day).

Before and after, the main thread's time in the tables' own layout over four openings of the note of tables, sampled every millisecond, both ways switched in one build: 305 and 203 ms on the iPad, 94 and 69 ms on the iPhone. What did not change, the visible cells' measuring, took 195 and 201 ms, and 61 and 68 ms, in the same runs. That is about 25 ms of an opening on the iPad and 6 ms on the iPhone; the whole opening (300 to 480 ms of the main thread) moved less than the runs differ.

## 5. Starting Graphite: the first frame shows the vault

Issue: [#529](https://github.com/Graphite-Note/Graphite/issues/529)

A start drew an empty window first and then drew the whole window again as the vault, its settings, its tabs, its file list and its index arrived: 12 to 14 times on both devices, each time with the sidebar, the bars and the document under it. Most of that work changed nothing. A window update that changes nothing cost 37 ms on the iPhone and 31 ms on the iPad.

- [x] Read the vault used last while SwiftUI makes the first window, and show its tabs, fonts and file list in the first frame.
  Done 2026-12-23: `LastVaultReading`, begun in `GraphiteApp.init` on the iPhone and the iPad. A reading that has not ended when the window is made or starts
  to open its vault, as when iCloud still downloads a settings file, holds nothing back: the window then opens the vault as before, and so it does when the folder of another vault lies at the last one's place. Tests: `LastVaultReadingTests` (10).
- [x] Update the window's root view less often: what only one part of it follows is read by that part.
  Done 2026-12-23: `WindowRequestsFollowing`, `WindowNotePDFExport`, `NoteLinksInspectorColumn` and, in the sidebar, `SidebarPanelLoading`.
- [x] Update less with it: the actions a window hands to its documents, its sidebar, its menus and its bars compare equal while they do and show the same.
  Done 2026-12-23: `UnchangingAction` and the window's action values. Tests: `WindowActionsTests` (3).

- [x] Make the connection the add-ons download over when something is downloaded, instead of at every start.
  Done 2026-12-24: `AddOnLibrary.session`. Tests: `WelcomeTourPicturesHostedTests` and the add-ons' package tests pass as before.

Before and after in turns in one build, six starts each, on the made-up vault of 1,400 notes with the long lecture in front, load 19 to 98, milliseconds after `GraphiteApp.init`, median (range). What comes before that, loading the system's libraries, is the simulator's and not a device's:

| Start | iPhone | iPad |
| --- | --- | --- |
| First frame | 706 (597–778), an empty window; now 577 (520–909), the tabs and the file list | 821 (445–1,033); now 709 (611–991) |
| The note is there | 2,265 (1,390–2,566); now 1,110 (990–1,620) | 2,124 (1,572–2,761); now 1,354 (1,193–1,992) |
| Nothing moves or works any more | 3,268 (2,542–3,763); now 2,162 (2,026–2,602) | 3,187 (2,645–5,201); now 2,392 (2,249–2,588) |
| Main thread in late frames | 2,074; now 728 | 1,542; now 911 |
| Root view, documents area, sidebar updated | 14, 8, 22 times; now 8, 3, 12 | 12, 8, 22 times; now 9, 3, 14 |

A third round after the change had its final form, six starts each (2026-12-23, load 11 to 172), milliseconds after `GraphiteApp.init`, median before and now:

| Start | iPhone | iPad |
| --- | --- | --- |
| The long note is there | 1,607; now 1,236 | 2,092; now 1,670 |
| The note in front of several tabs is there | 1,552; now 1,174 | 1,747; now 1,404 |
| A PDF is there | 1,378; now 1,072 | 1,796; now 1,504 |
| First frame, long note | 597; now 742 | 664; now 890 |
| First frame, several tabs | 486; now 628 | 484; now 726 |
| First frame, PDF | 644; now 608 | 528; now 790 |

So the document comes 0.3 to 0.4 seconds sooner, and the first frame, which has the vault in it instead of an empty window, 0.1 to 0.3 seconds later in all but one of the six. A PDF on the iPad counts as settled later, 2,254 ms after the start and 1,896 before, and that comes from how settling is measured: one frame of about 40 ms, about 0.6 seconds after everything else is still, used to come after the measurement had ended and now falls inside it. Without that frame the PDF settles after 1,440 to 1,722 ms, and after 1,752 to 2,013 before. Every other start settled sooner.

The first frame did not come sooner in every round, as it has the vault to draw where it was an empty window before. In an earlier round of eight starts each, before the change was in its final form, it came later: 692 ms before and 956 with the change on the iPhone (load 18 to 45), 630 and 1,034 on the iPad (load 35 to 205). The note was there sooner in that round too: 2,192 and 1,610 ms, 2,320 and 1,981.

A window update that changes nothing now takes 16 ms on the iPhone and 17 ms on the iPad, and reaches neither the documents nor the sidebar nor the bars. SwiftUI compares the action values only once it has prepared how, in the background, so the first updates of a start still reach some of them.

The connection for downloads made only when needed (2026-12-24, six starts each in turns, load about 200): from `GraphiteApp.init` to the first window's services 22 ms before and 17 now on the iPhone, 29 and 25 on the iPad (medians). The call trees of 12 starts had shown 10 to 19 ms for it. The first frame came sooner too (644 and 591 ms, 808 and 775), by less than the starts differ.

On the Mac, timed by the work on the Mac in turns with the version before (2026-12-24, medians): the first window with a vault and a note after 499 ms before and 460 now (14 starts each, load 20 to 72), without a vault 544 and 540; the last vault opened again took 11,204 million instructions before and 10,321 now (16 each), and typing in a list item 12 to 14 % fewer. The times overlap widely, so the instructions are the firm figures. The longest typing frame was 0.3 and 0.4 ms longer in two of five passages, within the spread.

Opening files on the Mac with the same change (2026-12-24, 16 openings of each in turns, load 20 to 80): 2 to 8 % fewer instructions for a note, a PDF, a canvas, a base and a note of formulas, and medians of 77 ms before and 56 now, 150 and 141, 91 and 86, 98 and 91, 66 and 63. The slowest single openings were longer (a PDF 205 and 321 ms), one of the changed runs having the highest load.

Not measured: a device, and a vault in iCloud.

## 6. A closed right sidebar reads nothing

Issue: [#530](https://github.com/Graphite-Note/Graphite/issues/530)

SwiftUI makes the views of a closed sidebar too and keeps updating them. So each letter typed in a note updated the closed panel of outline, links and tags, and started its reading of the note again, in every window that never opened the sidebar.

- [x] Make the panels once the sidebar is first opened, and let them rest while it is closed; opened again, they show the note as it is then.
  Done 2026-12-23: `NoteLinksInspectorColumn`, `NoteLinksInspector.isShown`. Tests: `InspectorRestsWhileClosedTests` (1).

While 60 letters were typed into the long lecture, the closed panel was updated and its reading started 60 times before, and never now. Two pairs of runs in turns: on the iPad in Live Preview a frame's main thread (95th percentile) took 16.5 and 16.2 ms before, 15.8 and 13.5 ms now, with 22 and 14 of 240 frames late before and 29 and 2 now; on the iPhone 12.2 and 11.9 ms before, 11.5 and 11.3 ms now. The iPad's frames differ more from run to run than between the two ways.

On the Mac (2026-12-24, in turns, load 5 to 38, medians before and now): the sidebar's first opening in a window takes 18 % more instructions, 4,272 and 5,061 million, as its panels are made then; opened again its longest step is 29 and 15.5 ms, closed 28 and 19. A letter and the pause after it take 462 and 330 million instructions with the sidebar never opened, 548 and 350 once it is closed again, and the same while it is open.

## 7. The Files panel's filter: a letter no longer makes every row

Issue: [#538](https://github.com/Graphite-Note/Graphite/issues/538)

The Files panel's filter held the screen for one to two seconds at each letter that left many files, in a vault of 30,000 files. The names were matched in time (#103), but the list then made a row for every file kept, and let go of every row it no longer showed. The choice between a file and a name field stood around each row, so SwiftUI did not know how many views a row has until it had made the row.

- [x] Make the rows near the screen only: the list sees one view per file or folder, and the choice between a file and its name field is inside the row.
  Done 2026-12-24: `FileTreeItemRow` in `FileTreeRows`, on the iPhone and the iPad; the Mac's tree is an outline of its own. Renaming and creating in the row, dropping, the reveal and the row's swipe actions work as before: 36 hosted tests of the file list pass on the iPad and 31 on the iPhone, where the other five are of the iPad's sidebar and now say so. Dragging a file out: `FileTreeDragHostedTests` asks the list in the iPad's window what a lifted row carries, in the whole tree, in a filtered one and beside a row being renamed; carrying the file into a second window by hand is not checked.
  Test: `FileTreeFilterHostedTests.testAFilterThatKeepsThousandsOfFilesMakesOnlyTheRowsNearTheScreen`, fewer than 300 rows made for each text over 3,000 files. With the rows as they were, 6,042 rows are made for "l" on the iPhone and 6,045 on the iPad.

The longest wait between two frames over 30,000 files in 300 folders, of which "l" keeps every one, milliseconds, median/worst of the repetitions. Before at a load of 16 to 33 (2026-12-23), now at 20 to 589 (2026-12-24), which makes the second figure too high rather than too low:

| What is typed | iPhone | iPad |
| --- | --- | --- |
| "l", which keeps every file | 1,522/1,716; now 200/233 | 1,801/1,980; now 304/346 |
| The next letters | 950/1,149; now 36/50 | 1,033/1,349; now 70/87 |
| "lecture 1" | 965/1,033; now 219/267 | 1,050/1,199; now 316/333 |
| A name that keeps a few | 32/32; now 33/33 | 33/33; now 50/50 |
| A name that keeps none | 833/916; now 202/221 | 949/983; now 233/252 |
| Back to "l" | 1,353/1,610; now 284/322 | 1,606/1,842; now 324/437 |
| The field emptied, from every file | 854/883; now 217/235 | 983/983; now 254/321 |
| The field emptied, from a few | 50/67; now 83/83 | 82/83; now 133/170 |
| The field emptied, from none | 49/54; now 99/100 | 85/100; now 150/167 |

Emptying the field after a name that kept few files or none took longer than before, 0.08 to 0.15 seconds where it was 0.05 to 0.09; how much of that is the load is not known. In a quieter run of the row's first form (load 34 to 137) it took 50 and 83 ms on the iPhone, 100 and 117 on the iPad, and "l" 138 and 202.

## 8. A canvas of text cards: cards show their text a few a frame

Issue: [#546](https://github.com/Graphite-Note/Graphite/issues/546)

A card with a list and a formula takes 5 to 12 ms to make, and a pinch past the size at which cards show their text made every card in view in one frame: half a second without movement on the iPad, a quarter on the iPhone. A pan made a whole column of cards in one frame.

- [x] On the iPhone and the iPad, make at most two new cards a frame, those nearest the middle of the view first; the others stand as empty cards of their colour until their turn. A board that opens still shows all of them at once, and so does the Mac's.
  Done 2026-12-24: `CanvasSessionDetailedCards.swift`, `CanvasBoardViewController.showWaitingCards`. Tests: `CanvasSessionTests.testCardsComingIntoViewTogetherShowTheirContentAFewAFrame`, `CanvasTests` in the iPhone and iPad simulators; the board seen filling in pictures of both.

- [x] Answer SwiftUI's question for the board's size from what the board is offered, which laid out every card for the answer.
  Done 2026-12-24: `CanvasBoardHost.sizeThatFits`. Tests: `CanvasTests` and `CanvasRecognizersResetHostedTests` pass as before.

Two runs each way in turns in one build, both changes together (2026-12-24, load 14 to 210), on a board of 60 cards with a list and a formula each, and on one of 60 plain cards. The longest wait between two frames in milliseconds, and the frames that came late:

| Movement | iPhone | iPad |
| --- | --- | --- |
| Magnified out and back in, lists | 283 and 267; now 50 and 50. Late 11 and 8 of 240; now 23 and 21 | 567 and 617; now 117 and 83. Late 54 and 29; now 71 and 34 |
| Moved 15 points a frame, lists | 99 and 99; now 50 and 50. Late 22 and 22 of 120; now 28 and 26 | 143 and 117; now 105 and 67. Late 22 and 19; now 32 and 37 |
| Moved 5 points a frame, lists | 100 and 100; now 50 and 50. Late 20 and 21 of 300; now 24 and 25 | 117 and 117; now 121 and 83. Late 39 and 18; now 106 and 48 |
| Magnified out and back in, plain | 100 and 100; now 33 and 133. Late 7 and 7 of 240; now 17 and 17 | 150 and 150; now 50 and 50. Late 7 and 7; now 33 and 34 |
| Moved 15 points a frame, plain | 50 and 50; now 33 and 33. Late 12 and 12 of 120; now 25 and 24 | 33 and 33; now 33 and 50. Late 15 and 14; now 24 and 23 |

So the long stop is gone and more frames come one or two sixtieths of a second late instead, as the same cards are made over several frames. One card a frame made twice as many frames late on the slow move (40 to 42 of 300 on the iPhone), since a frame with one card already takes about 30 ms, and four a frame left most of the stop (99 to 133 ms). Opening a board took as long as before.

The size answered from what is offered, measured alone on the iPad: 2 to 3 ms less of the main thread in each frame of a move, opening 83 ms where it was 100 to 117. No clear difference on the iPhone.

## 9. Links, tags and code: their text is no longer laid out in every frame it moves

Issue: [#547](https://github.com/Graphite-Note/Graphite/issues/547)

The area that takes taps on links and the rounded backgrounds of code and tags each ask SwiftUI where the runs of their text lie. As in section 3, the answer is a place on screen, so each such text was laid out again, and its links and backgrounds drawn, in every frame of a scroll and of a canvas being moved.

- [ ] Keep a text's layout for its links and backgrounds until its words, size or type change, on the Mac too (Textual patch 58).
  Done 2026-12-24: `KeptTextLayoutReader`. Tests: `KeptTextLayoutHostedTests` (3) in the iPhone and iPad simulators; the reading view's, the canvas's and the Mac's package tests pass as before.

Two rounds of two runs each way in turns in one build (2026-12-24, load 13 to 88), the main thread's median time per frame in milliseconds, and the frames that came late. The note has links, tags and code in each paragraph; the board is the one of section 8 with lists.

| Movement | iPhone | iPad |
| --- | --- | --- |
| Scrolled 10 points a frame | 16.8 to 18.5; now 3.5 to 4.1. Late 9, 207, 4 and 136 of 300; now none | 14.7 to 19.7; now 3.4 to 3.8. Late 1, 1, 44 and 55; now 1 in each run |
| Scrolled 30 points a frame | 17.2 to 18.0; now 3.7 to 4.0. Late 45 to 128 of 300; now none | 13.8 to 19.6; now 3.4 to 4.4. Late 3 to 166; now 1 or 2 |
| Board moved 5 points a frame | 6.4 to 10.6; now 3.9 to 6.5. Late 24 to 30 of 300; now 23 to 30 | 14.3 to 21.8; now 7.9 to 8.7. Late 29 to 107; now 28 to 38 |
| Board magnified out and back in | 8.2 to 12.3; now 4.3 to 7.8. Late 22 to 24 of 240; now 23 to 28 | 19.6 to 21.9; now 7.1 to 8.0. Late 68 to 129; now 35 to 40 |
| The note's width changed in each frame | 100 to 137; now 114 to 163 | 106 to 120; now 64 to 76 |

A layout kept as soon as it was read twice made the changing width slower on the iPhone (180 to 306 ms a frame), since each new width drew the text twice. So the reading ends once the size has rested for 150 ms. On the iPhone the width changes in many frames only on the iPhone Duo; its runs overlap.

## 10. Notes full of formulas: a text's formulas are one shape

Issue: [#549](https://github.com/Graphite-Note/Graphite/issues/549)

Each formula in a line of text was a view with about six more in it, and SwiftUI placed all of them again in every frame of a scroll. A list with four formulas a line has about 150 on screen: 10 to 16 ms of each frame, longer than a frame lasts at 120 Hz.

- [x] Draw the formulas of a text that take its color as one shape, from the layout section 9 keeps, on the Mac too (Textual patch 61). Formulas on their own line, with colors or with links stay views.
  Done 2026-12-24: `PlainInlineFormulas`. Tests: `KeptTextLayoutHostedTests.testPlainFormulasAreDrawnTogetherAsTheyWereAlone` (the same picture as formulas drawn as views, light and dark, iPhone and iPad simulators) and `AppProjectTextualPatchTests.testOnlyPlainFormulasInALineAreDrawnTogether`.

Two rounds of two runs each way in turns in one build (2026-12-24, load 18 to 260), the main thread's median time per frame in milliseconds:

| Movement | iPhone | iPad |
| --- | --- | --- |
| Scrolled 2 points a frame | 10.3 to 14.7; now 4.3 to 4.9 | 9.8 to 15.1; now 3.0 to 5.2 |
| Scrolled 10 points a frame | 10.4 to 15.1; now 4.1 to 5.3 | 10.2 to 16.0; now 3.1 to 4.5 |
| Scrolled 30 points a frame | 10.5 to 14.3; now 4.2 to 5.7 | 9.4 to 15.6; now 3.1 to 4.4 |
| The note's width changed in each frame | 158 to 274; now 227 to 256 | 106 to 138; now 71 to 107 |

At the simulator's 60 frames a second few frames came late either way (0 to 6 of 300 before, 0 to 4 after). On canvases, whose cards had one formula each, no clear difference.

## 11. A jump to a heading in Reading begins close to it

Issue: [#555](https://github.com/Graphite-Note/Graphite/issues/555)

A jump scrolled over the whole way to the heading on its spring, and built every row it passed. In a long note that is one frame of 350 ms, after which the scroll was nearly over: it was seen as a stop and a leap.

- [x] From more than two screens away, show the place a screen before the heading first and scroll the rest, on the side the view comes from. Near jumps, jumps that open a note and Reduce Motion stay as they are. On the Mac too.
  Done 2026-12-24: `ReadingPosition.approach(toBlock:)` and `ReadingJumpApproach`. Tests: `ReadingHeadingJumpHostedTests` (iPhone and iPad simulators: the sections seen in each frame of a jump down and up, a note of pictures, diagrams, formulas and tables, a second jump during the first, the note opened again where it was left) and `ReadingViewStartingPlaceTests.testAJumpDownAndUpALongNoteEndsAtTheHeading` and `testAJumpFromFarOffBeginsNearTheHeading` (Mac). Not timed on the Mac.

Fifteen far jumps in the long lecture a run, two runs each way in turns in one build (2026-12-24, load 88 to 313), medians in milliseconds:

| Far jump | iPhone | iPad |
| --- | --- | --- |
| Longest frame | 333 and 367; now 83 and 117 | 300 and 317; now 116 and 133 |
| Until it settled | 567 and 600; now 317 and 367 | 550 and 583; now 316 and 350 |
| Main thread | 452 and 490; now 157 and 221 | 430 and 460; now 180 and 216 |

## 12. Dragging through a large base: a row's cells hold only what they can use

Issue: [#570](https://github.com/Graphite-Note/Graphite/issues/570)

Dragging the scroll bar of a base's table brings a whole screen of rows with each step, 17 on the iPhone and 26 on the iPad, and each row made for every cell what only some can use: the first column's pinning and keyboard stop, a view for the line beside it, and a menu with the entry the row's menu has.

- [x] The pinning and the keyboard stop only on the first column's cells, the lines between the columns one drawing behind the row, and a menu of its own only on a cell that can be edited. A long press or a right click on another cell opens the row's menu, which says the same (Open), and lifts the row.
  Done 2026-12-25: `BaseTableRow` and `BaseColumnLines`. The table looks as before: no pixel differs on the iPhone and the iPad simulators, at the leading edge and scrolled sideways under the pinned column, from left to right and from right to left. Tests: `BaseColumnLinesTests`, `BaseRowMenusMacTests` (also a file's name), `BaseNotesFromTheKeyboardMacTests`, `BasesViewsTests`.

The scroll bar dragged through a made-up base of 1,000 notes, 30 steps, three runs each way in turns against the code on `main`, six drags of each base a run (2026-12-25, load 5 to 63), the medians of the runs in milliseconds:

| Dragging | iPhone | iPad |
| --- | --- | --- |
| Columns of the files, main thread per step | 45 to 57; now 33 to 48 | 59 to 77; now 43 |
| Columns of the notes' properties, main thread per step | 65 to 85; now 54 to 72 | 78 to 91; now 63 to 64 |
| Columns of the files, 95th percentile of the frames | 67 to 83; now 50 to 59 | 82 to 100; now 66 to 67 |
| Columns of the notes' properties, 95th percentile of the frames | 83 to 116; now 67 to 100 | 100 to 124; now 83 |

Each run was faster than the one it took turns with. The highest figures of both are from the first runs, at the highest load.

On the Mac, timed by the work on the Mac in turns with the version before (2026-12-25, 24 openings each way, load 5 to 23, medians): opening a table took 838 million instructions before and 778.5 now, and as long as before, 82.0 and 82.5 ms. The later build also had a change to formulas, which this base has none of. Pictures of the table are identical at twice the size, and at once the size 30 pixels differ by at most 2 of 255. Dragging was not timed.

## 13. Back to writing in a very long note: the editor keeps its laid-out text

Issue: [#573](https://github.com/Graphite-Note/Graphite/issues/573)

While the reading view shows, the editor's kept text view is out of the window, and its new container had a width of 0. The text view followed it, and at that width TextKit throws away the layout of the whole note, which it made again on the way back. In a note of thousands of paragraphs the places it then went by were estimates, and either view could open far from the text that was read ([HUNT-1192](Bug-hunt-todo.md)).

- [x] The text view keeps its width while it is out of the window, the reading view is told what the screen shows and not what an estimate says, and a place far off is brought on screen before it is lined up.
  Done 2026-12-25: `MarkdownEditorContainerView`, `EditorSwitchSpans` and `NativeMarkdownEditorViewSwitch`. Tests, on the iPad, iPhone and iPhone Duo simulators: `LongNoteSwitchHostedTests` (a passage dragged to, one scrolled to in Reading, the editor's width), which fails without the change on the iPad and the iPhone; `ViewModeSwitchPlaceHostedTests`. On the Mac `EditorSwitchSpansTests` and `ViewModeSwitchPlaceMacTests`.

A made-up note of 1,500 sections, the longest frame of the switch to writing, three runs each way in turns against the code on `main`, the last with the change in its final form (2026-12-25, load 8 to 264), in milliseconds:

| Back to writing | iPhone | iPad |
| --- | --- | --- |
| After a jump to a heading in the middle | 335 to 544; now 40 to 73 | 354 to 378; now 38 to 65 |
| After a drag of the scroll bar | 376 to 631; now 37 to 61 | 489 to 503; now 65 to 81 |
| After a drag, scrolled on in Reading | 275 to 467; now 257 to 309 | 303 to 320; now 310 to 415 |
| After a scroll by finger from the start | 64 to 165; now 32 to 37 | 95 to 105; now 41 to 65 |

Scrolled on in Reading, the text read is not laid out in the editor, and the way back costs about what it did: the editor lays the note out from its start again. The 415 is from a run at a load of 115. The switch to Reading takes about as long as before.

A sweep of 24 passages on each of the iPad, the iPhone and iPhone Duo, dragged to and then scrolled on by 0 to 31 points, to Reading and back: `main` lost 16 of the 72, in Reading and in the editor after it, and the change none. Where the top edge cuts a line, the text can still settle up to a line higher or lower, 9 times on the way back and 4 times in Reading on the iPhone, as the views space their paragraphs differently.

## 14. Starting Graphite: what the first frame does not need waits

Issue: [#580](https://github.com/Graphite-Note/Graphite/issues/580)

Two things were made before a start's first frame that the frame does not show. With a hardware keyboard attached, UIKit asks for the menu bar while the first window is made, on an iPhone too, and every one of its items was made, dimmed, before a window was there for it to act on. And the list of the add-ons, with every file of the guides, was put together and looked for on disk, though only the tour, Settings and the Guide ask about it.

- [x] The menu bar's items wait until a window has something for them to act on.
  Done 2026-12-25: `GraphiteCommands` and `FirstWindowActions`. UIKit builds the menu bar again as the window gets its actions, as it did before, and from then on the items stay, dimmed while no window is in front. Tests: `MenuBarShortcutsHostedTests` (every group and its shortcuts are there once the window has its actions) and `MenuBarRefusedGroupsHostedTests`, on the iPad and iPhone simulators. The Mac's menus are as they were (`MacMenuBarItems`).
- [x] The list of the add-ons' files is put together when a pack is asked about.
  Done 2026-12-25: `AddOnLibrary`. Tests: `AddOnIncludedCopiesTests` (making the library puts no list together) and, on the simulators, `WelcomeTourPicturesHostedTests`.

Cold starts before and now in turns in one build, 31 or 32 of each on each device, on a made-up vault of 1,000 notes with a long note in front of two others, load 6 to 27 (2026-12-25), milliseconds after `GraphiteApp.init`, median (middle half of the starts):

| Start | iPhone | iPad |
| --- | --- | --- |
| What the windows share is made | 19 (18 to 20); now 12 (11 to 12) | 18 (18 to 19); now 11 (11 to 11) |
| The menu bar is built the first time | 128 (123 to 133); now 86 (81 to 95) | 126 (118 to 162); now 84 (80 to 91) |
| First frame | 634 (599 to 671); now 606 (569 to 665) | 716 (685 to 791); now 683 (655 to 752) |
| The note is there | 915 (874 to 947); now 876 (830 to 952) | 1,129 (1,106 to 1,231); now 1,115 (1,082 to 1,233) |
| Instructions up to the first frame, millions | 12,150 (11,884 to 12,511); now 11,440 (11,080 to 11,672) | 14,233 (14,022 to 14,494); now 13,460 (13,065 to 13,579) |

The first two rows and the instructions are firm. The first frame comes about 30 ms sooner by the medians, which a round of 14 starts of each before it had too (586 and 566 on the iPhone, 758 and 708 on the iPad), but the starts differ by more than that. When the note is there is not clearly sooner. The test that measured ran in the app from its start, so the times are longer than a person's launch. Not measured: a device.

Corrected 2026-12-26: a simulator always tells UIKit that a hardware keyboard is attached, and the figures above hold only for that. Without one, as most iPhones and many iPads start, UIKit builds no menu bar, so the first item saves nothing there. Cold starts in turns again, 12 of each, load 2 to 16, medians before and now:

| Start | iPhone, keyboard | iPhone, no keyboard | iPad, keyboard | iPad, no keyboard |
| --- | --- | --- | --- | --- |
| What the windows share is made | 16; now 9 | 16; now 9 | 15; now 9 | 16; now 9 |
| Work on the menu bar | 17; now 9 | none; none | 13; now 7 | none; none |
| First frame | 520; now 489 | 478; now 475 | 604; now 572 | 561; now 556 |
| The note is there | 755; now 716 | 720; now 720 | 974; now 972 | 911; now 892 |
| Instructions up to the first frame, millions | 12,238; now 11,220 | 10,420; now 10,393 | 13,970; now 13,024 | 11,976; now 11,934 |

With a keyboard the first frame comes about 30 ms sooner. Without one only the 7 ms for what the windows share are saved, and the 3 to 5 ms at the first frame are less than the starts differ.

## 15. The graph: a color is made ready once a frame, not once for every node

Issue: [#584](https://github.com/Graphite-Note/Graphite/issues/584)

A graph of fewer than 10,000 nodes is drawn node by node, and in every frame each node built its color anew, had it converted for the screen and read the graph's model again, which SwiftUI takes note of each time. That took more than half of the time a frame spent on its nodes, though a graph has only a handful of colors.

- [x] Each color is made ready once a frame and the model is read once a frame.
  Done 2026-12-26: `GraphNodePainter`, which `GraphCanvasRenderer` draws the nodes with. The graph looks as it did. Tests: `GraphNodePainterTests` (3: every node in its own color though the colors are shared, the open note in the accent, a node that steps back fainter); the graph's 72 package tests on the Mac and `GraphTabHostedTests` on the iPhone and iPad simulators pass.

Main-thread work of a frame while a made-up graph is moved, before and now in turns in one build, four passages of 180 frames each, load 9 to 13 (2026-12-26), median of the passages (range):

| Nodes | iPhone | iPad |
| --- | --- | --- |
| 1,400 | 3.0 ms (2.5 to 3.8); now 2.6 (1.4 to 3.4) | 3.2 ms (3.0 to 3.5); now 2.2 (2.1 to 2.7) |
| 5,000 | 6.7 ms (6.6 to 6.7); now 3.9 (3.8 to 3.9) | 6.6 ms (6.6 to 6.6); now 3.6 (3.6 to 3.7) |

The iPhone's two later rounds with 1,400 nodes took longer in both versions; the new one was quicker in each pair. Frames that came late: 15 of 2,880 before, 1 of 2,880 now.

The graph of a vault of 1,400 notes opened from the list, ten times each in turns: on the iPhone the last late or busy frame came 634 ms after the tap before and 133 ms now. The longest frame is as long as it was (104 and 98 ms), and on the iPad the opening is not clearly quicker (83 and 67 ms, longest frame 50 and 47). Not measured: a device, and the Mac, which draws with the same code.

## 16. A PDF in a note leaves the keyboard to the note

Issue: [#585](https://github.com/Graphite-Note/Graphite/issues/585)

PDFKit's pages ask for the keyboard as they are made, before they are on screen, and the system grants it once they are. A note with a PDF was worked over for the keyboard as it opened and again as it was left, 14 to 18 ms the first time and 2 to 5 later. The same request took the keyboard from a note being typed in when a PDF further down scrolled into view (HUNT-1193 of [Bug-hunt-todo.md](Bug-hunt-todo.md)).

- [x] A PDF embedded in a note takes the keys only once it is tapped.
  Done 2026-12-26: `EmbeddedPDFKeyFocus` takes PDFKit's request back as the PDF gets its document. A tap on the PDF gives it the keys, for its zoom and pages. With a hardware keyboard, the arrows and ⌘+ used to reach such a PDF without a tap; they now need one. A PDF in a tab of its own is as it was. Tests: `PDFFirstResponderHostedTests` (2, iPad and iPhone simulators; both fail without the change).

Without and with the change in turns in one build, a note with a two-page PDF and a base after it, medians of twelve openings in each of four rounds, load 3 to 31 (2026-12-26):

| iPad | Before | Now |
| --- | --- | --- |
| Opening the note, main thread | 120, 118, 112, 113 ms | 100, 95, 110, 105 ms |
| Opening the note, longest frame | 63, 67, 51, 72 ms | 51, 51, 54, 51 ms |
| Opening the base after it, main thread | 129, 126, 130, 128 ms | 116, 117, 117, 116 ms |
| Opening the base after it, longest frame | 72, 72, 65, 71 ms | 64, 60, 67, 59 ms |

On the iPhone nothing is clearly quicker: opening the note took 310, 303, 275 and 281 ms of the main thread before and 274, 275, 270 and 277 now, and the base after it as long as before. Not measured: a device.

## 17. Typing after a new theme: the paragraphs below the screen are forgotten every time

Issue: [#586](https://github.com/Graphite-Note/Graphite/issues/586)

TextKit moves every paragraph it has made below an edit, so the editor has it forget those far below the screen at the next key ([section 7](Vault-index-speed-todo.md) of the index's record). How far down there were any was learned from the text shown on screen. After a new theme, TextKit looks for the screen's text through the whole note and makes every paragraph on the way, none of them shown. In a note of 5,000 lines on the iPad that happened in about half of the runs, and each key then took about three times as long, until the note was scrolled.

- [x] The editor counts the paragraphs TextKit holds, on screen or not.
  Done 2026-12-26: each paragraph's layout fragment (`ConcealedReplacementLayoutFragment`) tells `ParagraphsBelowTheScreen` when TextKit makes it and when TextKit lets it go, on the iPad, the iPhone and the Mac. With 500 more held than at the fewest since the last time, or the screen well above where the last ones were forgotten, the next key has those far below the screen forgotten. The last hundred or so, which TextKit makes again at nearly every key for the note's height, are no reason to: a first version counted the text made at each place in the note, with several questions to TextKit for each paragraph, and by its rule would have forgotten at every key in a note of long paragraphs. Counting costs a microsecond a key. Nothing is forgotten while the note is scrolled to a place TextKit has not laid out yet, since that would be the text on screen (`MacMarkdownEditorWidthChangeTests` caught it: a kept editor came back to another line). Tests: `ParagraphsBelowTheScreenTests` (5 on the Mac, two of them new: paragraphs that never come on screen, and long ones), `ParagraphsBelowTheScreenHostedTests`, and `EditingContinuityTests.testLongNoteRestyleCostWithAndWithoutATheme`, which failed on the iPad whenever the keys were slow. `EditingContinuityTests.testAKeyInALongNoteWithAccentsCostsWhatItDoesInEnglish` now waits for the scroll to the note's end before it types: keys typed during it had made it fail at random.

A key in a note of 5,000 lines after a new theme, medians of 40 keys, the build before and the new one in turns, load 8 to 22 (2026-12-26):

| Simulator | Before | Now |
| --- | --- | --- |
| iPad | 5.0, 10.4, 9.4, 3.2 ms | 3.8, 3.2, 3.1, 3.9 ms |
| iPhone | 3.7, 3.4, 3.2, 3.4 ms | 3.4, 3.3, 3.5, 3.4 ms |

Without a theme a key took 3.3 to 5.1 ms before and 2.9 to 3.7 now on the iPad. The iPhone was not seen in the slow state. The first key after a new theme takes 16 to 36 ms, as before: TextKit lays out the text above the cursor once more. In some rounds a key on the iPad stays about a millisecond slower with the theme than without. Not timed: the Mac and a device.

## 18. Typing: only the styles a letter changes are set

Issue: [#587](https://github.com/Graphite-Note/Graphite/issues/587)

After each letter the editor styled the letter's line and the ones above and below anew. TextKit lays out and draws again every paragraph whose attributes are set, equal or not, so a letter that changed no style still had three paragraphs laid out and drawn a second time. In a list on the iPad a letter took 25 ms of the main thread, against 10 ms in a bare text view.

- [x] The lines are styled in a copy of their attributes, and only the runs that came out different are set on the note.
  Done 2026-12-26: `StyledTextDraft`, used where a typed edit is restyled, on the iPad, the iPhone and the Mac. Folds, pictures, the theme and the cursor's markup are styled as before. `StyledTextDraftTests` types seven texts at three places of every line of a note with every kind of line, in Live Preview and Source, with and without a theme, and finds the same styles as with everything set, over the same text.
- [x] A drawn formula, picture or theme shape is left alone when it draws the same.
  Done 2026-12-26: each styling makes a new object for it (`DrawnTextStyle`), so a line with a formula, and the lines beside it, were set at every letter. `testALetterThatChangesNoStyleSetsNone` found it. The object is taken or left for all the text it covers: a first version decided it for each run of fonts and colors, and a theme's rounded highlight then came out in pieces when a letter was typed at its start or beside bold text in it (found in review, never on main; `testARoundedHighlightStaysOneBoxWhereverALetterIsTyped`).
- [x] A letter typed after another takes that one's styles.
  Done 2026-12-26: it came in as plain text and was styled a second time, in headings, lists, bold text and code. Not after hidden or drawn markup or a marker, where text being composed would be hidden with it.
- [x] The fold button beside a heading or a list item stays while its line is typed.
  Done 2026-12-26: it was made again for every letter, because a section's key holds its header's text (`FoldButtonOverlay`, `FoldButtonOverlayHostedTests`). The "…" after a folded line is made when a line is first folded.

A letter typed at the end of a line in a note of 22,400 characters, median of 60 letters on the main thread, the ways in turns within one run, load 5 to 10 (2026-12-26):

| Where | iPad before | iPad now | iPhone before | iPhone now |
| --- | --- | --- | --- | --- |
| A list item | 25.3, 24.9, 24.8 ms | 18.2, 17.4, 17.0 ms | 13.7, 13.5, 17.4 ms | 7.5, 9.2, 10.0 ms |
| A heading | 21.1, 20.7, 20.6 ms | 17.0, 16.7, 16.2 ms | 17.8, 14.1, 18.9 ms | 15.7, 10.7, 15.1 ms |
| A callout | 20.2, 19.0, 19.5 ms | 17.5, 16.8, 17.0 ms | 10.8, 9.5, 9.5 ms | 16.6, 10.5, 8.9 ms |
| A paragraph beside a formula | 11.3, 20.3, 19.9 ms | 8.1, 18.4, 17.8 ms | 8.9, 20.2, 11.8 ms | 7.7, 16.5, 15.8 ms |
| Source view | 18.6, 18.0, 17.9 ms | 15.9, 15.4, 15.4 ms | 9.3, 15.9, 16.2 ms | 7.5, 14.3, 14.4 ms |
| A short note | 10.5, 10.9, 10.6 ms | 8.3, 8.2, 8.2 ms | 10.3, 10.4, 9.9 ms | 9.2, 8.5, 9.2 ms |
| A bare text view | 10.0, 9.9, 9.6 ms | | 9.2, 9.0, 9.0 ms | |

Frames later than 25 ms among the 480 of a round in a list fell from 78, 92 and 94 to 46, 32 and 27 on the iPad, and from 48, 48 and 52 to 13, 17 and 16 on the iPhone. The simulated iPhone changed between a fast and a slow state, about twofold, during the run, which its figures for callouts and paragraphs show; in an earlier run without such a change, and without the second and fourth items, callouts went from 19.2 to 17.0 ms. Not timed: the Mac and a device.

The rules touched: ED-04 (changed: the next letter's styles), MD-16 and ED-03 (kept). Checked 2026-12-26: the Mac's 48 editor and styler test classes, the Mac app's build, and the hosted classes that use the note's editor, on the iPad and the iPhone simulator.

## 19. Erasing: the area erased before is read once

Issue: [#588](https://github.com/Graphite-Note/Graphite/issues/588)

A stroke cut by the pixel eraser keeps its whole path and a mask of what is left. To find the pieces of a stroke, Graphite asks at every half point of its length whether the mask still shows it, and `CGPath.contains` walks the whole mask for each question. Every pass adds curves to the mask, so rubbing over the same few words again and again made each pass slower than the one before: one stroke of the eraser held the main thread for up to 483 ms, and as much as 254 ms more followed at the lift. Of 148 ms in one such move, 134 were spent in `CGPath.contains`.

- [x] A pixel eraser that comes back to a stroke reads what was erased of it before once, not once for every point.
  Done 2026-12-26: `FilledAreaLookup` reads the mask once, as straight edges within a hundredth of a point of its curves, sorted into rows, and compares a point only with the edges of its own row. `PixelEraserPass` uses it. `FilledAreaLookupTests` compares its answers with Core Graphics' over areas rubbed six times, holes, overlaps, open parts and empty paths. `PixelEraserPassTests.testRubbingOverOneStrokeAgainAndAgainKeepsAMoveShort` rubs one stroke twelve times: its slowest move took 64 to 84 ms before and takes 13 to 14 ms, in a debug build on the Mac.
- [x] What the page writes into the PDF at the lift reads a stroke erased before the same way.
  Done 2026-12-26: `PencilStrokeSampler.visibleSegments` and `visiblePoints`, for every stroke with a mask, on the iPad, the iPhone and the Mac. The ink's masks and what is written to the file are unchanged.

Main-thread time of one stroke of the pixel eraser over the same words of a PDF page, medians, the longest in brackets, on the simulators (2026-12-26). Before and now are two runs of the same probe an hour and more apart, not turns within one run; PencilKit's own figures in the same two runs moved by up to 1.6 times:

| Page | iPad before | iPad now | iPhone before | iPhone now |
| --- | --- | --- | --- | --- |
| A little ink (60 strokes), while erasing | 62.5 (483) ms | 30.7 (45) ms | 34.8 (300) ms | 24.3 (35) ms |
| The same, after the lift | 138.7 (254) ms | 4.1 (26) ms | 74.2 (150) ms | 4.4 (27) ms |
| 1,000 strokes, while erasing | 46.4 (54) ms | 41.6 (52) ms | 44.0 (49) ms | 45.7 (52) ms |
| 6,000 strokes, while erasing | 199.3 (214) ms | 203.1 (207) ms | 223.6 (251) ms | 232.7 (247) ms |

The page of 1,000 strokes and the one of 6,000 did not change: there the eraser came to strokes erased little or not at all. Much of the time on the page of 6,000 is the probe's own reading of the drawing; Graphite's part at the lift is about 60 ms and is still open. The pen, the stroke eraser and PencilKit's own eraser were measured beside it and cost about what PencilKit's canvas costs alone. Not timed: a device.

The rules touched: INK-02 and INK-22 (kept). Checked 2026-12-26: the Mac's 25 ink test classes, the Mac app's build, and the 13 hosted classes about erased ink, on the iPad and the iPhone simulator. On the iPhone two of their 118 tests fail with and without this change, in the same checks: `ErasedInkStaysErasedHostedTests.testInkErasedWithEitherEraserStaysErasedAcrossTabsSavingAndReopening` and `FinePixelEraserTests.testAOnePointEraserCutsOnePointOfThePageAtTheFittedZoomAndAtFourTimes` are written for the iPad's zoom, and on the smaller page the first one's widths go to the other eraser than it expects. Not checked: a device.

## 20. Leaving a canvas: its cards are no longer made again on the way out

Issue: [#589](https://github.com/Graphite-Note/Graphite/issues/589)

When a note or a PDF opened in the tab of a canvas on the iPad, all 40 cards of the test board were made three more times, 120 in all, for a board that was about to go. Twice because the tab was updated: what the cards are shown with (`CanvasCardEnvironment`) holds closures, so SwiftUI took it for another one at every update. The third time after the board had left the window: SwiftUI drops the cards of a board that goes, and then made them all again for an update that was still to come. On the iPhone the way out leads over the file list, and the cards were not made again.

- [x] An update of a canvas's tab leaves the cards alone that show the same.
  Done 2026-12-26: `CanvasCardEnvironment` has a file of its own and compares what the cards show: the files, the index, the text's settings and versions, plugins, bases, picture actions and the tab. The closures are left out, as they ask the workspace when they run. The Mac shares this. `CanvasCardEnvironmentTests` checks that an update that changes nothing gives the same, that each of nine changes gives another, and that SwiftUI leaves a view alone that is shown with the same.
- [x] A board that is replaced lets go of its cards at once.
  Done 2026-12-26: `CanvasBoardHost.dismantleUIViewController`, on the iPad and the iPhone. `CanvasTests.testABoardLeftForAnotherFileLetsGoOfItsCards`.

A board of 40 cards of text left for another file, 6 rounds each way in turns within one run on the simulators (2026-12-26, load 9 to 15), medians, the range in brackets:

| Leaving the canvas | iPad before | iPad now | iPhone before | iPhone now |
| --- | --- | --- | --- | --- |
| for a PDF, the longest frame | 214 (176 to 517) ms | 114 (99 to 153) ms | 138 (102 to 227) ms | 116 (95 to 153) ms |
| for a PDF, the main thread's work | 236 (208 to 504) ms | 169 (152 to 173) ms | 244 (220 to 418) ms | 244 (231 to 263) ms |
| for a note, the longest frame | 175 (137 to 201) ms | 124 (94 to 150) ms | 114 (76 to 119) ms | 111 (79 to 117) ms |
| for a note, the main thread's work | 238 (197 to 278) ms | 146 (142 to 160) ms | 244 (205 to 300) ms | 249 (222 to 285) ms |
| Cards made while leaving | 120 | 0 | 0 | 0 |

On the iPhone nothing changed beyond the spread of the rounds. With the first item alone 40 cards were still made on the iPad, and the longest frame before a note was no shorter. Opening a canvas takes as long as before. Not timed: a device, and the Mac.

The rules touched: none. Checked 2026-12-26: the Mac's canvas test classes, the Mac app's build, and the hosted canvas tests on an iPad and an iPhone simulator (four of them are for the iPad's width and skip the iPhone). Without the change the new hosted test fails on both.

## 21. The picture of a tab holds the screen half as long

Issue: [#590](https://github.com/Graphite-Note/Graphite/issues/590)

A second and a half after a file is shown, the picture of its tab for the tab overview is taken (section 2 keeps it from being taken under a finger). It held the main thread for about two frames, whatever a person did just then: opening a table's cell, or a file moved or a property changed right after the note was opened. Most of that time UIKit averaged every pixel of the screen into the small picture. The picture it made also took eight bytes a pixel, 2.6 MB for each of the 24 tabs that have one on the iPad.

- [x] The screen is read at 960 pixels without the averaging, and made as small as it is kept (640 pixels) off the main thread, with four bytes a pixel.
  Done 2026-12-26: `TabThumbnails.keepSmaller` and `keptPicture`, on the iPhone and the iPad. A card shows the picture that was read until the small one is there, so the overview opens as before. Tests: `TabPictureHostedTests` (the size, the bytes, and a page of fine lines that must stay half dark; a closed tab's picture is not brought back).

Several ways were timed first, 10 pictures each in turns, for a short and a long note, a note of photos and a PDF. Reading straight into 640 pixels was quickest (15 ms on the iPad) and broke the letters of a PDF; at 960 pixels a picture put beside today's shows no difference. The main thread's time for one picture, medians over the four files (2026-12-26, the simulators, load 23 to 98), the lowest and highest file in brackets:

| Taking the picture | iPad | iPhone |
| --- | --- | --- |
| before | 39 (31 to 40) ms | 24 (22 to 25) ms |
| now | 19 (15 to 20) ms | 13 (11 to 13) ms |
| and off the main thread | 10 ms | 6 ms |

What a tab's picture takes in memory is half of before: 1.3 MB instead of 2.6 on the iPad, 1.0 instead of 2.0 on the iPhone, so 31 MB instead of 62 for the 24 kept on an iPad. Reckoned from the pictures' sizes. Not timed: a device. The Mac takes its picture another way and did not change.

The benchmark's own picture of nine kinds of files on the iPad (`testTheTabPictureTakenAfterOpening`, a build before and one after, load 26 and 43): 25 to 34 ms of the main thread before and 10 to 14 now, the longest frame 29 to 50 ms before and 18 to 33 now.

The rules touched: none. Checked 2026-12-26: the new tests on an iPad, an iPhone and an iPhone Duo simulator, the test of the size failing without the change, the phone's and the library's layout tests there, `TabOverviewTests` and `TabThumbnailsTests` on the Mac, and the Mac app's build.

## 22. Typing with the same note in Reading beside it: the other half waits for a pause

Issue: [#593](https://github.com/Graphite-Note/Graphite/issues/593)

With one note in both halves of the iPad's window, written in one and read in the other, every letter came a frame late. The reading view draws the typed text once typing pauses for 150 ms, but the pane around it read the note's text itself: each letter updated that pane, its toolbar and every paragraph on screen, with nothing new to show. The Links panel read the text in the same way and laid out its list again at every letter.

- [x] The reading view is given text typed in another place of the note once typing pauses, and the Links panel follows the text behind itself.
  Done 2026-12-27: `ReadingText`, which `MarkdownSession` keeps, and `NoteTextFollower`. A change made in the reading view itself, such as a ticked task, shows at once as before, and a switch to Reading starts with the newest text. The delay moved from `MarkdownPreview` to where the typing comes in; what is left there gathers changes around the note, as while the vault is indexed. Tests: `ReadingTextTests`; `InspectorRestsWhileClosedTests` covers the panel.

One letter in the middle of the long lecture and of a short note on the iPad, 60 letters eight times a second, four rounds each way in turns (2026-12-27, the simulator, load 24 at the start; medians, the lowest and highest round in brackets):

| Typing | Main thread a letter, before | Now | Late frames of 480, before | Now |
| --- | --- | --- | --- | --- |
| long note, itself in Reading beside it | 22.9 (21.7 to 23.7) ms | 12.8 (11.7 to 13.8) ms | 64 to 70 | 1 to 8 |
| short note, itself in Reading beside it | 12.8 (12.5 to 15.0) ms | 7.5 (6.8 to 8.6) ms | 1 to 22 | 1 |
| long note, with the Links panel | 16.2 (15.7 to 19.7) ms | 14.2 (13.1 to 14.6) ms | 24 to 39 | 7 to 19 |
| short note, with the Links panel | 10.5 (8.9 to 10.8) ms | 8.3 (6.7 to 9.3) ms | 1 | 1 |

Both now cost what the note alone does (12.8 to 14.6 ms for the long one), and so does another note in Reading beside it (11.4 to 13.4). Three letters a second, slow enough for the other half to draw each of them, take about as much of the main thread as before, with 5 to 25 late frames where 38 to 46 were. The Mac and two windows share the change and were not timed. Not timed: a device.

The rules touched: P-05 (when the reading view is built), kept and now pinned in part, and P-06 (the note's pane never reads its text), which the reading half did not follow. Checked 2026-12-27: 648 tests of the reading view, the note's session, the shared history and the panel on the Mac, the Mac app's build, and 40 hosted tests each on an iPad and an iPhone simulator (reading, ticking, Undo on both sides, the Links panel).

## 23. Notes with tables: no hidden second copy of the cells

Issue: [#594](https://github.com/Graphite-Note/Graphite/issues/594)

A note full of tables took the iPad's main thread longer to open than any other kind of note. A table learned how narrow its columns can be from a hidden copy of every cell that can wrap. Since section 4 a table that fits no longer measured those copies, but SwiftUI still made them: a second set of views in every table that comes on screen or is made ready below it.

- [x] A table learns how narrow its columns can be from its texts, only when it is wider than the note, and not from a hidden copy of each cell.
  Done 2026-12-27: Textual patch 70 (`TableNarrowestWidths`), which measures the texts without views as a table of more than 60 rows already does. A table with a picture that fits its column, and one that is printed or read with VoiceOver, keep the copies. Tests: `SmallTableWidthsTests` (every column and row where they are with the copies at six widths, with styles, links, formulas, line breaks and a table from right to left; a table that is made narrower, edited and zoomed; one view for each cell).

A note of twelve tables of twelve rows opened after a short note, ten times each way in turns in one build (2026-12-27, the simulators, load 26 to 74; medians, the lowest and highest in brackets):

| Opening | Main thread, before | Now | Longest frame, before | Now |
| --- | --- | --- | --- | --- |
| tables wider than the note, iPad | 328 (294 to 450) ms | 237 (212 to 288) ms | 126 (108 to 148) ms | 85 (74 to 117) ms |
| tables wider than the note, iPhone | 392 (332 to 457) ms | 311 (293 to 402) ms | 216 (114 to 257) ms | 181 (105 to 215) ms |
| tables that fit, iPad | 245 (230 to 322) ms | 204 (192 to 307) ms | 93 (76 to 149) ms | 80 (67 to 133) ms |
| tables that fit, iPhone | 292 (279 to 434) ms | 294 (265 to 460) ms | 182 (106 to 259) ms | 182 (97 to 261) ms |

Making the rows on demand in small tables too, as in those of more than 60 rows, took as long as this (226 and 212 ms on the iPad, 312 and 289 on the iPhone), so small tables keep all their rows. The Mac was not timed.

The rules touched: none. Checked 2026-12-27: 1,123 tests of the reading view, tables, Live Preview, callouts and the printed note on the Mac, the Mac app's build, and 40 hosted tests each on an iPad and an iPhone simulator. Not checked: the iPhone Duo and a device.

## 24. Starting Graphite: the hidden file list comes after the note

Issue: [#595](https://github.com/Graphite-Note/Graphite/issues/595)

A window that comes up with a note made its whole file list, with its bars and its search field, in the first frame, though on an iPhone the note covers it and on an iPad held upright it is folded away. That was about 30 % of the main thread's work before the first frame. A split view with two lines of text in it still takes 4,300 million instructions up to its first frame on the iPhone and 5,800 on the iPad, which is the system's part.

- [x] Make the file list once the note shows, as long as nobody can see it.
  Done 2026-12-27: `FileListAfterFirstFile`, with `DocumentsOnTheirWay.isFileListHeldBack`. The list is made 450 ms after the note's file has arrived, by when the note is drawn; at once when it comes into sight, as with Home or the sidebar's button; and after 2 seconds when the file is slow to come, as one that iCloud still downloads. A search and a plugin's sidebar view asked for meanwhile show as before. Tests: `DocumentsOnTheirWayTests` (three on the wait), `FileListAfterFirstFileHostedTests` (4).

Cold starts before and now in turns in one build (2026-12-27, the simulators, no hardware keyboard, a made-up vault of 1,000 notes with a long note in front of two others, load 30 falling to 9 on the iPhone and 2 to 3 on the iPad), milliseconds after `GraphiteApp.init`, median (middle half of the starts):

| Start | iPhone, 20 of each | iPad held upright, 24 of each |
| --- | --- | --- |
| First frame | 553 (513 to 626); now 384 (368 to 432) | 564 (556 to 757); now 422 (417 to 444) |
| The note is there | 797 (776 to 917); now 633 (607 to 700) | 918 (882 to 940); now 756 (742 to 770) |
| Instructions up to the first frame, millions | 10,656 (10,492 to 10,759); now 7,288 (7,191 to 7,364) | 12,066 (12,027 to 17,526); now 8,596 (8,487 to 8,629) |
| The first way to the file list after it, longest frame | 150; now 150 | 196; now 192 |

The list right after the file's arrival (50 ms) was made between the file and its text, and the note came 40 to 56 ms sooner instead of 146 to 164. On an iPad held sideways the sidebar shows, and its list is made in the first frame as before.

The rules touched: none. Checked 2026-12-27: the 11 classes of package tests on the Mac that touch the window, the sidebar and the requests, without a failure; the Mac app's build; the new hosted tests three times each on the iPhone, the iPad and the Duo; 48 hosted tests of the list, the search and the tabs on the iPhone, 127 on the iPad and 41 on the Duo, where the four that failed besides an earlier form of the new ones fail the same way without the change (`BugHuntLooksHostedTests` two that need a phone, `SidebarAtKeyboardHostedTests.testTheKeyboardOfAnUprightWindowLeavesTheSidebarPutAway`, and now and then `FileListPhoneAccessibilityHostedTests.testASearchAskedForAsTheListAppearsEndsUpOpen`); every check script. Not checked: a device, and a vault in iCloud.

The vault, the look and lists changed as a whole, timed the same day (the benchmark's vaults, medians of six, longest frame on the iPad and the iPhone): another vault opened 79 and 106 ms for the large one, 102 and 107 for the small one; every heading of the long note folded 108 and 82, unfolded 50 and 38; the dark look 116 and 30 in Live Preview, 132 and 36 in Reading, the light look 116 and 29, 149 and 33; the daily note 44 and 62; a bookmark 32 and 32; the files' extensions shown 41 and 32; one heading folded and a file changed by another app 17 and 17. Nearly all of it is the system drawing the window again, so nothing was changed there.

## 25. Starting Graphite on the iPad: the note in the first frame

Issue: [#598](https://github.com/Graphite-Note/Graphite/issues/598)

The first frame of a start had the vault and its tabs, and an empty page where the note goes. The note's file was read once the window had drawn, and the bars, the page and the window around them were then made ready a second time. On the iPad that second round took about 400 ms.

- [x] Read the note in front together with the vault, while the window is made, and draw it in the first frame.
  Done 2026-12-28: `LastVaultReading.readFrontNote` and `WorkspaceModel.showNoteReadAtStart`, on the iPad. A note with text that was not saved, one only in iCloud, one over 200,000 bytes, any other file, and a window with another file in front load as before, after the first frame. What another app writes to the note between the reading and the watching of the vault's folder is taken in at once. Tests: `LastVaultReadingTests` (5 new), `FileListAfterFirstFileHostedTests.testAWindowGivenItsNoteAtFirstDrawsItWithNoEmptyPageBefore`.

Cold starts before and with it in turns in one build, 16 of each on each device (2026-12-28, the simulators, no hardware keyboard, the vault of section 24, load 18 to 9), milliseconds after `GraphiteApp.init`, median (middle half of the starts):

| Start | iPad held upright, now so | iPhone, tried |
| --- | --- | --- |
| The note is there | 896 (867 to 930); now 654 (636 to 743) | 688 (666 to 804); 661 (621 to 777) with it |
| First frame | 478 (466 to 506), an empty page; now 652 (633 to 740), the note in it | 428 (408 to 550); 658 (618 to 773) with it |
| Instructions until the note is there, millions | 16,734 (15,534 to 17,285); now 12,906 (12,569 to 13,171) | 12,196 (11,132 to 12,513); 11,724 (10,466 to 12,124) with it |

On the iPhone the note came hardly sooner and the first frame 230 ms later, so an iPhone starts as before. The trial of 2026-12-23, which read the text before the window was made and found no gain, still loaded it after the first frame.

The rules touched: none. Checked 2026-12-28: 15 groups of package tests on the Mac that touch the start, the tabs, drafts and long notes, without a failure; the Mac app's build; 35 hosted tests of six classes (the list, the tabs, the note at a start, the reading view) on the iPad, the iPhone and the Duo, without a failure on the first two and with one on the Duo under heavy load (`FileListPhoneAccessibilityHostedTests.testAListChosenInTheSearchEndsTheSearchAndHasItsBar`), which passed six times of six alone; every check script. Not checked: a device, and a vault in iCloud.

Added 2026-12-29: the reading of the note holds the access to the vault's folder until the note is read. Swift may let go of it after its last use, and a vault outside Graphite's own folder can then not be read, so its note would have come the slower way. Read in the code, not seen happening; a simulator's folders need no such access, so no test can show it. The tests of the start passed again on the Mac, and the hosted ones on the iPad, the iPhone and the Duo.

## 26. The first index of a vault: iCloud is not asked about every file

Issue: [#615](https://github.com/Graphite-Note/Graphite/issues/615)

Until a vault has its index, the search, the suggestions for links, the tags, the bases and the graph miss notes. The scan that makes it asked the system for every file whether iCloud has still to download it (`ubiquitousItemDownloadingStatus`). In Graphite's own folder on the device that question takes 12 ms for each file on iOS 26.5 and about 1 on iOS 27.2, where reading the note takes 0.2. In the temporary folder, where the hosted tests keep their vaults, it takes 0.1, so no test showed it. It was found on the first day iOS 26 was measured beside iOS 27.

- [x] Ask iCloud only about a file that the file system does not show to be on the device.
  Done 2026-12-29: `CloudFileStatus.lookingAtTheDiskFirst`. A regular file that is not marked as a placeholder (`SF_DATALESS`) and has blocks on the disk has its contents here, which one `lstat` says. A marked file, an empty one, one kept without blocks, a link, and one the file system cannot tell about are asked about as before. A saved file is asked about the same way. Tests: `CloudFileStatusTests` (a scan and a save ask only about the note without blocks; the answers for files outside iCloud are those of before) and, since section 29, `FileContentsOnDiskTests` (which files are here for certain).

A vault of 1,000 short notes, written into Graphite's own folder just before, from its opening until the index is complete, asked as before and now in turns in one build, three of each on each device (2026-12-29, release build, the simulators, two at a time, load 91 to 485 on the iPhones and 31 to 203 on the iPads):

| First index | Before | Now |
| --- | --- | --- |
| iPhone, iOS 26.5 | 68, 90 and 92 s | 0.14 to 0.26 s |
| iPad, iOS 26.5 | 54, 64 and 77 s | 0.14 to 0.26 s |
| iPhone, iOS 27.2 | 0.84, 0.98 and 1.82 s | 0.16 to 0.19 s |
| iPad, iOS 27.2 | 1.00, 1.01 and 1.42 s | 0.19 to 0.21 s |

On iOS 26 that is more than 12 ms for each file because the system also reports the files just written as changed, and each report asked again. For files that were there before, the question alone comes to about 12 s for 1,000 notes. On the Mac the question took 52 to 69 ms for 1,000 files in a folder outside iCloud, and the look at the disk takes 4 to 6 (load about 130).

To take the figures again: a hosted test with the services of a normal launch (`ProcessServices.make(for: .normal)`) writes the vault into `URL.documentsDirectory`, opens it with `WorkspaceModel.openFolderAsVault` and waits for `hasCompletedIndexScan` without `isIndexing`. A vault in the temporary folder shows nothing.

IX-03 holds as before: a note known to be in the cloud is still asked about only once it has lost its mark. Checked 2026-12-29: the 378 package tests of the index and of files in the cloud on the Mac, without a failure; every check script; the iOS build, its hosted tests' build and the Mac app's build; 24 hosted tests of the start and the file list on the iPhone and the iPad with iOS 27.2 and with 26.5, without a failure. Not checked: a file that iCloud has really taken off a device, as that needs an account, and a physical device.

## 27. A vault in Graphite's own folder: no file is asked about its versions

Issue: [#619](https://github.com/Graphite-Note/Graphite/issues/619)

Graphite marks files that were changed in two places and of which iCloud, or another provider, kept both versions. To know them it asks the system about each file the list shows, in the background. No provider syncs Graphite's own folder on the device ("On My iPhone › Graphite"), so there the answer is always no, but on iOS 26.5 it takes 20 to 33 ms a file, about 1 of them the processor's, and on iOS 27.2 about 3. As in section 26, a vault in the temporary folder shows nothing of it.

- [x] Do not ask about versions of files in a folder that no provider syncs.
  Done 2026-12-29: `FileProviderConflictVersions` leaves out the files in the app's own folder on iPhone and iPad (`applicationFolder`). Vaults in iCloud Drive and in other apps' folders are asked about as before, and on the Mac every file is, since a Mac's Desktop and Documents can be in iCloud. Tests: `FileVersionConflictTests.testAFileInAFolderNoProviderSyncsIsNotAskedAbout` (a file with a real second version is not asked about in such a folder, also when the folder is reached through a link, and is beside one with a similar name) and `ConflictVersionsTests.testOnlyVaultsInGraphitesOwnFolderAreLeftOutOfTheQuestion` on the iPhone and the iPad.

A list of 1,000 notes in Graphite's own folder, from its being shown until every file has its answer, asked as before and now in turns in one build, four of each on each device (2026-12-29, release build, the simulators, two at a time, load 81 with iOS 26.5 and 245 with 27.2 at the end):

| 1,000 files checked | Before | Now | Processor before | Processor now |
| --- | --- | --- | --- | --- |
| iPhone, iOS 26.5 | 19.6 to 33.0 s | 0.07 to 0.09 s | 0.8 to 2.3 s | 0.07 to 0.09 s |
| iPad, iOS 26.5 | 19.8 to 31.9 s | 0.08 to 0.09 s | 0.8 to 2.1 s | 0.08 to 0.09 s |
| iPhone, iOS 27.2 | 3.3 s | 0.11 to 0.13 s | 0.9 to 1.9 s | 0.11 to 0.20 s |
| iPad, iOS 27.2 | 3.2 to 3.4 s | 0.12 s | 0.9 to 2.0 s | 0.11 to 0.12 s |

The work is in the background, so nobody saw a stutter from it: what is gained is the processor's time, and the system's work for the answers, after a vault opens. The processor's times are those of Graphite alone.

D-18 holds: asking still never starts a download, and only files that can have no versions from another device are left out. Checked 2026-12-29: 140 package tests on the Mac of versions, listings, handed-over files and files in the cloud, without a failure; the five hosted tests of the versions on the iPhone and the iPad with iOS 27.2 and with 26.5, without a failure; the iOS build, its hosted tests' build and the Mac app's build; every check script. Not checked: a real conflict in iCloud Drive on a device, as that needs an account.

## 28. The library's tiles of a vault in Graphite's own folder: iCloud is not asked about each file

Issue: [#621](https://github.com/Graphite-Note/Graphite/issues/621)

Before the library draws a file's tile it asks the system whether iCloud has still to download the file, so that a tile never starts a download. In Graphite's own folder on the device ("On My iPhone › Graphite") every file is here, yet on iOS 26.5 the answer takes 10 ms or more, and four tiles asking at once wait for each other. A page of the library stood there with empty tiles for more than a second. The cards of the tab overview are drawn by the same loader.

- [x] Do not ask iCloud about the files of a folder that no provider syncs before their tiles are drawn.
  Done 2026-12-29: `LibraryPreviewLoader.isOnThisDevice` takes a file in the app's own folder on iPhone and iPad (`FileProviderConflictVersions.applicationFolder`, section 27) to be here, and a link in it only if what it leads to is in that folder too. Files in iCloud Drive and in other apps' folders are asked about as before, and on the Mac every file is. Tests: `LibraryPreviewLoaderTests.testOnlyAFileThatAProviderCanSyncIsAskedAbout` and, on the iPhone and the iPad, `LibraryPreviewLoaderHostedTests.testAVaultInGraphitesOwnFolderIsNotAskedAbout`.

A page of 32 tiles from Graphite's own folder until the last one is made, four at a time as the library makes them, asked as before and now in turns in one build, five of each (2026-12-29, release build, the simulators, two at a time; medians, load 269 with iOS 26.5 and 554 with 27.2 at the end):

| 32 tiles, iOS 26.5 | iPhone before | iPhone now | iPad before | iPad now |
| --- | --- | --- | --- | --- |
| Notes | 1,524 ms | 55 ms | 1,551 ms | 61 ms |
| Pictures | 1,116 ms | 147 ms | 1,818 ms | 83 ms |
| PDFs | 1,264 ms | 72 ms | 372 ms | 72 ms |

The first tile came after 34 to 96 ms before and 6 to 17 now. The rounds before differed much, from 0.33 to 2.75 s for a page, those now from 0.03 to 0.15 s. On iOS 27.2 a page took 64 to 156 ms before and 58 to 156 now. In the temporary folder, where the hosted tests keep their vaults, both ways took the same.

Checked 2026-12-29 and 2026-12-30: 43 hosted tests of the library, its grid and its layouts passed on each of four simulators (iPhone and iPad, iOS 26.5 and 27.2), 49 package tests of the library, covers, tab overview and opened files passed, and the iOS and Mac apps build. Not checked: a vault in iCloud Drive on a device, where the question is asked as before.

## 29. Plugins that read the whole vault: iCloud is not asked about every note

Issue: [#623](https://github.com/Graphite-Note/Graphite/issues/623)

A community plugin that needs the whole vault has its notes read in the background, two at a time, and hears `resolved` at the end; until then its lists, counts and queries miss notes. So that this never downloads a vault, the system was asked before each read whether iCloud has still to download the note. As in section 26, that question takes most of the time in Graphite's own folder on iOS 26.5: 16 to 31 ms, where reading the note takes 3 to 9.

- [x] Ask iCloud only about the notes that the file system does not show to be on the device, when the community plugins' runtime reads a vault in the background.
  Done 2026-12-30: `CommunityPluginVaultBridge` looks at the disk first, as the index does since section 26. Both use one function, `FileContentsOnDisk.areHere` in Core. A marked note, one without blocks, a link, and one the file system cannot tell about are asked about as before. Tests: `FileContentsOnDiskTests` (2: which files are here for certain; a background read asks only about the note without blocks, and a read a plugin asks for asks nothing).

A changed behaviour: a note that is on the device and of which iCloud has a newer version was left out of the background reading; now it is read as it is here, and again when the newer version arrives, like any changed note.

From the start of the plugins until `resolved`, with a made-up vault of 1,000 notes in Graphite's own folder and one plugin that listens for it, asked as before and now in turns in one build, three of each on each device (2026-12-30, release build, the simulators, two at a time, load 60 to 64 with iOS 26.5 and 144 with 27.2 at the end):

| 1,000 notes read for a plugin | Before | Now | The question, a note | Now |
| --- | --- | --- | --- | --- |
| iPhone, iOS 26.5 | 19.8, 21.4 and 28.2 s | 16.2, 16.3 and 17.9 s | 16 to 31 ms | 0.02 ms |
| iPad, iOS 26.5 | 20.1, 20.7 and 22.4 s | 16.2, 16.2 and 16.8 s | 17 to 21 ms | 0.02 to 0.03 ms |
| iPhone, iOS 27.2 | 17.7, 19.3 and 20.4 s | 17.5, 18.3 and 19.1 s | 2.7 to 3.7 ms | 0.02 to 0.03 ms |
| iPad, iOS 27.2 | 17.9, 19.4 and 21.4 s | 17.4, 18.5 and 18.6 s | 2.8 to 4.0 ms | 0.02 to 0.03 ms |

The slowest of the times before is the first round on its device each time with iOS 26.5. Most of what is left is meant: the pass starts 4 seconds late and paused 10 ms between two notes, so that it stays out of the way (section 35 pauses less often). On iOS 27.2 the total did not change by more than the rounds differ, so the gain there is less work for the system, not an earlier `resolved`. The size and dates of a note, asked for in the same read, take 0.1 ms on both. On the Mac the question took 0.2 to 0.3 ms in the temporary folder and the look at the disk 0.02; the total was not measured there, as the test's page is in no window and WebKit slows the timers of such a page to about one a second.

Checked 2026-12-30, together with HUNT-1198 ([Bug-hunt-todo.md](Bug-hunt-todo.md) section 75): 20 hosted plugin tests passed on each of four simulators (iPhone and iPad, iOS 26.5 and 27.2), 360 package tests on the Mac without a failure, the runtime's 244 Node tests, every check script, and the iOS and Mac builds. Not run: 15 hosted tests that need real plugins. Not checked: a note iCloud has really taken off a device or has a newer version of, as that needs an account, and a physical device.

## 30. While a vault downloads from iCloud, Graphite asks less and holds nothing up

Issue: [#637](https://github.com/Graphite-Note/Graphite/issues/637)

After a scan, and after each batch of changes, the window asks iCloud for the notes the index could not read (at most 5,000) and then looks eight times in six minutes at which of them arrived. Two things were in the way of the person at work meanwhile:

- Asking for all of them ran on the main thread, and began anew after every batch of changes. While a vault downloads such a batch comes every two seconds, so the same 5,000 notes were asked for again and again.
- Each look asked the file provider about every note still away, one after another, on the index's own turn. A save, a search of the index or a scan's batch waited until the look was through.

By section 26 the provider takes about 1 ms (iOS 27.2) to 12 ms (26.5) for one question on a simulator, so with 5,000 notes away a look would hold the index for 5 to 60 seconds. That is an estimate: no vault that iCloud has taken off a device was measured, as that needs an account.

- [x] Ask iCloud for the notes and bases away from the main thread, and after a change of the vault only for what was not asked for since the last scan.
  Done 2026-12-30: `WorkspaceModel.startReadingNotesInTheCloud(asksAgain:)` and `filesAskedOfTheCloud`. Each scan still asks for all of them once more, as iCloud can drop a request, and a file that arrived and was later taken off the device is asked for again. A newer pass, or a vault being closed, stops the asking between two files. Tests: `WorkspaceCloudNotesTests` (a change asks only for the new note; a scan asks for all again).
- [x] Look at which notes arrived beside the index, and ask the file provider only about a note that the file system does not mark as away.
  Done 2026-12-30: `VaultIndex.readNotesNowOnThisDevice` looks at the mark (`SF_DATALESS`) first, which one `lstat` of about 0.02 ms says, and takes the index's turn only to read what arrived. A note without the mark, such as an empty one, is still asked about, and one deleted meanwhile still leaves the index (IX-03). Tests: `VaultCloudNotesTests` (5,000 marked notes: no question and nothing read; one without the mark is asked about at each look and read once it is here; a deleted note leaves the index; a save goes into the index while a look is still going through its notes).

Counted with a stand-in for iCloud, 5,000 notes away:

| Questions to the file provider | Before | Now |
| --- | --- | --- |
| One look, none arrived | 5,000 | 0 |
| The eight looks of a pass | 40,000 | 0 |
| Requests to download after a change that brings one more note, 4,999 asked for already | 5,000 | 1 |

- [x] Read notes that arrived together in parts, so that a save gets its turn between two of them.
  Done 2026-12-30: 100 notes at a time (`VaultIndex.maximumArrivedNotesReadAtOnce`). A look still reports one change, and one that a newer look or a closed vault ends early reports what it read, as those notes are no longer in the cloud for the next one. Tests: `VaultCloudNotesTests` (a save between two parts; a look ended after the first part).

The longest a save waited for its turn while 5,000 notes of 2.4 KB that had arrived together were read, on four simulators (iPhone and iPad, iOS 26.5 and 27.2, two rounds each, in two runs, load 92 to 367 as one and 56 to 267 in parts): 14.0 to 17.9 s as one, 0.34 to 0.45 s in parts of 100. Reading all of them took 14.2 to 18.0 s as one and 14.1 to 17.9 s in parts.

## 31. The Backlinks panel beside a note being read

Issue: [#638](https://github.com/Graphite-Note/Graphite/issues/638)

The panel lists up to 200 notes that link to the note shown, and up to 200 that name it, and reads up to 1,000 for those. It reads them again when any other note changes. The text of each was searched for links and names on the main thread, a few milliseconds a note, one after another, while the person scrolls or writes in the note beside it.

- [x] Search the notes' text away from the main thread, and stop when another note is shown.
  Done 2026-12-30: `WorkspaceModel.linkedMentions` and `unlinkedMentions`. Same lists in the same order. Tests: `WorkspaceMentionsLimitTests`, `SearchPanelsRecomputeTests`.

200 notes of 6 KB in each list, milliseconds of the main thread, four rounds each in turns with the old way:

| Device | Notes that link here, before | Now | Notes that name it, before | Now |
| --- | --- | --- | --- | --- |
| iPhone, iOS 27.2, load 346 | 538 to 550 | 149 to 153 | 454 to 463 | 136 to 138 |
| iPad, iOS 27.2, load 367 | 536 to 546 | 150 to 152 | 453 to 461 | 139 to 142 |
| iPhone, iOS 26.5, load 92 | 334 to 561 | 134 to 160 | 259 to 466 | 120 to 139 |
| iPad, iOS 26.5, load 92 | 326 to 567 | 90 to 176 | 352 to 484 | 86 to 138 |

The lists are there no sooner, after 0.6 to 1.8 s in both. A page moved beside them had no late frame in either, as the work was in pieces of a few milliseconds: what is gained is room for the typing and scrolling beside it, which these figures do not show by themselves.

## 32. Move to…: the folders appear sooner

Issue: [#639](https://github.com/Graphite-Note/Graphite/issues/639)

Move to… and the choice of a folder in Settings show a wheel until every folder of the vault is found. The walk asked the system about every file on the way, though a vault has a hundred files or more for each folder.

- [x] Find the folders from each folder's own list, which says what kind each item is, and ask only about the folders.
  Done 2026-12-30: `VaultFolderListing.folders`. As before, hidden folders, links to folders and the inside of packages are left out. Tests: `VaultFolderListingTests` (3).

A vault of 340 folders with 32,000 files, four rounds each in turns: 160 to 185 ms before and 41 to 58 ms now, on the four simulators (load 92 to 367).

## 33. Deleting pages and changing their paper: the PDF is written once

Issue: [#640](https://github.com/Graphite-Note/Graphite/issues/640)

Before pages are deleted, or their paper is changed, Graphite copies them as saving would write them, so that Undo can put them back. For each run of pages, and with new paper for each page, the whole PDF was written to memory again.

- [x] Write the PDF once and take every run of pages from that.
  Done 2026-12-30: `PDFPageManager.export(pageRuns:from:)`, used by `PDFFileService.export(baselineURL:edits:pageRuns:)` and `PDFRemovedPageDestinations.copyForUndo`. Tests: `PDFPageRunExportTests` (3: the document is written once for any number of runs; each run is what it was on its own; a page that is not there is refused).

Copying the pages, on the Mac, two or three rounds each in turns (load 15):

| Document | Runs of pages | Before | Now |
| --- | --- | --- | --- |
| Written notebook, 60 pages, 59 MB | 1 | 3.0 to 3.1 s | 3.0 to 3.1 s |
| | 3 | 8.9 to 9.2 s | 3.9 to 4.0 s |
| | 30 | 143 and 156 s | 16.4 and 16.5 s |
| | 60, each page on its own | 211 and 320 s | 31 and 52 s |
| Lecture, 60 pages, 12 MB, not written on | 1 | 24 to 34 ms | 23 to 33 ms |
| | 3 | 68 to 69 ms | 43 to 49 ms |
| | 30 | 655 and 962 ms | 353 and 431 ms |
| | 60 | 1.4 and 1.6 s | 0.6 and 0.7 s |

## 34. Opening a PDF

Issue: [#641](https://github.com/Graphite-Note/Graphite/issues/641)

What `PDFSession.open` did in the background before the first page could be drawn, step by step, on four simulators: a scan of 150 pages (73 MB) took 344 to 515 ms, of which 317 to 443 ms went to finding out whether the file has form fields, and a notebook with 15,000 strokes took 270 to 368 ms, of which 168 to 230 ms went to finding the strokes that are drawn as one picture and 65 to 87 ms to the form fields. The checksum took up to 49 ms, everything else up to 15.

- [x] Look through a file's bytes once for all kinds of annotations that opening asks about.
  Done 2026-12-30: `PDFAnnotationPages.mayHold` goes from slash to slash and compares the names there. Before, each of six kinds and the mark of packed objects had a reading of the whole file of its own, and a file without them, as most are, was read seven times to its end. Tests: `PDFFormFieldPagesTests` (each name anywhere in the bytes, and only when it is whole).
- [x] Read the numbers of a PDF's objects from its bytes, without making each a text.
  Done 2026-12-30: `PDFSyntaxScanner`. A stroke is mostly numbers, and each was made a text and checked letter by letter; whole numbers were each kept in memory of their own. It is also what reads the objects whenever Graphite writes a PDF. Tests: `PDFSyntaxScannerTests` (6: numbers, references, names, arrays and dictionaries, also damaged ones, and where the reading stands after each). Old and new reading gave the same values and places for all 20,088 objects of a file PDFKit wrote and for 5.1 million random values made of whole and damaged pieces.

The reading alone, 5,000 strokes on the Mac, in turns: 186 to 209 ms before, 44 to 54 ms now.

The whole of `PDFSession.open`, milliseconds, four rounds for each figure. The figures before and now are from two runs, with a load of 92 and then 56 for iOS 26.5, and of 346 to 367 and then 267 for iOS 27.2:

| Device | Scan, 73 MB, before | Now | Notebook, 15,000 strokes, before | Now | Text, before | Now |
| --- | --- | --- | --- | --- | --- | --- |
| iPhone, iOS 26.5 | 344 to 502 | 148 to 164 | 276 to 294 | 195 to 214 | 34 to 37 | 29 to 30 |
| iPad, iOS 26.5 | 390 to 511 | 151 to 165 | 270 to 277 | 214 to 250 | 36 to 39 | 29 to 32 |
| iPhone, iOS 27.2 | 469 to 506 | 191 to 195 | 323 to 368 | 244 to 259 | 51 to 55 | 32 to 38 |
| iPad, iOS 27.2 | 476 to 515 | 197 to 211 | 316 to 351 | 206 to 217 | 52 to 54 | 33 to 40 |

Within the second run, with the same load for both: six names looked for one after another in the scan took 328 to 485 ms, and all of them at once 12 to 16. Finding the strokes drawn as one picture, with numbers read as before and as now in turns, three rounds each, took 108 to 133 and 86 to 102 ms on iOS 26.5, and 174 to 225 and 115 to 159 on 27.2.

Writing the notebook gained nothing sure from the new reading: 2.6 to 3.3 s before and 3.2 to 3.3 now on iOS 26.5, 4.0 to 4.2 and 3.7 to 4.0 on 27.2.

Checked 2026-12-30, together with sections 30 to 33: 1,630 package tests on the Mac without a failure, 28 hosted tests on each of four simulators (iPhone and iPad, iOS 26.5 and 27.2), every check script, and the iOS and Mac builds. Not run: 15 hosted tests that need real plugins. Not checked: a vault iCloud has really taken off a device, as that needs an account, and a physical device.

## 35. Plugins that read the whole vault: a pause after every eight notes

Issue: [#642](https://github.com/Graphite-Note/Graphite/issues/642)

After section 29 the background reading of 1,000 notes still took 16 to 18 s, and most of that was its own pauses: 10 ms before every note, so that it stays out of the way of the person at work.

- [x] Read eight notes between two pauses.
  Done 2026-12-30: `continueThePass` in `community-plugin-runtime-metadata.js`. Still two notes at once, behind any note that something waits for, and stopped for 4 seconds after the person opens a note or types: that is now looked at before each note and not only at a pause. Tests: `lazy-note-reads.test.js` (5 pauses for 40 notes and two at once; a person at work stops the pass between two notes).

The pass alone, from its first to its last note, over a made-up vault of 1,000 notes, while a long note was scrolled beside it. Three rounds each in turns (2026-12-30, release build, simulators):

| Device | A pause before every note, before | After every 8, now | After every 32, not kept |
| --- | --- | --- | --- |
| iPhone, iOS 26.5, load 92 | 16.3 to 16.4 s | 8.8 to 13.5 s | 6.5 to 9.6 s |
| iPad, iOS 26.5, load 92 | 16.4 s | 7.6 to 9.8 s | 6.4 to 9.6 s |
| iPhone, iOS 27.2, load 346 | 16.3 to 17.7 s | 8.6 to 8.9 s | 7.6 to 8.1 s |
| iPad, iOS 27.2, load 367 | 16.2 to 16.9 s | 8.4 to 9.0 s | 6.9 to 8.3 s |

No frame of the scrolling came late with a pause after every note or after every 8. With 32 one round on the iPhone had two late frames and one on the iPad had one, of up to 47 ms, on iOS 27.2, so 8 was kept.

Checked 2026-12-30: the runtime's Node tests (246 passed, 47 that need real plugins not run), and, in one tree with sections 30 to 34, the tests and builds listed in section 34. Not checked: a physical device.

## 36. Handwriting in a PDF: moving or recoloring many strokes with the lasso

Issue: [#650](https://github.com/Graphite-Note/Graphite/issues/650)

In a PDF each stroke is an annotation of its own, and a stroke that is moved, resized or recolored gets a new one. PDFKit dates every annotation it makes. On iOS 27 it builds a date formatter each time to turn that date into the file's text: 27 % of the main thread's time of a lasso change, in a sample taken on the iPhone simulator.

- [x] Ink hands PDFKit the text of its date, as PDFKit would write it.
  Done 2026-12-31: `PDFOutlinedInkAnnotation.modificationDate` and `PDFDateText`. The text is in the device's time zone with its offset, like PDFKit's own in a document read from a file; the two were equal in ten time zones, with offsets of half and three quarters of an hour, summer time and dates before 1970. Tests: `PDFInkAnnotationFileFormatTests` (ink and a square dated by PDFKit have the same date in the written file; ink holds the text and keeps its date in a copy; a text is read with its offset).

A page written on, its strokes dated as before and as now in turns, 7 rounds each (2026-12-31, release build, simulators): the main thread's time until the change is on the page, medians, the range in brackets. Timed with the text of the last second kept; that was left out afterwards, which adds about 6 µs a stroke (on the Mac), 2 to 3 ms for 400:

| iOS 27.2, load 647 | Before | Now |
| --- | --- | --- |
| iPhone, 100 strokes dropped | 76 ms (69 to 90) | 56 ms (54 to 64) |
| iPhone, 400 strokes dropped | 240 ms (232 to 254) | 179 ms (162 to 204) |
| iPhone, 1,200 strokes dropped | 766 ms (680 to 933) | 597 ms (539 to 689) |
| iPhone, 400 strokes recolored | 230 ms (226 to 261) | 170 ms (158 to 194) |
| iPad, 100 strokes dropped | 81 ms (75 to 86) | 62 ms (60 to 69) |
| iPad, 400 strokes dropped | 258 ms (244 to 285) | 210 ms (203 to 216) |
| iPad, 1,200 strokes dropped | 877 ms (721 to 943) | 689 ms (638 to 748) |
| iPad, 400 strokes recolored | 226 ms (220 to 257) | 168 ms (168 to 173) |

A save makes the same annotations again, away from the main thread, before it writes the file. For 30 pages of 250 strokes each that part fell from 3.6 to 4.0 s to 2.5 to 2.8 s on both, 4 rounds each; the writing after it takes as long as before (3.6 to 4.0 s).

On iOS 26.5 (load 314) nothing changed: 400 strokes dropped took 102 ms before and after on the iPhone, 127 and 134 on the iPad. One stroke written takes 3 to 4 ms as before everywhere.

What is left of a large lasso change on iOS 27 is mostly PDFKit's: it looks up the person's name for every annotation it makes, and writes a line to the system's log for every one added to a page.

M-11 holds: the ink is standard `/Ink`, and its `/M` is what PDFKit writes. Checked 2026-12-31 on top of main ae738590: 112 package tests of ink and annotations on the Mac, and 38 hosted tests of the lasso, the stacking order, writing over ink and undo across tabs on four simulators (iPhone and iPad, iOS 26.5 and 27.2), all without a failure, and every check script. Not checked: a physical device.

## 37. A drawing with much ink: a pause in the writing no longer holds the screen

Issue: [#651](https://github.com/Graphite-Note/Graphite/issues/651)

Five seconds after the last stroke in a drawing its draft is kept, for a crash. For that the ink is archived on the main thread, with a list of the strokes written with the monoline pen, which PencilKit's archive forgets. That list was made by reading `PKDrawing.strokes` once for every stroke, and PencilKit makes the whole list again each time it is read, so twice the strokes took four times as long. The same happened again at Done, and for ink copied with the lasso.

- [x] The strokes are read once.
  Done 2026-12-31: `PencilDrawingArchive.monolineStrokeIndexes(of:)`, and the same in `PDFSignatureInk` for the strokes of a signature on a page, which was not timed. Tests: `PencilDrawingArchiveTests` and the signature tests hold the results as they were.

Making the list for a drawing, before and now within the same runs, medians (2026-12-31, release build, simulators):

| Strokes | iOS 26.5, load 95, before | Now | iOS 27.2, load 716 to 732, before | Now |
| --- | --- | --- | --- | --- |
| 500 | 15 and 17 ms | 0.1 ms | 21 and 22 ms | 0.1 ms |
| 1,000 | 58 and 61 ms | 0.1 ms | 86 and 86 ms | 0.1 ms |
| 2,000 | 251 and 291 ms | 0.2 ms | 370 and 370 ms | 0.3 ms |
| 4,000 | 1,024 and 1,084 ms | 0.4 to 0.5 ms | 1,429 and 1,447 ms | 0.7 ms |

PencilKit's archive itself takes 8 to 13 ms for 4,000 strokes, up to 77 the first time, and stays on the main thread.

Checked 2026-12-31: 38 package tests on the Mac (archives of drawings, signatures, templates), and hosted tests on four simulators (iPhone and iPad, iOS 26.5 and 27.2): the lasso, monoline ink and stickers, 43 on each without a failure. `PDFsSideBySideHostedTests` passed on both iPads and its 7 tests failed on both iPhones: the class is for the iPad only, and failed on an iPhone in the release check of 765bbf0d too, before this change. Every check script passed. Not checked: a physical device.

## 38. The lasso: copied ink and screenshots no longer wait for their picture

Issue: [#652](https://github.com/Graphite-Note/Graphite/issues/652)

Copy and Cut put the ink on the pasteboard, and a picture of it for apps that take no ink. The picture was drawn and packed as a PNG first, on the main thread, and Take Screenshot packed its picture before the share sheet came.

- [x] The ink is copied at once, and its picture follows from the background.
  Done 2026-12-31: `LassoPasteboard.copy(_:thenPicture:)` and `LassoAreaCapture.inkImage`. The picture joins the ink unless something else was copied meanwhile. A selection with pictures or page shapes in it is copied as before, as there the picture is what is pasted. Tests: `InkSelectionTests.testCopiedInkCanBePastedAtOnceAndItsPictureFollows`.
- [x] A screenshot is packed while the share sheet comes up.
  Done 2026-12-31: `LassoPasteboard.copyScreenshot`. Paste after Take Screenshot pastes it, as before (#410): `InkSelectionTests.testTakeScreenshotCopiesThePictureSoPasteRightAfterPastesIt`.
- [x] The app goes on until the picture is on the pasteboard, when another app is gone to at once.
  Done 2026-12-31: `LassoPasteboard.copyPicture` holds a `BackgroundTaskAssertion`. Looked at with 1,200 strokes copied and the app left at once, on the four simulators: the app was in the background after 0.8 to 1.6 s and the picture was there by then, with the assertion and without it. The test's app has no limit on its time in the background, so this shows neither that iOS would have stopped it nor that a picture made later still arrives.

The main thread's time, before and now, 7 rounds each, medians on the iPhone and the iPad (2026-12-31, release build, simulators; before includes the list of section 37):

| What | iOS 26.5, load 95, before | Now | iOS 27.2, load 716 to 732, before | Now |
| --- | --- | --- | --- | --- |
| Copying 50 strokes | 57 and 56 ms | 5 and 6 ms | 70 and 69 ms | 14 and 12 ms |
| Copying 400 strokes | 138 and 135 ms | 11 and 10 ms | 169 and 170 ms | 20 and 20 ms |
| Copying 1,200 strokes | 287 and 275 ms | 24 and 25 ms | 406 and 388 ms | 41 and 39 ms |
| Copying a screenshot, by its area's ink | 19 to 33 ms | under 0.1 ms | 24 to 48 ms | under 0.1 ms |

The first screenshot of a run still took 3 to 10 ms. Drawing the screenshot itself stays on the main thread, as it draws the page under the ink, and was not timed.

The checks are those of section 37.

## 39. The quick switcher on the iPhone: one template is enough

Issue: [#653](https://github.com/Graphite-Note/Graphite/issues/653)

Each time the quick switcher opens on an iPhone it listed the whole Templates folder on the main thread, only to learn whether to offer New from Template.

- [x] It stops at the first template.
  Done 2026-12-31: `WorkspaceModel.hasTemplateFile`. Tests: `SettingsChangedElsewhereTests` and `WorkspaceTemplatesVaultSwitchTests` (a folder with a template, and one whose settings cannot be read).

Main thread, 9 rounds each, medians on the four simulators (2026-12-31, load 95 and 716 to 732): with 100 templates 9 to 13 ms before and 0.3 to 0.4 now, with 500 43 to 66 ms before and 0.3 to 0.5 now, with 5 less than 1 ms both.

The checks are those of section 37.

## 40. A note to PDF: a block is drawn until it settles once, not twice

Issue: [#654](https://github.com/Graphite-Note/Graphite/issues/654)

SwiftUI and Textual lay a block out over several drawings, so the export draws each block at least three times until it holds its size. It did that to measure the block, and again where the block was drawn on its page. All of it runs on the main thread, a block at a time.

- [x] A block's settled drawing is kept from measuring to its page.
  Done 2026-12-31: `NotePDFRenderer.settledRenderer`. At most 300 are kept, and each is let go of once its last page is drawn; blocks past that settle again, as before. Test: `NotePDFRendererTests.testABlocksDrawingIsKeptFromMeasuringToItsPageAndThePagesAreTheSame` (every page the same pixels with none, 5 and 300 kept, and none held at the end).

Notes of text, formulas, a table, code, a callout, a list and a picture, medians of 5 rounds (3 for 101 pages) on the iPhone and the iPad, before and now in turn (2026-12-31, release build, simulators):

| Pages | iOS 26.5, load 199 to 207, before | Now | iOS 27.2, load 290, before | Now |
| --- | --- | --- | --- | --- |
| 5 | 378 and 411 ms | 240 and 248 ms | 418 and 413 ms | 241 and 234 ms |
| 21 | 1,889 and 1,768 ms | 1,076 and 1,081 ms | 1,749 and 1,728 ms | 1,084 and 1,080 ms |
| 101 | 9.3 and 9.9 s | 8.6 and 9.0 s | 8.8 and 8.7 s | 7.7 and 7.7 s |
| The preview, of the 21 pages | 340 and 281 ms | 215 and 213 ms | 282 and 279 ms | 200 and 197 ms |

The text was the same in all, and so were the pictures of the first 30 pages. In a trial before, without the limit, the kept drawings of 21 pages took 29 to 35 MB; the memory at the limit was not measured apart, and is about 50 MB by that.

Checked 2026-12-31: 56 package tests on the Mac (the export, its renderer, its formulas and embeds, links to sections on a PDF) and 37 hosted tests on each of the four simulators (the export and the lasso), no failure. Every check script passed. Not checked: a physical device.

## 41. Deleting a folder of notes waited for a copy of each

Issue: [#657](https://github.com/Graphite-Note/Graphite/issues/657)

File recovery copies the notes of a folder before it is deleted, as the deletion may be permanent. Each copy asked the system to coordinate its two files with other programs and then to empty the drive's cache, one note after another, and nothing was seen to happen until the last one was there. The copies are in Graphite's own folder, where no other program writes.

- [x] The notes of a folder are read and copied in groups of 32, a group read under one file coordination, and the drive's cache is emptied once, before the first note goes.
  Done 2026-12-31: `FileRecoveryStore.takeSnapshots(of:at:)` and `flushToPermanentStorage()`, `WorkspaceModel.snapshotBeforeDeleting`. Each copy still reaches the drive before it gets its name, so none is half a note. A note whose copy fails is left out, and the others are still copied. Tests: `FileRecoveryTests` (20 notes copied together, the same text and a blank one left out, nothing left of the writing; copies of one moment and a full history), `FilesAndSavedDataTests.testACopyThatFailsLeavesTheOthersOfTheFolder` and `testNotesOnlyInICloudAreDownloadedForTheirCopiesAfterTheOthers`.
- [x] The last text of a note saved as its folder is deleted is its newest copy.
  Done 2026-12-31: deleting saves an open note first, and the copy of the text it had before was made in the background, sometimes after the last text's and dated later, so File recovery offered the older text first. It is now dated when it is replaced, the deletion waits for copies under way, and each group of copies is dated once its texts are read, as an open note can also be saved while others are copied (`WorkspaceModel.watchForRecovery`, `snapshotBeforeDeleting`). Found while writing `DeletedFolderCopiesHostedTests`. Tests: `FilesAndSavedDataTests.testTheLastTextOfANoteSavedAsItIsDeletedIsItsNewestCopy` and `testTheLastTextOfANoteSavedWhileOthersAreCopiedIsItsNewestCopy`, `FileRecoveryTests.testACopyOfAnEarlierTextMadeLaterIsListedBelowTheLastText`.
- [x] A copy that a crash left half written is removed a day later.
  Done 2026-12-31: `FileRecoveryStore.pruneSnapshots`, as a vault opens. Test: `FileRecoveryTests.testWhatACrashLeftOfACopyIsRemovedADayLater`.
- [x] The file that says which note a folder of copies is of reaches the drive before the copy, and is written only when it is missing or says something else.
  Done 2026-12-31: `FileRecoveryStore.nameNoteDirectory`, for a note copied alone too. A copy without that name is not listed. Test: `FileRecoveryTests.testANameThatIsMissingOrDamagedIsWrittenWithTheNextCopy`.

Until the folder is gone, its notes not copied before, three rounds each way in turn on one build, medians (2026-12-31, release build, simulators, load 62 to 267):

| Notes in the folder | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 50 | 647 ms | 153 ms | 819 ms | 237 ms | 647 ms | 167 ms | 888 ms | 296 ms |
| 500 | 6.3 s | 1.3 s | 6.1 s | 1.5 s | 6.4 s | 1.5 s | 6.6 s | 1.7 s |

Writing the 500 copies takes 0.9 to 2.3 s of that, which was 4.8 to 6.4 s. The time was asked of the drive and of file coordination, not of the main thread: no frame was longer than 22 ms either way.

On the devices: `DeletedFolderCopiesHostedTests` deletes a folder of 40 notes for good, one of them open with text not saved and one copied before, reads every copy back and restores one. That the drive's cache is emptied once is not observed by a test.

## 42. A photo opened from a note was read twice

Issue: [#658](https://github.com/Graphite-Note/Graphite/issues/658)

The viewer opens on the photo tapped and looks for the note's other pictures. When it had found them it made its pages again, and the photo was read a second time from the beginning.

- [x] A page made anew waits for the reading under way.
  Done 2026-12-31: `PictureGalleryImages.load`. Test: `PictureViewerPullHostedTests.testAPageMadeAnewWaitsForTheDecodingUnderWay`.

Until the photo was there, with the other pictures found 0 and 30 ms after the tap, medians of 5 (2026-12-31, release build, simulators; before at load 416 on the iPhone with iOS 27.2 and 244 on the iPad with iOS 26.5, now at 128 and 38, so each is compared with one reading in the same run):

| Photo | Read once, before | Found after 0 and 30 ms, before | Read once, now | Found after 0 and 30 ms, now |
| --- | --- | --- | --- | --- |
| 12 megapixels, iPhone | 74 ms | 94 and 115 ms | 77 ms | 78 and 74 ms |
| 12 megapixels, iPad | 76 ms | 92 and 117 ms | 51 ms | 48 and 50 ms |
| 48 megapixels, iPhone | 383 ms | 445 and 458 ms | 400 ms | 405 and 398 ms |
| 48 megapixels, iPad | 417 ms | 437 and 463 ms | 307 ms | 308 and 294 ms |

## 43. Renaming a note held the app while the PDFs linking to it were read

Issue: [#659](https://github.com/Graphite-Note/Graphite/issues/659)

A page of a PDF can show a section of a note and link to it. When the note is renamed or moved, each PDF with such a link gets the new address, and one that is not open was opened and searched for the links on the main thread, every annotation of every page.

- [x] A closed PDF is searched away from the main thread.
  Done 2026-12-31: `WorkspaceModel.sectionLinkEdits(inPDFAt:holding:rewriting:)`. What is written is as before: `SectionLinksOnPDFTests` (a closed and an open PDF, one moved with its note, a tab opened meanwhile).

The search held the main thread for 92 ms with 30 pages of 60 strokes and 948 ms with 300 pages on the iPhone (iOS 27.2, load 416), 108 and 1,073 ms on the iPad (iOS 26.5, load 244), and 5 to 7 ms with 300 pages without ink (medians of 3, 2026-12-31). It takes as long now, beside the main thread. A PDF that is open is still searched on the main thread, as its document belongs to the page on screen.

## 44. A letter in the map's filter made every marker again

Issue: [#660](https://github.com/Graphite-Note/Graphite/issues/660)

- [x] The markers of notes shown before and after stay; only the others are taken off or added.
  Done 2026-12-31: `NotesMapView.Coordinator.exchangeMarkers`. The same for a note added while the map is open. Tests: `UiMapPinsTests.testAFilterTakesOffAndAddsOnlyTheMarkersOfTheNotesItChanges` (the marker itself stays, its icon changes with the note's, a note that moved meanwhile stands at its new place) and `testTheSameNotesWithAPlaceMovedMoveTheirMarkerAndKeepTheCamera`.

The longest frame, two rounds each way on one build (2026-12-31, release build, simulators, load 15 to 128):

| Notes on the map | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 5,000 to 1,667 | 154 and 153 ms | 129 and 125 ms | 242 and 244 ms | 174 and 160 ms | 279 and 244 ms | 137 and 114 ms | 685 and 636 ms | 257 and 329 ms |
| 1,667 to 5,000 | 197 and 180 ms | 135 and 120 ms | 256 and 244 ms | 157 and 136 ms | 1.9 and 1.8 s | 2.2 and 2.0 s | 4.2 and 3.7 s | 4.4 and 4.5 s |
| 1,000 to 334 | 61 and 49 ms | 37 and 38 ms | 90 and 82 ms | 56 and 53 ms | 69 and 45 ms | 36 and 36 ms | 106 and 77 ms | 71 and 38 ms |
| 334 to 1,000 | 88 and 65 ms | 47 and 70 ms | 103 and 89 ms | 74 and 75 ms | 128 and 144 ms | 130 and 119 ms | 220 and 205 ms | 157 and 181 ms |

On iOS 26.5, thousands of markers that come back at once still stop the map for seconds, all of it in the system's own grouping of them; iOS 27.2 takes a fifteenth of that or less.

Checked for sections 41 to 44 (2026-12-31): 21 package tests of the core and 81 of the interface that concern them, 18 hosted tests (the viewer's, the map's) and `DeletedFolderCopiesHostedTests` on each of four simulators, iPhone and iPad with iOS 27.2 and 26.5. Not checked: a physical iPhone or iPad, and notes that are really in iCloud, which a stand-in replaces in the test.

## 45. A scan waited for each page's words in turn

Issue: [#661](https://github.com/Graphite-Note/Graphite/issues/661)

A scanned document is written once the words on all its pages are recognized, one page after another, behind a progress overlay.

- [x] Two pages are recognized at a time.
  Done 2026-12-31: `ScannedDocumentPDFBuilder.build(pageImages:)`. The pages are written in their own order, each with its own words, and Cancel stops as before at the next page. Tests: `ScannedDocumentPDFBuilderTests.testPagesRecognizedSideBySideKeepTheirOrderAndTheirWords` (a first page that is done last; never more than two at once) and the eleven there before.

A document of 6 pages, 300 dots per inch, medians of three rounds each way in turn on one build, the same words found (2026-12-31, release build, simulators, which recognize without a Neural Engine):

| Device | Load | Before | Now |
| --- | --- | --- | --- |
| iPhone, iOS 27.2 | 61 | 14.0 s | 7.6 s |
| iPad, iOS 27.2 | 298 | 14.9 s | 8.4 s |
| iPhone, iOS 26.5 | 436 | 23.7 s | 14.1 s |
| iPad, iOS 26.5 | 817 | 24.4 s | 13.8 s |

With the Neural Engine, as devices have one, recognizing alone takes 2.5 s for one page at a time, 1.7 s for two and 1.6 s for three (on the Mac, load 115 to 230, up to 610, 624 and 666 MB of memory in use), so two are the most. Not timed on a physical iPhone or iPad.

## 46. A drawing kept as a PDF was drawn twice for each save

Issue: [#662](https://github.com/Graphite-Note/Graphite/issues/662)

The drawing's editing data holds a digest of its page. The page was drawn once to learn it, and again with the data.

- [x] The page is drawn once, and the editing data put into the finished file.
  Done 2026-12-31: `PDFDrawingFile.encode`, with the replacement that a drawing's recordings already use (`PDFDocumentMetadataReplacement`). The file is read back before it is saved, as before (invariant M-18). Tests: `VectorDrawingTests.testEditingDataIsPutIntoThePageDrawnOnce` (the page's digest is that of the drawing without editing data) and the tests of drawings as PDF, with pictures, papers and recordings.

Making the file, medians of five rounds each way in turn on one build (2026-12-31, release build, simulators, load 93 to 190), off the main thread, before the editor closes:

| Strokes | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 50 | 31 ms | 21 ms | 29 ms | 20 ms | 22 ms | 14 ms | 27 ms | 18 ms |
| 600 | 294 ms | 194 ms | 337 ms | 216 ms | 209 ms | 132 ms | 279 ms | 180 ms |
| 4,000 | 2.0 s | 1.3 s | 2.1 s | 1.3 s | 1.5 s | 1.0 s | 1.6 s | 1.0 s |

It applies only where drawings are kept as PDF (Settings); PNG is the default. The file is about 1 % smaller.

Checked for sections 45 and 46 (2026-12-31): 123 package tests that concern them. Not checked: a physical iPhone or iPad.

## 47. Share waited for every open document to be saved

Issue: [#664](https://github.com/Graphite-Note/Graphite/issues/664)

The Share sheet showed its choices once everything open was saved, as the note may embed any of it. With fresh ink in a PDF beside the note, that is the writing of the whole PDF.

- [x] The choices come once the shared note is saved, and the other documents are saved meanwhile.
  Done 2026-12-31: `NoteSharing.readNote` and `waitForOtherSaves`, `NoteShareSource.saveNote` and `saveOtherDocuments`. The note's Markdown file goes at once. A ZIP or a PDF, which hold what the note embeds, wait for the saves under way, and Cancel ends the wait at once. Tests: `NoteSharingTests.testTheFormsAreOfferedWhileOtherDocumentsAreSavedAndTheZIPWaitsForThem` and `testTheZIPHasWhatWasJustTypedInAnotherOpenNote`.

From Share… to its choices with an unsaved change in a PDF of 60 written pages (9,000 strokes), medians of three rounds each way in turn on one build (2026-12-31, release build, simulators, load 33 to 64):

| Device | Before | Now |
| --- | --- | --- |
| iPhone, iOS 27.2 | 2.9 s | 3 ms |
| iPad, iOS 27.2 | 3.1 s | 2 ms |
| iPhone, iOS 26.5 | 3.6 s | 3 ms |
| iPad, iOS 26.5 | 4.3 s | 2 ms |

With nothing unsaved it takes 1 to 3 ms, as before.

## 48. Renaming a property wrote the notes one by one

Issue: [#665](https://github.com/Graphite-Note/Graphite/issues/665)

Each note with the property was read, changed on the main thread, written, and the drive's cache emptied for it, before the next one was read.

- [x] The notes that are closed are read and written in groups of 32, changed away from the main thread, and the drive's cache is emptied once for each group.
  Done 2026-12-31: `WorkspaceModel.renameProperty` with `VaultStore.readTogether` and `saveTogether`. An open note is changed through its editor as before, also one opened after its group was read, with what is typed in it and a step of its own for Undo. A note that another device or program changed after it was read keeps what came and is named in the message, as is one that cannot be read or written; the others are renamed. A note only in iCloud is downloaded and renamed alone. Tests: `WorkspaceOpenNoteWritesTests.testAPropertyIsRenamedInEveryNoteOfSeveralGroups`, `testANoteChangedElsewhereWhileItsPropertyIsRenamedKeepsWhatCame` and the seven there before.

Until every note has the new name, medians (three rounds each way, two for 1,000 notes; one build, release, simulators, load 33 to 64, 2026-12-31):

| Notes | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 50 | 0.64 s | 0.33 s | 0.74 s | 0.42 s | 0.72 s | 0.41 s | 0.58 s | 0.30 s |
| 200 | 2.3 s | 1.0 s | 3.0 s | 1.7 s | 2.5 s | 1.3 s | 2.3 s | 1.2 s |
| 1,000 | 10.1 and 11.5 s | 5.2 and 6.2 s | 11.9 and 14.9 s | 6.5 and 6.8 s | 12.3 and 13.9 s | 6.0 and 8.1 s | 11.4 and 11.6 s | 6.4 and 10.2 s |

## 49. Importing several files emptied the drive's cache after each

Issue: [#666](https://github.com/Graphite-Note/Graphite/issues/666)

- [x] The drive's cache is emptied once, after the last file of an import.
  Done 2026-12-31: `WorkspaceModel.copyIntoVault`, `AtomicFileWriter.copy(from:to:expecting:flushesDriveCache:)`. It comes before the temporary copies of a drop are removed and before the import says that it is done, and covers the files that arrived when one fails. Test: `WorkspaceImportFilesTests.testAFileThatFailsInTheMiddleOfAnImportLeavesTheOthersInTheVault`. That the cache is emptied once is not observed by a test.

Files of 200 KB, medians of three rounds each way in turn on one build (2026-12-31, release build, simulators, load 33 to 64):

| Files | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 10 | 112 ms | 77 ms | 152 ms | 108 ms | 129 ms | 90 ms | 113 ms | 72 ms |
| 100 | 1.1 s | 0.6 s | 1.5 s | 1.0 s | 1.2 s | 0.8 s | 1.2 s | 0.7 s |

Checked for sections 47 to 49 (2026-12-31): 477 package tests of the core, the index and the interface that concern saving, moving, importing, sharing and undoing passed, run together with section 50, and the hosted tests compile. The new tests were not run against the code before. Not checked: a physical iPhone or iPad, and notes that are really in iCloud.

## 50. Files saved together were written one after another

Issue: [#667](https://github.com/Graphite-Note/Graphite/issues/667)

A move's link updates and a property's new name go through `VaultStore.saveTogether`, which emptied the drive's cache once but still wrote one file after another. About half of such a write is waiting for the system's file coordination.

- [x] Files saved together are written four at once.
  Done 2026-12-31: `AtomicFileWriter.writeTogether`. Each file has its own coordination, its expected text and its own result, and is replaced whole or not at all, as before. The drive's cache is emptied once, after the last write ended and before any result is given. A file named twice, also under names that differ only in capitals or in how an accent is written, makes the whole group go one after another. Tests: `VaultStoreSavingTogetherTests` (three new), `WriteAsAnotherProgramWritesTests.testAFileWrittenMeanwhileIsRefusedAloneAmongSeveralWrittenTogether`, `VaultMonitorOwnWriteTests.testManyFilesSavedTogetherAreNotReported` (200 files are not taken for another program's change, and another program's write right after is).

One after another and four at once, medians each way in turn on one build (2026-12-31, release build, simulators, load 97 to 174). Eight at once took as long as four on the Mac.

| What | iPhone 27.2, one | Four | iPad 27.2, one | Four | iPhone 26.5, one | Four | iPad 26.5, one | Four |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 file (never side by side) | 10 ms | 10 ms | 13 ms | 12 ms | 10 ms | 10 ms | 9 ms | 9 ms |
| 2 files | 19 ms | 13 ms | 20 ms | 16 ms | 16 ms | 13 ms | 14 ms | 11 ms |
| 3 files | 25 ms | 15 ms | 27 ms | 18 ms | 22 ms | 15 ms | 21 ms | 14 ms |
| 20 files | 111 ms | 44 ms | 150 ms | 59 ms | 133 ms | 64 ms | 88 ms | 42 ms |
| 200 files | 0.90 s | 0.31 s | 1.2 s | 0.46 s | 1.4 s | 0.56 s | 1.0 s | 0.37 s |
| A note moved, with links to it in 200 notes | 0.90 s | 0.35 s | 1.3 s | 0.54 s | 0.85 s | 0.36 s | 1.3 s | 0.48 s |
| A property renamed in 200 notes (section 48) | 1.3 s | 0.67 s | 1.6 s | 0.96 s | 1.2 s | 0.67 s | 1.5 s | 0.80 s |

With section 48, a property renamed in 1,000 notes takes 3.1 to 5.2 s instead of 12 to 16 (medians, same runs).

Checked for section 50: the 477 package tests of sections 47 to 49 ran with it, and the hosted tests compile. Not checked: a physical iPhone or iPad, and a vault in iCloud Drive or with another file provider.

## 51. PDF pages put into a PDF were made ready on the main thread

Issue: [#672](https://github.com/Graphite-Note/Graphite/issues/672)

An import, a PDF dropped on the page list, Redo of either, and Undo of deleted pages read where every link of the new pages leads and wrote a copy without the links, while the app stood still. Two PDFs dropped together were also put together there.

- [x] The pages are made ready away from the main thread, which only puts them into the document that is shown.
  Done 2027-01-01: `PDFPagesToInsert` (`PDFPageInsertion.swift`), `PDFSession.importPages` and `insertDroppedPDFs`, `PDFPageListDropReader.combined`. Undo and Redo keep the pages as they were made ready, also in the files the history writes for large ones. The bytes saved are made in the same way as before. Tests: `PDFLinksOfNewAndMovedPagesTests.testAPDFWithLinksOnManyPagesIsInsertedWithoutCopyingWhatTheyLeadTo` (made ready ahead, kept and read back), `PDFPageListDropTests.testTheLinksOfManyInsertedPagesLeadToThemAfterUndoRedoAndAnUndoneDeletion`. On the way HUNT-1199 was found and fixed: attached files of such a PDF were lost.

The longest the main thread was held at once, medians of three (release build, simulators; before 2026-12-31 at load 103 to 130, now 2027-01-01 at load 179 to 489):

| What | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 pages with links imported | 46 ms | 16 ms | 56 ms | 19 ms | 233 ms | 33 ms | 136 ms | 32 ms |
| 400 pages with links imported | 226 ms | 95 ms | 237 ms | 83 ms | 967 ms | 152 ms | 599 ms | 142 ms |
| Two PDFs of 100 pages with links dropped | 416 ms | 47 ms | 511 ms | 58 ms | 1.0 s | 62 ms | 605 ms | 69 ms |
| Two PDFs of 400 pages with links dropped | 2.1 s | 286 ms | 2.1 s | 258 ms | 4.4 s | 341 ms | 2.5 s | 308 ms |
| Two PDFs of 400 pages without links dropped | 840 ms | 100 ms | 970 ms | 123 ms | 1.0 s | 139 ms | 730 ms | 131 ms |

Until the pages show takes about as long as before (400 pages with links: 0.20 to 0.23 s on iOS 27.2, 1.0 s on iOS 26.5), except on the iPad with iOS 26.5, where it was 0.6 s in the quieter run before. 400 pages without links, imported, hold the main thread for about 60 ms as before: that is PDFKit taking the pages in.

## 52. Several notes deleted, put back or copied did the same work once for each

Issue: [#673](https://github.com/Graphite-Note/Graphite/issues/673)

After each note the file lists of all windows were told of it, and for copies and deletions for good the drive's cache was emptied.

- [x] The lists are told of 16 notes at a time, and the drive's cache is emptied once.
  Done 2026-12-31: `WorkspaceModel.delete(_:)` and its undo (`ItemsToList` in `WorkspaceFileBatch.swift`), `showInListings(_:)` and `VaultListings.refreshFolders(above:)` for several paths, `VaultStore.duplicate(_:flushesDriveCache:)`. Before several notes are deleted for good, their last texts are copied for File Recovery together. Tests: `WorkspaceFileBatchTests.testTheListsFollowManyDeletionsAndTheirUndoInGroups`, `FilesAndSavedDataTests.testSeveralNotesDeletedForGoodEachHaveACopyOfTheirLastText`.

The lists told after each note and in groups, in turn on one build, two medians of three each (2027-01-01, release build, simulators, load 93 to 259), in a folder with 3,000 other notes, into the vault's trash:

| What | iPhone 27.2, each | Groups | iPad 27.2, each | Groups | iPhone 26.5, each | Groups | iPad 26.5, each | Groups |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 20 notes deleted | 0.24 and 0.24 s | 0.22 and 0.20 s | 0.71 and 0.43 s | 0.36 and 0.25 s | 0.33 and 0.38 s | 0.25 and 0.24 s | 0.27 and 0.28 s | 0.24 and 0.27 s |
| 100 notes deleted | 1.1 and 1.8 s | 1.2 and 1.4 s | 1.5 and 1.6 s | 1.2 and 1.3 s | 2.8 and 2.2 s | 1.3 and 1.2 s | 1.7 and 1.8 s | 1.1 and 1.1 s |
| Undo of 20 | 81 and 86 ms | 61 and 64 ms | 226 and 286 ms | 66 and 77 ms | 264 and 130 ms | 90 and 82 ms | 145 and 111 ms | 67 and 99 ms |
| Undo of 100 | 0.34 and 0.63 s | 0.33 and 0.43 s | 0.72 and 0.51 s | 0.31 and 0.37 s | 1.3 and 1.0 s | 0.38 and 0.43 s | 0.69 and 0.57 s | 0.38 and 0.46 s |

On the iPhone with iOS 27.2 the difference is within the noise. The drive's cache emptied once instead of for each note, in turn on one build (2026-12-31, load 164 to 767):

| What | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Make a Copy of 20 notes | 266 ms | 175 ms | 245 ms | 174 ms | 236 ms | 168 ms | 253 ms | 195 ms |
| Make a Copy of 60 notes | 766 ms | 493 ms | 779 ms | 489 ms | 743 ms | 526 ms | 761 ms | 519 ms |
| 20 notes deleted for good | 322 ms | 243 ms | 309 ms | 280 ms | 295 ms | 258 ms | 372 ms | 263 ms |

## 53. Duplicating many cards of a canvas counted all its names for each copy

Issue: [#674](https://github.com/Graphite-Note/Graphite/issues/674)

- [x] The names in use are read once for all copies.
  Done 2026-12-31: `CanvasIdentifierMaker` in `CanvasFileEditing.swift`. The copies, their names' form and their connections are as before. Tests: `CanvasEditingTests`.

On the main thread, medians of three (release build, simulators; before 2026-12-31 at load 103 to 130, now 2027-01-01 at load 93 to 259):

| Cards, with a connection from each to the next | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 300 | 27 ms | 4 ms | 29 ms | 4 ms | 31 ms | 4 ms | 23 ms | 4 ms |
| 1,000 | 230 ms | 14 ms | 284 ms | 14 ms | 291 ms | 14 ms | 226 ms | 14 ms |

## 54. Change Template and scattered page deletions read the whole PDF for each page

Issue: [#675](https://github.com/Graphite-Note/Graphite/issues/675)

Each page whose paper changes, and each run of pages deleted, is taken out of the document as a PDF of its own. For every one of them the annotations of all pages were read, every stroke of a notebook.

- [x] Only the annotations of the pages taken out are read, and the file's own objects once for all of them.
  Done 2026-12-31: `PDFPageManager.export` in `PDFPageExport.swift`, `PDFKeptFile.objects(of:)`. Tests: those of `PDFCarriedAnnotationEntriesTests`, `PDFKeptFileTests`, `ApplePdfFixTests` and `PDFLinksOfNewAndMovedPagesTests` that compare what a page taken out holds.

Until the change is done, pages with 60 strokes each, in turn on one build, two runs each (2027-01-01, release build, simulators, load 93 to 259):

| What | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Template of 20 pages changed | 3.4 and 4.0 s | 2.0 and 2.7 s | 3.4 and 3.8 s | 2.0 and 2.7 s | 4.6 and 5.0 s | 2.9 and 2.4 s | 4.9 and 5.3 s | 3.0 and 2.5 s |
| Template of 40 pages changed | 10.6 and 11.2 s | 5.4 and 4.8 s | 10.2 and 10.7 s | 5.4 and 4.6 s | 15.5 and 17.0 s | 6.5 and 5.0 s | 16.5 and 17.2 s | 6.0 and 5.2 s |
| Every other of 40 pages deleted | 4.8 and 5.7 s | 2.0 and 2.8 s | 4.8 and 5.7 s | 1.9 and 2.9 s | 8.7 and 9.0 s | 2.6 and 3.7 s | 8.9 and 9.4 s | 2.8 and 3.8 s |

This is away from the main thread, which is held for 0.15 to 0.23 s as 40 changed pages take their place, as before.

## 55. Notes from another app and a ZIP's folders emptied the drive's cache one by one

Issue: [#676](https://github.com/Graphite-Note/Graphite/issues/676)

- [x] New notes and attachments of an import share one emptying of the drive's cache for each 50, and the folders of a ZIP one at the end.
  Done 2027-01-01: `NoteAppImportWrittenFiles`, `NoteAppImportDestination.writeNewFile`, `VaultStore.save(_:at:expecting:flushesDriveCache:)`, `WorkspaceArchiveImport.swift`. It comes before the files are told of as written. A file that an import replaces is still saved with an emptying of its own. Invariant D-02 names these cases. Tests: `NoteAppImportRunTests`, `NotionImportDestinationTests` and `ArchiveImportByFileTypeTests` as before; that the cache is emptied once is not observed by a test.

300 notes of a line each, medians of three each way in turn on one build (2027-01-01, release build, simulators, load 179 to 489): iPhone 27.2 2.7 to 1.2 s, iPad 27.2 2.6 to 1.3 s, iPhone 26.5 2.7 to 1.4 s, iPad 26.5 2.6 to 1.4 s. A ZIP's folders were not timed by themselves.

Checked for sections 51 to 55 (2027-01-01): the package tests of the classes concerned on the Mac, 779 of them, of which one failed and led to HUNT-1199, and after its fix 551 about PDFs and imports, all passed. On four simulators (iPhone and iPad, iOS 26.5 and 27.2) 83 hosted PDF tests passed, but on iOS 26.5 one fails that concerns a limit known since HUNT-2009: the answer to a changed comment loses its link to it. Not checked: a physical iPhone or iPad, a vault in iCloud Drive, and an import from a real Notion or other account.

## 56. A PDF page with photos decoded each of them with every touch and scroll step

Issue: [#679](https://github.com/Graphite-Note/Graphite/issues/679)

A photo on a page is kept with it as megabytes of text. To know whether a finger or the Pencil came down on a picture, and where the frame of the selected one belongs as the page scrolls, every photo of the page was decoded.

- [x] Only the place, turn and name of each picture are read; a picture is decoded when its pixels are needed.
  Done 2027-01-01: `PDFPicturePlacement`, `PDFPageManager.picturePlacements(on:)` and `picture(named:on:)`, used by the selection's frame and toolbar, taps, the lasso, the pictures of linked sections and the Mac's Images tool. Tests: `PDFPicturePlacementTests`.
- [x] A stroke of the Pencil no longer asks what is under it, as its double tap does nothing there.
  Done 2027-01-01: `PDFDoubleTapAction.of`. Test: `PDFZoomStaysPutHostedTests.testWhatADoubleTapDoes`.

On the main thread, a page with three photos of 3.6 MB each, medians of 20 (release build, simulators, 2027-01-01; before at load 219 to 770, now at load 95 to 144, where decoding all three still takes 6 to 8 ms):

| What | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A scroll step with a picture selected | 8.9 ms | under 0.1 | 8.9 ms | under 0.1 | 8.2 ms | under 0.1 | 8.3 ms | under 0.1 |
| A touch on the page | 8.7 ms | under 0.1 | 8.4 ms | under 0.1 | 8.4 ms | under 0.1 | 9.5 ms | under 0.1 |

With the toolbar of the picture beside it, a scroll step cost twice that.

## 57. Searching the community plugins held the screen for each letter

Issue: [#680](https://github.com/Graphite-Note/Graphite/issues/680)

- [x] The list is searched away from the main thread, and Graphite's list and Obsidian's are asked for at once instead of one after the other.
  Done 2027-01-01: `CommunityPluginMatches`, `CommunityPluginBrowser`. Tests: `CommunityPluginMatchesTests`.

3,000 plugins, a word typed (release build, simulators): 18 to 20 ms of the main thread for each letter before (load 219 to 770), 0 to 0.7 ms now (load 95 to 116), with the results 11 to 19 ms after the letter. What asking for both lists at once saves depends on the network and was not timed.

## 58. Close All Tabs and the Keyboard Shortcuts page did one thing many times

Issue: [#681](https://github.com/Graphite-Note/Graphite/issues/681)

- [x] The tabs are closed, saved and shown as one change.
  Done 2027-01-01: `closeAllUnpinnedTabs`. Test: `TabOverviewTests.testCloseAllTabsNamesTheTabsOfBothSidesItClosesAndNoPinnedOne`. 61 tabs: 22 to 33 ms before (load 219 to 770), 0 to 2 ms now (load 95 to 116), on the four simulators.
- [x] The page of shortcuts reads its table once to know whether Reset All has something to reset.
  Done 2027-01-01: `KeyboardShortcutsSettingsPage`. With 60 commands of plugins that was 3.4 to 4.1 ms each time the page was drawn, as for each letter of its search.

## 59. Objects moved together on a PDF page were each a change of their own

Issue: [#682](https://github.com/Graphite-Note/Graphite/issues/682)

Moving, recoloring or deleting several pictures, text boxes and shapes with the lasso, and their Undo and Redo, held the screen for 0.1 to 0.6 s. PDFKit only adds an annotation on top, so an object that changes takes everything over it, strokes too, off the page and back. That was done for each object. After each, every object on the page was also read and drawn again.

- [x] The objects are replaced first and put at their places in one pass, in the PDF shown, in Undo and Redo, and in the background as the file is written.
  Done 2027-01-01: `PDFReplacementsTogether`, `PDFPageManager.replacingObjectsTogether`, `PDFSession.changeObjectsTogether`. Tests: `PDFReplacementsTogetherTests` (the order of replacing one by one; one pass over 200 strokes; an edit of another kind and a failed one find the page in order; the written file) and `PDFStackingOrderSessionTests.testObjectsMovedTogetherKeepTheirPlacesAndSoDoTheirUndoAndRedo`.
- [x] The views of the page are told once, after the last change.
  Done 2027-01-01: `PDFPageObjectChanges`, `PDFUndoManager.duringHistoryStep`. Test: `PDFStackingOrderSessionTests.testTheViewsAreToldOnceOfObjectsChangedTogetherAndOfTheirUndoAndRedo`.
- [x] An object over the ink that did not change keeps its drawing.
  Done 2027-01-01: `PDFPageObjectsOverInkView`. Tests: `PDFPageObjectLayersHostedTests`.
- [x] The lasso and the frame of a selected shape look the objects up once.
  Done 2027-01-01: `lassoShapesByIdentifier`, `textBoxesByIdentifier`, `PDFShapeSelection.update`.

Main thread, a page with 20 shapes, 40 strips of tape, 20 text boxes and 150 highlights (release build, simulators, 2027-01-01, load 49 to 144 before and 63 to 83 now):

| What | iPhone 27.2, before | Now | iPad 27.2, before | Now | iPhone 26.5, before | Now | iPad 26.5, before | Now |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 20 objects moved, 300 strokes | 180 ms | 32 | 229 ms | 31 | 151 ms | 22 | 133 ms | 26 |
| 20 objects moved, 2,000 strokes | 250 ms | 64 | 346 ms | 67 | 257 ms | 39 | 182 ms | 35 |
| That undone | 225 ms | 54 | 330 ms | 52 | 240 ms | 29 | 168 ms | 28 |
| 40 objects moved, 2,000 strokes | 490 ms | 106 | 628 ms | 109 | 530 ms | 49 | 351 ms | 61 |
| 20 shapes recolored, 300 strokes | 221 ms | 25 | 304 ms | 24 | 163 ms | 13 | 143 ms | 16 |

Five shapes that lie under 2,000 strokes, recolored one by one (as before) and together (load 59 to 78): 0.8 to 1.1 s and 0.16 to 0.23 s on iOS 27.2, 0.17 to 0.24 s and 0.03 to 0.05 s on iOS 26.5.

M-15 holds: the page's annotations end in the order that replacing the objects one by one gives, in the PDF shown and in the file.

Left as it is: one object under 2,000 strokes still takes all of them off the page and back when it changes, 0.17 to 0.34 s on iOS 27.2 and 0.04 to 0.05 s on iOS 26.5. On iOS 27.2 more than half of that is PDFKit's own: it describes each annotation that is added in the system's log. Hiding the annotations meanwhile, taking them off from the last, and not displaying them saved nothing.

## Measured without a gain, not kept

- 2027-01-01, the work left when the iPhone's list is back after Home, 45 to 75 ms to close the note (medians of 7 to 11 turns, iOS 27.2 and 26.5, load 5): left as it is, but for when it runs ([bug hunt, section 82](Bug-hunt-todo.md)). The page of the empty tab, which a phone never shows, left out of it gains 0 to 13 ms, no more than the turns differ by. The rest is spread over SwiftUI's updates of the column, the bar (about 4 ms) and the list's rows (about 5 ms). A note kept open leaves 45 to 73 ms of the system's own after the slide.
- 2027-01-01, the whole app against the one of 2026-12-29 (starts, opening, scrolling, the library, in turns on an iPhone and an iPad, iOS 27.2, load 3 to 5): nothing became slower, except a switch from Source to Live Preview on the iPhone, 95 and 93 ms of the main thread against 78 and 77.
- 2027-01-01, found by reading the code and then timed on four simulators (load 219 to 770), left as they are:
  - The previews of 30 tabs in the tab overview, made one after another: the first after 3 to 6 ms, all after 60 to 99.
  - The choices of the base picker with 100 bases in the vault: 0.2 to 0.3 s, away from the main thread.
  - The rows of 300 bookmarks asking whether their files are there: 28 to 35 ms for all of them.
  - A vault of 400 files copied, as the Guide is once: 90 to 107 ms.
  - The list of templates opened at the cursor: about 0.1 ms of the main thread for each template, once as it opens (section 39's figures): under 1 ms for 5, 9 to 13 ms for 100.
  - One sample of the eraser over a page with 150 highlights: 0.3 to 0.7 ms.
  - 40 pages of 60 strokes taking the place of others as their template changes: 0.27 to 0.30 s on the main thread, PDFKit putting pages in and taking them out. In steps, the PDF would show some of its pages twice meanwhile.
- 2026-12-31, timed on four simulators (load 103 to 767), left as they are:
  - Rotating all 300 pages of a PDF: 1 ms. Duplicating 10 pages: 2 to 8 ms, 60 pages 14 to 48, all 300 pages 67 to 223.
  - A canvas of 1,000 cards: undoing a duplication of all of them 3 to 4 ms, the color of one card 2 ms.
  - Restoring a version of a note of 460 KB: 11 to 13 ms, the first time 38 to 49.
  - Returning to the app with 12 open notes of 40 KB, each checked for changes: 25 to 32 ms, in steps.
- 2026-12-31, on the main thread, four simulators (load 33 to 64), left as they are:
  - A base's calendar works out its entries again when the month or the day under a dragged entry changes: 3 to 5 ms with 1,000 rows, 18 to 24 with 5,000.
  - A PDF's outline is read when its pages list or More menu first asks for the bookmarks: 4 to 6 ms with 200 entries, 57 to 85 with 1,000 and 77 to 112 with 2,000, in a document of 1,000 pages. Once for a document; after a bookmark is added it takes 1 ms.
- 2026-12-31, found by reading the code and then timed on four simulators (load 110 to 433), with nothing in them worth a change:
  - Done on a drawing until its embed is in the note: 17 to 33 ms with 50 strokes, 87 to 93 with 600, no frame above 33 ms. 3,000 files in the vault's root add 30 to 37 ms.
  - Files brought into a note together: 15 to 24 ms each, 3 MB a file. A row of 12 pictures: 0.15 to 0.23 s.
  - The picture viewer's list of a note's 120 pictures: 50 to 73 ms, in short steps.
  - The local map's notes around one: 0.2 ms in a vault of 20,000.
  - The file of a drawing of 4,000 strokes as SVG (0.4 s) and PNG (0.5 s): the time is spread over outlines, text and archive, none of it done twice.
- 2026-12-31, places found by reading the code and then timed (iPhone on iOS 27.2 at load 416, iPad on iOS 26.5 at load 244), with nothing in them worth a change:
  - Moving 50 files into a folder at once: 0.7 to 1.0 s, about 15 to 20 ms a file, with no frame above 18 ms.
  - Parts of a PDF embedded in a note: ten named by their place in 41 to 46 ms, and in 143 ms from a PDF of 300 pages with 18,000 strokes. Ten that name an annotation took 0.6 and 1.0 s there (22 and 116 MB), as the file is searched for each, 46 and 198 ms. All of it runs away from the main thread, and a part drawn once is kept.
  - A copied drawing whose picture is finished only three seconds after the app was left: the system took it, so nothing copied is lost (section 38).
  - The map told where to look before its markers come, instead of after: no clear difference on either system.
- 2026-12-31, a card moved to another column of a board, until the board shows it there, on four simulators (load 212 to 978): 32 to 51 ms with 200 notes in the vault and with 2,000, the slowest move of a round 41 to 154. The card is not shown there before it is saved.
- 2026-12-31, a step of a scroll or a pinch in a drawing, on four simulators (load 134 and 296): its paper is drawn again in 1.6 to 2.2 ms when ruled, 2.1 to 2.9 when squared and 0.9 to 5.4 when dotted, most with the whole width in view. All dots as one shape took longer (4.5 ms instead of 2.4, on the Mac). The ink's bounds, read at each step of a pinch, take 0.5 ms with 1,000 strokes and 1.9 to 2.0 with 4,000.
- 2026-12-31, one file added to a large flat folder, and the colors of the graph's groups, on the main thread, four simulators (load 314 and 647):
  The file tree's rows take 0.4 to 0.7 ms with 5,000 files and 1.6 to 2.8 with 20,000.
  Three groups are matched against every note in 3 ms with 5,000 notes and 12 to 14 with 20,000; with a search for a tag among them 15 to 17 and 61 to 67. That is once as the graph opens and at each letter typed into a group's search, less than a frame up to 5,000 notes.
- 2026-12-31, three candidates found by reading the code and then timed on four simulators (iPhone and iPad, iOS 26.5 at load 65 and iOS 27.2 at load 183):
  A plain list instead of a sidebar one: rows made in 26 to 41 ms from 1,000 rows on and a row added in 10 to 18 ms of the main thread, with no difference between the two styles or between 1,000 and 10,000 rows. (On the Mac the sidebar style does work for rows off screen.)
  The thumbnail of the page being written, drawn on the main thread after the Pencil rests: 2 ms for 100 strokes, 6 to 9 for 400, 19 to 25 for 1,200, 58 to 75 for 3,000.
  Moving a page: 0.1 to 5 ms. The first move in a document reads its links once, 1.8 to 2.4 ms for 100 pages and 140 to 156 for 1,000 pages with three links each.
- 2026-12-30, five candidates found by reading the code and then timed on four simulators (iPhone and iPad, iOS 26.5 and 27.2, load 92 to 367):
  Suggestions after `#` answered from tags kept in memory: 0.02 to 2 ms a letter instead of 0.3 to 12, both less than a frame and away from the main thread, with 1,001 and 1,401 tags in 1,000 and 5,000 notes.
  Opening another file beside the save of the one left: the next note is there 18 to 26 ms later after an edit of a note, and 38 to 49 ms later after one of a 300-page PDF (medians). Reading beside the save would win back at most the reading, about 10 ms.
  A page's ink packed into its record on the main thread before the page is moved or deleted: 2 ms for 100 strokes, 16 to 21 for 1,000, 48 to 69 for 3,000, once, before a write that takes far longer.
  The files inside a folder and the files of one kind, from the index: 0.2 to 8 ms with up to 32,000 files (on the Mac).
- 2026-12-22, opening a note and going back on the iPhone: the list without its selection; the note without its toolbar, its bottom bar, its search field and suggestions; the More menu's actions compared before they are made again; the menu bar's second build left out; plain rows in the list. Each moved the main thread's time by less than the runs differ.
- 2026-12-22, tables in the reading view: the header's shading and the lines placed by the table's own layout instead of read from the cells' anchors, and no shading or lines at all. A frame of the scroll cost the same 11 to 13 ms.
- 2026-12-22, scrolling the reading view: no layout reader for the links of a selectable text either, as its selection's view follows them. A frame of the long note cost 2.6 and 2.6 ms on the iPhone against 2.4 and 1.9 ms, 2.2 and 2.3 on the iPad against 2.2 and 2.5 (load 5 to 10).
- 2026-12-22, Settings on the iPhone in a plain navigation stack instead of a split view: its longest frame 195 ms against 211 ms (first opening 358 against 384), less than the runs differ. (Probably too high, see the round of 2026-12-29: a second window was asked to open Settings too.)
- 2026-12-22, not built: the text between two headings, formulas or code blocks shown as a row per paragraph, so a long stretch is not made in one frame (30 to 55 ms). Text is selected within one row, so a selection could no longer go from one paragraph to the next.
- 2026-12-22, changing the view of a long note: the search for the place the other view opens at stops at the text laid out below the screen instead of walking to the note's end. To Reading on the iPad took 186 and 144 ms of the main thread before, 166 and 167 after.
- 2026-12-22, sheets, palettes and the Links panel: a change of the window's state evaluates the file list and the documents again though nothing in them changed. Told that they are equal, they are left alone, and the Links panel's presentation was put in a modifier of its own. Settings took 137 and 170 ms of the main thread before and 141 and 146 after on the iPhone, 205 and 227 before and 296 and 224 after on the iPad; the new note's sheet and the palettes moved as little. Only a sheet with two plain rows came sooner, on the iPhone (longest frame 84 and 88 ms before, 60 and 61 after). A sheet without the system's dimming of the tint behind it: no difference.
- 2026-12-22, the iPad's sidebar shown over or beside a note: nearly all of its 184 to 300 ms frame is the system's split view and SwiftUI's layout, about 4 ms is Graphite's own. Without the file list in it the frame is about 50 ms shorter; without the toolbars it only settles sooner.
- 2026-12-22, opening files: the vault list told every view that the last opened file changed, and each way back to a phone's list was counted in the window's state, which evaluated the whole window again two or three times for each file. Without both, three pairs of runs overlap on the iPhone and the iPad (the short note 301, 289 and 353 ms of the main thread before, 342, 327 and 282 after on the iPhone; 74, 68 and 122 before, 88, 79 and 72 after on the iPad).
- 2026-12-22, a table, formula or code block of Live Preview prepares its text twice, the second time to look up the files it shows. Once for a block that shows none saved about 1 ms of the main thread for each file opened, too little for the code it takes.
- 2026-12-22, a new note on the iPhone: its title takes the keyboard once the note has slid in instead of while it slides. The longest frame fell from 377 to 204 ms, but the keyboard came later (601 ms before, 992 after; 337 and 782 in a quieter run) and everything had settled at the same time (1,983 and 1,928 ms). On the iPad nothing changed. One round each way at a load above 120, medians of five.
- 2026-12-22, a canvas moved by a finger: cards made one a frame, 160 points before they come on screen. Magnifying a board past the size at which cards show their text got smoother (longest frame 383 to 417 ms before, 111 to 123 after on the iPhone; 517 to 1,084 and 167 to 183 on the iPad), but moving it got worse: on a board of 60 cards with lists and a formula, 58 to 96 of 300 frames came late before and 254 to 282 after on the iPad, 20 to 23 and 73 to 89 on the iPhone. Each card kept on the board costs main-thread time in every frame of a move (a median frame of 20 ms on the iPad, 11 on the iPhone), because SwiftUI places them all again.
- 2026-12-23, moving a canvas: every card in one view of UIKit's own that a pan or a pinch moves and enlarges, so SwiftUI places no card again. On boards of text cards a frame of a pan cost more, 6.4 to 6.9 ms of the main thread before and 8.7 to 9.7 after on the iPhone, 12.1 to 13.1 and 15.9 to 17.6 on the iPad, and the longest frame, in which cards are made, went from 67 to 83 ms to 99 to 115, and from 83 to 100 ms to 132 to 133. On boards without text nothing changed.
- 2026-12-23, starting Graphite: the window's root view compared by its workspace before SwiftUI makes it again. On the iPhone and the iPad it was made again
  as often as without it, since the window's shape and phase, which it reads itself, are what changes.
- 2026-12-23, starting Graphite: the text of the tab in front read before the window is made, with the vault's settings and tabs. The note was there after 1,236 ms without and 1,222 with it on the iPhone, 1,670 and 1,788 on the iPad.
- 2026-12-24, a PDF's size answered from what its view is offered, as section 8 does for a canvas: opening a PDF and changing the window's width took as long as before.
- 2026-12-24, not built: changing the width of the iPad's window. The first small step takes 33 to 50 ms, and a step of 200 points 200 to 350 ms, nearly all of it the system's own bars and columns.
- 2026-12-24, not built: the first letters typed after a large vault opens. The letters themselves take 5 to 18 ms; the wait is for the keyboard's first appearance (130 to 400 ms, and about a second the first time after a start), all of it in the system's making of the keyboard.
- 2026-12-24, notes full of formulas: every attachment a view as before, placed from the text's kept layout. A frame of a scroll cost about a quarter less on the iPhone (10.1 to 13.2 ms before, 6.7 to 12.4 after) and nothing clear on the iPad, and a change of width took up to a third longer. Section 10 went to the cost itself, the views.
- 2026-12-24, opening Settings on the iPad: the page beside the list built from a task as it appears, and the General page without its three sheets (tour, What's New, Guide). Neither made it shorter: the longest frame is 332 ms as it is, 433 and 448 with them (medians of six openings in turns, load 35 to 60, ranges overlap). With no page at all it is 267, with a short list 298, with neither 200, and a sheet of two plain rows takes 100. The first opening after a launch takes 514 to 629 ms. (Probably too high, see the round of 2026-12-29: a second window was asked to open Settings too.) Most of it is the system's layout of the sheet and the split view.
- 2026-12-24, not built: the quick switcher's first opening on the iPad (230 ms for its longest frame, 33 to 50 later). Nearly half of the work that shows it is the system making the keyboard. Showing the palette before the keyboard would lose the first letters typed.
- 2026-12-24, scrolling the reading view: a long stretch of text made over several frames instead of one. Every step cost about as much as the whole stretch, since the row is laid out again each time: 29 and 30 of 300 frames came late on the iPhone before and 27 and 33 after, 35 and 38 and then 39 and 44 on the iPad.
- 2026-12-24, not built: the text of the reading view parsed away from the main thread. Parsing is about 6 % of what a new stretch costs (0.85 of 15 ms). What is left of a late frame is SwiftUI's making and layout of the new paragraphs, 17 ms of work scrolling down and 24 up. The late frames in which no text is made mostly wait: 10 ms of work, most of it drawing the text made before.
- 2026-12-25, starting Graphite on the iPad: the toolbar held back until the first file is there, as on the Mac. Windows opened over their last vault, in turns, two rounds of 24: 422 and 413 ms of the main thread without and with it, then 307 and 290, and neither the first frame nor the note came clearly sooner.
- 2026-12-26, not built: the Find bar in a note. The quarter of a second before it can be typed in is the system making the keyboard.
- 2026-12-26, starting Graphite: the first window waiting up to 150 ms for the vault, and the list of known vaults decoded once instead of entry by entry. The vault is read 16 ms after `GraphiteApp.init` and every window had it when it was made, about 145 ms after it, so nothing waits; the list took 6.4 ms either way on the iPhone. The note was there after 719 ms without and 722 with both on the iPhone, 914 and 920 on the iPad (medians of 12 or 13 cold starts, no hardware keyboard).
- 2026-12-26, opening a PDF to read: the Pencil's hidden palette no longer told to hide. In the app on the iPhone, 20 openings each way in turns: 153 ms of the main thread as it is, 155 with the change, and the longest frame no shorter (medians, load about 5). A palette alone on the iPad, told to hide or left alone: 5.5 and 5.5 ms, then 5.0 and 4.9.
- 2026-12-26, the graph: neighboring nodes of one color drawn as one shape. With 5,000 nodes the main thread worked a little less (3.3 ms a frame instead of 3.9 on the iPhone, 3.2 instead of 3.6 on the iPad), but 116 and 66 of 720 frames came late, where none did with a shape for each node.
- 2026-12-26, opening a PDF to write on, on the iPad: the Pencil's palette shown two frames after the PDF. The longest frame went from 116 to 90 ms in one round and stayed at 88 and 90 in the next, and the main thread worked as long.
- 2026-12-26, a round of everyday actions on the iPhone and the iPad, with nothing in it worth a change. Longest frame, medians (load 3 to 8): ticking a task 17 to 33 ms, folding a heading 17 to 34, a note changed by another program 17 to 35, the text size 33 to 100, dark or light 67 to 117, following a link 38 to 77, back to a note 43 to 127, a jump to a page of a PDF of 400 pages 36 to 49, its list of pages 50 on the iPad and 84 on the iPhone, opening it 133 and 44.
- 2026-12-26, text size or theme changed in a note of 5,000 lines, scrolled to the middle: 200 to 300 ms of the main thread on the iPad, 195 to 240 on the iPhone (load 14 to 30). About three quarters is TextKit laying out the 2,500 paragraphs above the passage once, which `EditorSwitchSpans.layOut(through:)` asks for so the place is exact. Not built: going by estimated places had brought notes back many sections away. In a note of ordinary shape the longest frame is 33 to 100 ms. Remembering marker widths better would save about 10 µs a list line.
- 2026-12-26, first keys after a jump into a note of 5,000 lines: the first takes 16 to 23 ms, and on the iPhone every key typed while the view still scrolls, and the key at which the line wraps the first time, 16 to 25 ms. TextKit lays out all text above again. The same with and without `ParagraphsBelowTheScreen`.
- 2026-12-26, files arriving from another device while a note is read or typed in: 200 files in 7.5 seconds (notes changed, notes added, pictures added) in a vault of 1,400 notes. Nothing to fix. Of 600 frames 0 or 1 came late while nothing was done and 1 while scrolling, as in the quiet rounds; the longest main-thread work of a frame was 5 to 8 ms while nothing was done and 9 to 11 while scrolling. Coming back to the app after a second away: no late frame. iPhone and iPad simulators, load about 10.
- 2026-12-26, scrolling Live Preview: the fold buttons of lines that left the screen given to the lines that came, instead of new ones, and the "…" after a folded line made only when it is folded (kept, in section 18). A frame of a scroll past headings and lists took 3.6 to 3.9 ms without and 3.6 to 3.7 with it on the iPhone, 4.1 to 4.2 and 4.0 to 4.2 on the iPad.
- 2026-12-26, opening a canvas: its cards made two a frame, as cards that come into view are (section 8). On a board of 40 cards on the iPad the longest frame went from 185 to 252 ms to 83 to 133, but the board was complete only after 633 to 817 ms instead of 250 to 317, and the main thread worked 449 to 632 ms instead of 199 to 266.
- 2026-12-26, the lift of the eraser on a page of 6,000 strokes: Graphite's part is about 45 ms once a lift, 32 of them for recording the change (`recordDrawingChange`). PencilKit's own work after a pen stroke on that page is about 160 ms.
- 2026-12-26, back to the list on the iPhone, which now and then was timed at 0.65 to 1.1 s instead of 0.15: nothing to fix. The timer stops after 24 quiet frames, and in those rounds it still ran when the slide ended and counted the work done there, such as the picture for the tab overview. No frame was much longer for it: 67 to 167 ms in the quick rounds, 81 to 197 in the others, several of them while the Mac was busier.
- 2026-12-26, the iPad's library and list. From the library back to the list the longest stop is about 190 ms, and nearly all of it is the sidebar opening, which takes 218 ms by itself (medians of 8, load about 30). Graphite's own part is about 5 ms, the rest the system's split view and SwiftUI's layout of the column, as on 2026-12-22.
- 2026-12-26, the library kept behind an open file on the iPad instead of made again on the way back to it: the longest frame went from 64 to 53 ms, and opening a file from it took as long (113 and 114 ms; medians of 24 in turns). Too little for a library that would follow the vault while nobody sees it. What the way back did lose, the place the library was scrolled to, is kept now (HUNT-1194).
- 2026-12-26, Back and Forward: the file shown until the next one is read is drawn by a second branch of the tab's view, so its editor is made again for that moment. With one branch for both nothing got quicker between two notes, a note and a PDF, or a note and a canvas (longest frame 35 and 65 ms, 131 and 140, 150 and 144 back on the iPad; six rounds each way in turns on the iPhone and the iPad, ranges overlap).
- 2026-12-26, a round of writing and of handling files on the iPhone and the iPad, with nothing in it worth a change. Medians of six (load 5 to 11), in a short note and in the one of 5,000 lines: a letter, a new line, bold text, and the suggestions after `[[` and `#` take one frame, the main thread 4 to 60 ms. 200 lines put in at once take 41 to 66 ms for the longest frame, undoing and redoing them 50 to 108, selecting all 66 to 117. Changing, closing and opening tabs takes 47 to 78 ms, a first empty tab on the iPhone 134, a new note 116 to 142, most of it the system making the keyboard or sliding the page in. Splitting the iPad's window takes 68 ms, renaming a note 46 to 48, the daily note 44 to 89.
- 2026-12-26, a round of bases, tables, properties and files on the iPhone and the iPad (medians of six, load 22 to 58), of which only section 21 came. A base of 600 notes: sorting, filtering, changing the view and opening it take 48 to 110 ms for the longest frame, nearly all of it SwiftUI making and laying out the rows that come on screen; a changed cell 52 to 61. A table in Live Preview: opening a cell 116 to 125 ms, most of it the system's keyboard, the next cell with Tab 45 to 52, a row or a column added or removed 49 to 92. Properties 18 to 38, deleting or moving a file 28 to 48, stacking the tabs 58 to 66.
- 2026-12-26, a round on the tab overview, turning the device, canvas edits and the pages of a PDF, with nothing in it worth a change besides section 21 (medians of six, load 22 to 46). The overview opens with a longest frame of 52 ms on the iPhone and 66 on the iPad, of which the tab's picture as it was took 21 and 28, and closes with 30 and 18. Turning the iPhone takes 149 to 166 ms in one frame, the system's own but for 5 to 8 ms; the iPad's window did not turn in the test, so that is not timed. A page of a PDF 22 and 33 ms. On a canvas of 40 cards, selecting, moving and undoing take 17 to 49 ms, magnifying 33. Opening a card's text takes 144 and 138 ms and closing it 100 and 112, the system making and taking away the keyboard and the focus. Fitting the whole board on the iPad has 9 late frames of 50 ms at most, as cards show their text two a frame (section 8).
- 2026-12-26, a round on marks, pictures and slides, with nothing in it worth a change (medians of six, load 3 to 75). Marking a line or a passage of a PDF and undoing it take one frame, adding a page to it 33 to 41 ms, the next place found 33. The Find bar of a PDF takes 228 ms on the iPhone and 352 on the iPad, the system making the keyboard. A picture enlarged 33 to 58 ms, a picture file opened 46 to 70. Presenting a note begins with 48 and 72 ms and ends with 33 and 66, the next slide takes 33. The slash commands and each letter typed in them 33.
- 2026-12-27, the whole benchmark again on the code of that day (load 21 to 157), and a short note's opening taken apart (load 20 to 38), with nothing in them worth a change. Files opened from the iPhone's list: longest frame 119 to 238 ms, going back 97 to 140. From the tap to the first movement 150 to 165 ms pass in one frame: about 30 are the system's slide of a page, 60 SwiftUI's updates and 11 the menu bar, and the longest function of Graphite's own takes 4.5. On the iPad opening a file takes 48 to 200 ms in its longest frame, a large canvas 284.
- 2026-12-27, a round of notes with tables, pictures and formulas, a long note and a short one, opened on the iPhone and the iPad (medians of twelve, load 44 to 194), of which section 23 came. On the iPhone the longest frame is 176 ms for a short note and 182 to 204 for the others, nearly all of it the system's: making the bars, sliding the note in and SwiftUI's own updates. Graphite's own part of it is about 5 ms for the picture of the list and 4 for the menu bar. The long note's text takes 11 ms to style on the iPad and 9 on the iPhone.
- 2026-12-28, what is left of a start on the iPhone. Between the first frame and the note the main thread works about 260 ms (4 starts, the simulator, load 8 to 48): 70 are the note's editor, 28 of them the styling of its text and 9 its formulas, and nearly all the rest SwiftUI and UIKit making the page and its bars once. No part of Graphite's own is done twice.
- 2026-12-28, the first return to the library on the iPad after a start: no slower than later ones. Longest frame 102 ms the first time and 121 the next, all late frames together 149 and 184 (medians of 16 starts, load 18 to 61).
- 2026-12-28, starting Graphite on the iPad with a PDF in front, read and drawn as section 25 does for a note. Its page came 74 to 88 ms sooner, 854 to 766 ms for 60 pages and 842 to 768 for 400, but the first frame, in which the window and its bars are there, came 335 to 348 ms later (431 to 766, 420 to 768). A note gained 242 ms for 174. A PDF of 71 MB of scanned pages was not read by the time the window was made, and was then read twice: 936 and 948 ms. Medians of 8 cold starts each way in turns, the simulator, load 4 to 59. Between the first frame and the PDF the main thread works about 440 ms (sampled, 8 starts), and nearly all of it is SwiftUI and UIKit making the page and its bars. The largest part Graphite asks for by itself is the Pencil's palette, 58 ms, all PencilKit's; the picture of its laser pointer takes 16 ms, once a launch.
- 2026-12-29, a round of every page of Settings and of five sheets, with nothing in it worth a change. Longest frame, medians of four or more openings (load 9 to 33, no keyboard): Settings 108 ms on the iPhone and 194 on the iPad, its pages 33 to 92 and 33 to 116, the list of vaults 84 and 106, file recovery 92 and 133, moving a file 108 and 134, a new notebook 150 and 200. The first opening after a start takes longer: Settings 267 and 397, a new notebook 288 and 284, the others 92 to 161. Graphite's own functions take 2 to 4 ms of any of them; the rest is the system's presentation of a sheet and SwiftUI's making of the views.
  Two faults of the measuring were found with it. The test host has a window of its own, without a vault, which was asked for Settings and the other sheets as well, so the earlier figures for sheets and palettes on this page (2026-12-22 and 2026-12-24) are most likely too high, on both sides of what they compared. And a simulator told to have no hardware keyboard still told Graphite of one (`GCKeyboard`), so the name field of a new notebook brought up the keyboard, which no device does: 201 and 236 ms.
- 2026-12-29, a tab that comes back to the front, in Reading and in Live Preview. Milliseconds until settled, longest frame and main thread, medians (the simulator, load 37 to 59): in Reading a long note 283, 106 and 192 on the iPhone and 333, 177 and 264 on the iPad, tables 167, 89 and 137 and 200, 117 and 186, formulas 250, 83 and 122 and 183, 93 and 142. In Live Preview the longest frame is 42 and 73 for a long note and 105 and 100 for tables; pictures and diagrams stay at 40 to 63. The round found that the note often came back at other text (HUNT-1197, [Bug-hunt-todo.md](Bug-hunt-todo.md) section 74), which is fixed. The text is at its place about as soon as before: 141 and 166 ms for a long note on the iPhone, 183 and 164 for tables, 217 and 224 and 217 and 239 on the iPad (load 7 to 22).
  Four ways to have it there sooner gained nothing: starting at the block instead of at the distance, leaving out only the second scroll, going to the block without corrections, and scrolling an empty page of the right height first, which SwiftUI does not lay out before the text. A scroll asked for before the first layout is carried out only once the note's top has been laid out.
- 2026-12-29, a round of finding in a note, embeds, callouts, canvases, and bases as calendars and cards, with nothing in it worth a change. Longest frame on the iPhone and the iPad, medians (the simulator, load 13 to 64): opening a canvas 123 and 60 ms, a calendar 99 and 109, cards 129 and 56, a note of embeds 145 and 78, one of callouts 166 and 84; a letter typed in the Find bar 17 and 17, the next place 17 to 50 and 25 to 33. The Find bar shown takes about 200 ms on both, the system making the keyboard (2026-12-26). The long note dragged from its beginning to its end in 1.5 seconds in Reading draws several screens of new text in every frame, and about 100 of the 180 frames come late on both devices.
- 2026-12-29, the wishes of the pages inside a window for its bottom edge and its subtitle (`PhoneBottomEdgeNeededPreferenceKey`, `DocumentSubtitleKey`), which SwiftUI collects from every view under it, not collected at all. No gain in eight rounds in turns on each device (load 4 to 116): opening the long note 296 ms of the main thread on the iPhone without them and 308 to 316 with them, scrolling it 888 against 855 to 880; on the iPad 198 against 197 to 208.
- 2026-12-29, the first use of a thing after a start, five starts on each device (load 100 to 500, so the times are only good for finding candidates). The keyboard, the Find bar, the change to Reading, a formula and a PDF take up to twice as long the first time, nearly all of it the system making its own views. The iPad's first way from the library to the list looked slow here (330 to 690 ms in one frame), but in the quieter round of 2026-12-28 it was no slower than later ones.
- 2026-12-29, cold starts on the newest version, to see whether the support for iOS 26 made them slower: it did not. 15 starts on each device as in sections 24 and 25 (load 9 to 27): the first frame after 364 ms and the note after 599 on the iPhone, both after about 600 on the iPad. On iOS 26.5, beside 27.2 at the same time (9 starts each, load 36 to 124): the note after 783 ms on the iPhone and 632 on the iPad, against 972 and 729.
- 2026-12-29, iOS 26.5 beside 27.2, the whole benchmark and a round of finding, embeds and bases on the iPhone and the iPad (load 7 to 87). Apart from the index above nothing in it is worth a change. The longest frame of opening a note is alike or up to 80 ms longer on 26.5, and going back to the iPhone's list has the same longest frame (100 ms, 92 on 27.2), with more of the system's own work while the page slides.
- 2026-12-29, a vault in Graphite's own folder on iOS 26.5, where a question to the system about a file takes about 10 ms: nothing on the main thread waits for one. While 41 files of every kind were opened there, 46 of 80,600 samples of the main thread on the iPhone and 33 of 29,400 on the iPad were in a call about a file or a read of one made by Graphite, spread over some twenty places (load 60 and 115). Opening files from there and from the temporary folder in turns, three rounds each, made no clear difference on the iPhones (4 ms less and 5 ms more in the longest frame); on the iPads it was 42 and 45 ms more, in rounds with a much higher load. A video or a recording asks one question when it is shown or tapped, 10 to 14 ms, and was left alone.
- 2026-12-29, the first calendar's freeze of 0.3 to 11 s in the hosted tests is not Graphite's. SwiftUI warns there about a `SceneStorage` value read outside a view, and XCTest looks up the names of the functions that led to the warning on the main thread. It happens in every folder and on both systems.
