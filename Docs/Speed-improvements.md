# Speed improvements

What got faster or lighter since 2026-12-21, with the figures from before and after. Each row was measured in the work it links to, where the method, the load of the Mac and every other figure are. The README's speed section shows a few of these rows.

A change that makes Graphite faster or lighter adds its row here in the commit that ticks its item, once it is on `main`. The README is changed with it when the change moves a figure the README shows.

Last updated: 2026-12-31, for main dd4517e4, the sizes for a84c1d10. The README's figures for the Mac, with their conditions, are in [Implementation coverage](Coverage.md).

How to read the figures:

- Before and after ran in turns on the same Mac, mostly with other builds running, so the differences hold better than the times themselves. Two figures joined by "and" are two runs, a range is all of them.
- The iPhone and iPad figures come from simulators on that Mac, not from devices.
- The vaults are made up: 1,400 notes with 31,400 pictures for the apps, 8,000 to 100,000 notes for the index.

## iPhone and iPad

| What | Before | Now |
| --- | --- | --- |
| Starting Graphite until the last note is there, iPhone ([section 5](Snappiness-iPhone-and-iPad-todo.md)) | 1,607 ms | 1,236 ms |
| The same, iPad | 2,092 ms | 1,670 ms |
| Swiping Home from a note, from the finger lifting until the file list takes touches, iPhone simulator ([coverage](Coverage.md)) | 1.53 s | 0.55 to 0.66 s |
| Starting with a hardware keyboard attached, from the app's first step to the first menu bar, iPhone ([section 14](Snappiness-iPhone-and-iPad-todo.md)) | 128 ms | 86 ms |
| The same, iPad | 126 ms | 84 ms |
| Starting with a hardware keyboard attached, processor instructions up to the first frame, iPhone | 12.2 billion | 11.4 billion |
| The same, iPad | 14.2 billion | 13.5 billion |
| Moving a graph of 5,000 nodes, main thread per frame, iPhone ([section 15](Snappiness-iPhone-and-iPad-todo.md)) | 6.7 ms | 3.9 ms |
| The same, iPad | 6.6 ms | 3.6 ms |
| Opening the graph of 1,400 notes until everything rests, iPhone | 634 ms | 133 ms |
| Opening a short note until everything rests, iPhone ([section 1](Snappiness-iPhone-and-iPad-todo.md)) | 867 to 1,043 ms | 311 to 342 ms |
| Scrolling tables in the reading view, main thread per frame, iPhone ([section 3](Snappiness-iPhone-and-iPad-todo.md)) | 13.6 to 19.2 ms | 2.2 to 2.5 ms |
| The same, iPad | 16.9 to 20.2 ms | 2.4 to 2.5 ms |
| Scrolling a long note in the reading view, iPhone and iPad | 6.1 to 7.8 ms | 2.1 to 2.7 ms |
| Scrolling text with links, tags and code, iPhone and iPad ([section 9](Snappiness-iPhone-and-iPad-todo.md)) | 13.8 to 19.7 ms | 3.4 to 4.4 ms |
| Scrolling a note full of formulas, iPhone and iPad ([section 10](Snappiness-iPhone-and-iPad-todo.md)) | 9.4 to 15.6 ms | 3.0 to 5.7 ms |
| Scrolling back to a table of 90 rows in the reading view, longest frame, iPhone ([section 11](Snappiness-Mac-todo.md)) | 150 and 183 ms | 50 and 50 ms |
| The same, iPad | 150 and 167 ms | 50 and 67 ms |
| The same, a table of 260 rows, iPhone | 283 and 385 ms | 83 and 150 ms |
| The same, iPad | 283 and 300 ms | 83 and 100 ms |
| A jump to a heading far off in the reading view, longest stop, iPhone ([section 11](Snappiness-iPhone-and-iPad-todo.md)) | 333 and 367 ms | 83 and 117 ms |
| The same, iPad | 300 and 317 ms | 116 and 133 ms |
| First letter in the Files filter over 30,000 files, longest wait, iPhone ([section 7](Snappiness-iPhone-and-iPad-todo.md)) | 1,522 ms | 200 ms |
| The same, iPad | 1,801 ms | 304 ms |
| Zooming a canvas of 60 text cards, longest stop, iPhone ([section 8](Snappiness-iPhone-and-iPad-todo.md)) | 267 and 283 ms | 50 and 50 ms |
| The same, iPad | 567 and 617 ms | 83 and 117 ms |
| Dragging the scroll bar of a base of 1,000 notes, columns of the files, main thread per step, iPhone ([section 12](Snappiness-iPhone-and-iPad-todo.md)) | 45 to 57 ms | 33 to 48 ms |
| The same, iPad | 59 to 77 ms | 43 ms |
| Back to writing from Reading in a note of 1,500 sections after a drag of the scroll bar, longest stop, iPhone ([section 13](Snappiness-iPhone-and-iPad-todo.md)) | 376 to 631 ms | 37 to 61 ms |
| The same, iPad | 489 to 503 ms | 65 to 81 ms |
| Opening a note with a PDF, main thread, iPad ([section 16](Snappiness-iPhone-and-iPad-todo.md)) | 112 to 120 ms | 95 to 110 ms |
| Opening another file after such a note, longest frame, iPad | 65 to 72 ms | 59 to 67 ms |
| A key in a note of 5,000 lines after a new theme, iPad ([section 17](Snappiness-iPhone-and-iPad-todo.md)) | 3.2 to 10.4 ms | 3.1 to 3.9 ms |
| Installed size of the app for every iPhone and iPad, builds of 24 and 25 December ([App size](App-size-todo.md)) | 93.5 MB | 90.6 MB |
| A key at the end of a long note with accents, iPad ([section 4](Vault-index-speed-todo.md)) | 51 to 76 ms | 9 to 13 ms |
| A key in a long note scrolled through to its end and back, iPad ([section 7](Vault-index-speed-todo.md)) | 14.6 ms | 5.9 ms |
| A letter typed in a list of a long note, main thread, iPad ([section 18](Snappiness-iPhone-and-iPad-todo.md)) | 25 ms | 17 to 18 ms |
| The same in a heading, iPad | 21 ms | 16 to 17 ms |
| Late frames of 480 while typing in a list, iPad | 78 to 94 | 27 to 46 |
| The same, iPhone | 48 to 52 | 13 to 17 |
| Rubbing the same words with the pixel eraser, main thread after the lift, iPad ([section 19](Snappiness-iPhone-and-iPad-todo.md)) | 139 ms | 4 ms |
| The same, iPhone | 74 ms | 4 ms |
| The longest stroke of the eraser there, iPad | 483 ms | 45 ms |
| The same, iPhone | 300 ms | 35 ms |
| Opening a PDF from a canvas of 40 cards, the longest frame, iPad ([section 20](Snappiness-iPhone-and-iPad-todo.md)) | 214 ms | 114 ms |
| Opening a note from it, iPad | 175 ms | 124 ms |
| Taking a tab's picture for the tab overview, main thread, iPad ([section 21](Snappiness-iPhone-and-iPad-todo.md)) | 39 ms | 19 ms |
| The same, iPhone | 24 ms | 13 ms |
| Memory of the 24 pictures kept, iPad | 62 MB | 31 MB |
| Scrolling up through 36 photos in Live Preview, frames in which the text or a photo jumps, iPad simulator, load 19 to 531 ([Scope](Editor-scrolling-todo.md#scope)) | 135 to 148 of 734 | 0 of 752 |
| The same, frames with a photo's room still empty | 116 to 145 of 734 | 4 to 6 of 752 |
| Scrolling down through them, frames with a photo's room still empty | 106 to 141 of 511 | 2 to 5 of 512 |
| Scrolling down through them in the reading view, photos that appear late | 33 to 35 | 4 to 6 |
| Scrolling up through them in Live Preview, frames shown over 25 ms after the one before, load 64 to 221 ([Later](Editor-scrolling-todo.md#later)) | 25 and 28 of 752 | 0 and 0 of 752 |
| The same, longest main-thread work in one frame | 20 and 25 ms | 12 and 11 ms |
| The same late frames on an iPhone simulator, one run each | 25 of 528 | 3 of 528 |
| Scrolling down through lines of two photos in Live Preview, frames with a photo's room still empty, iPhone simulator, one run each ([Later](Editor-scrolling-todo.md#later)) | 54 of 202 | 0 of 202 |
| The same, peak memory | 199 MB | 83 MB |
| Scrolling up through lines of two photos in the reading view, jumps of what is on screen, iPad simulator, one run each | 10, up to 1,592 points | none |
| Scrolling down through the same lines, photos that came after their line was on screen, two runs each | 16 and 12 of 36 | 0 and 2 of 36 |
| A letter typed in a long note with the same note in Reading beside it, main thread, iPad ([section 22](Snappiness-iPhone-and-iPad-todo.md)) | 22.9 ms | 12.8 ms |
| Late frames of 480 there | 64 to 70 | 1 to 8 |
| A letter typed in a long note beside the Links panel, main thread, iPad | 16.2 ms | 14.2 ms |
| Opening a note of twelve tables wider than the note, main thread, iPad ([section 23](Snappiness-iPhone-and-iPad-todo.md)) | 328 ms | 237 ms |
| The same, iPhone | 392 ms | 311 ms |
| Opening a note of twelve tables that fit, main thread, iPad | 245 ms | 204 ms |
| Starting Graphite with a note in front, first frame, iPad held upright ([section 24](Snappiness-iPhone-and-iPad-todo.md)) | 564 ms | 422 ms |
| The same, until the note is there | 918 ms | 756 ms |
| The same with the note in the first frame, until the note is there, iPad ([section 25](Snappiness-iPhone-and-iPad-todo.md)) | 896 ms | 654 ms |
| Starting Graphite with a note in front, first frame, iPhone | 553 ms | 384 ms |
| The same, until the note is there | 797 ms | 633 ms |
| Turning a list of 7,000 open rows scrolled far down, iPad, measured with the list alone ([section 68](Bug-hunt-todo.md)) | 66 to 107 ms | 22 to 24 ms |
| Opening a folder in that list | 222 ms | 46 ms |
| Starting Graphite with a note in front, first frame, iPhone: types asked for directly ([section 12](Snappiness-Mac-todo.md)) | 444 ms | 377 ms |
| The same, until the note is there | 690 ms | 640 ms |
| The first index of a vault of 1,000 notes just written into Graphite's own folder, iPhone, iOS 26.5, load 91 to 485 ([section 26](Snappiness-iPhone-and-iPad-todo.md)) | 68 to 92 s | 0.14 to 0.26 s |
| The same, iPad, iOS 26.5, load 31 to 203 | 54 to 77 s | 0.14 to 0.26 s |
| The same, iPhone, iOS 27.2, load 91 to 485 | 0.84 to 1.82 s | 0.16 to 0.19 s |
| The same, iPad, iOS 27.2, load 31 to 203 | 1.00 to 1.42 s | 0.19 to 0.21 s |
| A list of 1,000 notes in Graphite's own folder checked for second versions, in the background, iPhone, iOS 26.5, load 81 ([section 27](Snappiness-iPhone-and-iPad-todo.md)) | 20 to 33 s | 0.07 to 0.09 s |
| The same, iPad, iOS 26.5 | 20 to 32 s | 0.08 to 0.09 s |
| The same, iPhone and iPad, iOS 27.2, load 245 | 3.2 to 3.4 s | 0.11 to 0.13 s |
| A page of 32 library tiles of notes in Graphite's own folder, iPhone, iOS 26.5, load 269 ([section 28](Snappiness-iPhone-and-iPad-todo.md)) | 1,524 ms | 55 ms |
| The same, iPad, iOS 26.5 | 1,551 ms | 61 ms |
| The same with pictures, iPhone and iPad, iOS 26.5 | 1,116 and 1,818 ms | 147 and 83 ms |
| The same with PDFs, iPhone and iPad, iOS 26.5 | 1,264 and 372 ms | 72 and 72 ms |
| 1,000 notes in Graphite's own folder read in the background for a plugin that needs the whole vault, from the plugins' start, iPhone, iOS 26.5, load 64 ([section 29](Snappiness-iPhone-and-iPad-todo.md)) | 19.8 to 28.2 s | 16.2 to 17.9 s |
| The same, iPad, iOS 26.5, load 60 | 20.1 to 22.4 s | 16.2 to 16.8 s |
| The same reading alone, from its first to its last note, with a note scrolled beside it, iPhone and iPad, iOS 26.5, load 92 ([section 35](Snappiness-iPhone-and-iPad-todo.md)) | 16.3 to 16.4 s | 7.6 to 13.5 s |
| The same, iOS 27.2, load 346 to 367 | 16.2 to 17.7 s | 8.4 to 9.0 s |
| A save's longest wait while 5,000 notes that arrived from iCloud together are read, iPhone and iPad, iOS 26.5 and 27.2, load 92 to 367 before and 56 to 267 now ([section 30](Snappiness-iPhone-and-iPad-todo.md)) | 14.0 to 17.9 s | 0.34 to 0.45 s |
| The Backlinks panel of a note with 200 links to it, main thread, iPhone and iPad, iOS 27.2, load 346 to 367 ([section 31](Snappiness-iPhone-and-iPad-todo.md)) | 536 to 550 ms | 149 to 153 ms |
| Every folder for Move to…, 340 folders with 32,000 files, iPhone and iPad, iOS 26.5 and 27.2, load 92 to 367 ([section 32](Snappiness-iPhone-and-iPad-todo.md)) | 160 to 185 ms | 41 to 58 ms |
| Copying 3 separate runs of pages before they are deleted, a written notebook of 60 pages, on the Mac, load 15 ([section 33](Snappiness-iPhone-and-iPad-todo.md)) | 8.9 to 9.2 s | 3.9 to 4.0 s |
| The same, 30 separate pages | 143 and 156 s | 16.4 and 16.5 s |
| Opening a scan of 150 pages (73 MB), in the background before its first page, iPhone and iPad, iOS 26.5, load 92 before and 56 now ([section 34](Snappiness-iPhone-and-iPad-todo.md)) | 344 to 511 ms | 148 to 165 ms |
| The same, iOS 27.2, load 346 to 367 before and 267 now | 469 to 515 ms | 191 to 211 ms |
| The same with a notebook of 15,000 strokes, iOS 26.5, load 92 before and 56 now | 270 to 294 ms | 195 to 250 ms |
| The same with that notebook, iOS 27.2, load 346 to 367 before and 267 now | 316 to 368 ms | 206 to 259 ms |
| Moving 400 handwritten strokes in a PDF with the lasso, main thread, iPhone and iPad, iOS 27.2 (no change on iOS 26.5), load 647 ([section 36](Snappiness-iPhone-and-iPad-todo.md)) | 240 and 258 ms | 179 and 210 ms |
| Recoloring them, the same way | 230 and 226 ms | 170 and 168 ms |
| Making the ink of 30 written pages for a save, in the background, before the file is written, iOS 27.2, load 647 | 3.6 to 4.0 s | 2.5 to 2.8 s |
| A pause in the writing of a drawing with 4,000 strokes: finding its monoline strokes for the draft, main thread, iPhone and iPad, iOS 26.5, load 95 ([section 37](Snappiness-iPhone-and-iPad-todo.md)) | 1,084 and 1,024 ms | 0.5 and 0.4 ms |
| The same, iOS 27.2, load 716 to 732 | 1,447 and 1,429 ms | 0.7 and 0.7 ms |
| Copying 400 strokes with the lasso, main thread, iPhone and iPad, iOS 26.5, load 95 ([section 38](Snappiness-iPhone-and-iPad-todo.md)) | 138 and 135 ms | 11 and 10 ms |
| The same, iOS 27.2, load 716 to 732 | 169 and 170 ms | 20 and 20 ms |
| Finding out whether there are templates as the quick switcher opens, 100 templates, main thread, iPhone, iOS 26.5 and 27.2, load 95 and 716 ([section 39](Snappiness-iPhone-and-iPad-todo.md)) | 12 and 13 ms | 0.3 and 0.4 ms |
| A note of 21 pages to PDF, iPhone and iPad, iOS 26.5, load 199 to 207 ([section 40](Snappiness-iPhone-and-iPad-todo.md)) | 1,889 and 1,768 ms | 1,076 and 1,081 ms |
| The same, iOS 27.2, load 290 | 1,749 and 1,728 ms | 1,084 and 1,080 ms |
| Deleting a folder of 500 notes, until it is gone, iPhone and iPad, iOS 27.2, load 83 and 267 ([section 41](Snappiness-iPhone-and-iPad-todo.md)) | 6.3 and 6.1 s | 1.3 and 1.5 s |
| The same, iOS 26.5, load 197 and 62 | 6.4 and 6.6 s | 1.5 and 1.7 s |
| Deleting a folder of 50 notes, iPhone and iPad, iOS 27.2 | 647 and 819 ms | 153 and 237 ms |
| A letter in the map's filter, 5,000 notes to 1,667, longest frame, iPhone and iPad, iOS 26.5, load 15 to 128 ([section 44](Snappiness-iPhone-and-iPad-todo.md)) | 262 and 661 ms | 126 and 293 ms |
| The same, iOS 27.2 | 154 and 243 ms | 127 and 167 ms |
| A 12-megapixel photo opened from a note of several pictures, iPhone (iOS 27.2, load 416 before and 128 now) and iPad (iOS 26.5, load 244 and 38) ([section 42](Snappiness-iPhone-and-iPad-todo.md)) | 94 to 115 and 92 to 117 ms | 74 to 78 and 48 to 50 ms |
| Renaming a note that a closed PDF of 300 written pages links to, main thread, iPhone (iOS 27.2, load 416) and iPad (iOS 26.5, load 244) ([section 43](Snappiness-iPhone-and-iPad-todo.md)) | 948 and 1,073 ms | not on the main thread |
| Making the PDF of a 6-page scan with its words, iPhone and iPad, iOS 27.2, load 61 and 298 ([section 45](Snappiness-iPhone-and-iPad-todo.md)) | 14.0 and 14.9 s | 7.6 and 8.4 s |
| The same, iOS 26.5, load 436 and 817 | 23.7 and 24.4 s | 14.1 and 13.8 s |
| Saving a drawing of 4,000 strokes kept as PDF, iPhone and iPad, iOS 27.2, load 190 and 93 ([section 46](Snappiness-iPhone-and-iPad-todo.md)) | 2.0 and 2.1 s | 1.3 and 1.3 s |
| The same, iOS 26.5, load 110 and 169 | 1.5 and 1.6 s | 1.0 and 1.0 s |
| Share… on a note until its choices show, with an unsaved change in a PDF of 60 written pages, iPhone and iPad, iOS 27.2, load 64 and 33 ([section 47](Snappiness-iPhone-and-iPad-todo.md)) | 2.9 and 3.1 s | 3 and 2 ms |
| The same, iOS 26.5, load 52 and 41 | 3.6 and 4.3 s | 3 and 2 ms |
| Renaming a property in 200 notes, iPhone and iPad, iOS 27.2, load 64 and 33 ([section 48](Snappiness-iPhone-and-iPad-todo.md)) | 2.3 and 3.0 s | 1.0 and 1.7 s |
| The same, iOS 26.5, load 52 and 41 | 2.5 and 2.3 s | 1.3 and 1.2 s |
| Importing 100 files of 200 KB, iPhone and iPad, iOS 27.2, load 64 and 33 ([section 49](Snappiness-iPhone-and-iPad-todo.md)) | 1.1 and 1.5 s | 0.6 and 1.0 s |
| The same, iOS 26.5, load 52 and 41 | 1.2 and 1.2 s | 0.8 and 0.7 s |
| A note moved, with links to it in 200 notes, until they are written, iPhone and iPad, iOS 27.2, load 97 and 114 ([section 50](Snappiness-iPhone-and-iPad-todo.md)) | 0.90 and 1.3 s | 0.35 and 0.54 s |
| The same, iOS 26.5, load 105 and 174 | 0.85 and 1.3 s | 0.36 and 0.48 s |
| Renaming a property in 1,000 notes, iPhone and iPad, iOS 27.2, load 97 and 114 (sections 48 and 50) | 14.9 and 15.7 s | 3.7 and 5.2 s |
| The same, iOS 26.5, load 105 and 174 | 11.9 and 12.5 s | 3.1 and 4.1 s |
| Two PDFs of 400 pages with links dropped on a PDF's page list, the longest the app stood still, iPhone and iPad, iOS 27.2, load 103 to 130 before and 179 to 489 now ([section 51](Snappiness-iPhone-and-iPad-todo.md)) | 2.1 and 2.1 s | 286 and 258 ms |
| The same, iOS 26.5 | 4.4 and 2.5 s | 341 and 308 ms |
| 100 notes deleted in a folder of 3,000, iPhone and iPad, iOS 27.2, load 211 and 234 ([section 52](Snappiness-iPhone-and-iPad-todo.md)) | 1.5 and 1.5 s | 1.3 and 1.2 s |
| The same, iOS 26.5, load 214 and 93 | 2.5 and 1.7 s | 1.2 and 1.1 s |
| Make a Copy of 60 notes, iPhone and iPad, iOS 27.2, load 164 to 767 ([section 52](Snappiness-iPhone-and-iPad-todo.md)) | 766 and 779 ms | 493 and 489 ms |
| The same, iOS 26.5 | 743 and 761 ms | 526 and 519 ms |
| Duplicating the 1,000 cards of a canvas, iPhone and iPad, iOS 27.2, load 103 to 130 before and 211 to 234 now ([section 53](Snappiness-iPhone-and-iPad-todo.md)) | 230 and 284 ms | 14 and 14 ms |
| The same, iOS 26.5, load 103 to 130 before and 93 to 214 now | 291 and 226 ms | 14 and 14 ms |
| The template of 40 written pages changed, iPhone and iPad, iOS 27.2, load 211 and 234 ([section 54](Snappiness-iPhone-and-iPad-todo.md)) | 10.9 and 10.5 s | 5.1 and 5.0 s |
| The same, iOS 26.5, load 214 and 93 | 16.2 and 16.9 s | 5.8 and 5.6 s |
| 300 notes brought in from another app, iPhone and iPad, iOS 27.2, load 179 and 379 ([section 55](Snappiness-iPhone-and-iPad-todo.md)) | 2.7 and 2.6 s | 1.2 and 1.3 s |
| The same, iOS 26.5, load 489 and 283 | 2.7 and 2.6 s | 1.4 and 1.4 s |
| A scroll step with a picture selected on a PDF page of three photos of 3.6 MB, main thread, iPhone and iPad, iOS 26.5 and 27.2, load 219 to 770 before and 95 to 144 now ([section 56](Snappiness-iPhone-and-iPad-todo.md)) | 8.2 to 8.9 ms | under 0.1 ms |
| A letter in the search of 3,000 community plugins, main thread, iPhone and iPad, iOS 26.5 and 27.2, load 219 to 770 before and 95 to 116 now ([section 57](Snappiness-iPhone-and-iPad-todo.md)) | 18 to 20 ms | 0 to 0.7 ms |
| Closing 61 tabs with Close All Tabs, the same way ([section 58](Snappiness-iPhone-and-iPad-todo.md)) | 22 to 33 ms | 0 to 2 ms |
| Moving 20 objects together on a PDF page with 2,000 strokes, main thread, iPhone and iPad, iOS 27.2, load 49 to 144 before and 63 to 83 now ([section 59](Snappiness-iPhone-and-iPad-todo.md)) | 250 and 346 ms | 64 and 67 ms |
| The same, iOS 26.5 | 257 and 182 ms | 39 and 35 ms |
| Undoing that, iOS 27.2 | 225 and 330 ms | 54 and 52 ms |
| Recoloring 20 shapes on a PDF page, iOS 27.2 | 221 and 304 ms | 25 and 24 ms |
| The longest stop while a finger throws the file list half a second after Home, iPhone, iOS 26.5 and 27.2, load 97 before and 57 to 62 now ([bug hunt, section 82](Bug-hunt-todo.md)) | 50 to 113 ms | 31 to 33 ms |

The start is counted from the app's own first step. The loading of the system's libraries comes before it, and in a simulator that says nothing about a device.

## Mac

| What | Before | Now |
| --- | --- | --- |
| The first window, with a vault and a note open ([section 5](Snappiness-iPhone-and-iPad-todo.md)) | 499 ms | 460 ms |
| From the first window to the last note, first launch ([section 1](Snappiness-Mac-todo.md)) | 701 ms | 536 ms |
| Opening a PDF ([section 5](Snappiness-Mac-todo.md)) | 257 ms | 112 ms |
| Opening a canvas | 163 ms | 107 ms |
| Opening a note with formulas | 118 ms | 91 ms |
| Opening a split ([section 2](Snappiness-Mac-todo.md)) | 142 ms | 99 ms |
| Closing a split | 186 ms | 122 ms |
| Laying out the first key after a switch of the view, 5,000 lines ([section 7](Vault-index-speed-todo.md)) | 33 to 39 ms | 16 to 18 ms |
| Memory at rest, a vault and a note open: menus made after the window ([section 4](Snappiness-Mac-todo.md)) | 104.0 MB | 95.6 MB |
| The same: formulas without the graphics renderer ([section 6](Snappiness-Mac-todo.md)) | 92.8 MB | 79.5 MB |
| Highest memory while starting with a note of formulas | 295.0 MB | 83.9 MB |
| Installed size of the app ([App size](App-size-todo.md)) | 63 MB | 55.4 MB |
| Program of the app, its interface code compiled for size ([section 3](App-size-todo.md)) | 53.2 MB | 49.6 MB |
| Scrolling a note full of formulas in Reading, a frame, median ([section 7](Snappiness-Mac-todo.md)) | 36 ms | 6 ms |
| The same, the longest frame | 66 ms | 11 ms |
| Resizing a window over that note, a frame, median ([section 10](Snappiness-Mac-todo.md)) | 66 ms | 24 ms |
| Scrolling down that note for the first time, the longest frame | 88 ms | 46 ms |
| Scrolling Graphite's README in Reading, the longest frame | 277 ms | 167 ms |
| Scrolling back to a long table in Reading, the longest frame ([section 11](Snappiness-Mac-todo.md)) | 145 ms | 47 ms |
| Scrolling a long lecture in Reading, the main thread's processor time | 1,650 ms | 811 ms |
| A further letter in the Files filter that leaves the same rows, 30,000 files ([section 8](Snappiness-Mac-todo.md)) | 63 ms | 5 ms |
| A letter there that leaves fewer rows | 36 ms | 29 ms |
| From the start of the app to a note a key can be typed in ([section 9](Snappiness-Mac-todo.md)) | 779 ms | 683 ms |
| Starting with a note in front, processor instructions up to the first window ([section 12](Snappiness-Mac-todo.md)) | 5.19 billion | 4.83 billion |
| Starting with a note in front until its text is there, a small and a large vault ([section 13](Snappiness-Mac-todo.md)) | 714 and 708 ms | 661 and 640 ms |
| Starting with a note in front, the longest stop of the main thread after its text ([section 19](Snappiness-Mac-todo.md)) | 151 ms | 117 ms |
| The same start until the text is there, the toolbar's buttons after it, on a loaded Mac ([section 14](Snappiness-Mac-todo.md)) | 993 and 1,190 ms | 812 and 1,019 ms |
| From Files to Tags in the sidebar, 3,174 tags, on a loaded Mac ([section 16](Snappiness-Mac-todo.md)) | 243 ms | 84 ms |
| Starting with a note in front until its text is there, a small and a large vault, on a quiet Mac ([section 18](Snappiness-Mac-todo.md)) | 600 and 581 ms | 584 and 576 ms |
| A note in a new window until its text is there, a small and a large vault ([section 17](Snappiness-Mac-todo.md)) | 369 and 674 ms | 282 and 219 ms |
| A note on a new side of the window until its text is there, on a loaded Mac ([section 17](Snappiness-Mac-todo.md)) | 264 ms | 184 ms |
| Back from Tags to Files, three folders open with 1,194 rows | 261 ms | 50 ms |
| Starting with a small and a large vault, memory once the start has settled ([section 13](Snappiness-Mac-todo.md)) | 83 and 86 MB | 80 and 82 MB |
| Starting with a note in front until everything rests, the main thread's processor time | 803 ms | 757 ms |
| Asking whether 1,000 files outside iCloud are on the disk, as a first scan does, load about 130 ([section 26](Snappiness-iPhone-and-iPad-todo.md)) | 52 to 69 ms | 4 to 6 ms |
| The library: a folder of 900 files until its tiles are there, and until every picture on screen is ([section 20](Snappiness-Mac-todo.md)) | 134 and 626 ms | 34 and 121 ms |
| The same for a folder of 14 files | 70 and 159 ms | 20 and 48 ms |
| Scrolling the folder of 900 files, the longest frame | 50 to 99 ms | 9 to 12 ms |
| The same, frames over 16 ms, of 120 | 47 to 79 | none |

## Every device: the index, search and typing

Measured on the Mac. The iPhone and the iPad run the same code.

| What | Before | Now |
| --- | --- | --- |
| Reading 8,000 notes for the first time, first step ([section 3](Vault-index-speed-todo.md)) | 9.6 and 10.1 s | 3.1 and 3.3 s |
| The same, second step, timed on another day's load | 2.9 to 3.3 s | 2.2 to 2.4 s |
| Search in 100,000 notes, a word no note has ([section 5](Vault-index-speed-todo.md)) | 20.7 ms | 4.0 ms |
| A phrase few notes have | 29.6 ms | 5.4 ms |
| `line:` with two words | 34.4 to 34.6 ms | 10.1 to 10.5 ms |
| A regular expression with a fixed run of letters, such as `/Lecture 9\d+/` | 721 ms | 102 ms |
| Quick switcher in 100,000 notes, one letter | 29.3 ms | 12.9 ms |
| The names above the results of the phone's search, a word in 30,000 names ([section 5](Vault-index-speed-todo.md)) | 10 to 15 ms, with accents 37 to 78 ms | 0.1 ms |
| Links into a note, 32,000 notes ([section 1](Vault-index-speed-todo.md)) | 17 and 24 ms | 0.2 ms |
| Every nested tag with its count | 108 and 127 ms | 25 and 27 ms |
| The graph's links read ([sections 1 and 3](Vault-index-speed-todo.md)) | 1,632 and 2,010 ms | 280 and 330 ms |
| The graph shown with its tags | 175 to 197 ms | 1 ms |
| A folder of 32,000 notes sorted by name | 180 ms | 24 ms |
| A note's 14 bases loaded for the first time ([Bases, section 2](Bases-speed-todo.md)) | 1,471 and 2,406 ms | 781 and 789 ms |
| A base filtered by a part of the file's name, 32,000 notes | 622 and 642 ms | 8 ms |
| A base that lists every file as a table, 32,000 notes, load 23 to 27 ([Bases, section 6](Bases-speed-todo.md)) | 141 ms | 111 ms |
| The same in groups | 207 ms | 157 ms |
| A gallery of 100 cards inside a note, computed as the note is opened, 68,000 files ([Bases, section 4](Bases-speed-todo.md)) | 139 and 164 ms | 13 ms |
| 40 covers of a gallery whose photos are only in iCloud, until all are here, measured outside the app | 28.7 s | 7.5 s |
| The same, the first cover | 11.7 s | 1.6 s |
| A letter in a list item with math or code, 112,000 characters, the scan of the note ([section 2](Vault-index-speed-todo.md)) | 5.8 ms | 0.02 ms |
| Finding the letter just typed in a note of 186,000 characters open in a second place ([section 7](Vault-index-speed-todo.md)) | 2.4 ms, with accents 8.5 ms | 0.09 ms, with accents 0.2 ms |
| The same for a list numbered anew, a block moved by its handle or a plugin's change | 1.6 to 7.8 ms | 0.03 to 0.2 ms |
| Finding the downloaded videos among 70,000 files, at each return to the app with Offload Watched Videos on, not counting iCloud's answers ([section 8](Vault-index-speed-todo.md)) | 3.3 to 3.7 s | 0.4 s |
| Saves of a note's text, with four properties in it, that made the graph and the lists of tags and properties load again ([section 65](Bug-hunt-todo.md)) | 3 of 20 | none of 20 |
| 4,000 notes whose dates alone changed, as after a sync ([section 68](Bug-hunt-todo.md)) | 1.27 s | 0.73 s |
| Written to the disk by that | 179 MB | 1 MB |
| Written to the disk as 1,500 long notes with 52 MB of text arrive from iCloud | 713 MB | 472 MB |
| Written to the disk to save a pen stroke in a PDF of 6.4 MB | 13.0 MB | 6.5 MB |

A sync that only marks files, without changing them, no longer has the sidebars, bases and search panels read again ([section 8](Vault-index-speed-todo.md)). The panels of a closed right sidebar no longer read the note at each letter ([section 6](Snappiness-iPhone-and-iPad-todo.md)).

## Large notes and lists, measured in a debug build

Found and repaired in the Mac bug hunt ([Bug hunt, sections 49 to 51](Bug-hunt-todo.md)). A debug build on a busy Mac: these rows compare before with after and are not the app's own times. The iPhone and the iPad run the same code, except for the two rows of the Mac's file list.

| What | Before | Now |
| --- | --- | --- |
| Opening a note with a table of 1,000 rows in Live Preview | 3.5 to 8.5 s | 0.47 s |
| The same, 3,000 rows | 32 s | 1.2 s |
| Showing a changed cell of a table of 1,000 rows | 1.7 s | 0.38 s |
| An indented list of 4,000 items above a line of dashes | 2 s | 0.02 s |
| Searching a common word in a note that is one line of 8,000 words | 1 s | 0.03 s |
| Unlinked mentions of a note with 8,000 brackets or comments never closed | 0.5 to 9.8 s | 0.003 s |
| A letter in the Files filter, 30,000 notes in 1,000 folders, Mac | 208 to 569 ms | 52 to 155 ms |
| Memory added by 60 changes of that filter, Mac | 18 MB | 3 MB |

Notes, bases and diagrams leave memory when their tab is closed. Before, each note read took about 1.3 MB for 5,000 lines and each base 3.6 MB for 3,500 rows until the app quit.

## What got slower with it

- Numbering a list anew when its numbers get a digit longer also moves the lines under each item: 739 ms for 16,000 lines under one item in a debug build, before 155.
- The first frame of a start comes 0.1 to 0.3 seconds later on the iPhone and the iPad in five of six cases. It now holds the vault, where it was an empty window before.
- On an iPad held upright the first frame of a start comes after 652 ms, before 478 ([section 25](Snappiness-iPhone-and-iPad-todo.md)). It now holds the note, where it was an empty page before, and the note is there 242 ms sooner.
- Emptying the Files filter after a name that kept few files or none takes 0.08 to 0.17 seconds, before 0.05 to 0.10. How much of that is the Mac's load is not known.
- On a canvas of text cards more frames come one or two sixtieths of a second late, in place of one long stop.
- An `OR` search with one word that every note has takes 10.9 ms, before 7.9.
- A regular expression without a fixed run of letters, such as `/\d+/`, takes as long as before.
- The Mac app was 53.4 MB on 2026-12-23 and has grown since with what was added.
- The first letter in the Mac's Files filter, and clearing the field after a name nothing has, take 4 to 5 % more instructions, in no more time.
- The highest memory while the Mac app starts is 1 MB higher.
- Saving a PDF of up to 32 MB takes more memory for that moment, 31 MB for one of 17 MB.
- Scrolling up from a long table in Reading takes 3 % more instructions on the Mac, in no more time.
- The program of the iPhone and iPad app is 0.1 MB larger with types asked for directly, and the Mac app takes about 1 MB more memory at rest with a large vault.
- A gallery that runs again at once, with nothing changed, takes 12 to 13 ms, before 9 to 11.
- The first search after the Mac app starts stops the main thread for 72 ms in its longest stretch, before 62, and the first Tags panel for 58 ms, before 52. Later ones take the same work as before.
- At a start of the Mac app the note is there for about 0.2 seconds without the toolbar's buttons for it. Before, neither was there.

## Not established

- Any of this on an iPhone or an iPad itself, or in a vault kept in iCloud.

## Checked and level

Typing and scrolling on the Mac in 5387b288 against 33e2b039, the version before the 164 repairs of the Mac bug hunt. Under load a typing frame had looked slower, 6.6 ms (5.6 to 11.4) against 5.9 (3.8 to 22.7). The instructions, which the load hardly changes, show the same work. Millions of instructions in `testOpeningScrollingAndTypingInALongNote`, Release, medians of three passages, one run of each version on 2026-12-24:

| What | 33e2b039 | 5387b288 |
| --- | --- | --- |
| Typing in plain text | 3,388 | 3,395 |
| Typing in a list item | 1,713 | 1,686 |
| Typing in a callout | 926 | 919 |
| Scrolling down a long note | 14,305 | 14,496 |
| Scrolling back up | 10,216 | 10,352 |

Timed on a quiet Mac the same day (load 7 to 14, nine passages of each in turns), the median frame and its range:

| What | 33e2b039 | 5387b288 |
| --- | --- | --- |
| Typing in plain text | 3.8 ms (3.2 to 4.4) | 3.6 ms (3.1 to 4.1) |
| Typing in a list item | 5.2 ms (4.3 to 5.9) | 5.0 ms (4.5 to 5.4) |
| Typing in a callout | 4.9 ms (4.4 to 5.7) | 5.1 ms (4.2 to 5.7) |
| Scrolling a long note | 12.1 ms (11.2 to 13.7) | 12.3 ms (11.3 to 13.7) |
