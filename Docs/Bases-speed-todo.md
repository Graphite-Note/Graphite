# Bases: finding every note, loading faster, using less memory

Request (2026-12-19): "how can we make bases load and refresh faster; sometimes you have to open a note for the base to discover it; also make it use less RAM than currently".

What the code shows (read 2026-12-19 on main 747b79ef, nothing changed yet):

- **Why a base sometimes finds a note only after it is opened.** The index never reads a note that iCloud has not downloaded (`VaultIndex.checkScannedFiles` and `refresh` store it as `IndexedContentState.notDownloaded`, with no properties, tags or links). A base asks the index, so a note in the cloud that a base filters on by property or tag (`type == "restaurant"`, `file.hasTag`) is missing, or shows empty cells, until opening it downloads it and refreshes its rows. On the iPad, iCloud leaves notes made on another device in the cloud until something opens them. On this Mac, `Vault` has no such notes, while `appartement_hunt` (which has `Apartments.base`) has 55. Downloading for the index was avoided on purpose so far (HUNT-045, HUNT-079, HUNT-143, the plugin runtime and library tiles never download), so this section changes that rule for note text only.
- **Why bases load slowly.** Every base query runs on the `VaultIndex` actor through the writer's connection (`readThroughTheWriter`): `baseRecords(matching:contents:reusing:)`, `basePropertyKeys`, `baseRecord(at:)` (for `this` and for every changed file in `showsTheSame`). The bases of one note therefore load one after another (`Restaurants.md` embeds 14), and each waits for every batch a scan writes and for every refresh that follows a save. Search, the graph and link lookups already read on the four readers (`readOnAReader`, HUNT-316).
- **Refreshing.** A change another app reports with only the vault folder named reaches a base when the spaced scan ends, up to 30 s later (HUNT-042, on purpose). After its own saves, a base runs again unless `showsTheSame` proves the saved files cannot change it.
- **Memory.** Not measured yet. What each base holds: its result's cells, its loaded records for reuse (all candidates, not only rows), and its thumbnails; off screen, an embed's model keeps its result in `EmbeddedBaseModelCache` (8 models, 32 MB estimated). Each run that asks more than 8 link questions (a `file.backlinks` formula, as in `Batikha-Adventures.base`, or `linksTo` over many rows) loads the whole vault's names and links into `BaseLinkMemory` for that run alone, again at every run and once per base.

## 1. Notes in the cloud reach bases

