# Renaming without waiting: implementation TODO

Created: 2026-12-14.

Status: sections 1 and 2 built and tested on 2026-12-14; section 3 measured on the Mac and the iPad simulator. Issues: [#416](https://github.com/Graphite-Note/Graphite/issues/416) (section 1), [#417](https://github.com/Graphite-Note/Graphite/issues/417) (section 2), [#418](https://github.com/Graphite-Note/Graphite/issues/418) (section 3).

## Request

Reported 2026-12-14: "renaming any file, is super buggy", on the iPad, the Mac and the iPhone; the app looks frozen (a beachball, or taps and typing not answered) while it is slow.

## Decisions

- Measured in vaults made up for the purpose, never a person's notes: `OwnerShapedVault.ownersSize` (1,400 notes, 31,400 pictures, 3,174 tags, about 32,800 files) and a generated vault of 32,101 notes in course folders that link to each other. Both on this Mac's disk; a vault in iCloud Drive was not timed (section 3).
- A rename is a move (`WorkspaceModel.move`): it waits for this launch's index scan (up to 10 s), saves open notes, plans the link changes (`VaultFileOperations.linkUpdates`), moves, writes the linking notes, then lists the tree again.

## 1. Folder renames planned in seconds, not minutes

Issue: [#416](https://github.com/Graphite-Note/Graphite/issues/416)

Found 2026-12-14 in a Debug copy of the Mac app with the vault of 32,101 notes: renaming the folder "Signals" (3,210 notes) left its old name in the tree for about 3 minutes before anything moved on disk. `sample` of the app put the index's writer in `linkUpdates` → `linkingNotes(to:)` → `backlinkSources` → `resolvedPaths`: the notes linking into the folder were looked up one moved file at a time, each lookup resolving its candidate links again. The main thread itself was mostly idle, but the tree kept the old name and a second rename of the item was refused as already moving.

- [x] The notes linking to any moved file are read together. Done 2026-12-14: `VaultIndex.backlinkSources(toAnyOf:includesPropertyLinks:in:)` reads the link rows for 200 moved files a query and resolves each written target once per folder and kind; `linkingNotes(toAnyOf:)` is what `linkUpdates` and the PDFs' section links (`pdfsLinkingToSections`) ask. Timed in the package test with the generated vault (Debug): the 3,210 files' linking notes in 1.8 s, where one file at a time took 0.22 s per 300 files and grew with the vault's links. Test: `FolderRenamePlanningTests.testTheNotesLinkingToAFoldersFilesReadTogetherAreThoseEachFileFindsAlone` (every kind of link: by name, picture, path end, root path, alias, property, relative Markdown link).
- [x] In a linking note that stays where it is, only the links that may reach a moved file are resolved. Done 2026-12-14: resolving a link costs a file check and an index read, about 3 ms per linking note, 1.7 s for a folder of 107 notes and about 33 s for the 11,046 notes linking into "Signals". `MovedFileNames` holds the moved files' folded names and aliases; a link whose path, path end, name with or without its extension and (for a Wikilink) alias name none of them is left alone. A moved note's own links are all resolved, as their relative paths change. Tests: `FolderRenamePlanningTests.testOnlyLinksNamingNoMovedFileOrAliasAreLeftUnresolved`, `testRenamingTheFolderRewritesEveryKindOfLinkToItsFiles`, and every rename and move test of the package.
- [x] A link from the vault's root keeps its slash when a move rewrites it. Found 2026-12-14 while testing: `[[/Course/Week 1]]` became `[[Lectures/Week 1]]`, which names the end of any path and could reach another file. `LinkRewriter.pathPart(linkingTo:…)` keeps a written leading `/`. Test: `FolderRenamePlanningTests.testRenamingTheFolderRewritesEveryKindOfLinkToItsFiles`.
- [x] A rename asked while this launch's scan runs says it is under way. Done 2026-12-14: the move waits up to 10 s for the scan, and until now said nothing while it waited, the item keeping its old name; "Moving “…”…" now shows after a second of that wait as of any slow move. Test: `FilesAndSavedDataTests.testAMoveWaitingForTheScanSaysItIsMovingThenWhyItStopped`.

## 2. The Mac tree renames the folder picked

Issue: [#417](https://github.com/Graphite-Note/Graphite/issues/417)

Found 2026-12-14 in a Debug copy of the Mac app: with a note open, a click on a folder's row selected it, and unfolding it gave the selection back to the open note's row as the tree listed the folder, so Return renamed the note, and ⌘⌫ and ⌘C acted on it, instead of the folder.

- [x] A folder picked in the tree stays selected until another file opens. Done 2026-12-14: `FileTreeController.outlineViewSelectionDidChange` keeps a folder the person picks, as a folder revealed was kept (`folderKeptSelected`). Test: `FileTreeKeysMacTests.testAFolderPickedStaysSelectedWhenItUnfoldsAndReturnRenamesIt`.

## 3. Single renames timed on every device

Issue: [#418](https://github.com/Graphite-Note/Graphite/issues/418)

- [x] Time a note's and a picture's rename in a window of the vault of the real vault's shape. Done 2026-12-14 (Debug, `updatesLinksAutomatically` on, four notes of "Course 0" and a picture of "Attachments/Batch 0", three folders open in the tree, 1,194 rows). Mac, List mode: renamed in 39 to 85 ms, the main thread's own time 51 to 90 ms, longest step 27 to 39 ms; Library mode: 28 to 107 ms, 33 to 94 ms, 15 to 43 ms; a picture 18 to 25 ms. iPad simulator (iPad Pro 11-inch (M5), iOS 27.2, the hosted tests' build, two runs), List mode: 22 to 113 ms, 34 to 162 ms, 26 to 57 ms; Library mode: 25 to 90 ms, up to 37 ms, 9 to 37 ms; a picture 38 to 53 ms. No step reached the length of a freeze.
- [ ] Time a rename in a vault in iCloud Drive, on the Mac and on a physical iPad, where the move, the linking notes' writes and the tree's listing go through file coordination. Not done: it needs a test vault put in iCloud Drive, which was not agreed.
- [ ] Find the freeze reported on the devices. The steps timed here do not freeze; what the reported vault holds beyond them (iCloud, community plugins, more open tabs) is not known. A frozen window records itself in `Library/Diagnostics` (`MainThreadWatchdog`); those records from a device that froze would show where.
