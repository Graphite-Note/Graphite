# Premium feel: implementation TODO

Created: 2026-12-18 (rewritten from the four GitHub issues, see Decisions).

## Request

Requested 2026-12-11: make Graphite feel premium on the iPhone, the iPad and the Mac, as Apple's apps and the best third-party apps do. A research pass collected rules from Apple's Human Interface Guidelines, WWDC talks and articles on how premium apps feel (motion that fits the platform, no flashing spinners or jumping layouts, the keyboard returned to the note, pressed and hover states, haptics at commits, no fixed waits). One hunter per platform then read the code for places that break those rules. Each item keeps its ID: `IOS-nn`, `PAD-nn` and `MAC-nn`. An item that names another (`= IOS-27`) is the same defect seen on a second platform, fixed once.

## Decisions

- The review ran as 180 findings, 60 per platform. This file lists the 88 items the issues #379 to #382 carry (27, 26, 24 and the 11 of Later). The other findings were handled in a working copy of that run and are not recorded here; none of that work is on main.
- The first version of this file was never committed. The issues point at it, so it is rebuilt here from the issues' own item lines (IDs, wording and file:line references as the issues give them). The line numbers date from 2026-12-11 and will have moved.
- Nothing is ticked on the strength of the issue text. An item is ticked only with the commit and test that fixed it. On 2026-12-18 origin/main's history since 2026-12-11 was read for the files the items name, and the items on files that changed were looked at (below); the commit list shows no change made for this review.
- Numbers missing from a section (IOS-08, PAD-06, PAD-18 and the like) are in Later, which is the one place an ID appears.
- Items marked "(unconfirmed)" were suspected from the code and not seen; confirm them first and drop them if they do not happen.
- Mac items follow [Mac-UX-todo.md](Mac-UX-todo.md): a pointer and a keyboard, no iOS patterns.

## Checked 2026-12-18 against origin/main

