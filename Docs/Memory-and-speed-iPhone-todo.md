# Memory and speed on the iPhone: TODO

Created: 2026-12-18.

Status: baseline measured 2026-12-18 on main 82b8d378; section 1 (whole-note searches when a long note opens) landed in ae1a4d49 on 2026-12-19, issue #445; the plugins' page measured 2026-12-19 (section 2: most of it is the plugins' own indexes; plugins that only draw now wait for their first use, 3a98c0b4, issue #460; starting only the plugin a first use needs is built and not measured); the app's size recorded (section 3). The iPad's pen, PDF and drawing work and the Mac's own code are recorded in their own files.

## Request

Requested 2026-12-18: the app uses far too much memory; make it use much less, launch and run faster, feel smoother and be lighter, at least five times better overall. Work in a loop: measure, find the biggest consumer, fix, test, land, record, measure again. This file covers what the iPhone and the iPad share below the pen: Core, the index, the vault model, launch, the iOS text editor, the reading view, the plugin runtime's web view, and the settings, sidebar and search screens.

## Baseline (2026-12-18, main 82b8d378)

How measured: a Release build on an own iPhone 17 Pro simulator (iOS 27.2); `footprint` for the physical footprint, `heap -s` and `vmmap -summary` for what it holds, Instruments' Time Profiler through `xctrace` for time. Vaults are generated, never personal notes: *Demo* has 3,001 notes (132 MB, a Zipf vocabulary over the system's word list, 340 tags, frontmatter, headings, lists, tasks, callouts, tables, code, math, 55 pictures, three course PDFs, a 288 KB lecture note and a note embedding 30 photos of 4032×3024); *Large* has 30,001 notes (462 MB). A simulator's numbers are not a device's: dyld, the scan of protocol conformances and accessibility cost more there, and the GPU's memory is not counted the same way.

