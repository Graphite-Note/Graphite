# Making Graphite feel alive: motion and interaction TODO

Created: 2026-12-30.

## Request

Requested 2026-12-30: audit how Graphite behaves (bounce past the end, words that stretch when an abbreviation expands, toggles, springs instead of straight lines, curvature), then "fix it all, do it all".

A second round the same day covered sheets, search, typing, pages and presenting (sections 10 and 11), on the request to keep finding and fixing until told to stop.

The findings, with what happens today, what should happen, the fix and the file, are in `Docs/UX-aliveness-audit-2026-12-30.md`. The IDs in brackets below are that file's.

## Decisions

- Springs come from `GraphiteMotion` and `GestureMotion`. Nothing linear, nothing new under Reduce Motion beyond a fade, and Mac commands stay short and unanimated.
- A lone picture in a note stays square, as Obsidian draws it. Only blocks that already round are given one radius.
- No `matchedGeometryEffect` in a bar's `ToolbarItem`: it aborted the iPad app before.

## 1. Folders and lists

Issue: [#624](https://github.com/Graphite-Note/Graphite/issues/624)

- [x] Opening a folder moves the rows below instead of printing two lists over each other (F1). Done 2026-12-31: the rows already moved, but the system list drew the new rows, and the leaving ones, under them as they passed. Each row of an opened folder now fades in once the rows below have passed it, and the rows of a closing folder fade out before the rows below move up (`FileTreeRowFade`, `FileTreeRowMotion`). Tests: `FileTreeRowMotionTests`. Filmed on the iPad simulator, opening and closing a folder of three notes; not checked on the iPhone, the Mac or a device.
- [x] New, deleted, renamed and re-sorted files at the top of the vault animate (A3). Done 2027-01-01: rows a change takes away fade out before the others move, a row put back waits for its room, and a list put in a new order fades to it instead of flying its rows through one another. Covered by `FileTreeRowMotionTests` and the `FileList*`/`FileTree*` hosted tests on an iPad and an iPhone simulator. Delete, Undo, a rename made on disk and re-sorting were filmed on an iPad simulator; renaming in the name field, a new file, the iPhone and a device were not filmed
- [ ] Library tiles slide and fade when added, removed, sorted or moved (A4, G8)
- [ ] Choosing items keeps the same list and slides the selection in (A10, M3)
- [ ] Bookmark rows swipe to remove, as file rows do (G12)
- [ ] Empty screens bounce when pulled (S6)

## 2. Folding and jumping

Issue: [#625](https://github.com/Graphite-Note/Graphite/issues/625)

- [ ] A heading or list fold in the editing view slides (F2, A7)
- [ ] The editor's fold arrow turns (M5)
- [ ] Jumping to a heading glides while editing, as in Reading view (S2)
- [ ] A fold straight after a jump shows the photos further down in its slide: its picture is taken before they have appeared, so they are missing or pale until it ends
- [ ] The last line under an iPhone's bottom bar is not doubled while a fold slides. Tried 2026-12-31: ending the slide's cover at the bottom inset. The line above the bar stayed doubled, where the system's fade starts, and photos were cut hard at the bar, so it was dropped
- [x] Unfolding a section just jumped to keeps its heading on screen. Done 2026-12-31: the layout after a fold kept the lines below in place, so the fold now puts the tapped line back where it was (`FoldSlide`). Tested by `NoteEditorPlaceAndGuardHostedTests.testUnfoldingASectionJustJumpedToKeepsItsHeadingAtTheTop` (failed before, passes on the iPad and iPhone simulators) and filmed on the iPad simulator; not checked on a device or iPhone Duo

## 3. Zoom, glide and camera

Issue: [#626](https://github.com/Graphite-Note/Graphite/issues/626)

- [ ] Canvas and graph pinch give past the limit and spring back (G4, S1, C5)
- [ ] Canvas zoom commands use a spring that keeps its speed, still under Reduce Motion (S3, C2)
- [ ] The graph's Show All and centre on note travel there (S4, G9, C6)
- [ ] Trackpad scrolling on the Mac graph and board resists past the content and returns (C10)
- [ ] The next note on a map card is under the finger (G10, S8)
- [ ] The pointer changes over the board's and graph's handles on the Mac (C1)

## 4. Going in and coming back

Issue: [#627](https://github.com/Graphite-Note/Graphite/issues/627)

- [ ] The page shrinks into its tab card and a card grows back (F4, A2)
- [ ] A drawing grows out of the note into the editor and returns (A1)
- [ ] A library folder or file is entered and left with a direction (A5)
- [ ] An embedded PDF grows into the full view (A12)
- [ ] Find Note does not leave the button showing under the search field (F5)
- [ ] The phone's Bookmarks, Tags and other lists follow the back swipe (G1)

## 5. Press, tick and selection

Issue: [#628](https://github.com/Graphite-Note/Graphite/issues/628)

- [ ] Cards, rows and days in bases answer the press and the pointer (T1, C4)
- [ ] Checkboxes in bases and properties tick as note tasks do (T2, M7)
- [ ] The chosen pen, size and colour are reached by motion, not a jump (T3)
- [ ] The table add strips answer a finger (T6)
- [ ] The split divider's grabber answers when held (T7)
- [ ] Switching buttons morph their symbol and fill (T8)
- [ ] The Links sheet's capsule slides between tabs (T9)
- [ ] Custom controls answer the iPad pointer (T10)

## 6. Holding, dragging and throwing

Issue: [#629](https://github.com/Graphite-Note/Graphite/issues/629)

- [ ] A held paragraph is picked up, with a haptic and a tick per place (T4)
- [ ] Reordering favourite colours and table rows is felt and springs (T5)
- [ ] A dragged table row or column moves with the finger (G2)
- [ ] The camera preview can be flicked to a corner and gives past the edges (G3, S7)
- [ ] The command palette leaves at the finger's speed (G5)
- [ ] Banners and the Undo bar can be flicked away (G6)
- [ ] A dropped board card or calendar entry settles into place (G7)
- [ ] The audio bar answers while held and lets the note scroll (G11)
- [ ] Picture width, cover position and column width give past their limits (G13, S9)
- [ ] A dragged block on the Mac shows its picture (C3)

## 7. Words, symbols and numbers

Issue: [#630](https://github.com/Graphite-Note/Graphite/issues/630)

- [ ] Long and short wording stretch into each other (M1)
- [ ] "Pull to Add a Page" changes only its first word (M2)
- [ ] Play and Pause morph (M4)
- [ ] The recording control morphs and its time rolls (M8)
- [ ] Copy Code's tick morphs (M9)
- [ ] Page numbers, chips and save status change smoothly (M10)
- [ ] The note's name fades into the phone's bar once the title has scrolled away (M6)
  2026-12-30, on an iPhone simulator: in landscape the name shows in the bar once the title has scrolled away. In portrait the bar's title is set but the system does not draw it, for Home and the five-button group leave no room. The buttons stay as they are (decided 2026-12-30), so this is a landscape behaviour; the system fades the name, not the app.

## 8. Things appearing

Issue: [#631](https://github.com/Graphite-Note/Graphite/issues/631)

- [ ] Base rows and cards travel when sorted, filtered or moved (A6)
- [ ] Warning strips above a document slide in (A8)
- [ ] Writing tools slide in when Write is tapped (A9)
- [ ] Progress cards and the recording preview arrive and leave (A11)
- [ ] The search field rides down with the keyboard on the way to Tags (F3)
- [ ] The outline does not blink after a rename (F6)
- [ ] Calendar months can be swiped and slide (S5)

## 9. Shape

Issue: [#632](https://github.com/Graphite-Note/Graphite/issues/632)

- [ ] Board cards' corners follow their column's (C7)
- [ ] Blocks in a note share one radius (C8)
- [ ] Floating panels share two radii (C9)
- [ ] A code block keeps its corner shape between writing and reading (C11)

## 10. Search, sheets and waiting

Issue: [#633](https://github.com/Graphite-Note/Graphite/issues/633)

- [ ] Sidebar search keeps its last answer while the next is found (R1)
- [ ] A drop onto a note being read shows where it goes and where it went (R2)
- [ ] A plugin block keeps its room while it draws (R3)
- [ ] The scan cover fades in and out (R4)
- [ ] The community plugin list does not move under the finger (R5)
- [ ] A plugin's Install button turns into progress and a tick (R6)
- [ ] The quick switcher's panel resizes with a spring (R7)
- [ ] A folder held under a drag in the library swells and opens (R8)
- [ ] Spinners in sheets wait before showing (R9)
- [ ] New Folder in the Move sheet slides open (R10)
- [ ] A finished transcript card changes smoothly and is felt (R11)
- [ ] The PDF export preview cross-fades between options (R12)
- [ ] Choosing another app in Import cross-fades the form (R13)

## 11. Typing, pages and presenting

Issue: [#634](https://github.com/Graphite-Note/Graphite/issues/634)

- [ ] The suggestion list keeps its side while open (E1)
- [ ] The suggestion list stays where the query starts (E2)
- [ ] Slides move with the finger (E3)
- [ ] PDF page thumbnails travel when moved, added or deleted (E4)
- [ ] An embedded PDF part keeps its room and fades in (E5, E8)
- [ ] The selection bar leaves as it came (E6)
- [ ] The iPhone's Aa and block panels slide over the keys (E7)
- [ ] Presentation controls brighten when touched or hovered (E9)

## 12. Vaults, chips, versions and waits

Issue: [#644](https://github.com/Graphite-Note/Graphite/issues/644)

A third look, 2026-12-31, at what the first two rounds had not: vault switching, properties, the welcome tour, conflicts, imports, waits and Settings.

- [ ] Another vault fades in instead of cutting (V1)
- [ ] A property's chips shrink away and the others move up (V2)
- ~~A tap on the next chip's cross right after removing one removes it too.~~ Dropped 2026-12-31: the chips are still moving then, and the leaving chip taking the tap is what keeps a passing one from being removed. Tried letting the tap through on an iPhone simulator: two taps 0.13 s apart removed a third tag that was sliding past. A tap after the chips have settled removes the chip under it
- [ ] Welcome tour pictures fade in (V3)
- [ ] Deciding about conflicting versions moves and is felt (V4)
- [ ] The split divider and tour columns glide when iPhone Duo's pose changes (V5)
  To check first on a Duo simulator: the system's own movement as the hinge turns may already carry it.
- [ ] A long import ends with a haptic (V6)
- [ ] Sidebar panels and plugin views wait before showing a spinner (V7)
- [ ] The empty tab's rows answer the pointer (V8)
- [ ] Plugin rows open and close in Settings (V9)
  To check first: the list may already animate them.
- [ ] Recording a keyboard shortcut answers (V10)