- No item is fixed. Files that changed since 2026-12-11 were read for the items they carry: MAC-03 still waits for a double click (`onTapGesture(count: 2)` before `onTapGesture(count: 1)` in `CanvasBoardMacInput.swift`; `f783f490` only gave the keyboard back to the board), MAC-01 still has only quote and dash substitution switched off in `NativeMarkdownEditorMac.swift`, MAC-07 still shows `Color.clear` in `GraphiteWindows.swift`, IOS-04 still observes `keyboardDidShowNotification`, IOS-05 has no `HapticMoment.warning` caller.
- MAC-16 is partly met: `7ea53dd4` (#409) makes and opens a plain note at once on the iPhone and the iPad, and the Mac names it in its file-tree row (`NewNoteNaming.place`); the Mac without a tree still opens a naming sheet, so the item stays open.


## 1. The iPhone

Issue: [#379](https://github.com/Graphite-Note/Graphite/issues/379)

The iPhone's items; the first of each line is its ID.

- [ ] IOS-01 Bug: tap on note/Back/New Note shows nothing for 0.4–0.7 s; row not kept marked
- [ ] IOS-02 Bug: Links/Outline sheet shows false empty states for 250 ms+ (NoteLinksInspector.swift)
- [ ] IOS-03 Bug: reading-view pictures 60 pt spinner then jump to full height (MarkdownPreview.swift:4003)
- [ ] IOS-04 Bug: keyboard avoidance on keyboardDidShow, after the keyboard (FileTreeRowNaming.swift:227, NewTableCellEditing.swift:72) — Looked at 2026-12-18 and left: moving to keyboardWillShow would scroll before the list's keyboard inset exists; needs a simulator check of both sheets first.
- [x] IOS-05 HapticMoment.warning never played; failures silent. Done 2026-12-19: the error alert plays the warning haptic when a message appears or changes (MessageAlert.playsWarning). Covered by PremiumFeelHapticsTests (appearing, replaced, dismissed and unchanged messages; the warning maps to the warning feedback). Checked in the iPhone simulator: a link to a missing note raises the alert. Haptics cannot be felt in a simulator, so the firing is proven by the test.
- [ ] IOS-06 NoticeBanner no transition (MessageAlert.swift:47) — Built 2026-12-18 (NoticeBanner slides in from the top under the control spring, a fade under Reduce Motion); Mac package builds; not seen on a device, so open. Auto-dismiss (PAD-12) is not built. Not ticked: the slide-in was not seen in a simulator (no reachable trigger for a notice in the scripted run).
- [ ] IOS-07 Sheet name fields not focused on open (VaultSwitcher, NewNotebookSheet, BaseViewEditorSheet, MyTemplateDraftSheet)
- [ ] IOS-09 Delayed spinner pops, launch restore hard cut, Base spinner at once (WorkspacePanes.swift:919, BaseDocumentView.swift:477)
- [x] IOS-10 Bug: view-mode haptic fires on programmatic changes (NoteViewModeControl.swift). Done 2026-12-19: the tick follows a counter that only a tap on another segment advances (NoteViewModeControl.isChoice), so commands, links and restored notes stay silent. Covered by PremiumFeelHapticsTests and NoteViewModeControlTests. Checked in the iPhone simulator: tapping the Reading and Editing segments switches the mode.
- [ ] IOS-11 Switcher lookups serial; rows no pressed state (QuickSwitcher.swift:44, QuickPalette.swift:208)
- [ ] IOS-12 Tab count symbol swaps without transition (TabOverview.swift:415)
- [ ] IOS-13 Base count and view switch without transition
- [ ] IOS-14 Properties add/remove/move rows pop (PropertiesPanel.swift:111)
- [ ] IOS-15 Calendar panel instant swaps, identical confirmation, no haptic
- [ ] IOS-16 Completion rows no pressed state; popup vanishes before the edit (EditorCompletion.swift:123)
- [ ] IOS-17 Add Property sheet re-lists per keystroke, heading changes (PropertyAddSheet.swift:76)
- [ ] IOS-18 Pull-down hint swaps; overshoot creates Untitled with no Undo (FileListPullDown.swift)
- [ ] IOS-19 Welcome tour Next→Done instant, no completion feedback
- [ ] IOS-20 Cover/icon/embedded pictures pop from placeholder
- [ ] IOS-21 Picture grid spinner per tile, dead tap, no press state (PictureGrid.swift:93)
- [ ] IOS-22 Search-jump highlight: fixed 250 ms, pops in, 1.8 s hold (NativeMarkdownEditor.swift:2198)
- [ ] IOS-24 Fixed 250 ms in template picker and deep links
- [ ] IOS-25 Timed UIKit curves, Reduce Motion ignored (EmbedDropGap, EmbedBesidePreview, FloatingSelectionToolbar, PencilArcPalette)
- [ ] IOS-26 Haptics missing at commits (new note, capture, bookmark, move, undo, vault, export)
- [ ] IOS-27 Link to Note picker: false "No Results", dismiss waits, no focus (MarkdownPane.swift:1092)
- [ ] IOS-29 Open-note mark teleports between rows (FileListPhone.swift)
- [ ] IOS-30 Plain buttons with drawn backgrounds have no pressed state

## 2. The iPad

Issue: [#380](https://github.com/Graphite-Note/Graphite/issues/380)

The iPad's items.

- [ ] PAD-01 Bug: editor never gets the keyboard back after palette, overview, sheet, tab switch
- [ ] PAD-02 Bug: width change shows another passage, jumps back 0.35 s later (NativeMarkdownEditor.swift:1263)
- [ ] PAD-03 Bug: Esc does not close the tab overview or the over-document sidebar
- [ ] PAD-04 Bug: Library folder open blanks the grid with a spinner at once (LibraryModel.swift:115)
- [ ] PAD-05 Bug: Link to Note sheet flashes "No Results" (= IOS-27)
- [ ] PAD-07 Bug: canvas and graph do not glide on the iPad (CanvasBoardHost.swift:84, GraphCanvas.swift:209)
- [ ] PAD-08 Bug: active tab's medium weight reflows the tabs (WorkspaceTabItem.swift:136)
- [ ] PAD-09 Bug: gallery tap-to-close waits for double-tap failure (FilePreviewPane.swift:249)
- [ ] PAD-10 Bug: embedded PDF/video toolbar buttons 28–34 pt (EmbeddedPDFViewer.swift:245)
- [ ] PAD-11 Tab overview card close: neighbours jump
- [ ] PAD-12 Notice banner no transition, never auto-dismisses (= IOS-06)
- [ ] PAD-13 Split open/close/centre instant
- [ ] PAD-14 Tab strip insert/remove unanimated; no drop insertion mark
- [ ] PAD-15 Library tiles no hover; selection marks pop
- [ ] PAD-16 Pencil bar and other plain buttons no pointer effect
- [ ] PAD-17 Library tile context menu no preview
- [ ] PAD-19 Drawing editor bars jump; saving spinner flashes
- [ ] PAD-20 Embedded PDF annotate bar inserted without animation
- [ ] PAD-21 Search highlight (= IOS-22)
- [ ] PAD-23 Timed curves (= IOS-25)
- [ ] PAD-25 Squeeze palette plain fade (PencilArcPalette.swift:80)
- [ ] PAD-26 Link-preview Close button label-sized
- [ ] PAD-27 Rotation: sidebar visibility set a pass late, unanimated (unconfirmed)
- [ ] PAD-28 Never-loaded tab: blank, spinner, content without fade
- [ ] PAD-29 Zoomed picture loses anchor on size change
- [ ] PAD-30 PDF re-applies zoom 0.4 s after resize (unconfirmed)

## 3. The Mac

Issue: [#381](https://github.com/Graphite-Note/Graphite/issues/381)

The Mac's items.

- [ ] MAC-01 Bug: main Mac editor leaves autocorrect, text replacement, smart insert/delete, completion, data/link detection on (NativeMarkdownEditorMac.swift:90-98)
- [ ] MAC-02 Bug: keyboard not returned to the note after ⌘O, tab click, ⌘⇧], ⌃Tab (WorkspaceTabs.swift:217)
- [ ] MAC-03 Bug: canvas single click waits for double-click interval (CanvasBoardMacInput.swift:82)
- [ ] MAC-04 Bug: right-click in a note awaits plugins before the menu opens; paste too (MarkdownMacTextView.swift:358-390)
- [ ] MAC-05 Bug: tabs activate on mouse-up, no pressed state (WorkspaceTabItem.swift:162)
- [ ] MAC-06 Bug: file-tree folders snap open/shut, rows pop a frame later, whole-folder reloads (MacFileTree.swift:292,336,576)
- [ ] MAC-07 Bug: first window blank Color.clear until WorkspaceModel exists (GraphiteWindows.swift:220)
- [ ] MAC-09 Speed: mouse moves run 4 hit-tests + layout per event (MarkdownMacTextView.swift:123)
- [ ] MAC-10 Mac uses iPhone springs/durations (GraphiteMotion.swift)
- [ ] MAC-11 Keyboard/menu actions animate (Focus Mode, PDF thumbnails, panel fold, Undo bar)
- [ ] MAC-12 Completion popup scales in on every trigger (CompletionPopup.swift:37)
- [ ] MAC-13 IPad grab capsule on the Mac split divider, 27 pt hit zone (SplitDivider.swift:41)
- [ ] MAC-14 Tab overview 1.06 zoom over 0.35 s (TabOverview.swift:267)
- [ ] MAC-15 LibraryView.swift:290 easeOut outside the motion system
- [ ] MAC-16 ⌘N without a tree opens a naming sheet instead of Untitled (NewNoteNaming.swift:25)
- [ ] MAC-17 Fixed 250/150 ms waits between palette steps (GraphiteRootView.swift:752, MarkdownPane.swift:973)
- [ ] MAC-18 Palette selection wraps around; no ⌃N/⌃P, Home/End (QuickPalette.swift:349)
- [ ] MAC-19 Completion rows 46–48 pt on the Mac, no hover (CompletionPopup.swift:159)
- [ ] MAC-20 No middle-click close on tabs
- [ ] MAC-21 Closing a tab reflows the row under the pointer
- [ ] MAC-22 Tab row scrollTo on every resize step (WorkspacePanes.swift:416)
- [ ] MAC-24 Quit saves windows one after another (GraphiteMacScenes.swift:123)
- [ ] MAC-25 PDF thumbnail sidebar springs on every toggle (PDFPane.swift:226)
- [ ] MAC-28 Quick switcher sleeps 60 ms before first search (QuickSwitcher.swift:46)

## Later

Issue: [#382](https://github.com/Graphite-Note/Graphite/issues/382)

Items that wait for a measurement, a larger change, or the move-files work (#370).

- [ ] MAC-08 Speed: note open sets and restyles the whole text synchronously (NativeMarkdownEditorMac.swift:104,122) (needs measuring or a larger change first)
- [ ] MAC-23 Live resize does more than layout per step (needs measuring or a larger change first)
- [ ] MAC-26 Restore on iCloud not traced (unconfirmed) (needs measuring or a larger change first)
- [ ] MAC-27 Seven root sheets; map and reader would suit a window/popover (needs measuring or a larger change first)
- [ ] MAC-29 Sidebar search waits 180 ms before the first character (VaultSidebar.swift:251) (the file is being changed by the move-files work (#370); after it lands)
- [ ] IOS-08 Rename sheet selects the name after a fixed 350 ms (FileSheets.swift:148) (the file is being changed by the move-files work (#370); after it lands)
- [ ] IOS-23 Edge-swipe Home uses a stale list snapshot; cannot regrab during settle (PhoneBackSwipe.swift:125) (needs measuring or a larger change first)
- [ ] IOS-28 Tab overview captures a screenshot inside the tap (TabOverviewModel.swift:48) (needs measuring or a larger change first)
- [ ] PAD-06 Bug: reveal in sidebar scrolls 10 times, fights the person (VaultSidebar.swift:172) (the file is being changed by the move-files work (#370); after it lands)
- [ ] PAD-18 Drop on a file row shows no target; no drop confirmation (VaultSidebar.swift:961) (the file is being changed by the move-files work (#370); after it lands)
- [ ] PAD-24 PDFs have no keyboard commands for pages and zoom (not started)
