# Memory and speed on the iPad: TODO

Created: 2026-12-18.

Status: baseline measured 2026-12-18 (below); sections 1 to 9 done, section 10 open. One GitHub issue per finding, opened and closed once the fix is on main, label `memory-and-speed` and `ipad`.

## Request

2026-12-18: the app uses "ridiculous" amounts of memory; make it use far less memory, run faster and feel smoother (Pencil ink and scrolling above all), at least 5x better overall. The iPhone, the iPad and the Mac each have a file; this is the iPad's: PencilKit and ink, PDFs and their page pictures, thumbnails and tiles, the canvas board, notebooks, drawings in notes, split panes and windows. Ink quality and correctness are never traded for memory.

## How it is measured

- A Release build on a simulator of its own (iPad Pro 13-inch (M5), iOS 27.2), with a generated vault: the release test vault (`Tests/ReleaseVault`, no person's notes, no audio or video) plus generated lecture PDFs of 60, 150 and 300 pages with Graphite ink and highlights, a 100-page handwritten notebook, a note embedding eight densely written PDFs and a note of twelve large drawings, all written by Graphite's own ink writers (`DenseHandwritingNotebook`, `GraphitePNG`).
- `footprint <pid>` (phys_footprint, what iOS holds against the app's memory limit) and its categories; `vmmap` and `heap` to name what holds it; the reference tree of `leaks --traceTree` for what keeps an object alive.
- Nothing reads the app's accessibility while a PDF is measured: PDFKit's accessibility parses every page of the document it is asked about (a measurement that read it once held 352 MB more), so screens are looked at by screenshots (`xcrun simctl io <device> screenshot`).
- In the simulator, pictures drawn by the GPU (PencilKit's tiles, layers' backing stores) live in the simulator's host processes, not the app: heap numbers (Malloc, Untagged) are what the iPad's would be, picture memory is a lower bound. The Mac was under heavy load from other simulators while measuring (load average 250 to 975), so times are not compared across runs.

### Baseline (main 82b8d378, 2026-12-18)

| Moment | Footprint |
| --- | --- |
| Launched, no file open | 47 MB |
| A densely written page open (`PDFs/Dense formula sheet.pdf`, 1,500 strokes) | 120 MB |
| That PDF's tab closed | 119 MB |
| `PDFs/Written in Graphite.pdf` open (4 pages, light ink, text boxes, pictures) | 100 MB |

Opening peaks (`vmmap`'s peak footprint, the app relaunched on a small note before each open; the first open of a file also indexes it, so the second is given):

| PDF opened | Peak | Settled |
| --- | --- | --- |
| `PDFs/Slides 60 pages.pdf` (19 MB) | 221 MB | about 100 MB |
| `PDFs/Textbook 150 pages.pdf` (48 MB) | 249 MB | about 110 MB |
| `PDFs/Lecture 300 pages.pdf` (330 pages, 97 MB) | 420 MB | 122 MB |

At the lecture's peak, `malloc_history -highWaterMark` named 238 MB of 392 MB live as `PDFFormFieldPages` reading every page's dictionaries, 97 MB as `FileRevision.read` and 123 MB as PDFKit's own form detection (below).

## 1. A PDF whose tab closes stays in memory

Issue: [#442](https://github.com/Graphite-Note/Graphite/issues/442) (closed)

- [x] Done 2026-12-18: closing a PDF's tab let go of the PDFs no tab holds (`keepOnlyTheViewsOfOpenPDFs`) before SwiftUI took the PDF's view down; taking it down then kept the view in `HiddenPDFViews`, with its coordinator, every page's canvas, every annotation and the second copy of the file that the combined-ink pictures draw from, until another PDF was left or a memory warning came. Found by `leaks --traceTree` on the closed PDF's `PDFDocument`: `HiddenPDFViews.keptViews` → `PDFAnnotationCoordinator` → `PDFCombinedInkPictures` → `PDFPageInkRenderer.SeparateCopy`. The same happened to a hidden tab's PDF let go beyond the limit (PDF-13). `HiddenPDFViews` now remembers the sessions the tabs held at its last `keepOnly`; a session a tab held and none holds any more is not kept again (it is open again once a tab holds it again). Test: `PDFTabSwitchHostedTests.testAPDFWhoseTabClosesIsNotKept`. Checked in a Release build in the simulator: after the dense page's tab closes, `heap` finds no `PDFDocument`, `PDFAnnotationCoordinator` or `PDFPageCanvasView`, and the footprint falls from 136.6 MB to 105.5 MB (it stayed at 119 MB before). The hosted test passes on an iPad Pro 13-inch (M5) simulator (iOS 27.2) and fails with the earlier `HiddenPDFViews`.

## 2. Opening a PDF reads every page's dictionaries for form fields

Issue: [#443](https://github.com/Graphite-Note/Graphite/issues/443) (closed)

- [x] Done 2026-12-18: `PDFFormFieldPages.pageNumbers(at:)`, which finds the pages whose fields are made read-only, opened the whole file as one `CGPDFDocument` and read every page's `/Annots`: CoreGraphics keeps every page and object it parsed until the document goes, 238 MB in 5.25 million allocations for the 330-page lecture, all of it at the opening's peak. It now maps the file and first looks for the bytes `/Widget` and `/ObjStm` (a field's annotation names its subtype `/Widget`, which an object stream may compress): a file with neither holds no field and is not read page by page. A file that may hold one is read 16 pages to a `CGPDFDocument`, which goes before the next 16 are read. Tests: `PDFFormFieldPagesTests` (5: a file naming no widget is not read page by page; fields are found on every part of a long file read 16 pages at a time). Opening peak in the simulator: lecture 420 MB → 218 MB, textbook 249 MB → 213 MB; settled 98 MB.

### Left at the opening's peak

- `FileRevision.read`: section 5.
- PDFKit's own form detection, about 123 MB: section 6.
- Making each shown page's canvas (`PDFPageCanvasView`, 24.6 MB) and `PDFShownDocument` (11 MB).

## 3. A PDF view built again by the health monitor opened at the first page

Issue: [#444](https://github.com/Graphite-Note/Graphite/issues/444) (closed)

- [x] Done 2026-12-18. Found while scrolling the 330-page lecture in the simulator: five quick flicks the simulator sent too fast to scroll made the health monitor write `PDFStoppedTakingTouches` and build the PDF's view again, as it should; the new view showed the first page while the title said page 4, and opening it again took the peak from 238 MB to 306 MB. `PDFSession.viewGeneration` makes SwiftUI build the new view before it takes the old one down, and the old view keeps its place only as it is taken down, so the new view found none. `rebuildViewAfterRecordingInk` now keeps the place (`PDFSessionViewer.placeToRemember`) before the view is built again. Test: `PDFTabSwitchHostedTests.testAPDFViewBuiltAgainComesBackAtItsPage` (passes in the simulator). Not yet seen again in the app with fast flicks.

## 4. A PDF opened again in its tab builds a new view

Issue: [#446](https://github.com/Graphite-Note/Graphite/issues/446) (closed)

- [x] Done 2026-12-19: `PDFTabSwitchHostedTests.testAPDFOpenedAgainInItsTabIsNotReadAgain` failed on main (iPad Pro 13-inch (M5) simulator, iOS 27.2, 2026-12-18): another file opened in a PDF's tab, then the PDF again, reused the session but built a new view, so its pages were laid out and drawn and its ink decoded again. A tab's side has one `PDFSessionViewer` for every file it shows; the other file's view is made before the PDF's view goes, and `makeCoordinator` and `makeUIView` make it the viewer's view, so `GraphitePDFView.dismantleUIView` took the PDF's view for an older view of the same PDF and detached it instead of keeping it. A view whose side now shows another file is the PDF's newest there and is kept (`HiddenPDFViews`, at most one, as before); only a side still showing the PDF keeps the view's place. The PDF opened again shows its kept view, with no page drawn or ink decoded again; that view is the one hidden PDF view the window already allowed for. Tests: the four of `PDFTabSwitchHostedTests` pass, with `PDFInkSafetyTests`, `PDFLinkFollowingTests`, `PDFUndoAcrossTabsHostedTests`, `PDFCanvasShownAgainTests` and `PDFGestureWinsTests` (simulator, 2026-12-19).

## 5. Reading a file's revision holds the whole file

Issue: [#449](https://github.com/Graphite-Note/Graphite/issues/449) (closed)

- [x] Done 2026-12-19: `FileRevision.read` (GraphiteCore) hashes a file a megabyte at a time; `FileHandle.read(upToCount:)` returns each part autoreleased, and the parts stayed until the caller's autorelease pool drained, after the read returned: as much memory as the file. `malloc_history -highWaterMark` named it at the opening of the 330-page lecture: 93 allocations, 96.7 MB. Each part is now let go in an autorelease pool of its own. All 8 callers read through this one function: opening a PDF, saving a PDF and checking it changed on disk, the whole-or-nothing writer's staging and replacement checks, a community plugin's write, large files of the vault and unsaved drafts. Tests: `FileRevisionReadTests` (3: a file of several parts and files of one part and of no bytes have the revision of their bytes; reading a 48 MB file inside an undrained pool leaves memory in use under 4 MB larger). The same measurement outside Graphite: 48 MB held after the read before, 0 MB after. In the Release app on the simulator (2026-12-19), the high water mark at the lecture's opening holds no part of the read (237.9 MB live in all, 392.3 MB before sections 1 and 5); the footprint sampled every 0.3 s while the lecture opens peaks at 266 MB, 495 MB before sections 1 to 5. The PDF page analysis left at that peak stays on the iPad and the iPhone: the Mac's change (`MacPDFPageAnalysis`) covers the Mac only.

## 6. PDFKit analyses every page shown in a PDF's tab

Issue: [#450](https://github.com/Graphite-Note/Graphite/issues/450) (closed)

- [x] Done 2026-12-19: every `PDFView` analyses the pages it shows with Vision (Live Text in pictures, fields in flat forms), and on the iPad its form detector, a CoreML model run through Espresso, held about 140 MB of the 238 MB high water mark at the 330-page lecture's opening (`malloc_history`, stacks through PDFKit's page analyser, TextRecognition or Espresso). Decided 2026-12-19 for every platform: off for PDFs with their own text, on for scans, and Settings › General › Live Text in Every PDF turns it on for every PDF. The Mac had it from 56bfc23a; its `MacPDFPageAnalysis` is now `PDFPageAnalysis` on every platform, owned on the iPad and the iPhone by `PDFAnnotationCoordinator` (made in `GraphitePDFView.makeUIView` before the document is set, kept with a hidden tab's view, stopped when the view goes), and `updateUIView` passes the switch to open tabs. The Settings row shows on iOS too. Found while measuring: a PDF counted as a scan if any of the 8 pages read had no text, and the generated lecture has a picture as a whole page among them, as lecture slides often have; a PDF is now a scan when at least half the pages read have no text. Before → after in the Release app on the simulator, the same build with the switch on (as before) and off (the default), two runs each: the lecture's opening peak 209 → 98 MB, the 150-page textbook's 207 → 94 MB, settled footprint about 89 → 86 MB; a one-page scan still turns the analysis on (its text recognised and selectable). Tests: `PDFViewDocumentAnalysisTests` (9, among them slides with one picture page have their text and half picture pages are a scan), `PDFEmbedDocumentAnalysisHostedTests` (2: a typed PDF's tab is not analysed until the switch is turned on, and stops when it is turned off; a scan's tab is analysed), `PDFTabSwitchHostedTests` (4). Checked in the simulator: the switch in Settings › General on the iPad.

## 7. The renderer of a page's ink pictures keeps every stroke it read

Issue: [#461](https://github.com/Graphite-Note/Graphite/issues/461) (closed)

- [x] Done 2026-12-19: `PDFPageInkRenderer` draws a combined ink group's picture (and a thumbnail's ink, and on the Mac a page's ink layer) from a PDF document of its own, read from the file as it opened and opened again every 16 pages; PDFKit keeps every annotation of each page it has read, and the document stayed as long as its PDF's view. In a note of 8 densely written one-page PDFs (8 copies of a page of 6,000 strokes in Graphite's groups), `malloc_history` of the settled app named its largest live allocations there: 38.6 MB in 656,614 allocations under `PDFPageInkRenderer.draw(_:from:)`, the page's annotations read to find the group's strokes. The renderer now lets go of its document 3 s after its last picture (`idleTimeBeforeLettingGo`, timed by an injected `ApplicationClock`), on the main thread as before, and opens the file again for the next picture; a picture drawn meanwhile keeps it. The pictures already shown stay. Before → after in the Release app on the simulator, the note settled: 153 to 168 MB → 128 to 135 MB. A note of 8 five-page PDFs whose ink has no Graphite groups (PDFs put together by other apps) stays at about 355 MB, as its strokes are PDFKit's annotations with a layer each; that is the next item. Tests: `PDFCombinedInkGroupTests.testTheRendererLetsGoOfItsCopyOfTheFileWhenIdleAndDrawsTheSamePictureAgain` (manual clock: kept 1 ms before the wait ends, let go at it, and the picture drawn again has the same pixels), the rest of `PDFCombinedInkGroupTests`, `MacPDFAnnotationSharpnessTests`, `PDFThumbnail*` and `MacPDFPageInk*` (29 in all); hosted `PDFCanvasShownAgainTests`, `PDFInkSafetyTests` and `PDFTabSwitchHostedTests`, 2 of 3 `DenseInkPageSmoothnessHostedTests` and 3 of 4 `PDFInkOnTheDeviceHostedTests` (simulator, 2026-12-19). `DenseInkPageSmoothnessHostedTests.testAPageLeavingTheScreenKeepsItsInkHiddenUntilItsCanvasIsLetGo` failed the same way on main without this change: it took a page's canvas whose stored ink was decoded but not yet drawn by PencilKit, while the page's ink annotations still showed (they stay shown until then since HUNT-425); it now waits for the drawing, and all three pass (simulator, 2026-12-19); the autosave timing test of `PDFInkOnTheDeviceHostedTests`, budgeted for the iPad itself, took 95 to 126 ms in one frame with the machine loaded by other builds.

## 8. Letting go of the ink renderer's copy of a PDF takes a frame

Issue: [#462](https://github.com/Graphite-Note/Graphite/issues/462)

- [x] Done 2026-12-19: since section 7 the renderer lets go of its document when idle. Freed whole on the main thread, as it was since HUNT-361, the document of a densely written notebook took a 300 to 338 ms frame in a Read-mode scroll (`PDFInkOnTheDeviceHostedTests.testScrollingADenseNotebookInReadModeFreezesNoFrameAsEachPagesInkIsRead`, the stall catcher's stack in `-[PDFDocument dealloc]` under `PDFPageInkRenderer.SeparateCopy`), at the idle let-go and at the reopen every 16 pages. Measured on the Mac with 9 pages of the notebook read: the whole copy freed on the main thread took 32 ms, its annotations alone 23 ms, and its document without them, on another thread, 10 ms without a warning. The renderer now takes out the annotations of the pages it drew, frees the document where it let go of it, and hands the annotations to `PDFAnnotationGradualRelease`, which frees 300 of them on the main queue every 4 ms, also while a scroll tracks. After: the Read-mode scroll's longest work of the main thread in one frame is 9 ms, no stall caught (the test's budget is 50 ms), and the other three `PDFInkOnTheDeviceHostedTests`, the three `DenseInkPageSmoothnessHostedTests` and the three `PDFCanvasShownAgainTests` pass (iPad Pro 13-inch (M5) simulator, iOS 27.2, 2026-12-19). Tests: `PDFAnnotationGradualReleaseTests` (1,000 annotations: none freed when handed over, at most 300 between two looks at the run loop, all freed), `PDFCombinedInkGroupTests`, `PDFThumbnail*`, `MacPDFPageInk*` and `MacPDFAnnotationSharpnessTests` (24 in all).

## 9. Other apps' ink keeps a layer for every stroke

Issue: [#465](https://github.com/Graphite-Note/Graphite/issues/465)

- [x] Done 2026-12-19: ink another app wrote (Apple's Markup writes one `/Ink` annotation a stroke) has no Graphite group, and only Graphite's groups were combined into one annotation (`PDFShownInkCombining`, HUNT-347), so PDFKit gave each of its strokes a layer of its own: in a 100-page notebook of 1,500 such strokes a page, 3,090 IOSurfaces and 49.5 MB of Core Animation's memory. Graphite never edits such strokes (the lasso, the erasers and the Mac's Draw tool only take Graphite's own ink), so a run of at least 64 of them that follow each other in a page's `/Annots` is now held by its first stroke too, which draws the run's picture in the page's overlay (`PDFShownInkCombining.OtherAppsInkRun`, found by the strokes' places among the page's ink without a group and checked against the page PDFKit read; a page read otherwise is shown stroke by stroke). The overlay draws over everything PDFKit draws on the page, so a run is combined only when nothing after it on the page is drawn by PDFKit (links, pop-ups and combined groups and runs may follow), and a stroke the file hides begins no run. The overlay now shows or hides each combined picture's layer by its own annotation's visibility, a hidden picture kept in its layer to be shown again without being drawn: it showed all of a page's pictures or none, so a page with a Graphite group under its canvas and another app's run would have shown the group's picture under the canvas too. Thumbnails drawn page by page and the lasso's picture of the page draw the shown runs. Saving, export and sharing replay edits on the file as read, one annotation per stroke. Before → after in the Release app on the simulator, the same build with the same strokes kept stroke by stroke by a mark after them on each page: the 100-page notebook opening peak 422 to 423 MB → 244 to 261 MB, settled 293 to 295 MB → 137 to 138 MB (the same notebook with Graphite's groups: 136.5 MB); the note of 8 five-page homework PDFs settled 348 MB → 102 to 103 MB, Core Animation 143.6 MB → 5.4 MB; the ink looked the same. Tests: `PDFOtherAppsInkCombiningTests` (7: a run of 200 strokes is one annotation drawing them as PDFKit does, two runs between links, a mark after a run and a short run after a long one keep them stroke by stroke, a hidden first stroke begins no run, a Graphite group and a run after it both combined with the group still editable, saving keeps every stroke), hosted `PDFOtherAppsInkHostedTests` (the overlay shows the run's picture and not the group under the canvas), with `PDFCombinedInkGroupTests` and the thumbnail, page ink layer, sharpness, stacking and duplication tests (61), and hosted `PDFInkOnTheDeviceHostedTests` (4), `DenseInkPageSmoothnessHostedTests` (3), `PDFCanvasShownAgainTests` (3), `PDFInkSafetyTests` (5) and `PDFTabSwitchHostedTests` (4), 20 hosted in all (iPad Pro 13-inch (M5) simulator, iOS 27.2, 2026-12-19). Not done: the Mac, which does not combine ink and draws only Graphite's ink in its page ink layers, keeps a layer per stroke of other apps' ink.

## 10. A PDF embed holds about three times the pixels it shows

Issue: [#466](https://github.com/Graphite-Note/Graphite/issues/466)

Measured 2026-12-19 in the Release app on the simulator (main 13fbc8c4), footprint settled and `vmmap`'s IOSurface regions (resident on a device):

| Note or file | Footprint | IOSurface |
| --- | --- | --- |
| A note without embeds | 63.7 MB | none |
| A note with one embed of `Written in Graphite.pdf` (4 pages, page 1 on screen) | 88.5 MB | 48.1 MB in 18 surfaces: 8 of 4.1 MB, 4 of 3.3 MB |
| The same embed 150 lines below the screen | 65.4 MB | none: an embed off screen is not built |
| `Written in Graphite.pdf` in a tab of its own | 100.5 MB | 61.6 MB in 31 surfaces: 8 of 4.1 MB, 15 of 1.7 MB |
| `Embeds/PDFs in every form` (11 embeds, 2 on screen) | 140 MB | 112 MB in 39 surfaces |
| `Homework/Homework 1` (8 PDF embeds) | 103 MB, peak 205 MB | 33 MB in 8 surfaces |

The embed shows about 1,060 × 880 points, 15 MB of pixels at the screen's scale, and holds 48 MB of surfaces.

Measured again 2026-12-21 in a Debug build of the tree on 9adc0267 (own iPad Pro 13-inch (M5) simulator, iOS 27.2, in portrait), with the layers of the running app listed by lldb: each layer's contents name their surface.

- [x] Name the 8 surfaces of 4.1 MB, in an embed and in a tab. Done 2026-12-21: they are PDFKit's page tiles (`PDFPageLayerTile`), 1,026 × 1,026 pixels each, 4 for the page on screen and 4 for the page after it, which PDFKit draws before it is scrolled to. In the embed the next page lies wholly below the embed's edge, so its 16.6 MB show nothing. The tiles have a fixed size: the page's 1,438 × 1,111 pixels (6.1 MB) take 4 tiles of 16.6 MB. PDFKit has no public setting for the tile's size or for drawing the next page ahead, and a page drawn only once it is scrolled to would show blank first, so both stay.
- [x] Name the embed's 4 surfaces of 3.3 MB. Done 2026-12-21: they are the PencilKit tiles (930 × 930 pixels) of the ink of the page on screen, not of pages off screen as supposed: the pages after it have a canvas each and no tile. Nothing off screen is there to let go of. In a tab of the same PDF, 10 of the smaller surfaces are the tiles of page 1's ink, and 5 (8.5 MB) those of page 4, which PDFKit had laid out below the screen.
- [x] Name what makes the opening peak of a note of 8 PDF embeds twice its settled footprint. Done 2026-12-21 on a made-up note of 8 copies of `Dense formula sheet.pdf` (1,500 strokes a page): peak 153 to 157 MB, settled 114 to 118 MB. Of the 181 MB live at the high-water mark (`malloc_history -highWaterMark`, which counts pictures and stacks too), 50.6 MB are `PDFPageInkRenderer.picture`, drawing the combined-ink pictures: 38 MB are the strokes PDFKit reads in the renderer's own copy of each PDF, which goes 3 s after the last picture (section 7), and 11 MB the pictures. The rest is 18 MB for the pages' canvases (15.6 MB of it PencilKit's drawing resources, made once), 13 MB PencilKit's cache of the strokes, 8 MB the index's first scan and 7 MB `PDFLoader`.
- [x] Measure two panes. Done 2026-12-21, each opened by itself after a relaunch:

  | Shown | Footprint | Peak | IOSurface |
  | --- | --- | --- | --- |
  | `Written in Graphite.pdf` in one tab | 90 MB | 105 MB | 61.6 MB in 31 |
  | It beside `Dense formula sheet.pdf` | 140 MB | 256 MB | 37.9 MB in 20 |
  | A note with its embed beside `Dense formula sheet.pdf` | 129 MB | 228 MB | 24.5 MB in 17 |

  Two panes hold fewer surfaces than one, as their pages are drawn smaller.
- [x] Make the opening's peak smaller: draw the combined-ink pictures of one PDF at a time and let go of its copy before the next PDF's is read (38 MB of the peak above). `Sources/GraphiteUI/PDFPageInkRenderer.swift`.
  Done 2026-12-24: the renderers of a window take turns (`PDFInkCopyTurns`), and one lets go of its copy as soon as another PDF's ink is drawn. Measured in an iPad Pro 11-inch simulator (iOS 27.2, Debug) with a made-up note of 8 copies of `Dense formula sheet.pdf`, three launches of each build: the build of 2026-12-22 without the turns peaked at 155, 165 and 163 MB, the one with them at 131, 137 and 132 MB; settled both hold 117 to 127 MB. The two builds are two days of other work apart.
- [x] Decide whether an embed that is only read needs a PencilKit canvas: without one until Annotate is chosen, the embed above would hold 13.3 MB less, and PDFKit would draw the page's ink, which costs main-thread time on a densely written page (HUNT-344). `Sources/GraphiteUI/EmbeddedPDFViewer.swift`, `GraphitePDFView.swift`.
  Decided 2026-12-24: the canvas stays. An embed off the screen is not built, so one or two of them hold these 13.3 MB, while drawing the ink through PDFKit froze densely written pages before, and Annotate would have to put the canvas in its place in front of the reader.
