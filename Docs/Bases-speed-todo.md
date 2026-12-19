# Bases: finding every note, loading faster, using less memory

Request (2026-12-19): "how can we make bases load and refresh faster; sometimes you have to open a note for the base to discover it; also make it use less RAM than currently".

What the code shows (read 2026-12-19 on main 747b79ef, nothing changed yet):

- **Why a base sometimes finds a note only after it is opened.** The index never reads a note that iCloud has not downloaded (`VaultIndex.checkScannedFiles` and `refresh` store it as `IndexedContentState.notDownloaded`, with no properties, tags or links). A base asks the index, so a note in the cloud that a base filters on by property or tag (`type == "restaurant"`, `file.hasTag`) is missing, or shows empty cells, until opening it downloads it and refreshes its rows. On the iPad, iCloud leaves notes made on another device in the cloud until something opens them. On this Mac, `Vault` has no such notes, while `appartement_hunt` (which has `Apartments.base`) has 55. Downloading for the index was avoided on purpose so far (HUNT-045, HUNT-079, HUNT-143, the plugin runtime and library tiles never download), so this section changes that rule for note text only.
- **Why bases load slowly.** Every base query runs on the `VaultIndex` actor through the writer's connection (`readThroughTheWriter`): `baseRecords(matching:contents:reusing:)`, `basePropertyKeys`, `baseRecord(at:)` (for `this` and for every changed file in `showsTheSame`). The bases of one note therefore load one after another (`Restaurants.md` embeds 14), and each waits for every batch a scan writes and for every refresh that follows a save. Search, the graph and link lookups already read on the four readers (`readOnAReader`, HUNT-316).
- **Refreshing.** A change another app reports with only the vault folder named reaches a base when the spaced scan ends, up to 30 s later (HUNT-042, on purpose). After its own saves, a base runs again unless `showsTheSame` proves the saved files cannot change it.
- **Memory.** Not measured yet. What each base holds: its result's cells, its loaded records for reuse (all candidates, not only rows), and its thumbnails; off screen, an embed's model keeps its result in `EmbeddedBaseModelCache` (8 models, 32 MB estimated). Each run that asks more than 8 link questions (a `file.backlinks` formula, as in `Batikha-Adventures.base`, or `linksTo` over many rows) loads the whole vault's names and links into `BaseLinkMemory` for that run alone, again at every run and once per base.

## 1. Notes in the cloud reach bases

Issue: [#468](https://github.com/Graphite-Note/Graphite/issues/468)

- [ ] After a scan, download Markdown notes the index found in the cloud (at most `maximumIndexedNoteBytes` each; never PDFs, pictures or other files), a few at a time at utility priority, read them as a scan reads, and record one index change per batch so open bases run again.
  Built 2026-12-19, not yet checked in the app: `VaultIndex.notesInTheCloud`, `requestDownloads(ofNotes:root:)` and `readNotesNowOnThisDevice` (`VaultCloudNotes.swift`); the window asks for up to 5,000 notes after each scan and reads those that arrived after 2 s, then 5, 10, 20, 40, 60, 120 and 120 s, one index change per look (`WorkspaceCloudNotes.swift`). The workspace's pass has no test of its own yet.
- [ ] A note reported by another device while in the cloud is downloaded and read the same way.
  Built 2026-12-19, not yet checked: files another app reports start the pass once the index has taken the report in (`applyExternalChanges`); a reported folder starts it through its scan.
- [x] Tests with an injected `CloudFileStatus`: a base filtering on a property shows a note that was in the cloud once it has been read, without opening it.
  Done 2026-12-19: `VaultCloudNotesTests.testANoteInTheCloudIsAskedForAndReachesAPropertyFilterOnceItArrives` (only the note is asked for, not a PDF; nothing is read while it is in the cloud; once it arrives the property filter finds it and the change reports new structure).
- [ ] Checked on the iPad with Optimize Storage: a note made on the Mac appears in a base without being opened.

## 2. Bases read on the index's readers

Issue: [#467](https://github.com/Graphite-Note/Graphite/issues/467)

- [x] Base record loading, property keys and single records read on a reader (`readOnAReader`), outside the actor, so the bases of a note load side by side and never wait for a scan's writes or a refresh.
  Done 2026-12-19: `baseRecords(matching:contents:)`, `baseRecords(matching:contents:reusing:)`, `basePropertyKeys` and `baseRecord(at:)` are `nonisolated` reads on a reader. Covered by the existing base tests (`BaseIndexTests`, `UiBasesRecordReuseTests`, the prefilter tests and `UiBases*`), all passing; the speed-up itself is not measured yet (next item).
- [ ] Measured before and after: a note with 14 embedded bases over a generated vault shaped like the owner's (32,000 files, 3,000 tags), first load and the run after a save, with a scan running and without.

## 3. Less memory per base

Issue: [#469](https://github.com/Graphite-Note/Graphite/issues/469)

- [ ] Measure first: the footprint of the app's process with one large base and with a note of 14 embedded bases, and what of it is results, loaded records, link memory and thumbnails.
- [ ] Load the vault's names and links once per index version for all bases of the vault, instead of once per run of each base.
- [ ] Keep for reuse only what the next run needs (the records of rows and of files close to the filters), not every candidate.
- [ ] Measured after on the Mac and the iPad.