| Measure | Result |
| --- | --- |
| Idle after launch, Demo | 51 MB |
| Idle after launch, Large (30,001 notes), indexing done | 68 MB; 58–72 MB while indexing at first launch |
| Large: search for "the" / Tags shown | 79 MB / 88 MB |
| Long note (288 KB) open in Live Preview | 66–72 MB; 85 MB after six flings |
| Long note in the reading view | 71 MB; 119–120 MB after eight flings (heap +7 MB: the rest is freed malloc pages kept dirty and Core Animation layers) |
| Note embedding 30 photos | 64 MB |
| 120 large notes opened one after another | levels off at 95–106 MB; heap +14 MB over 110 notes (math layout caches, SwiftUI), 2–3 text views alive |
| Peak at launch with the long note restored | 130–143 MB: two 4032×3024 photo thumbnails decoding at once (18 MB each in YUV) and a 17 MB bitmap context |
| Plugins off | no WebKit process |
| Plugins on (measured 2026-11-28, issue #50) | the plugins' page 390 MB settled without Omnisearch, about 825 MB with it |
| Plugins on (measured again 2026-12-19, section 2) | 721 MB with nine plugins, 654–668 MB with Dataview and Omnisearch |
| Launch, the app's own work | about 50 ms (process services 22 ms, static initializers about 8 ms); the rest of the simulator's 3–4 s is dyld and the conformance scan |
| Typing in the long note | Graphite's own work about 3.8 ms per key (restyling about 2.7 ms); UIKit, TextKit and accessibility take the rest |
| Opening the long note | about 0.5 s of main thread: the text view made 126 ms (styling the whole note 78 ms, of which the style scanner 35 ms and the colour-marker search 22 ms), the block scan 43 ms (21 ms of it Foundation's `contains` on each line), taking the old editor down 37 ms, the tab thumbnail 25 ms, SwiftUI layout about 236 ms |
| App bundle | 209 MB in the simulator build: the binary 168 MB unstripped (58 MB of code, of which about 13 MB is the MLX, language model and speech stack and about 2.5 MB NIO and PostgreSQL), Assets.car 28 MB (20 alternate app icons of about 1.15 MB each) |

The iPhone's own screens hold their memory: nothing grows without bound and nothing is kept per note opened. The large numbers are the plugins' page when plugins are on and, on the iPad and the Mac, pages, ink and PDFs (their own files).

## 1. Whole-note searches when a long note opens

Issue: [#445](https://github.com/Graphite-Note/Graphite/issues/445)

- [x] Done 2026-12-19 in ae1a4d49: opening or restyling a long note read every character of it about seventeen times to decide what to look at closer: one case-insensitive search per colour or size marker (`~={` and fourteen HTML tag starts, `NSString.range(of:options: .caseInsensitive)`), and Foundation's Character-by-Character `contains` for `![` and `<` on every line of the block scan. `ASCIIMarkerSearch` reads the text once as UTF-16 for all the markers, and each line's bytes for `![` and `<`; it never misses a marker the closer look finds. Measured on the 288 KB note, optimized build on the Mac, best of 15: the colour-marker check 12.71 → 0.13 ms, the `![` and `<` checks of its 2,422 lines 8.33 → 0.50 ms (19 hits either way). `MarkdownStyleScanner.inlineSpans` also reads which ASCII characters a line holds once and runs only the patterns whose required character is there (`[`, `$`, `^`, `*` or `_`, `~`, `=`, `#`, `\`). Tests: `ASCIIMarkerSearchTests` (agreement with Foundation on made-up lines and notes, markers across chunk boundaries, case folding outside ASCII), `MarkdownStyleScannerTests`, `LivePreviewBlockTests`, `WebFrameEmbedTests`, the full package suite.
- [x] Done 2026-12-19 in ae1a4d49: leaving a note asked the find interaction to dismiss a find bar never shown, twice: the editor's `suspend` dismissed it, and `MarkdownTextView` turned the interaction off as it left the window, which makes UIKit dismiss it too. Either way UIKit first built its keyboard and loaded TextInputUI (34–35 ms in the open profiles, the first time a note is left while the keyboard has not shown). The editor now dismisses the bar only while it is shown, and the text view turns find off only while a find session is live (the session must still end off screen). Test: the hosted `NoteEditorPlaceAndGuardHostedTests.testLeavingTheWindowEndsAFindSessionAndLeavesTheInteractionAloneWithoutOne`.
- [x] Done 2026-12-19: measured in the Release app on the simulator, opening the 288 KB note in Live Preview from a short note (Time Profiler, main thread): 522 → 439 ms before the find-bar change; the text view made in 126 → 66 ms; styling the whole note 78 → 44 ms (the style scanner 35 → 21 ms, its inline patterns 24 → 7 ms, the colour-marker search 22 ms → none); the block scan 42 → 15 ms (its image-line checks 21 → 2 ms, the web-frame check 9 ms → none).

## 2. The plugins' page

Issue: [#460](https://github.com/Graphite-Note/Graphite/issues/460)

Measured 2026-12-19 on main ae1a4d49: an own iPhone 17 Pro simulator (iOS 27.2), the hosted `CommunityPluginRealVaultMeasurementHostedTests` with `tools/measure-plugin-runtime.sh` (Debug build), the vault of `tools/make-measurement-vault.py` (1,364 notes, 75 MB, a Zipf vocabulary of 161,000 words), plugins built from the commits the Node tests pin. Course Timetable for Bases is in no pinned list and was not measured (its page held 67 MB alone on the Mac on 2026-11-10). A simulator's web content process carries about 57 MB of dirty `__DATA_CONST` that a device shares, and the simulator charges no GPU or IOSurface memory: a device's numbers are lower.

| Plugins on | The plugins' page, settled | The app |
| --- | --- | --- |
| Nine (Dataview, Tasks, Calendar, Recent Files, Admonition, Omnisearch, Highlightr, Natural Language Dates, Templater) | 721 MB | 46–74 MB |
| Dataview and Omnisearch | 654–668 MB | 46–71 MB |

A block's copy shown in a note is a process of its own (81–88 MB each in the simulator); the iPhone's screen holds two of the dashboard's eight.

What the page holds, from `vmmap` (634 MB live in WebKit's allocator, 8 % of it free space) and a heap snapshot of the runtime in Node over the same vault:

- Omnisearch's own index: about 280 MB of MiniSearch maps (822,000 `Map`s) and each note's whole text in its document cache (75 MB here, twice that for notes with a character outside Latin-1), as in Obsidian.
- Dataview's own index of every page: about 110–140 MB.
- Graphite's runtime: about 10 MB; its metadata cache of every note about 50 MB, of which the positions of 198,000 sections, headings, links, tags and list items take about 24 MB in JavaScriptCore (128 bytes each: an object and two locations).

Checked and not a cause: the runtime starts when the vault opens with plugins on and stays until the vault closes, and reads the whole vault only when a plugin asks for it; iOS suspends the page in the background and ends it under pressure, and Graphite starts it again; the app keeps no note text for the page; a keystroke reaches the page as the change, not the note; no metadata string keeps its note's text (36dc8706 holds); Dataview's list items cut from a note's text do keep it in Node, but in WebKit its worker's structured clone copies them.

- [x] Choose what Graphite does about the plugins' own indexes. Done 2026-12-19: start the plugins that only draw when something first needs them (below). Considered and not chosen:
  - Starting every plugin only when something needs it, whatever it does: a plugin that follows what the person does (Recent Files, Calendar, editor suggestions) would miss it until then.
  - Starting at vault open every plugin that registers any vault event (the literal rule): Dataview and Omnisearch both listen to the vault, so it would save nothing.

  The rule chosen (R2): a plugin waits for its first use unless it was seen writing a vault file outside its own folder, offering editor suggestions, showing files of its own types, or listening to a workspace event that follows the person (`file-open`, `active-leaf-change`, `editor-change`, the editor's, file and link menus, and the like); listening to the vault and the metadata cache does not count, as such a plugin builds its index from the whole vault when it starts. Calendar listens to `file-open`, so with it on the plugins start with the vault. The one change a person can notice: a plugin that reacts to vault events without writing (a notice when a note changes) says nothing about changes made while it waited.
  - Answering Omnisearch's API from Graphite's own search, so Omnisearch can stay off.
  - Compacting the positions in the metadata cache: about 20 MB at most.
- [x] Done 2026-12-19 (3a98c0b4): start the plugins that only draw on their first use. When every enabled plugin, as last seen running, only draws (code blocks, sections, base views, commands, ribbon buttons, settings) and listens at most to the vault and its metadata cache, the vault opens without the plugins' page; the page starts when a note draws one of their blocks or sections, a base shows one of their views, or one of their commands, ribbon buttons, settings or links is used. A plugin seen writing a note outside its own folder, offering editor suggestions, showing files of its own types or listening to what the person does (opening a file, editing, the editor's and file menus) starts the vault's plugins when it opens, as before, and so does a plugin with no record for its present code. What each plugin did is kept on the device across launches, under a fingerprint of its code and its settings (`data.json` as it loads it): a plugin loaded for the first time, updated, or with changed settings starts with the vault, is recorded, and waits from the next launch on; settings saved again unchanged, as Omnisearch saves its own at each start, keep it waiting. A plugin that changes how notes read (Dataview's inline queries, `= …` and `$= …` in inline code, drawn by its post-processor in any note) has every section of a note in the reading view offered to it, so the first note drawn there starts it. Nothing watches the vault while the plugins wait, and nothing is replayed: they read the vault as it is when they start.
  Measured 2026-12-19 (the same simulator, vault and Debug build, Dataview and Omnisearch on; `testDrawingPluginsWaitForTheDashboardWhenTheVaultOpensAgain` with `GRAPHITE_PLUGIN_MEASURE_PHASES`): opened the first time, the plugins' page holds 742–762 MB once they load, as before. Omnisearch writes its settings at its first start, so the second open starts them again and learns them again (6 s); from the third open on no page runs (none until needed), the vault opens in 213 ms and the app holds 54–72 MB; opening the dashboard in the reading view starts them, the first table shows its results 36.0 s later in this run (20.7 s in an earlier one: the start, Dataview's index of the vault and Omnisearch's, the wait of opening the dashboard right after the vault), and the page then holds 709–754 MB, the same as a start with the vault. With the measurement's nine plugins on, Calendar listens to `file-open` and has a sidebar view to restore, so the plugins start with the vault, as R2 says. In this vault set Admonition offers editor suggestions in WebKit (callout types), so with it on, the plugins start with the vault. Tests: `CommunityPluginHostStartOnFirstUseTests` (11, Mac, WebKit: a drawing plugin waits on the second open and its block draws on its first open; a note with only an inline query draws on its first open; a recorded command starts it and runs; a plugin listening to the vault waits and reads a note changed meanwhile as it is, without being told of it as a change; a plugin saving its settings again unchanged waits; one whose settings changed, one seen following opened notes, one seen writing a note and one whose code changed start with the vault; the rule; the fingerprint), `tests/plugin-activity.test.js` (3, Node), the message contracts in both languages.
- [x] Done 2026-12-19: the wait of a plugin's first use, measured in a Release build, and made visible. Time from opening the dashboard in the reading view to its first table showing its 30 results (`testTheDashboardsFirstTableWithTheStartAtVaultOpenOrAtFirstUse`, Release hosted build with testability, an own iPhone 17 Pro simulator on iOS 27.2, the same made-up vault of 1,364 notes, Dataview and Omnisearch on, after two earlier opens so both starts follow the same history):

  | Dashboard opened | Plugins start with the vault (as before) | Plugins start at their first use |
  | --- | --- | --- |
  | right after the vault opens | 33.3 s | 22.8 s |
  | 60 s after the vault opens | 1.3 s | 20.7 s and 38.2 s (two runs) |

  With Dataview alone, the first use takes 8.1 s (right away) and 10.4 s (after 60 s): most of the wait with both on is Omnisearch indexing the vault in the same page as Dataview. Opened right away, both starts wait for the same start and index; opened later, the start with the vault has already indexed, and the first use waits as long as an opening right away. What changed with the measurement: a plugin's block says "Starting Dataview…" from the moment it shows until the plugin has loaded, then "Dataview is drawing this block…" (`isStartingPlugin(drawingLanguage:)`); and opening a note in any view, Live Preview and source included, starts waiting plugins when it holds one of their code blocks or a Dataview inline query (the prefixes from Dataview's settings, `=` and `$=` by default), rather than when the reading view first draws it (`startForFirstUseIfTheActiveNoteUsesThem`). Tests: `CommunityPluginHostStartOnFirstUseTests` (14: opening a note with the plugin's block starts it before it is drawn and a plain note does not; the note scan; Dataview's prefixes). The trade-off of a long first wait against no page until needed is open: starting only the plugin a first use needs, and the others at their own first use, would leave Dataview's 8–10 s; starting the plugins a little after the vault opens would bring back the page.

- [ ] Start only the plugin a first use needs; the other plugins wait for their own first use. Chosen on 2026-12-19, after the measurement above, as "Start only what's needed". Built 2026-12-21 on the all-or-nothing start (3a98c0b4) and the "Starting …" placeholder (0ad0216f), with every part of the list below; open because it is not measured. The tests named below pass (`CommunityPluginHostStartOnFirstUseTests`, 20, on the Mac in WebKit; `tests/plugin-activity.test.js` in Node). The measurement needs a quiet Mac and a Release build. Made-up plugins that index the vault stand in for the real ones (`tools/make-measurement-plugins.py`, start modes `first-use`, `first-use-of-all` and `vault-open` in `CommunityPluginRealVaultMeasurementHostedTests`); the times of the released Dataview and Omnisearch stay open, as their code is not on this Mac. What it takes:
  - Per-plugin waiting. `CommunityPluginHost.isWaitingForFirstUse`, one Bool for the vault, becomes the set of waiting plugins with their recorded entries. `recordedContributionsIfEveryPluginWaits()` becomes a per-plugin decision: a plugin with no record, changed code or settings, or activities the rule rejects (writes, suggests, shows files, follows the person) starts with the vault as today; the others wait, and no page runs when none must start. With Calendar and Dataview on, Calendar then starts at open and Dataview waits, where today both start.
  - A first use starts its plugin only. When the page is stopped it starts with that plugin (and its recorded dependencies); when it runs, the plugin loads through the path that loads a plugin enabled while plugins run (`setEnabled(true)`), in the enabled list's order among those loaded together (PL-12). Each caller names its plugin:
    - a code block: its language's owner;
    - a section: the waiting plugins that draw sections;
    - a command, a ribbon button, a settings page, a base view or a link: its plugin.

    The callers are `CommunityPluginShownCodeBlock.draw` and `attachView`, `run(_:)` of commands and ribbon buttons, `showSettings`, `openBasesView`, `viewTypeMayStillArrive`, `openPluginLink` and `startForFirstUseIfTheActiveNoteUsesThem`.
  - The recorded contributions of waiting plugins stay beside the running plugins' own. `codeBlocks.changed`, `commands.changed`, `ribbon.changed`, `postProcessors.changed`, `basesViews.changed` and `plugin.settingTabChanged` replace the host's lists today, and must keep the waiting plugins' entries.
  - Plugins that use each other:
    - In the runtime, `app.plugins.getPlugin(id)` and `app.plugins.plugins[id]` (behind a Proxy) for an enabled plugin not yet loaded note `uses:<id>` for the calling plugin (`runtime.callingPluginIdentifier()`) and ask the host to start it; they return nothing until then, as during Obsidian's own start.
    - The record keeps the use, and a plugin starts with the plugins it was seen using.
    - Globals that a plugin's `onload` adds to `window` (`DataviewAPI`, `omnisearch`) are noted in its first run. While it waits, a configurable getter stands in for each: reading it notes the use and starts the plugin, and the plugin's own assignment replaces it.
  - Omnisearch: its command, ribbon button and search start it, and the command says "Starting Omnisearch…" while its first search waits for its index.
  - Tests:
    - two drawing plugins, where drawing one block starts its plugin only;
    - a plugin asking for a waiting one by name starts it, and next time both start together;
    - a plugin that starts at open beside a waiting one;
    - `testAPluginSeenFollowingOpenedNotesStartsTheVaultsPluginsWhenItOpens`, which expects both to start, changes.
  - To measure (Release, as above):
    - the dashboard opened 60 s after the vault with Dataview and Omnisearch, expected near Dataview alone's 8.1–10.4 s against 20.7–38.2 s now;
    - the page before and after Omnisearch's first use.

## 3. The app's size

Measured 2026-12-19 on the Release simulator build of ae1a4d49.

- [x] Done 2026-12-19: the alternate app icons cannot be cut without a visible change. Assets.car (28 MB) holds five icons rendered by `actool` from the Icon Composer files in `App/Icons` (SVG layers, 40 KB each): per icon a light and a dark 1024×1024 image of about 1.15–1.19 MB and a tinted one of about 0.56 MB, each once for the iPhone and once for the iPad, stored as lossless LZFSE. There is no source picture to recompress, and App Store thinning already sends a device only its own idiom's half (about 14 MB). Fewer appearances or a lossy encoding would change what people see.
- [ ] Candidates for the downloadable core plugins (`Docs/Downloadable-core-plugins-todo.md`, issues #264 to #267), measured as code in the binary: the on-device language model and speech stack, about 13 MB (MLX's C++ core 7.5 MB, MLXLMCommon 1.4 MB, MLXLLM 1.1 MB, the Hugging Face hub client 1.1 MB, MLXAudioTTS 0.55 MB, MLX 0.46 MB, Jinja 0.39 MB, MLXAudioCodecs 0.34 MB); SwiftNIO and PostgreSQL, about 2.5 MB (NIOCore 0.74 MB, PostgresNIO 0.48 MB, the connection pool 0.48 MB, NIOPosix 0.44 MB, the rest of NIO). Recorded here; nothing removed.
