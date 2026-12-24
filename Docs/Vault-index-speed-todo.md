# Speed of the vault's index and of the note's blocks: TODO

Created: 2026-12-22.

Status: links, backlinks, bases, the graph, tags, properties, note icons and the map's places are quicker (section 1, 2026-12-22). Typing in list items and callouts no longer reads the whole note (section 2). Typing in a long note with accents costs what it does in English (section 4). Search and the quick switcher take a third to a half of the time in a vault of 100,000 notes (section 5), and a vault that opens reads its settings files at once (section 6). Since then the graph's filters and layout, the file tree's filter and lists sorted by name are quicker too, and the first scan of a vault takes about a third of the time; what is left is in section 3.

## Request

Requested 2026-12-22: "find ways to make the app faster snapier [...] make it snapier everywhere". This file covers the code every device shares (`GraphiteCore` and `GraphiteIndex`): what an open vault asks of its index, and what Live Preview asks of a note at each letter. The views have their own files (Memory-and-speed-iPhone-todo.md, Memory-and-speed-iPad-todo.md, Memory-and-speed-Mac-todo.md, View-switching-speed-todo.md).

## How it is measured

`swift build -c release --product GraphiteBenchmarks`, then `GraphiteBenchmarks work 32000` (`VaultWorkBenchmark.swift`, under half a minute): a made-up vault of 32,000 notes, each with five properties, two tags, an alias and links by name, by partial path and by alias. Seven samples of each read; the builds before and after run in turns, twice each. The note icons and the last numbers of the property names come from a later pair of turns, in which the build before had the other changes of section 1: its property names took 63 and 84 ms. The graph, the tags with their counts, the property names with their values, and a note's backlinks were compared through a fingerprint of every answer: the same before and after.

## 1. Links, backlinks, bases, the graph, tags and properties

