# Memory and speed on the Mac: TODO

Created: 2026-12-18.

Status: baseline measured 2026-12-18 (section 1). Freed memory given back to the system (section 2) and PDFKit's page analysis limited to scanned PDFs, with a setting for every PDF (section 3), landed 2026-12-19 (624150ee, 56bfc23a). PDFKit's tiles (section 4) open.

## Request

Requested 2026-12-18: the app uses far too much memory. It should use much less, run faster, feel smoother and be lighter, about five times better overall. On the Mac the point is to be native, small and light. The work runs in a loop: measure, find the biggest consumer, fix it, test, land, record, measure again. This file covers the Mac (AppKit and `#if os(macOS)` code); the iPhone and the iPad have files of their own.

## 1. Baseline

How it was measured:

- A Release build of main 82b8d378 (arm64), copied with its own bundle identifier and signed ad hoc, opened through Launch Services (`open`).
- A generated vault with no personal notes: 3,000 notes in 15 folders, 400 nested tags, 80 pictures up to 3000 × 2000, 12 text PDFs of 12 to 120 pages, a 133 KB long note and a note of 40 pictures.
- A window of 1200 × 820 points on a Retina screen.
- Read 30 to 40 s after launch with `footprint`: the physical footprint, which Activity Monitor's Memory column shows.