Issue: [#468](https://github.com/Graphite-Note/Graphite/issues/468)

- [x] After a scan, download Markdown notes the index found in the cloud (at most `maximumIndexedNoteBytes` each; never PDFs, pictures or other files), a few at a time at utility priority, read them as a scan reads, and record one index change per batch so open bases run again.
  Done 2026-12-21, built 2026-12-19: `VaultIndex.notesInTheCloud`, `requestDownloads(ofNotes:root:)` and `readNotesNowOnThisDevice` (`VaultCloudNotes.swift`); the window asks for up to 5,000 notes after each scan and reads those that arrived after 2 s, then 5, 10, 20, 40, 60, 120 and 120 s, one index change per look (`WorkspaceCloudNotes.swift`). Since 2026-12-30 a look asks the file provider only about notes without the file system's mark, beside the index, and a change of the vault asks iCloud only for what was not asked for since the last scan ([Snappiness-iPhone-and-iPad-todo.md](Snappiness-iPhone-and-iPad-todo.md) section 30).
  Tests, passing on the Mac with a stand-in for iCloud: `WorkspaceCloudNotesTests` (notes arriving look by look, one index change each and a PDF never asked for; closing the vault ends the pass). Not checked with a real iCloud vault (last item).
- [x] A note reported by another device while in the cloud is downloaded and read the same way.
  Done 2026-12-21, built 2026-12-19: files another app reports start the pass once the index has taken the report in (`applyExternalChanges`); a reported folder starts it through its scan. A refresh of a reported file asks whether it is in the cloud through the same `CloudFileStatus` as a scan. Test: `WorkspaceCloudNotesTests.testANoteAnotherDeviceMadeIsAskedForAndReadOnceItArrives`, for a reported file; a reported folder has no test of its own.
- [x] Tests with an injected `CloudFileStatus`: a base filtering on a property shows a note that was in the cloud once it has been read, without opening it.
  Done 2026-12-19: `VaultCloudNotesTests.testANoteInTheCloudIsAskedForAndReachesAPropertyFilterOnceItArrives` (only the note is asked for, not a PDF; nothing is read while it is in the cloud; once it arrives the property filter finds it and the change reports new structure).
- [ ] Checked on the iPad with Optimize Storage: a note made on the Mac appears in a base without being opened.

## 2. Bases read on the index's readers

Issue: [#467](https://github.com/Graphite-Note/Graphite/issues/467)

- [x] Base record loading, property keys and single records read on a reader (`readOnAReader`), outside the actor, so the bases of a note load side by side and never wait for a scan's writes or a refresh.
  Done 2026-12-19: `baseRecords(matching:contents:)`, `baseRecords(matching:contents:reusing:)`, `basePropertyKeys` and `baseRecord(at:)` are `nonisolated` reads on a reader. Covered by the existing base tests (`BaseIndexTests`, `UiBasesRecordReuseTests`, the prefilter tests and `UiBases*`), all passing; the speed-up itself is not measured yet (next item).
- [x] Measured before and after: a note with 14 embedded bases over a generated vault shaped like the owner's (32,000 files, 3,000 tags), first load and the run after a save, with a scan running and without.
  Built 2026-12-21: `GraphiteBenchmarks bases` (`BasesOfOneNoteBenchmark.swift`) makes that vault and prints both times, with a scan's writes and without, and what the bases hold in memory.
  Done 2026-12-22 (Release, on the Mac, load average 10 to 22, medians of seven, two runs of each build in turns, before = f8ff8c18 with the properties already sorted by note), until all 14 bases are loaded: first load 1,471 and 2,406 ms before, 789 and 781 ms now; again after a save 1,428 and 2,352 ms before, 723 and 754 ms now; first load with a scan writing 1,575 and 2,392 ms before, 822 and 1,035 ms now; after a save with a scan writing 1,527 and 2,257 ms before, 789 and 963 ms now. The first base shows after 0.11 to 0.19 s in both. They hold 28 MB instead of 72 MB.

## 3. Less memory per base

Issue: [#469](https://github.com/Graphite-Note/Graphite/issues/469)

- [x] Measure first: the footprint of the app's process with one large base and with a note of 14 embedded bases, and what of it is results, loaded records, link memory and thumbnails.
  The benchmark above prints the results, the loaded records and the link memory; the app's own footprint, thumbnails included, is measured by `PerformanceBenchmarkTests.testMemoryOfTheBasesOfANote`.
  Done 2026-12-24, on an iPad simulator (iOS 27.2) with a made-up vault of 4,000 notes and 200 covers: a plain note takes 53 MB, a note of 14 bases 164 MB as it is first opened and 122 and 131 MB after that, and a base of 2,666 notes as cards 67 to 69 MB, 80 to 83 MB with its cards scrolled through. So what is left is the views of 14 bases more than their records (15 MB on the Mac) or the thumbnails (about 15 MB).
- [x] Load the vault's names and links once per index version for all bases of the vault, instead of once per run of each base.
  Done 2026-12-21, what it saves is not measured (last item): `BaseSharedLinks` (Index) loads them once for all bases and keeps them for 10 s after the last run that asked. The index writes a new revision in the transaction that changes a path, an alias, a link or a property link, and a run compares it in the same transaction as it reads, so a save that changes no link keeps what is loaded and any other change loads it again. Tests, passing on the Mac: `BaseSharedLinksTests` (7: one load for 14 bases; a save with and without a link change; a new, renamed, moved and deleted note; an alias; a scan and an emptied index; an unchanged vault; let go once no base asks).
- [x] Keep for reuse only what the next run needs (the records of rows and of files close to the filters), not every candidate.
  Done 2026-12-22: of a file the filters left out, only its index row is kept (`BaseFilesLeftOut`, `LoadedBaseRecords.lettingGo(of:)`), and the next run passes over it while that row, the filters, the formulas, the property types, the day and a note named by `this` are unchanged. Filters that read other files or the time of day keep every record, since their answer can change without the file.
  Measured 2026-12-22 with `GraphiteBenchmarks bases` (Release, on the Mac, two runs of each build in turns, load average 14 to 20): the 14 bases of the made-up vault keep 10,274 records instead of 16,182, and 14.8 MB instead of 16.3 and 16.4 MB (2.5 MB results, 12.3 MB records); the highest while they load is 33.9 MB instead of 35.3 and 37.5 MB. All 14 are loaded in as long as before, within what two runs differ by.
- [x] Measured after on the Mac and the iPad. Done 2026-12-24: the Mac's figures are under the item above, with those from before; the iPad's, in the simulator and without any from before, under the first item. The footprint goes back near a plain note's once the bases are left (66 and 67 MB).

## 4. A base inside a note shows sooner

Issue: [#576](https://github.com/Graphite-Note/Graphite/issues/576)

Request (2026-12-25): "bases embedded in notes take waayyy to long to load".

What was found: the base itself is computed in about 0.15 s, but a gallery's covers were pictures only in iCloud. Each was downloaded in full, eight at a time, to be shown a few hundred pixels wide. In the vault it was reported for, the first picture of 744 of 1,045 notes beside a base was only in iCloud.

- [x] Covers only in the cloud are shown from the thumbnail their provider keeps, without downloading the photos.
  Done 2026-12-25: `ImageFileService.thumbnailImage` and `CloudPictureThumbnail` (Apple) ask the system's thumbnail service, as the Finder does. A photo without a thumbnail, or with one under half the size asked for, is downloaded as before; so are SVG drawings and PDFs, whose thumbnails are not what Graphite draws. Printing still downloads the photo.
  Measured 2026-12-25 on the Mac, with photos of about 0.5 MB in a real iCloud vault, outside the app, load average 11 to 77, one run each: 40 covers downloaded as before, the first after 11.7 s and all after 28.7 s; 40 others as thumbnails, 1.6 and 7.5 s, and asked for again 0.01 and 0.13 s. With 16 covers the two are close the first time: 4.9 s, and 3.4 and 6.0 s. The photos stayed in the cloud, and a thumbnail was as sharp as one made from its photo.
  With every cover on the Mac nothing else is slow: a note with a gallery of 60 cards among 3,500 notes showed its covers 0.45 s after it was asked for, 0.24 and 0.26 s when opened again, and one with a table its rows after 0.1 to 0.2 s (debug build, one run, load average about 70).
  Tests, with a stand-in for iCloud: `CloudPictureThumbnailTests`.
- [x] A gallery loads the vault's names only after 500 covers looked up, and its links only for backlinks.
  Done 2026-12-25: the ninth cover had every name and link of the vault loaded (`BaseLinkMemory`, `BaseSharedLinks`). Measured with `GraphiteBenchmarks gallery` (68,000 files, 100 cards, Release, on the Mac, load average 12 to 14, two runs of each build in turns, medians of nine): 139 and 164 ms before, 13 ms now, as a note is opened. Run again at once it takes 12 to 13 ms, before 9 to 11.
  Tests: `BaseSharedLinksTests.testABaseThatOnlyFollowsLinksLoadsNoLinks`, `VaultIndexWorkCountTests`, `BaseRunAtVaultScaleWorkCountTests`.
- [x] A `.base` file only in iCloud is asked for after each scan, before the notes, so that a note embedding it does not wait for it.
  Done 2026-12-25: `VaultIndex.basesInTheCloud` (at most 500 a pass) and `WorkspaceCloudNotes`. Tests, with a stand-in for iCloud: `VaultCloudNotesTests.testBasesInTheCloudAreFoundWithoutTheOnesOnThisDevice`, `WorkspaceCloudNotesTests.testABaseInTheCloudIsAskedForWithNoNoteToRead`.
- [ ] Checked in the app with a vault in iCloud, on the Mac and on an iPhone or iPad: a note with a gallery whose photos are only in iCloud. Also whether a photo with a transparent background keeps it, as every thumbnail looked at was of an opaque one.

## 5. A base still in iCloud is shown from what the device last had

Issue: [#592](https://github.com/Graphite-Note/Graphite/issues/592)

Request (2026-12-27): "bases load forever. fix that!", with a picture of a note whose three embeds of one `.base` file only showed spinners.

What was found on the Mac: the `.base` file, 4 KB, was only in iCloud, and iCloud did not bring it: a plain read of it had not ended after 50 s, nor had one of another base. The base waited for the download without a limit and without a word.

- [x] A base whose file is only in iCloud is shown at once as this device last had it. A line above it says so when the file has changed since; when it has not, nothing is missing and a note says nothing. Its views cannot be edited until the file is there, and Calendar Copy copies nothing from an earlier version.
  Done 2026-12-27: the index keeps the text of the bases it can read here (`VaultRememberedBases.swift`, table `remembered_bases`, renewed after each scan and each change reported by another device), and `BaseDocumentModel.readSource` (`BaseCloudWait.swift`) takes it when the file is only in the cloud. Tests, passing on the Mac with a stand-in for iCloud: `VaultRememberedBasesTests` and `BaseCloudWaitTests`. A base that was already only in iCloud when this version is first opened has nothing kept yet and falls under the next item.
- [x] A base this device never had says that it is still being downloaded and shows itself as soon as it arrives, instead of a spinner without end. Waiting for it holds no thread.
  Done 2026-12-27: `followFileInTheCloud` asks for the download and looks at the file after 1, 2 and 5 s, then every 10 s while the base is on screen. Tests: `BaseCloudWaitTests`, one through the embed's own view, one with the view's task cancelled the moment the wait ends, one for Calendar Copy. Pictures of the embed in all three states were looked at on the Mac.
- [ ] Checked in the app with a base that iCloud does not bring.

## 6. A base of the whole vault

Issue: [#649](https://github.com/Graphite-Note/Graphite/issues/649)

A base without a filter, or with one the index cannot answer, loads a record for every file and works out every row. `BaseWholeVaultTimingTests` allows 1.5 s for one over 32,000 files; on a busy Mac it took up to 1.9 s (2026-12-30).

- [x] Load the records of every file, and work out their rows, without work whose result nothing asks for.
  Done 2026-12-31: the columns of a row are read by their place instead of looked for by name, a file's properties are filed under its path once, and a property with a single value is read where its bytes lie (`BaseRecordQueries.swift`, `EncodedScalarNode.swift`). The evaluator makes its table of records by path only when a file's record is asked for, and grouping takes the records in the rows' order (`BaseEvaluator.swift`, `BaseQuery.swift`). Results are the same. Tests: 358 of the engine's and all 391 of the index's passed, among them `IndexFileOperationsFixTests.testScalarFastPathDecodesExactlyAsJSONDecoder` (now also other alphabets, an escaped backslash and text that breaks off) and `BaseWholeVaultTimingTests`. Not measured in the app.

`GraphiteBenchmarks everyfile` (new): 32,000 made-up notes with four properties each, Release, on the Mac, load average 23 to 27, three runs of each build in turns; the middle one of the three medians of nine:

| | Before | Now |
| --- | --- | --- |
| A table of every file, records loaded | 93.2 ms | 76.1 ms |
| The same, rows worked out | 47.5 ms | 35.2 ms |
| Every file in groups, records loaded | 112.1 ms | 80.4 ms |
| The same, rows worked out | 94.7 ms | 76.9 ms |

Processor instructions, which other programs hardly change: 3.17 before and 2.37 thousand million now for the table, 4.28 and 3.32 for the groups. The code was divided into functions after these runs. Measured again as it is now, with a load average of 250 to 270, the instructions were within one percent of these; the times swung too much to be read.