Issue: [#488](https://github.com/Graphite-Note/Graphite/issues/488)

Medians on the Mac (Release, load average 9 to 13), the two turns:

| Read | Before (b951f2e3) | After |
| --- | --- | --- |
| A link by partial path (`[[Folder/Note]]`) | 16 and 25 ms | under 0.1 ms |
| Backlinks of a note | 17 and 24 ms | 0.2 ms |
| A base with a backlinks column, first run | 1,657 and 1,693 ms | 526 and 544 ms |
| The same base, again | 156 and 192 ms | 24 and 28 ms |
| 14 bases with a backlinks column at once | 1,227 and 1,789 ms | 125 and 129 ms |
| The graph's read | 1,632 and 2,010 ms | 623 and 582 ms |
| Every nested tag with its count | 108 and 127 ms | 27 and 25 ms |
| Every property name with its count and values | 175 and 230 ms | 46 and 34 ms |
| Every note icon | 143 and 222 ms | 36 and 25 ms |

A base without links, a save, a link by name, the quick switcher and searches take what they took.

- [x] A link by partial path finds its file through the index of file names. It compared the end of every path of the vault, for each link, and a note's backlinks and the first eight link questions of a base each paid for that.
  Done 2026-12-22: `VaultIndex.pathsByEndingQuery`. Tests: `GraphLinkResolverTests.testAPartialPathIsFoundThroughTheIndexOfFileNames` (SQLite's plan reads no whole table) and `testResolvesExactlyAsTheIndexDoes` with more partial paths.
- [x] Names and paths of plain ASCII skip Foundation: they are their own composed form, and a path with no `.`, `..` or empty component is stored as it is written. Resolving a link makes up to four paths and folds each.
  Done 2026-12-22: `VaultPath.init`, `WikiLinkResolver.comparisonKey`, `pathPart`, `fileNameVariants` and `directCandidates`. Tests: `VaultTests.testPathsWrittenAsTheyAreStoredAndOthersComeOutTheSame`, `WikiLinkResolverTests.testCandidatesInOrderWithoutRepeats`.
- [x] The graph and the bases read the vault's links one row at a time through one function, instead of copying every row and searching it by column name.
  Done 2026-12-22: `GraphLinkResolver.readEveryLink`. Existing tests: `VaultGraphTests`, `BaseSharedLinksTests`, `VaultIndexWorkCountTests`, `VaultScaleWorkCountTests`.
- [x] Nested tags are counted in one pass over the rows, sorted by note. Property names are counted from their index alone, and a property's spelling and values come from its first notes by path, so they no longer change with the note saved last.
  Done 2026-12-22: `VaultTagsAndPropertyNames.swift`. Tests: `VaultTagsAndPropertiesTests` (levels of a tag, a note counted once, a property named and typed after its first notes).

- [x] A base loads its notes' properties without looking up each row, and a filter on a property reads only that property. The rows of a note were spread over the table in the order the notes were last saved, and the index on names held no values: more than half of a base's load went on finding rows.
  Done 2026-12-22: the migration `properties-by-note-and-name-19` sorts the table by note (`WITHOUT ROWID`) and puts the values in the index on names (`properties_key_path_node`). An index already on a device is converted when the vault opens, without reading a note again (0.3 s for 256,000 properties on the Mac). Tests: `VaultIndexMigrationsTests.testAnOlderIndexKeepsItsPropertiesWhenTheyAreSortedByNote`, `BasePrefilterPushdownTests` (SQLite's plan answers a filter from the index alone).
- [x] A filter on a property whose name is plain ASCII finds its notes through the index on names, and the property names a base offers come from the files it loaded, not from a second run of its filter.
  Done 2026-12-22: `propertyNamesOutsideASCII`, `basePropertyKeys(of:limit:)`. Tests: `BasePrefilterPushdownTests` (names with accents and capitals keep their notes; the names of the files loaded).
- [x] The values suggested for a property are counted over every note that has it, not over its first 20,000, and each different value is read once.
  Done 2026-12-22: `VaultIndex.propertyValues`. Tests: `PropertyValueQueriesTests`, `PropertySuggestionQueryTimingTests`.
- [x] Note icons that are pictures are found in one read, once for each folder, and each written icon is read once.
  Done 2026-12-22: `VaultIndex.resolvingPictureLinks`, `noteIcons(fromRows:)`. Existing tests: `NoteIconQueriesTests`.
- [x] The map's places are read on a reader, so they no longer wait for a scan's writes.
  Done 2026-12-22: `VaultIndex.placedNotes`. Existing tests: `VaultPlacesTests`.
- [x] The reads never timed before are timed: the names behind the file tree's filter, note icons, the map's places, headings in the quick switcher, unlinked mentions, `folder:` searches, and the notes that embed a changed one.
  Done 2026-12-22: `VaultWorkBenchmark`. Headings, unlinked mentions and embedding notes take under 1 ms and `folder:` 9 ms.

## 2. Typing in list items and callouts

Issue: [#489](https://github.com/Graphite-Note/Graphite/issues/489)

- [x] A letter typed in a list item or a callout's line that holds inline math, code or a renamed link (`- Count the stages: $N = 4$`) moves the note's rendered blocks instead of looking for them again in the whole note.
  Done 2026-12-22: `LivePreviewBlockShifting.LineRole`, `isCalloutBodyLine`. For such a list item, 1.1 ms a letter became 0.01 ms in a note of 22,000 characters, and 5.8 ms became 0.02 ms in one of 112,000 (Release, on the Mac, median of 200 letters, in turns). Tests: `UiEditorEditTrackingTests` (list items and callouts with math and code; 6,000 made-up edits against a full scan). The same check found HUNT-523, fixed with it.

## 3. What is left

Issue: [#490](https://github.com/Graphite-Note/Graphite/issues/490)

- [x] Time the 14 mixed bases of `GraphiteBenchmarks bases` with the properties sorted by note (section 1): only the runs before that change are timed, on a busy Mac.
  Done 2026-12-22: the times are under "Measured before and after" in Bases-speed-todo.md, section 2.
- [x] The graph's read still took 0.53 and 0.60 s for 32,000 notes with 196,000 links, and the first base with a backlinks column 0.53 and 0.76 s: SQLite looked up the rows of `links` in the order of their notes, and each written name was compared with every way a link can be written.
  Done 2026-12-22: the links are read in the order they are stored and sorted by note in memory (`BacklinkSourceBatches.everyLinkQuery`, `VaultIndex.linkGraph`), a plain name is settled by one lookup (`GraphLinkResolver.resolvePlainName`), and a base's backlinks are sorted once (`BaseLinkMemory`). The graph's read became 0.28 and 0.33 s, the first base with backlinks 0.27 and 0.28 s (Release, on the Mac, in turns with the build before, the same nodes and links). Tests: `GraphLinkPlainNamesTests` (the lookup against every candidate, the same graph whichever note was saved last), `GraphLinkResolverTests`, `VaultGraphTests`, `BaseSharedLinksTests`.
- [x] The first scan of a vault, and the first after an update that reads the notes again, parsed one note after another and wrote nothing meanwhile. Half of the time spent writing went on SQLite moving its log into the index.
  Done 2026-12-22: a batch is parsed in up to four tasks, the next batch is read and parsed while the last one is written, and SQLite empties its log less often during a scan (`VaultIndex.readAndPrepare`, `writeBatch`, `VaultIndexCheckpoints`). For 8,000 notes on the disk 10.1 and 9.6 s became 3.1 and 3.3 s (`GraphiteBenchmarks scan 8000`, Release, on a busy Mac, in turns with the build before; the pair before it, on a busier one, 20.4 and 25.1 s against 5.4 and 3.8 s). A scan that finds nothing changed, or 20 notes, takes what it took: under 0.2 s. Not timed on an iPhone or iPad. Tests: `ScanBatchesTests` (many batches, a note that cannot be read, SQLite's own number of pages put back), `IndexVaultIndexScanBatchTests`, `VaultIndexScanProgressTests`.
- [x] The graph's filters, counts, local graph and layout looked both notes of every link up by name, several times each time the graph opened.
  Done 2026-12-22: `LinkGraph.nodeLinks` keeps a link as the places of its nodes. For 32,000 notes with 192,000 links and 64,000 tags (Release, on the Mac, best of seven, in turns with the build before, the same answers): shown with tags 175 to 197 ms became 1 ms, filtered by a word 199 to 220 ms became 13 ms, filtered by a tag 75 to 80 ms became 12 ms, counted 49 to 55 ms became 3 ms, the layout made 74 to 79 ms became 3 ms, two links around a note 63 to 68 ms became 1 ms. Tests: `LinkGraphByNameTests` (made-up graphs against a graph followed by name, every filter and local graph option), `LinkGraphTests`, `LocalGraphTests`, `GraphColorGroupTests`, `VaultGraphTests`.
- [x] The names behind the file tree's filter take about 0.15 s the first time the field is used.
  Done 2026-12-22: 89, 147 and 180 ms became 34, 29 and 32 ms for 32,000 notes named with numbers, with dates and with words (Release, on the Mac, best of seven); with the read of the index, 172 and 279 ms became 45 and 56 ms (`GraphiteBenchmarks work 32000`, medians, in turns): names of plain ASCII are folded, and a path's name, extension and stem read, from their bytes (`VaultNameMatching.folded`, `VaultPath`), each folder is worked out once, and the names are sorted as below. Tests: `VaultPathNamePartsTests` (made-up paths against the Foundation reading), `FileTreeNameFilterTests`.
- [x] Lists sorted by name compared two names at a time as the Finder does, which takes most of the time of a long list: the file tree, the library's folders, the tags, a base's rows by name and the choices of a folder.
  Done 2026-12-22: `NaturalNameOrder.sorted` puts the names nearly in order by a key of bytes and lets `localizedStandardCompare` settle the order, about once per name. The order is the same. One folder of 32,000 notes: by name 180 ms became 24 ms, by date 182 ms became 14 ms (Release, on the Mac, best of seven). Tests: `NaturalNameOrderTests` (numbers, accents, capitals, punctuation and other scripts against the plain sort).
- [x] A base that reads a property of a linked note (`file.properties.name`, `link.asFile().properties.name`) loaded every property of every note it touched.
  Done 2026-12-22: `BaseRecordContents` names the property and `BaseEvaluator` reads that one. Tests: `BaseEvaluatorTests`, `BasePrefilterPushdownTests.testCompactRecordsKeepOnlyWhatTheBaseNames`.
- [x] A base filtered by a part of a file's name, folder or path (`file.name.contains("Note 77")`, `startsWith`, `endsWith`, `containsAny`) or by its dates (`file.mtime > now() - "7 days"`) loaded every note of the vault and then left most of them out.
  Done 2026-12-22: the index is asked for the paths that hold the text and for the files of that time (`BasePrefilterRequirement.pathContainsAny`, `hasTime`, `BasePrefilterSQL`); the evaluator still checks each file it gets. In a vault of 32,000 notes, `file.name.contains("Note 77")` (111 notes) took 8 ms instead of 622 and 642 ms, and `file.mtime < now() - "7 days"` (no note) 21 and 32 ms instead of 627 and 807 ms (Release, on the Mac, median of seven, two pairs in turns, `GraphiteBenchmarks work 32000`); a base of one folder takes as long as before. Tests: `BasePrefilterPushdownTests` (20 more filters against a full evaluation, with names and folders outside ASCII, the vault's root, `not`, `or`, and files without a creation date).
- [x] Reading a note for the index (its links, headings, tags and properties) spent a third of its time on questions beside the note: every parsed piece was asked whether it is each of a dozen types, Yams read the app's whole environment at each call to find its text encoding, and the check for properties nested too deeply took longer than reading them. A save, a rename, the links panel and the reading view read notes the same way.
  Done 2026-12-22: `MarkdownNodeTypes` finds what a type is once, `BoundedYAML.composed` names the encoding, and `YAMLNesting` and `YAMLAliasExpansion` settle nearly every note in one pass over its bytes. For a note of 1,700 bytes 397 to 410 µs became 290 to 293 µs, for a short note with properties 118 to 141 µs became 47 to 48 µs (Release, on the Mac, best of seven, four pairs in turns). Links, headings, tags, aliases, properties and text of 20,000 made-up notes, and the answers of the checks for 60,000 made-up property texts, are the same as before. Tests: `CoreSemanticsParseTests`, `CoreSemanticsTextRulesTests`, `MarkdownRuleParityTests`, `ParserNestingLimitsTests.testYAMLWithManyShallowBracketsAndLongRulesIsNotDeep`, `UntrustedNoteInputTests`.
- [x] Most of what was left of a first scan went on writing, and two fifths of that on ending each batch of 64 files: every commit writes the pages it changed to SQLite's log, much the same ones each time.
  Done 2026-12-22: a batch holds up to 256 files (4 MB of text at most, as before) and SQLite empties its log at 8,000 pages during a scan (`VaultIndex.maximumBatchFileCount`, `VaultIndexCheckpoints`). For 8,000 notes on the disk 2.9 to 3.3 s became 2.2 to 2.4 s, and 5.6 to 7.3 s became 4.2 to 5.8 s on a busier Mac (`GraphiteBenchmarks scan 8000`, Release, in turns). The peak of memory rose from 27 to 33 MB, the log on the disk can reach 32 MB instead of 16, and the index takes in a note saved during the scan after 29 and 31 ms instead of 24 and 15 (median; at most 183 instead of 85 ms, on the busy Mac). Not timed on an iPhone or iPad. Tests: `ScanBatchesTests`.
- [x] ~~A base over the whole vault that no filter narrows holds 60 to 70 MB of loaded notes.~~
  Left as it is, 2026-12-24: the figure is for 32,000 notes, about 2 KB for each, so some 6 MB for 3,000. A base keeps only the properties its text names, and tags and links only when it asks for them (`BaseRecordContents`); of notes its filters leave out it keeps a line of the index. The notes are held only while the base is on screen: a base in a note lets go of them when it is scrolled away (`BaseDocumentModel.releaseLoadedRecords`). They are what lets a save run the base again by reading one note instead of all.

## 4. Typing in long notes with accents

Issue: [#518](https://github.com/Graphite-Note/Graphite/issues/518)

- [x] A key in a long note that holds an accent, a dash or an emoji compared the whole note with itself about five times (Observation, the session, autosave twice, the word count), each time by Swift's `==`, which normalizes a text of the text view from its start when it holds more than ASCII.
  Done 2026-12-22: `ExactText` compares the characters as they are, and the session's text, its observers and both editors use it. One comparison of 118,800 characters with accents in every line: 13.1 ms became less than 0.001 ms when a letter was added, 13.9 ms became 0.05 ms when both are the same (Release, on the Mac, median of 20); in English both took a few microseconds and still do. A key at the end of a note of 1,500 parts with accents in each, until the main thread is free: 51 to 76 ms became 9 to 13 ms, as in the same note in English (iPad simulator, Release, medians of 30 keys, four runs of each in turns on a busy Mac). A note rewritten with its accents spelled the other way (`é` as one character or as two) now counts as changed and is saved; it did not. The rest of what the engine does with a note was timed with and without accents (17 steps, 96,000 characters): nothing else stands out; the most is styling the whole note, 25.6 ms and 32.4 ms, and Live Preview's blocks, 9.8 and 15.2 ms. Tests: `ExactTextTests`, `EditingContinuityTests.testAKeyInALongNoteWithAccentsCostsWhatItDoesInEnglish` (iPad simulator).

## 5. Search and the quick switcher in a large vault

Issue: [#521](https://github.com/Graphite-Note/Graphite/issues/521)

- [x] A search read the name of every file twice, once for the files that lead and once for the results, each time in `files`, whose rows hold everything else the index knows of a file. Words found in the text were matched to it one file at a time.
  Done 2026-12-22: the names are read once, in their own index (`SearchedNames`), a word in the text is looked up once, and what they find is joined as sets of one bit a file (`SearchRowSet`, `SearchRowPlan`); a page is then read in the order of the results (`SearchCandidates`). Tags, paths, folders, properties, regular expressions and text without word breaks still go through `SearchSQLCompiler`, and so does a search of words that are each in more than 1,000 names, which finds a page soon. When more than 1,000 names match, the 20 that lead are ordered by their folded names, so names of one length no longer come with capitals first. The times are in the table below. Tests: `SearchRowPlanTests` (34 searches against the rows of their SQL condition, pages in every order in a vault of 1,300 notes, the files that lead among many), `IndexSearchFixTests`, `SearchRankingAndOrderTests`, `SearchSyntaxTests`.
- [x] The quick switcher read `files` at every key too, sorted every match and folded what was typed once for each name.
  Done 2026-12-22: `QuickSwitcherNames` reads the index on names, starting with the names that begin with what was typed: when notes among those fill the 3,000 that are ranked, no other name is read (notes come before other files since 2026-12-23, HUNT-1495). `FuzzyMatcher.PreparedQuery` folds the query once. Tests: `QuickSwitcherNamesTests` (every name `FuzzyMatcher` accepts, with its score; the exact and the shortest names among 3,200 that start with the letter), `QuickSwitcherTests`, `IndexSearchFixTests`.
- [x] Looking for several words in the folders as well (round 10 of the Mac bug hunt) read every row of `files`, for every path with the letters in order.
  Done 2026-12-22: it reads the index on paths, for the paths that hold each word in one piece, and so do queries with a `/`. In turns with cfe55859 on a busy Mac `lec 4242` took 18 to 25 ms instead of 30 to 48. Tests: `QuickSwitcherNamesTests` (words with accents and capitals in folders, only one kind of file, a query with a `/`), `IndexSearchFixTests`; all 322 index tests.

- [x] A regular expression was tried at every character of every note by ICU, the slowest search left.
  Done 2026-12-23: the longest run of ASCII characters that every match holds, such as `Lecture 9` in `/Lecture 9\d+/`, is looked for in the note's bytes first (`RegularExpressionRequiredText`), and only a note that holds it goes to ICU; `line:`, `block:`, `section:` and `task:` with a pattern leave out the same notes. `/Lecture 9\d+/`, which a tenth of the notes hold in part, took 23 ms instead of 226 in 30,000 notes and 102 ms instead of 721 in 100,000 (medians of 10, Release, both builds at the same moment on a busy Mac). A pattern without such a run (`/\d+/`), with a choice at its top level (`/cat|dog/`) or with inline options takes as long as before. A note with a character that folds to ASCII letters (`ß`, `ﬁ`, the Kelvin sign) always goes to ICU. Tests: `RegularExpressionRequiredTextTests` (4,000 made-up patterns against ICU's answers), `IndexSearchFixTests`; all index tests. Not timed on an iPhone or iPad.

`GraphiteBenchmarks 100000`, Release, on the Mac, medians of 10 in milliseconds, both builds at the same moment so that they share the Mac. The first pair ran on a quiet Mac and before the search for a word in every name was added to the benchmark; the other column is the range of two later pairs on a busy one:

| Search | Before | After | Before, busy | After, busy |
|---|---|---|---|---|
| A word no note has | 20.7 | 4.0 | 33 to 35 | 7 |
| `file:` with such a word | 11.2 | 3.6 | 18 to 19 | 6 to 7 |
| A phrase few notes have | 29.6 | 5.4 | 49 to 51 | 9 |
| A phrase every note has | 18.2 | 10.4 | 33 to 34 | 17 to 18 |
| A word in every name and note | not run | not run | 25 to 27 | 16 to 18 |
| `-` with a word every note has | 26.5 | 12.1 | 45 | 19 to 21 |
| `OR`, one word in every note and one in none | 7.9 | 10.9 | 13 to 14 | 18 to 19 |
| `path:` and a word | 8.2 | 8.8 | 14 to 15 | 13 to 15 |
| `line:` with two words | 34.4 to 34.6 | 10.1 to 10.5 | 59 to 62 | 18 to 19 |
| A regular expression | 380 | 375 | 658 to 674 | 639 to 663 |
| Quick switcher, `l` | 29.3 | 12.9 | 36 to 44 | 22 to 25 |
| Quick switcher, `lec 4242` | 14.3 | 7.7 | 21 to 25 | 14 |
| Quick switcher, a name no file has | 12.8 | 5.9 | 18 to 23 | 10 to 11 |

The table compares with 960c6723, before round 10 made `lec 4242` look into the folders too. Only the `OR` is slower: it now reads the names, which it did not need to fill its first page. Not timed on an iPhone or iPad.

## 6. The settings files read as a vault opens

Issue: [#522](https://github.com/Graphite-Note/Graphite/issues/522)

- [x] Opening a vault read eight settings files one after another, in turns on the vault's store, and the first note waited behind the templates, daily notes, shortcuts and bookmarks for its fonts. A file that iCloud still downloads held up all that came after it, and the file list was asked for only once the index was open.
  Done 2026-12-22: each file is read beside the store's turns, on a thread of its own (`VaultStore.readSettingsFile`), and all at once; the first note waits, 150 ms at most as before, for `appearance.json` and `app.json` alone (`WorkspaceModel.startReadingVaultSettings`), and the root is listed while the index opens. A reading that a save overtakes is made again, so a setting saved meanwhile is kept (`SettingsFilesRecord`). Nine such files took 11 to 15 ms at once and 19 to 36 ms one after another (Mac). The whole start of the app was not timed with and without it. The files are not read through `readTogether`: its coordination opens them on the one queue Foundation has for coordinated access, and a file still being downloaded then kept every other file of the app from being read or closed, which `VaultSwitchQueueTests` caught. Tests: `VaultStoreSettingsReadingTests` (a file still awaited holds up neither a note nor another settings file, a reading overtaken by a save is made again, a save starts from what was read), `WorkspaceSettingsReadingTests` (the note, its fonts and the file list with the bookmarks still in iCloud), `VaultSwitchQueueTests`.

## 7. What a key rebuilds around the editor

Issue: [#524](https://github.com/Graphite-Note/Graphite/issues/524)

- [ ] A key typed in a note rebuilt the note's pane, its toolbar and the editor on the Mac and the iPhone. Since 454a370c (2026-12-02) the note's name above the page read the whole text to know whether its first heading is that name, and so followed every change of it. On the Mac, SwiftUI's work was a third of a key in a list item (samples of a Release build).
  Built 2026-12-23: `MarkdownSession.openingHeading` changes only when the note's opening heading does, and `InlineTitleVisibility.isName` compares that with the note's name. The editors answer `sizeThatFits` with the room they are offered; SwiftUI had Auto Layout measure the text view with every table, formula and picture in it, 8 % of a key. On the Mac the "…" of a section is a button only once the section is folded. Tests: `PhoneNoteHeaderTests.testTypingTellsNoOneThatFollowsTheOpeningHeadingUntilThatChanges`. Open: timed against the build before, on the Mac and the iPhone.
- [x] TextKit keeps every paragraph it has laid out and gives each one below an edit its new place, twice for a key (the letter, then its styling). In a note read to its end that was most of what the text view did for a key: in a plain AppKit text view of 4,000 lines, all laid out, a key took 8 to 12 ms instead of 1.
  Done 2026-12-23: once more than 16,000 characters below the screen are laid out, putting the cursor in the note or the next key makes TextKit forget those more than 8,000 below it (`ParagraphsBelowTheScreen`, in the editors of the iPad, the iPhone and the Mac). They are laid out again as the note is scrolled down to them, as in a note just opened, so the scroll bar's height is an estimate again until then. The text on screen stays where it is, and spelling marks stay. Tests: `ParagraphsBelowTheScreenTests`, `ParagraphsBelowTheScreenHostedTests` (the text and the page stay where they are, what is far below is forgotten and laid out again when gone to). In a note of 1,500 lines gone through to its end and back, a key and the layout after it take 5.9 ms on the iPad simulator, as in the note just opened (5.9), instead of 14.6 with every paragraph kept (Release, medians of 21 keys, one run, busy Mac). On the Mac a Debug build went from 3.3 to 2.5 ms in a short note; its Release build is not timed yet.
- [x] A new theme, a changed editor setting and a switch to the reading view first read which lines are on screen, to keep them in place. That walk was to end a screen below, but a paragraph not laid out yet says its place is 0, so it went on to the note's end, and TextKit made every paragraph on the way: about 0.1 s in a note of 5,000 lines, and each key typed afterwards moved all of them.
  Done 2026-12-23: the walk ends at the first paragraph below the screen that is not laid out (`EditorSwitchSpans.shownSpans`). In a note of 5,000 lines on the Mac, reading the lines on screen takes 1 ms instead of 50 to 117 (45 the first time), and a key typed afterwards costs what it did before it (6.5 to 7.5 ms, before 6.1 to 7.0); without the change it went from 4.6 to 6.0 ms to 11.4 to 14.6. Medians of 40 keys in three rounds, the build without the change optimised as a Debug build and the one with it not, so only the two halves of each pair compare. Tests: `EditorSwitchSpansTests` (how many paragraphs TextKit makes; 1,385 and 2,000 of 2,000 before), and those of the view switch. On the iPad simulator, in a note of 5,000 lines (Release, 2026-12-24), a key takes 3.6 to 4.3 ms after each of four switches of the theme and 4.1 with no switch before (medians of 30 keys each); one earlier run had given 17 ms, which did not come back. Not timed on an iPhone.
- [x] The first key after a switch between Live Preview and Source, or after a theme was turned on or off, took 35 to 45 ms to lay out in that note on the iPad simulator, instead of 1 with no switch before it. TextKit makes every paragraph above the screen anew there, and for each of them the editor looked at once for what it has to draw besides its text, though none of them is drawn.
  Done 2026-12-24: that is found when a paragraph is first drawn or asked how far its drawing reaches (`ConcealedReplacementLayoutFragment`, on the iPad, the iPhone and the Mac). In turns in one run (Release, 5,000 lines, four rounds of each): the first key after a switch of the view takes 16 to 18 ms to lay out instead of 33 to 39 (medians of 6), and laying out the whole note 67 to 91 ms instead of 106 to 125 (medians of 3). What is left is TextKit's own. Tests: `ParagraphDrawingOnFirstUseTests`, and those of the editors and their drawing. Not timed on an iPhone or a Mac.

## 8. What a sync that only touches files costs

Issue: [#544](https://github.com/Graphite-Note/Graphite/issues/544)

iCloud reports a file as changed when it uploads it, downloads it or sets an attribute of it. In a vault of 70,488 files, 4,500 were reported in ten minutes and the contents of 12 of them had changed; Graphite, open and unused, kept 44 % of a core busy with the rest (samples of a Release build on the Mac, 2026-12-24).

- [x] Every report moved the index's version, so the sidebars, open bases and search panels read again what had not changed.
  Done 2026-12-24: the index says whether it wrote or removed a row (`IndexRefreshChange.changedRows`), and `WorkspaceModel` records a change only then, or when a hidden file is among those reported, as the index holds none. Two windows on one vault each hear of a change once. Tests: `IndexRecoveryAndChangeTests`, `WorkspaceListingWorkTests.testFilesASyncOnlyTouchedMoveNoIndexVersion`.
- [x] Community plugins were told that each of those files was modified, and the runtime asked for the size and dates of every one in a message of its own, answered on the main thread.
  Done 2026-12-24: the sizes and dates go with the report (`CommunityPluginReportedChange`), and `modify` is sent only for a file whose size or date moved, as in Obsidian. A note that could not be read while it was only in the cloud is read once it has arrived. Tests: `CommunityPluginReportedChangeTests`, `lazy-note-reads.test.js`, `metadata-cache.test.js`.
- [x] Finding where a path of the vault is asked for every symbolic link on the way at each folder, for each file reported, listed or opened.
  Done 2026-12-24: one look at each folder settles a path without links (`VaultPath.locationWithoutSymbolicLinks`), and any other is followed as before. A note four folders deep takes 30 µs instead of 96 (Release, on the Mac, medians in turns). Tests: `VaultPathDirectLocationTests` (both ways give the same location for 22 names in five forms of a vault's folder, and links inside and out of the vault), `GraphiteCoreTests`.
- [x] Two pictures are decoded at a time in the whole app, and a picture only in the cloud was downloaded inside its place: two of them kept every other picture from being shown, for about 4 s in the samples. A PDF only in the cloud held up the note it is embedded in.
  Done 2026-12-24: a file only in the cloud is waited for before it takes a place, up to eight at once (`CloudFileArrival`), and an embedded PDF not here yet is shown as a PDF and looked at again once it has arrived. Tests: `CloudFileArrivalTests` (files that stand in for the ones in the cloud).
- [x] Each folder a sync reports is scanned again, and the scan ended by counting the vault's unread notes, for which SQLite read the row of every file: a third of the scan's samples in the vault above. The search for notes that are only in the cloud, after each report of files, read them all as well.
  Done 2026-12-24: an index of only the notes whose text was not read (`files_unread_notes`, migration `unread-notes-26`) answers both. In a made-up index of 70,488 files the count takes 0.03 ms instead of 10 with the file already in memory; the index is made once, in 16 ms there. The count of a folder's scan now includes unread `.markdown` notes, as the vault's always did. Tests: `VaultUnreadNotesTests` (SQLite's plan for both queries, and the counts of a folder's scan and of the vault's), `VaultIndexMigrationsTests`.
- [x] A folder reported had every open document rebuilt with all its pictures, since it may hold anything they show, and a sync reports folders in which no file changed.
  Done 2026-12-24: the open documents are rebuilt once the folder's scan finds that something in it did change, or at once for a change a scan found before the report came (`WorkspaceScanFollowUp`). A file reported by its name is still drawn again by itself. Tests: `WorkspaceScanFollowUpTests`, `WorkspaceListingWorkTests.testAFolderReportedRebuildsOpenDocumentsOnlyOnceItsScanFindsAChange`.
- [x] A base of a vault in iCloud Drive loaded without end, though its file was on the Mac: a CSS snippet and `community-plugins.json` were only in iCloud and their downloads never came. They were read in turn on the vault's store, and every other read and save of the vault waited behind them (seen in the Mac app on 2026-12-24: idle, with two threads waiting for a file coordination).
  Done 2026-12-24: files, themes, snippets, the lists of plugins and the settings files left out in section 6 are read beside the store's turns, each on a thread of its own (`VaultStore.read`); only a step that goes on to write by what it read still reads in turn (`readInTurn`), so a change of a settings file that is itself still awaited holds up the store. In a vault in iCloud Drive, with the snippet still only in iCloud, the base's file was read in 5 ms; before, it was not read when the run was stopped after 40 s. Tests: `VaultStoreSettingsReadingTests.testNoFileStillAwaitedHoldsUpABase` (a base is read and saved while a snippet, a theme, a plugin's manifest, the plugin list, two settings files or a note is awaited; it failed for all seven before).
- [ ] The app beside a real sync: how busy it is with a vault in iCloud Drive, and a note whose pictures are only there.