| Scenario | Footprint | Main parts |
| --- | --- | --- |
| Vault open, no note | 72–75 MB | Malloc Small 52–54 MB |
| Long note in Live Preview | 123–155 MB | Malloc Small 80–98 MB, Malloc Large 15 MB, Core Animation 13 MB |
| Long note in the reading view | about 121 MB | |
| Note of 40 pictures, Live Preview | 128–145 MB | CG raster data 16 MB |
| Note of 40 pictures, reading view | 120–127 MB | |
| A 60-page lecture PDF open | 154–405 MB | Malloc Small 69–105 MB, Malloc Large 37–52 MB, IOSurface 26–34 MB (PDFKit's page tiles), in some runs 139–171 MB of graphics memory owned but not mapped (section 4) |

What is alive with the long note open (malloc stack logging): about 68 MB of live allocations.

- SwiftUI's toolbar: about 13 MB. Of that, the toolbar's Format, Insert and More menus are about 5 MB (a build with those menus emptied: Malloc Small 81–85 MB against 88–90 MB).
- The main menu made from SwiftUI commands: about 11 MB.
- The symbol images of the toolbar menus' entries: 2 to 3.4 MB, most of it AppKit's representations of 26 symbol images, asked for again at each drawing.
- The note editor and its styling: about 3 MB.
- The file tree: 0.4 MB.

The footprint is about 20 MB above the live allocations, and more after a PDF: memory the app freed but the allocator kept (section 2).

## 2. Freed memory given back to the system

Issue: [#448](https://github.com/Graphite-Note/Graphite/issues/448)

- [x] Done 2026-12-19: freed memory no longer counts against the app (`App/Info.plist`, `LSEnvironment`), landed in 624150ee. Test: `InfoPropertyListDeclarationsTests.testTheMacAppGivesFreedMemoryBack`. Checked in a Release copy of the Mac app (numbers below), the full Mac package suite, the iOS hosted-test build and the Mac Release app build.
  - The allocator keeps large blocks the app freed, and pages of small ones, for reuse. They stay in the app's footprint until the system is short of memory: the window snapshot AppKit takes for window restoration (15 MB), PDFKit's page analysis, the pictures decoded for a note.
  - `MallocLargeCache=0` returns them when they are freed. The app sets it through `LSEnvironment` in its Info.plist, so it applies when the Mac app is opened from the Finder, the Dock or `open` (not when Xcode runs the executable itself). It applies under the hardened runtime and without the debugging entitlement (checked in a copy signed both ways). iOS has no such setting and ignores the key.
  - Measured in the copy, two runs each:

    | Scenario | Default | `MallocLargeCache=0` |
    | --- | --- | --- |
    | PDF open | 207–219 MB | 132–134 MB |
    | Long note | 153–155 MB | 112–113 MB |
    | Pictures note | 145 MB | 119 MB |
    | Vault open | 74 MB | 67 MB |

  - The cost: a block allocated again is new memory, which the system fills with zeros on first touch. In a C benchmark, allocating, touching and freeing a block took 0.3 ms for 4 MB and 2.8 ms for 16 MB, against microseconds with the cache.
  - Frames did not get slower. `PerformanceBenchmarkTests` (release build, two rounds of each, three runs per round, load average 13 to 310 from other builds), medians of the rounds:

    | Scenario | Frame median, default → setting | Frame 95th percentile | Peak footprint |
    | --- | --- | --- | --- |
    | Long note, scrolling | 22.4–23.5 → 16.7–23.0 ms | 42.0–45.4 → 29.4–40.7 ms | 652–664 → 487–488 MB |
    | Long note, typing | 18.8–19.8 → 13.5–18.7 ms | 20.6–26.4 → 17.6–24.4 ms | 595–649 → 481–483 MB |
    | Long note, finger scroll down | 7.6–7.8 → 5.1–7.0 ms | 18.0–18.3 → 11.5–16.3 ms | 594–601 → 475–476 MB |
    | Long PDF with its pages sidebar, scrolling | 5.5–9.1 → 6.4–10.5 ms | 8.7–12.1 → 9.0–14.5 ms | 560–627 → 524–530 MB |
    | Switching to a PDF tab | 193–349 → 273–316 ms | | 596–615 → 403–423 MB |

    The benchmark process keeps every scenario's memory, so its footprints are higher than the app's.

## 3. PDFKit's page analysis only in scanned PDFs

Issue: [#447](https://github.com/Graphite-Note/Graphite/issues/447)

- [x] Done 2026-12-19: PDFKit's page analysis runs only in PDFs without their own text, unless Settings asks for every PDF, landed in 56bfc23a. Tests: `PDFViewDocumentAnalysisTests` (8). Checked in a plain PDF view and in a Release copy of the Mac app (numbers below), the full Mac package suite, the iOS hosted-test build and the Mac Release app build. Not looked at by eye: the Settings switch.
  - PDFKit analyses each page it shows with Vision (`PDFPageAnalyzerV2`): text in pictures (Live Text) and fields to fill in forms that have none. It starts whenever the pages shown change. Embedded PDFs already went without it (HUNT-366).
  - The cost, in a plain PDF view showing a 60-page lecture PDF scrolled over 30 pages, two runs each:
    - Malloc Small: 61 MB with the analysis against 14 MB without it.
    - Footprint after scrolling: 209–227 MB against 90–93 MB.
    - Processor time: 20 s against 0.8 s.
    - Peak footprint: 447–529 MB against 337–384 MB.
    - A single page analysed adds about 40 MB.
  - Decided 2026-12-18, "Off, plus a setting":
    - A PDF's own tab on the Mac starts with the analysis off.
    - It reads up to eight pages spread over the document for their text, off the main thread (about 15 ms for eight lecture pages), from a document of its own.
    - It turns the analysis on only when at least half the sampled pages have no text, as a scan without recognised text has, so a scan keeps its selectable text (from 2026-12-19; before, any sampled page without text did, which took slides with a picture as a whole page for a scan, `Docs/Memory-and-speed-iPad-todo.md` section 6).
  - Settings › General › Live Text in Every PDF (`PDFPageAnalysisPreference`) turns the analysis on for every PDF. Open tabs follow the switch:
    - Turned on, the pages shown are analysed at once, rather than at the next scroll.
    - Turned off, no page shown from then on is analysed; what was already found stays until the PDF is closed.
  - The iPad and the iPhone keep the analysis in a PDF's tab.

## 4. PDFKit's page tiles

- [ ] Find what holds the 139–171 MB of graphics memory that some PDF openings leave.
  - Seen in some runs only: 43 regions of about 4 MB, the size of PDFKit's 1024-pixel page tiles, owned by the app but no longer mapped in it.
  - PDFKit itself keeps 6 to 8 tile surfaces, and the window's layers hold 6 tiles.
  - A plain PDF view in a small test program does the same in about half of its openings (108–172 MB), with or without page analysis and with or without `NSViewCanUseGPUAcceleration` off. It stays while the view is left alone (24 s and more), is not given back after a layout, a redraw or a scroll of one point, and is given back once pages scroll by.
  - The size matches what Core Animation's Metal renderer reserves when it starts (about 170 MB, `MacViewDrawing` in Architecture.md).
  - PDFKit's shared tile pool keeps 62–102 MB of IOSurface after its view is gone.
  - Measured again 2026-12-19, in a Release copy of the Mac app with both fixes above: the same 60-page PDF opened at 123–126 MB in two runs out of four and at 245–246 MB in the other two, the difference being 122 MB of this memory. It is the largest cost left in a PDF's tab.
  - What it is not, from a small test program with a plain PDF view (runs of 4 to 8 each):
    - Not tiles PDFKit drew twice: good and bad openings created the same tile surfaces (42 created, 18 given back, counted in PDFKit's tile pool), and the memory is in place 1 s after opening.
    - Not the window or the view: the same window and view with no document leave none.
    - Not the order of opening: setting the document before or after the view is in its window, at its final size or at zero size, changes PDFKit's mapped tile surfaces (37–99 MB) but not how often this memory stays.
    - Not given back by PDFKit's own tile refresh (`forceTileRefresh`, which can also leave a new amount), by hiding and showing the view, or by drawing on a layer that draws asynchronously.
    - Not changed by Core Animation's settings `CA_TRANSIENT_HEAP_FACTOR`, `CA_PERSISTENT_HEAP_FACTOR`, `CA_OFFSCREEN_LIMIT`, `CA_NO_ACCEL`, `CA_DISABLE_GPU_PATH_FILLER` or `CA_ACCEL_BACKING`.
    - How often it happens depends on the state of the system: 2 openings in 6 on one run of tests, 6 in 6 an hour later, in every way of opening.
  - Where it comes from: PDFKit draws each tile on its tile pool's queue into a CoreGraphics IOSurface context (`CGIOSurfaceContext`, with `CGIOSurfaceContextPassLimit` 16), which Core Animation draws in the app's own process with Metal. The memory is 26 to 43 regions of 0.8 to 8 MB of graphics memory that the app owns and does not map. Who maps it cannot be read without root (`footprint --unmapped`).
  - PDFKit's user default `PDFKit2_UseIOSurfaceForTiles` (`+[PDFView setUseIOSurfaceForTiles:]`) set to false draws tiles into bitmaps instead. That never leaves this memory and keeps the peak at 216–225 MB instead of 330–345 MB, but the PDF then steadies at 211–218 MB, against 102–133 MB in a good opening with surfaces, and takes twice the processor time (0.46 s against 0.23 s). So it is no gain on average, and it is not used.
  - Drawing more tiles afterwards (scrolling a page, a second small PDF view) sometimes gives it back and sometimes keeps it or raises it. It behaves like the drawing renderer's working memory, which the app cannot release with a public call.

## 5. The note toolbar's menus made on click

Issue: [#459](https://github.com/Graphite-Note/Graphite/issues/459)

- [x] Done 2026-12-19: the Mac note toolbar's Format, Insert and More menus are made when they are opened (`ToolbarMenuMadeOnClick`), not each time the bar shows them, landed in e305954c. Tests: `ToolbarMenuMadeOnClickTests`, `MacNoteMoreMenuCoverTests`. Checked: the full Mac package suite, the iOS hosted-test build and the Mac app build; the menus not yet opened by hand in the installed app.
  - A SwiftUI `Menu` in the Mac toolbar makes an AppKit menu item for each entry as soon as the bar shows it, keeps them while the note is open, and makes them again each time AppKit lays the toolbar out, as when the note's toolbar comes back after the library. With the note open, the Format, Insert and More menus held about 5 MB (a build with them emptied: Malloc Small 81–85 MB against 88–90 MB, section 1).
  - Each is now a SwiftUI toolbar button that makes its menu (`NSHostingMenu`) when clicked and opens it under itself, in the toolbar's environment, so the More menu's entries still reach the workspace, the preferences and the plugins. Folded into the overflow menu (») in a narrow window, the button stays an item of that menu, and choosing it opens its menu at the pointer instead of as a submenu. None of these menus' entries has a keyboard shortcut of its own: the menu bar's commands carry them.
  - In a test program with three toolbar menus of 25 entries (three runs each): footprint 38.5–40.2 MB with SwiftUI's menus against 29.9–30.1 MB, and bringing the toolbar back after a library-like view 101–105 ms against 25–28 ms. The menu opens under its button and draws as SwiftUI's own menu does (captured side by side).
  - Library → List in `PerformanceBenchmarkTests.testSwitchingViewsInAVaultOfTheOwnersSize` (Debug, the window of 32,800 files, six switches per run, runs taken in turn with and without the change): the list drawn in 146–161 ms against 208–224 ms at load average 4 to 5, and 149–207 ms against 206–517 ms at load average 5 to 7. List → Library is unchanged (90–133 ms).
  - Found while measuring: the benchmark's wait for the file tree's open folders after Library → List never ends (60 s, 12 times a run), with and without this change. Its `busy_ms` reads 60 s for that reason; `shown_ms` is unaffected. Open, below.
- [x] Done 2026-12-19: the benchmark's file tree loses no rows after Library → List: 1,194 rows with its three folders open before and up to 20 s after each switch back, in the small and the full-size vault. The wait never ended because finding the tree by walking the window's views at each poll took 5 to 10 ms, so no poll of the watch was ever quiet; `ViewSwitchingBenchmarks` now finds the tree once, landed in 56cbe538. Library → List then reads busy 221–808 ms, shown 170–294 ms (Debug, 0 failures, 65 s a run against 832 s with 12 timeouts). Not checked: open folders in the installed app.
- [x] Done 2026-12-19: `ViewModeSwitchPlaceMacTests.testTextUnderAPictureAcrossTheTopStaysThrough`, found failing while checking (the text under a picture across the top moved 12 pt from Reading to Live Preview, in its first frames and settled, on 7904aced with and without this section's change), passes on 39672775: the whole class (11 tests) once and the test alone three times out of three. A commit landed between the two fixed it; which one was not looked for.

## 6. The menu bar's symbol images

Issue: [#463](https://github.com/Graphite-Note/Graphite/issues/463)

Measured on 2026-12-19 in a Release copy of 39672775 (section 1's method): the long note in Live Preview at 107–109 MB (Malloc Small 68–70 MB), against 123–155 MB at the baseline. With malloc stack logging, 59 MB of live allocations, of which the menu bar made from SwiftUI commands holds 11.4 MB and the window's toolbar about 6 MB; the symbol images of the menu bar's Format and Insert entries (`MenuItemLabel`) are 2.6–2.9 MB of the menu bar's part.

- [ ] ~~Keep each menu symbol's image once, or draw it once into a small bitmap, so the menu bar holds less symbol data.~~ Dropped 2026-12-19, no gain: in a test program with 60 symbol entries in two menu bar menus, rebuilt 20 times, 5.1 MB of symbol data stays live (about 85 KB a symbol) whether each entry makes its image or one image per symbol is kept, and 5.2 MB with each symbol drawn once into a template bitmap and the symbol image let go (footprint 37 MB against 30 MB). AppKit keeps a symbol's data once it has been drawn, so only showing fewer symbols would lower it.

## 7. The Mac app's size

Issue: [#464](https://github.com/Graphite-Note/Graphite/issues/464)

The Mac app is 179.5 MB in the latest upload against its 61.5 MB budget (`scripts/app-size-budget.json`; 68 MB in October). The only Mac archive kept, Graphite-macOS-20261211.2226 (168 MB), breaks down as follows (no October archive is kept to compare with):

- The executable is 153 MB, and it is universal: x86_64 80.6 MB, arm64 72.7 MB. It is stripped (8,550 symbols). In the arm64 slice, `__text` is 56 MB of a 67.5 MB `__TEXT` segment.
- Resources are 15 MB: SwiftUIMath 7.3 MB, Cmlx 2.4 MB, Assets.car 2.0 MB, GraphiteUI 1.6 MB, GraphiteApple 1.3 MB. There are no frameworks or plug-ins.
- The large code linked in: MLX (mlx-audio-swift with mlx-swift, swift-transformers, swift-jinja), which runs the downloadable Read Aloud voices, and PostgresNIO (swift-nio, swift-nio-ssl, BoringSSL in swift-crypto) for the PostgreSQL mirror.
- `MACOSX_DEPLOYMENT_TARGET` is 26.0, which still runs on Intel Macs, so the x86_64 slice cannot go without dropping those Macs.

- [x] Measure each package's share of the arm64 slice with a linker map of a Release build (`-Xlinker -map`), and record the October to December growth by package.
  Done 2026-12-22: measured in the archive Graphite-macOS-20261222.0221 from the addresses of the 373 MB dSYM's symbols instead of a linker map, so no further build was needed (code and data of named symbols; the executable is 76 MB stripped):

  | Part | Size | Largest modules |
  | --- | --- | --- |
  | Graphite's own code | 22.8 MB | GraphiteUI 16.9, GraphiteCore 4.2, GraphiteApple 1.3, GraphiteIndex 0.5 |
  | Read Aloud's voice runtime | 16.0 MB | MLX's C++ core 7.9, MLXLLM 1.7, MLXLMCommon 1.7, HuggingFace 1.2, MLXAudioTTS 0.7, MLX 0.5, MLXAudioCodecs 0.5, Jinja 0.5 |
  | The PostgreSQL mirror's client | 5.6 MB | SwiftNIO 1.7, AsyncAlgorithms 0.9, BoringSSL 0.9, PostgresNIO 0.6, the connection pool 0.5 |
  | MermaidDiagrams | 5.4 MB | |
  | Reading view and Markdown | 1.7 MB | Textual 0.9, swift-markdown 0.5, SwiftUIMath 0.3 |
  | GRDB | 1.6 MB | |
  | Importers | 1.4 MB | NotionImport 0.6, NotebookImport 0.5, ImporterCore 0.2 |
  | Pictures and YAML | 0.9 MB | SwiftDraw 0.7, Yams 0.2 |
  | Not named by module | 19.4 MB | Swift generics 5.2, C functions 4.9, other C++ 2.1, strings 1.9, SwiftUI 1.4, unwinding tables 1.9 |

  October to December: the Mac binary was 60.1 MB on 2026-10-23 (`App-size-todo.md`) and is 77.8 MB. No October archive or dSYM is kept, so growth by package is only known where October named it: MermaidDiagrams from 1.3 to 5.4 MB is the largest; the voice runtime and the mirror's client were linked in October already.
- [x] Ask whether Intel Macs stay supported: an arm64-only build saves about 80 MB, or the minimum becomes macOS 27, which runs only on Apple silicon. Done 2026-12-19: the owner chose to drop Intel. The project builds the Mac app and its packages for arm64 only (`"ARCHS[sdk=macosx*]" = arm64` in both project configurations); the iOS builds and `MACOSX_DEPLOYMENT_TARGET` 26.0 are unchanged, so the app still runs on macOS 26, on Apple silicon only. Checked: a Release build of the Mac app (942a215f with the change) succeeded and its executable is arm64 only (`lipo -info`): 78.99 MB once stripped (`strip -rSTx`), against 153 MB universal in the archive of 2026-12-11, with 15 MB of resources. The uploaded archive of bc68bb25 (Mac build 20261219.1718) measures 93.2 MB for the app and 78.2 MB for the executable, against 179.8 MB and 164.7 MB for the archive of f803214b; the budget is 61.5 MB and 46.6 MB.
- [x] Record the MLX voice runtime and the PostgreSQL mirror as downloadable add-ons under the lean-core rule (features stay, the code leaves the core app), with the size each would save.
  Done 2026-12-22: recorded in `App-size-todo.md` section 3 ([#216](https://github.com/Graphite-Note/Graphite/issues/216)), which decides what becomes a download. On the Mac the voice runtime would save about 14.3 MB of code (without MLXLLM, no longer linked) and the 2.4 MB Metal library, the PostgreSQL mirror's client about 5.6 MB.
- [x] Check the resources: SwiftUIMath's 7.3 MB of fonts, and Cmlx's Metal library on the Mac, which only the voices use.
  Done 2026-12-22: formulas are drawn in Latin Modern everywhere and no setting offers another font, so the eleven other math fonts of SwiftUIMath are no longer bundled: 6.55 MB less in the Mac app, and in the iPad and iPhone app too. Nothing imports MLXLLM, the language models that came with the voices' text-to-speech target, so it is no longer linked (1.7 MB of code). Cmlx's Metal library (2.4 MB) is needed by the voices only and goes with them (#216).
