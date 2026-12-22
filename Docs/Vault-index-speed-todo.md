# Speed of the vault's index and of the note's blocks: TODO

Created: 2026-12-22.

Status: links, backlinks, bases, the graph, tags, properties, note icons and the map's places are quicker (section 1, 2026-12-22). Typing in list items and callouts no longer reads the whole note (section 2). Since then the graph's filters and layout, the file tree's filter and lists sorted by name are quicker too; what is left is in section 3.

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
- [ ] The graph's read still takes 0.53 and 0.66 s for 32,000 notes with 196,000 links (0.64 and 0.99 s before, in turns, 2026-12-22): `VaultIndex.linkGraph` looks each note up once and compares numbers for its links (`LinkGraphBuilder`). What is left is mostly SQLite finding the rows of `links` in the order of their notes, and resolving each written link once per folder.
- [x] The graph's filters, counts, local graph and layout looked both notes of every link up by name, several times each time the graph opened.
  Done 2026-12-22: `LinkGraph.nodeLinks` keeps a link as the places of its nodes. For 32,000 notes with 192,000 links and 64,000 tags (Release, on the Mac, best of seven, in turns with the build before, the same answers): shown with tags 175 to 197 ms became 1 ms, filtered by a word 199 to 220 ms became 13 ms, filtered by a tag 75 to 80 ms became 12 ms, counted 49 to 55 ms became 3 ms, the layout made 74 to 79 ms became 3 ms, two links around a note 63 to 68 ms became 1 ms. Tests: `LinkGraphByNameTests` (made-up graphs against a graph followed by name, every filter and local graph option), `LinkGraphTests`, `LocalGraphTests`, `GraphColorGroupTests`, `VaultGraphTests`.
- [x] The names behind the file tree's filter take about 0.15 s the first time the field is used.
  Done 2026-12-22: 89, 147 and 180 ms became 34, 29 and 32 ms for 32,000 notes named with numbers, with dates and with words (Release, on the Mac, best of seven); with the read of the index, 172 and 279 ms became 45 and 56 ms (`GraphiteBenchmarks work 32000`, medians, in turns): names of plain ASCII are folded, and a path's name, extension and stem read, from their bytes (`VaultNameMatching.folded`, `VaultPath`), each folder is worked out once, and the names are sorted as below. Tests: `VaultPathNamePartsTests` (made-up paths against the Foundation reading), `FileTreeNameFilterTests`.
- [x] Lists sorted by name compared two names at a time as the Finder does, which takes most of the time of a long list: the file tree, the library's folders, the tags, a base's rows by name and the choices of a folder.
  Done 2026-12-22: `NaturalNameOrder.sorted` puts the names nearly in order by a key of bytes and lets `localizedStandardCompare` settle the order, about once per name. The order is the same. One folder of 32,000 notes: by name 180 ms became 24 ms, by date 182 ms became 14 ms (Release, on the Mac, best of seven). Tests: `NaturalNameOrderTests` (numbers, accents, capitals, punctuation and other scripts against the plain sort).
- [x] A base that reads a property of a linked note (`file.properties.name`, `link.asFile().properties.name`) loaded every property of every note it touched.
  Done 2026-12-22: `BaseRecordContents` names the property and `BaseEvaluator` reads that one. Tests: `BaseEvaluatorTests`, `BasePrefilterPushdownTests.testCompactRecordsKeepOnlyWhatTheBaseNames`.
- [ ] A base over the whole vault holds 60 to 70 MB of loaded notes; `file.name.contains` and the like are not asked of the index, so such a base loads every note.
