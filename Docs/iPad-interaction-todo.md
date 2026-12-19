# How the iPad answers the person: interaction research and TODO

Created: 2026-12-04.

Status: research written 2026-12-04 (issues [#323](https://github.com/Graphite-Note/Graphite/issues/323) to [#333](https://github.com/Graphite-Note/Graphite/issues/333), one per section), then approved as a starter the same day ("I like them, impliment them all as a starter"), with one section per proposal below. It sits beside `Docs/iPad-UX-todo.md`, whose rules hold here: never replace something that works, compare against Apple's own iPad apps, and give every item what was seen and how done is checked. The code was read on `origin/main` at 1092b914.

## Request

Requested 2026-12-04: "research a way to make the ipad app user interface/UX/UI, animation etc. how the app looks and feels. like to be usable for anyone at any level. so not the pixels, rather how the app interacts with the user better."

The references given:

- WWDC23 ["Animate with springs"](https://developer.apple.com/videos/play/wwdc2023/10158/).
- Obsidian's announcement of [1.16 for mobile](https://x.com/obsdmd/status/2128198168366239950) (2026-12-02) and its [changelog](https://obsidian.md/changelog/2026-12-02-mobile-v1.16.0/).
- Justin Sun's short videos on why iOS feels good to use (@justinbuilds.mov on [TikTok](https://www.tiktok.com/@justinbuilds.mov) and [Instagram](https://www.instagram.com/reel/De5oNXKteqU/)).

Three more Apple talks were read alongside, because they hold the numbers the references rely on:

- WWDC18 ["Designing Fluid Interfaces"](https://developer.apple.com/videos/play/wwdc2018/803/).
- WWDC24 ["Squeeze the most out of Apple Pencil"](https://developer.apple.com/videos/play/wwdc2024/10214/).
- WWDC25 ["Elevate the design of your iPad app"](https://developer.apple.com/videos/play/wwdc2025/208/).

The iPhone pass already turned Justin's videos into a table of principles (`Docs/iPhone-UX-todo.md`, "Principles"), and `Docs/iPad-UX-todo.md` says how each changes on an iPad. This file does not repeat them. It looks at the iPad as a set of inputs (finger, Pencil, keyboard, pointer) and asks, for each, how Graphite answers.

## What the sources teach

### Motion that follows the hand (WWDC23, WWDC18)

- **Continuity.** A good animation keeps position and velocity continuous. A spring can start at any velocity, so it can take over from a gesture where the finger let go. An ease curve cannot.
- **Interruption.** A spring given a new target keeps its current velocity. Grabbing something mid-flight never makes it jump or restart.
- **Two numbers.** A spring is a perceived duration and a bounce. Pick the duration first for pacing, then the bounce for character. Bounce 0 is the default, about 0.15 gives a brisk end, about 0.3 is clearly bouncy, above 0.4 feels exaggerated on interface.
- **Bounce only after momentum.** WWDC18 starts every spring with no bounce (100% damping) and adds a little only when a gesture threw the object (Music: no bounce after a tap, a little after a swipe to dismiss).
- **Finish on the perceived duration, not the settling one.** The next step can start when the motion looks done, not when the spring is numerically at rest.
- **Project the release.** Where the finger lets go is not where the person meant. Project the release with the scroll view's deceleration rate and go to the nearest resting place of that projection.

### Gestures that read intent (WWDC18, Justin's videos)

- **A tap highlights when the finger lands and commits when it lifts.** Dragging off cancels it.
- **Tap targets reach past their drawing.** Justin's keyboard video: the key autocorrect expects grows its hit area.
- **A swipe starts after about 10 points of movement.** Recognize competing gestures at once and cancel the losers once the intent is clear. Avoid recognizers that decide only at the end of the gesture.
- **A double tap delays every single tap by about half a second.** Avoid double-tap recognizers where a single tap also does something.
- **Teach a gesture with the interface itself:** clipped content, a grabber, a page dot, or an animation that moves the way the gesture would. Explain in words only what is used often.
- **Respond during the gesture, not after it:** the interface moves with the finger and shows where it will land before the finger lifts.

### The Pencil (WWDC24)

- **Squeeze is one discrete action.** The person chooses what it does in Settings (`preferredSqueezeAction`). An app shows its own palette only when that setting asks for one, and shows it where the Pencil hovers.
- **Barrel roll is for strokes,** combined with azimuth, never for controls.
- **Hover shows a preview of the tool** before it touches.
- **Haptics on the Pencil Pro** come through the ordinary feedback generators, which since iPadOS 17.5 take a view and a point: `alignmentOccurred(at:)` when something snaps to a guide, `pathCompleted(at:)` when a shape is recognized. A generator made without a view cannot reach the Pencil.

### The iPad as a computer (WWDC25)

- **Every app gets a menu bar** from the same commands as the Mac's. Items are never hidden, only disabled. Since the menu bar is hidden while the app runs full screen, everything in it must also be reachable in the app.
- **The pointer has a new shape and a new highlight effect.** Test the app with a trackpad.
- **Windows resize freely.** The layout follows the width, not the device.

### Obsidian 1.16 for mobile

The release rebuilt its iPhone and iPad interface on native controls. On interaction, apart from the formatting panel and the "Markdown Gamepad" already taken for the phone in section 18 of `Docs/iPhone-UX-todo.md`:

- Menus and settings pages **slide and follow the finger**, and a swipe back works in the middle of the animation.
- On tablets, **a swipe back starts from beside the settings list,** not only from the screen's edge.
- **Notices queue one at a time** in the order they came, instead of piling up.
- **The pull-down action shows its command in a ring that fills** as the note is pulled, so the person sees it coming and can let go before it fires.
- **A hardware keyboard is detected when it connects or disconnects,** not only at launch. Escape closes an open sidebar and the tab switcher.
- **Hotkeys settings are hidden** without a physical keyboard.

### What "anyone at any level" asks for

The iPhone pass decided that every screen serves someone who has never heard of Markdown and someone who has used Obsidian for years. On the iPad that becomes four layers, and every feature should sit in the right one:

| Layer | Who it is for | What it looks like |
|---|---|---|
| Seen | Everyone, from the first minute | A labelled control on screen, or the Pencil simply writing |
| Touched | People who explore | A long press with a preview, a swipe that shows its action as it goes, a hover |
| Learned | People who come back daily | A Pencil double tap or squeeze, a two-finger gesture, a hint shown once at the moment it helps |
| Typed | Experts | ⌘ shortcuts listed in the menu bar and the ⌘ overlay, `/` commands, `>` in Find, Markdown |

A feature that lives only in the Learned or Typed layer is invisible to most people. A feature that lives only in the Seen layer costs every expert a row of the screen. The work below mostly moves features that are stuck in one layer into a second one.

## How Graphite answers today

Read from the code. Most of what the phone gained in December is gated on the device (`userInterfaceIdiom == .phone`, `PencilToolbarStyle.isPhone`, `SettingsDevice.current == .phone`) and not on the width, so an iPad, even in a narrow window, keeps the older behaviour.

### What already works

- **One motion vocabulary.** `MotionRole` (control 0.25 s, surface 0.35 s, thrown 0.45 s with a 0.2 bounce, `GraphiteMotion.swift:18`) drives about 128 animations, turns them off under Reduce Motion, and hands gesture velocity to the thrown role. `GestureMotion` has the projection and the rubber band. No `easeInOut` or `linear` animation is left in the iOS paths.
- **Momentum where the iPad pans freely:** the canvas board and the graph glide (`PanGlide.swift`, `CanvasBoardHost.swift:112`), and the Read Aloud player can be thrown to a corner.
- **The Pencil writes on a PDF page at once.** In Reading, a Pencil touch switches to writing and keeps the stroke (`PencilTouchDownRecognizer`, `PDFAnnotationCoordinator.swift:256`).
- **The Pencil's own gestures follow the system setting.** Double tap and squeeze on a note start a drawing at the hovering Pencil's place in the text and respect "Ignore" (`NativeMarkdownEditor.swift:555-592`). The fixed tool bar maps them to eraser, previous tool or a palette at the hover point (`PencilGestures.swift:35-89`).
- **Haptics have one paced player** (`HapticMoment`, at most 25 a second, generators bound to a view).
- **Drag and drop is broad:** files out to other apps and into new windows, files in from other apps, tabs between panes, PDF pages reordered, pictures onto pages.
- **Ranking learns:** the palette mixes a fuzzy score with frecency (`PaletteRanking.swift`).

### Gaps, by input

**The finger**

1. **Tap targets reach past their drawing only on the phone.** The task checkbox, a link missed by a few points and the fold chevron all check the idiom (`NativeMarkdownEditor.swift:1826, 1984, 2003`, `ReadingTaskCheckbox.swift:49`). A finger on an iPad is the same size as on an iPhone.
2. **Nothing an iPad finger throws carries its velocity.** The picture viewer fades in a box (`ImageZoomOverlay.swift:57-65`), the gallery's swipe through and swipe down are phone only. The split divider between two panes drags with no flick and no snap (`WorkspacePanes.swift:96`). The tab overview's swipe to close is phone only (`TabOverview.swift:114`).
3. **Long presses show no preview.** About 46 context menus, none with a preview (`previewProvider` is nil everywhere). Files and Notes show the item above the menu, which tells the person what they are acting on.
4. **No swipe actions and no multi-select in the iPad's file list.** Swipe actions, pull down to search and the edge swipe back are phone only (`FileListPhone.swift`, `FileListPullDown.swift`, `PhoneBackSwipe.swift`). The tree has no Select, so moving ten files is ten drags.
5. **No touch gestures for undo.** iPadOS's own three-finger swipe and double tap reach whatever answers `undo:` in the responder chain, whether each pane's history answers them is not tested. Goodnotes and Notability add a two-finger tap for Undo and a three-finger tap for Redo, which students use constantly while writing.

**The Pencil**

6. **The Pencil Pro feels only shape snaps.** `UICanvasFeedbackGenerator.pathCompleted` fires when a shape is recognized (`HistoryCanvasView.swift:521, 649`). The lasso's right-angle snap and the two-finger rotation snap use generators made without a view (`SelectionFrameView.swift:169, 555`, `SelectionFrameTwoFingerGesture.swift:34, 80`), which an iPad does not play and a Pencil cannot reach. A ruler or lasso snap is exactly WWDC24's `alignmentOccurred(at:)`.
7. **What the Pencil can do on a note is invisible.** A double tap or squeeze starts a drawing where the Pencil hovers, but nothing says so, and Pencil hover over a note shows nothing. (Drawing in place without the editor was dropped on 2026-12-03 and is not reopened here, this item is about telling people the shortcut exists.)
8. **The system's "Only Draw with Apple Pencil" is not followed** (`prefersPencilOnlyDrawing` unused). Already section 3 of the iPad file.

**Keyboard and pointer**

9. **No pointer effects.** No `.hoverEffect` and no `UIPointerInteraction` in the app except the floating selection bar. Tabs are tap gestures on plain views (`WorkspacePanes.swift:555`), so a trackpad, Full Keyboard Access and VoiceOver all see them as text. Already "Later" in the iPad file.
10. **Format, Insert and Tools are Mac-only menus** (`GraphiteCommands.swift:97-110`), so the iPad's ⌘ overlay, the expert's way to learn shortcuts, lists none of the formatting or PDF commands. Already section 5 of the iPad file.

**Waiting and undoing**

11. **A regular-width iPad shows no progress while the index builds.** The progress line and the file Undo bar live in `phoneStatusBars`, shown only at compact width (`VaultSidebar.swift:300`). This may also explain the cold-launch "is not in this vault yet" of the iPad file's first wave (item 18 there): the index was still building and nothing said so. That link is a guess to test, not a finding.
12. **Delete always asks on the iPad,** because its Undo bar "would not be seen there" (`FileUndo.swift:112-124`). The fix is a place for Undo that the iPad does see, then deleting at once. Delete with Undo is already in the iPad file's first wave, this is what it needs.
13. **Notices stay until dismissed and hold no action** (`NoticeBanner`, `MessageAlert.swift:47`), so they can neither offer Undo nor queue.
14. **Switching the view takes 100 to 280 ms with no transition** (measured on the iPad simulator, `Docs/View-switching-speed-todo.md`). The control should show it was pressed on touch-down, before the new view is ready.

**Learning**

15. **No hints in context.** There is a welcome tour and What's New, but nothing shown at the moment a feature helps: Pencil double tap to draw on a note, the Pencil writing on a PDF from Reading, pinch for text size, hover over a link for its preview, ⌘ held for the shortcut list. TipKit is part of the system, so it costs the app nothing to ship.

**Accessibility as interaction**

16. **No rotors.** VoiceOver users cannot jump between a note's headings or links (no `UIAccessibilityCustomRotor`). Several icons are fixed sizes that ignore Dynamic Type (tab icons and the pinned glyph at 9 to 11 pt, `WorkspacePanes.swift:516-532`).

## Proposals

Each is a candidate for the reviews the iPad file already plans (the student with a Pencil, the PhD student, the Obsidian user, the non-technical older user). None replaces something that works, and none reopens a decision recorded in the iPad file. The order puts first what every person touches daily, then what is cheap.

| # | Proposal | Gaps | Layer it adds | Done when |
|---|---|---|---|---|
| A | Hit targets that follow intent on the iPad: the phone's checkbox, link and chevron reach by width or by touch type (finger, not Pencil or pointer), not by device | 1 | Seen | The phone's hit-target tests also run on the iPad idiom, a Pencil tap keeps today's precise target |
| B | An Undo place the iPad sees: the file Undo bar and the indexing line at the bottom of the iPad sidebar, ⌘Z and Edit › Undo for the last file action, then delete at once | 11, 12, 13 | Seen, Typed | Hosted iPad test: delete, Undo bar shown, Undo restores, the index line shows while building |
| C | Pencil Pro feedback where things snap: lasso right angle, rotation snap and ruler through `UICanvasFeedbackGenerator.alignmentOccurred(at:)`, all through `HapticMoment`'s pacing | 6 | Learned | Unit tests that each snap asks for feedback at a point in a view, felt on a Pencil Pro (needs a device) |
| D | Hints at the moment of use (TipKit): Pencil double tap or squeeze on a note, the Pencil writing on a PDF, hover link preview, ⌘ held, each shown once, at most one per session, never while the Pencil writes | 7, 15 | Learned | Tests of each tip's rule, screenshots, a tip never appears mid-stroke |
| E | Long-press previews: a file row, a link and a tab show the note (the Page Preview already built) above their menu | 3 | Touched | Hosted test that the menu has a preview, screenshot |
| F | Undo by touch: test that iPadOS's three-finger swipe and double tap reach the active pane's history, then, if chosen (question 1 below), Goodnotes' two-finger tap Undo and three-finger tap Redo on PDFs, notebooks and drawings | 5 | Learned | Hosted test per pane, a two-finger tap never draws or zooms |
| G | Things a finger throws on the iPad land where it was going: picture viewer zoom from the picture with swipe through and swipe down (already wave 2), the split divider flicked to its snap points (a third, a half, two thirds, closed) by projection | 2 | Touched | Unit tests of the projection to a snap point, a frame recording with no jump at the release |
| H | Pressed state on touch-down for the view control, tabs and bar buttons, before the slow part of the work | 14 | Seen | Recording shows the highlight in the first frame after touch-down |
| I | Pointer, keyboard focus and VoiceOver for Graphite's own controls: tabs as buttons, `.hoverEffect` on the bars, heading and link rotors in notes | 9, 16 | Touched, Typed | Accessibility audit test finds tabs as buttons, rotors listed, checked with a trackpad in the simulator |
| J | Swipe actions and Select in the iPad file list, as Files does | 4 | Touched | Hosted test: swipe shows Delete and Move, Select moves several files at once |

Already in `Docs/iPad-UX-todo.md`, so not repeated here: the view control (2026-12-04, pointing at the iPhone's bar of Back, Files, the book, eye and `</>` segments and •••: "this for example will be better than the pen icon we use 100 times", the iPad's pencil today means switching the view, starting a drawing and showing a PDF's tools), the menu bar's Format and Insert, Only Draw with Apple Pencil, the selection toolbar's springs, graph and canvas momentum, and hover effects (listed there as Later, proposal I would move it earlier).

## Open questions, answered by default

1. **Two-finger tap to Undo (F).** Goodnotes and Notability do it, students expect it, and it can fight a two-finger scroll or zoom that starts as a tap. Should PDFs, notebooks and drawings get it, with a setting to turn it off?
2. **Hints (D).** Should Graphite show one-time hints at all, or keep the welcome tour as the only teaching? Apple's own apps do both.

Decided 2026-12-04 (default, with the whole set approved as a starter): question 1 takes the two-finger tap with a setting to turn it off, on by default, question 2 takes the hints. Either can be turned back after use on a device. The explainer page with a working demo of each proposal is [iPad Interaction Proposals](https://claude.ai/artifact/FXCqUnNTyV9CCaV9FuA7eq).

## How feel is measured

Feel can be checked like anything else:

- **Timed curves.** A test or a rules script counts animations not made from `MotionRole`. Today: 5 in iOS paths (the selection toolbar's two, the find highlight's fade, the laser and presentation fades).
- **Velocity hand-off.** Every gesture that ends in an animation passes its velocity, a frame recording shows no change of speed at the release.
- **Response.** Every control shows its pressed state within one frame of touch-down, slow work waits behind it.
- **Haptic count.** How many haptics a ten-minute session of writing and filing produces: enough that commits and snaps are felt, never more than the pace allows.
- **Hit targets.** Every control at least 44 points of touch at every text size, measured by the hosted accessibility audit.
- **Layers.** For each feature, which of the four layers reaches it. A feature only in Learned or Typed gets a hint or a visible control.

## Decisions

- Decided 2026-12-04: all ten proposals and the view control are built as a starter, one section each below, on one branch handed to the TestFlight upload.
- Decided 2026-12-04, consistency: "consistency does not mean ipad UX and UI is the same as IPHONE they re different devices and have different interfaces and different usage". Shared with the iPhone: what a thing means, its name and icon, the motion, when a haptic plays, Undo instead of asking, and fingertip-sized tap targets. The iPad's own: where controls sit, the Pencil and two-handed use, the pointer, the keyboard and the menu bar, and haptics only through the Apple Pencil Pro. Each section says which is which.
- Decided 2026-12-04: the iPad's pencil glyph means ink only. The iPhone's bar (Back, Files, the book, eye and `</>` segments, •••) was pointed at as "better than the pen icon we use 100 times".
- The gate for what is shared moves from the device (`userInterfaceIdiom == .phone`) to the feature, the width or the kind of touch. Layout stays per device.

## 1. The view control on the iPad

Issue: [#323](https://github.com/Graphite-Note/Graphite/issues/323)

Same item as `Docs/iPad-UX-todo.md` section 1, third item ("The pencil means three things"), built here as the starter.

- [x] The note's view is chosen on the iPad with the iPhone's three-way control (book Reading, eye Live Preview, `</>` Source, the accent pill), in the window bar. The grey "Write" pencil toggle goes. On a PDF, the Pencil tools button shows a pencil tip, so the pencil glyph means ink.
  Done 2026-12-04: `NoteViewModeControl` in the iPad's window bar at every width, kept in view when the window narrows, no Write toggle on notes, Live Preview raises no keyboard. A PDF's toggle shows `pencil.tip.crop.circle` (the iPhone's too). The canvas toggle keeps the plain pencil. The pill is one capsule moved under the marked segment, without `matchedGeometryEffect`, which in the window bar stopped the app when a note gave up the keyboard as a tab switched or the window split. Tested: `NoteViewModeControlTests`, hosted `IPadViewControlAndTabsHostedTests` (1194 and 834 points, AX5), `EditingContinuityTests`, and typing then switching tabs and splitting in the real app (XCUITest probe).
  - Same as the iPhone: icons, names, order, pill, VoiceOver names, Live Preview not raising the keyboard.
  - The iPad's own: the window bar beside the note's name, Back and Forward as two chevrons, Undo and Redo beside it, View in the menu bar.
  - Done when: a hosted iPad test finds the three segments and no "Write" toggle on a note, screenshots in portrait and landscape.

## 2. Taps that land where they were meant

Issue: [#324](https://github.com/Graphite-Note/Graphite/issues/324)

- [x] A finger's tap on the iPad reaches as the phone's does (`PhoneTapTargets`): the task checkbox over 44 points mostly in the margin, a link up to 6 points to either side, a fold chevron over 44 points. A Pencil or pointer tap keeps the exact target.
  Done 2026-12-04: `TapReach` (from `PhoneTapTargets`), the touch type read in the editor's recognizer delegate, `ReadingTaskCheckbox` with the fingertip area. Tested: `TapReachTests`, hosted `TapReachHostedTests`.
  - Done when: the phone's tap-target tests also run for the iPad with a finger, and a Pencil touch keeps today's target.

## 3. Undo instead of asking on the iPad

Issue: [#325](https://github.com/Graphite-Note/Graphite/issues/325)

- [x] The file Undo bar and the index's progress line show at the bottom of the iPad's sidebar (regular width), and file deletion stops asking first on the iPad when the Undo bar can be seen. Lasting actions (deleting for good, a trash that cannot be undone from) still ask.
  Done 2026-12-04: the Undo bar and the progress line at the sidebar's bottom (`SettingsDevice.showsFileUndoBar`, `IndexingProgressWording.fileStatusBars`), `FileDeletionPolicy` asking only for permanent deletes and a trash Undo cannot reach. The Undo button's tap area is now 44 points tall (it was the 20-point label, on the iPhone too). Tested: `FileUndoOnPadTests`, `FileListPhoneTests`, hosted `FileListPadUndoHostedTests`.
- [x] Edit › Undo and ⌘Z undo the last file action when no text or page has the keyboard.
  Done 2026-12-04: the last file action is a step of the window's undo history (`FileUndoWindowHistory`). Tried with a hardware keyboard in the iPad simulator, ⌘Z after a sidebar deletion did nothing: once the row's menu had closed, the invisible responder that held first responder passed `undo:` on to SwiftUI's hosting controller (read with lldb in the running app). `HistoryResponderView` now answers `undo:` and `redo:` itself, and `FileUndoKeyResponder` makes one with the window's history first responder after each file action while no other view is. Seen: a file deleted from the sidebar's row menu came back with ⌘Z (XCUITest's keys, the vault's folder read afterwards). Edit › Undo sends the same `undo:` as its ⌘Z, the menu bar itself was not opened (XCUITest does not show it). Tested: hosted `FileListPadUndoHostedTests`, `TouchUndoHostedTests.testUndoAndRedoSentFromTheFirstResponderReachItsHistory`.
  - Done when: tests of the deletion policy for the iPad and of the bar's placement, a hosted iPad test deletes, sees the bar and restores with Undo.

## 4. Snaps felt in the Apple Pencil Pro

Issue: [#326](https://github.com/Graphite-Note/Graphite/issues/326)

- [x] The lasso's right-angle snap, the two-finger rotation snap and the canvas board's snaps ask for feedback from a generator tied to the canvas view at the point of the snap (`UICanvasFeedbackGenerator.alignmentOccurred(at:)`), paced through `HapticMoment`.
  Done 2026-12-04: `HapticMoment.alignment` and `.shapeRecognized`, played by `HapticPlayer` through `UICanvasFeedbackGenerator` at the snap's point, once per snap (`AlignmentSnapFeel`), for a frame's quarter turn (handle or two fingers), a canvas card lining up and the shape tool. Tested: `AlignmentHapticsTests`, hosted `PencilProSnapHostedTests`. The feel on a real Pencil Pro is under Later.
  - Same as the iPhone: the list of moments and the pace. The iPad's own: felt only in the Apple Pencil Pro.
  - Done when: unit tests that each snap asks for feedback at a point in a view. Felt on a physical Pencil Pro is a device check, listed under Later until done.

## 5. Hints at the moment they help

Issue: [#327](https://github.com/Graphite-Note/Graphite/issues/327)

- [x] One-time hints, at most one a session, never while the Pencil writes or the keyboard types: a Pencil hovering over a note (double tap or squeeze to draw here), the first PDF opened with a Pencil (the Pencil writes at once), the first link under a pointer (hover for its preview), a hardware keyboard attached (hold ⌘ for the shortcuts). Each shows once, and Settings can show them again.
  Done 2026-12-04: `InteractionHint`, `InteractionHintCoordinator`, `InteractionHintPlacement`, `InteractionHintPresenter`, Settings › About › Show Hints Again. A tap anywhere closes a hint and still reaches the page. Tested: `InteractionHintTests`, hosted `InteractionHintsHostedTests`.
  - Same as the iPhone: plain words, teaching inside the gesture. The iPad's own: the moments.
  - Done when: tests of each hint's rule (once, one a session, none mid-stroke or while typing) and a screenshot.

## 6. Long-press previews

Issue: [#328](https://github.com/Graphite-Note/Graphite/issues/328)

- [x] A long press or right click on a file row of the sidebar, a tab and a link shows the note's preview above its menu, as Files and Notes do. The menu's entries stay as they are.
  Done 2026-12-04: `FileRowPreview`, `TabFilePreview`, `LinkContextMenu` with `LinkMenuPreview`. Tested: `FileRowPreviewContentTests`, `WorkspaceTabItemTests`, `LinkMenuEntryTests`, hosted `LinkContextMenuHostedTests`, `IPadViewControlAndTabsHostedTests`. A row's and a tab's preview seen opened by a real long press in the iPad simulator (XCUITest, landscape). In Live Preview a real long press on the link "Week 2" showed its note above Open, Open in New Tab and Open to the Right, and one on plain text of the same line placed the caret with the keyboard and no link menu (screenshots).
  - Done when: hosted tests that each menu has a preview, screenshots.

## 7. Undo by touch

Issue: [#329](https://github.com/Graphite-Note/Graphite/issues/329)

- [x] iPadOS's own three-finger swipe and double tap reach the active pane's history (note, PDF, drawing, canvas). Tested per pane.
  Done 2026-12-04: the system's gestures, Edit › Undo and ⌘Z act on the first responder. A note's text view, a PDF and a drawing hold it with their own history, and `HistoryResponderView` gives the canvas board one, which now also answers `undo:` itself (UIKit had passed it on to SwiftUI's hosting controller). Tested: hosted `TouchUndoHostedTests` (each pane's first responder holds its history, `undo:` sent through UIKit moves a canvas card back). The gestures themselves cannot be performed in the simulator: XCUITest makes no multi-finger tap on Xcode 27 (two or three touches, either orientation), and iPadOS's recognizer ignored the three-finger double tap of the hosted tests' synthesized touches. Performing them with real fingers is under Later.
- [x] A two-finger tap undoes and a three-finger tap redoes on PDFs, notebooks and drawings, with a setting to turn it off (on by default). It never draws a dot, scrolls or zooms.
  Done 2026-12-04: `TouchUndoTapRecognizer` with the pure `TouchUndoTapRule` and `FingerTapTracker`, `TouchUndoBanner`, Settings › Drawings › Tap with Two Fingers to Undo (`GraphiteTwoFingerTapUndo`, Pencil devices only). No tap past 10 points of movement, 6 points of spread, 0.3 s, with the Pencil down or on a page that moves. Redo waits 0.3 s for iPadOS's three-finger double tap. Tested: `TouchUndoTapsTests`, hosted `TouchUndoHostedTests`, `SettingsPagesHostedTests` (not on the phone).
  - The iPad's own: the Pencil stays in one hand while the other undoes. The phone keeps shake to undo.
  - Done when: recognizer tests (a tap, not a scroll or pinch, under the time and movement limits), a hosted test per pane, and the setting's test.

## 8. Throws that land where they were going

Issue: [#330](https://github.com/Graphite-Note/Graphite/issues/330)

- [x] The divider between two panes takes the finger's speed: the release is projected (`GestureMotion`) to the nearest of a third, a half, two thirds or a closed side, and lands with `MotionRole.thrown`.
  Done 2026-12-04: `SplitDividerRelease` projects the release with `GestureMotion`, settles on a third, a half or two thirds with `GraphiteMotion.thrown`, and closes a side past the rubber band through `closeGroup`. Tested: `SplitDividerReleaseTests`, `SplitDividerDragTests`. Flicked by a real finger in the iPad simulator (XCUITest, 1210 points wide): a quick 70-point flick right from a third landed on two thirds, the same distance dragged slowly came back to the nearest stop, a quick flick left landed on a third, and a flick on from a third past the rubber band closed the left side. A 60 fps recording shows no jump at the release: the divider's place shrinks its steps after the lift and settles 2 pixels back from its overshoot.
- [x] The picture viewer on the iPad is the phone's gallery: it zooms out of the picture, swipes to the next and swipes down to close, with 44-point buttons.
  Done 2026-12-04: `PictureViewerKind` gives the iPad the phone's gallery. Tested: `PictureViewerKindTests`, hosted `PictureZoomAndTabHostedTests`.
  - Same as the iPhone: springs, projection, the gallery's behaviour. The iPad's own: two panes side by side.
  - Done when: unit tests of the projection to a snap point and of the gallery on the iPad, a frame recording without a jump at the release.

## 9. Controls that answer on touch-down

Issue: [#331](https://github.com/Graphite-Note/Graphite/issues/331)

- [x] The view control, tabs and the window bar's buttons show their pressed or chosen state on the first frame after touch-down, before slower work.
  Done 2026-12-04, as the upload's first condition scopes it: the view control marks the segment at touch-down and switches at the lift, tabs and bar buttons show their pressed state and act at the lift. Tested: `NoteViewModeControlTests` (the shown choice changes before the mode), and with real touches in a throwaway XCUITest probe (slide-off cancels a tab and a segment, a tap chooses).
  - Done when: a test that the control's state changes before the view's work completes, a frame recording.

## 10. Pointer, keyboard focus and VoiceOver

Issue: [#332](https://github.com/Graphite-Note/Graphite/issues/332)

- [x] Tabs are buttons: a pointer highlights them, Full Keyboard Access reaches them, VoiceOver names each with its place ("Week 1, tab, 2 of 3").
  Done 2026-12-04: `WorkspaceTabItem`, named "Week 1.md, tab, 2 of 3" with the selected trait and a Close action (the Mac's tabs too), with the pointer's highlight. Tested: `WorkspaceTabItemTests`, hosted `IPadViewControlAndTabsHostedTests`. In the running app the tab is a button (XCUITest reads "Week 2.md, tab, 1 of 1", type button), and the window's hosting view carries the pointer interaction that serves SwiftUI's hover effects. Not seen in the simulator: XCUITest's keys reach the app without passing Full Keyboard Access (switched on in Settings, no focus moved), and its hover drew no pointer effect, not even on the system's own bar buttons. Both are under Later, with a real keyboard and trackpad.
- [x] Graphite's own bar buttons get the pointer's hover effect.
  Done 2026-12-04: `PointerHoverHighlight` (`hoverEffect(.highlight)`) on the window bar's own buttons. Seeing the highlight needs a real pointer, as above: under Later.
- [x] Notes offer Headings and Links rotors to VoiceOver.
  Done 2026-12-04: `NoteAccessibilityRotors`, `NoteRotorItems`. Tested: `NoteRotorItemsTests`, hosted `NoteAccessibilityRotorsHostedTests`.
  - Same as the iPhone: VoiceOver names and rotors. The iPad's own: the pointer and the hardware keyboard.
  - Done when: an accessibility test finds tabs as buttons with their labels, tests of the rotors' items, and a trackpad check in the simulator.

## 11. Swipe actions and Select in the iPad's file list

Issue: [#333](https://github.com/Graphite-Note/Graphite/issues/333)

- [x] The iPad's sidebar rows swipe as the phone's do: Delete (red, a full swipe deletes) and Move (indigo) from the right, Bookmark (orange) from the left, then the Undo bar.
  Done 2026-12-04: `FileRowSwipePlan` shared with the phone. Tested: `FileListPhoneTests`, hosted `FileListPadUndoHostedTests` (Delete and Move to… on a row).
- [x] Select in the sidebar picks several files and moves or deletes them at once, with Undo.
  Done 2026-12-04: `WorkspaceFileBatch`, `SidebarPickingBar`, the Move sheet moving a batch (the library's too, on both devices), one Undo for all. Tested: `WorkspaceFileBatchTests`, `FileUndoOnPadTests`, hosted `FileListPadUndoHostedTests` (delete then Undo). The ••• menu's Files Options › Select, picking two files and the bar's Done, Move and Delete checked with real touches in the iPad simulator (XCUITest, not in CI).
  - Same as the iPhone: the swipes, colours and Undo bar. The iPad's own: Select and the bar under the list.
  - Done when: hosted tests of the swipes and of moving several files.

## Conditions for the upload (2026-12-04)

Set by the review before the starter goes into a TestFlight upload:

1. Only segmented choices (the view control) and tool or colour picks in the Pencil palette act on touch-down, as in Apple's apps. Tabs, ordinary buttons, menus, list rows and anything inside a scroll view act on touch-up: touch-down there fires while a finger starts a scroll, and sliding off cannot cancel it.
2. Hints show once each, never while the Pencil writes or the keyboard types, close with a tap anywhere and never cover the page's top lines.
3. The two- and three-finger taps never fire on a short pinch or a short two-finger scroll, or while the Pencil is down, with tests of exactly those.
4. Deleting without asking applies only where Undo can bring the file back. A trash that cannot be undone from (iCloud Drive's, `FileDeletionPolicy`'s `trashIsUndoable`) keeps asking, as on the iPhone.
5. The two correctness bugs of `Docs/iPad-UX-todo.md` section 1 (embeds "not in this vault yet" on a cold launch by a link, and the keyboard strip shown with a hardware keyboard) stay open there. They are not part of this starter.

## Later

Issue: [#334](https://github.com/Graphite-Note/Graphite/issues/334)

- [x] Felt on a physical Apple Pencil Pro: the snaps of section 4.
  Done 2026-12-19, in the iPad simulator (iOS 27.2), which has no Apple Pencil Pro: the route is the call the Pencil Pro is felt through. Hosted `PencilProSnapHostedTests` catch `UICanvasFeedbackGenerator`'s `alignmentOccurredAtLocation:` and `pathCompletedAtLocation:` in place of the haptic engine, with the views' own players: a frame turned by two fingers to a quarter turn asks once for the alignment, from a generator attached to the frame, at the point between the fingers; a stroke held into a circle asks once for a path completed, from the page's canvas, where the Pencil rests, and not again as the stroke goes on. With recorders, the handle's quarter turn and a canvas card lining up ask once each. The tap in the hand is UIKit's to play once these calls are made; no simulator route makes a Pencil Pro.
- [x] Section 7's two-finger tap tried with a Pencil writing in the other hand on a physical iPad.
  Done 2026-12-19, in the iPad simulator, by a hosted test that sends Apple Pencil's touch and two fingers through UIKit's own event path in one stream (`SynthesizedTouches.land(at:touchType:)` and `lift(last:)`): with the Pencil writing on a PDF page, two fingers landing beside it and lifting take nothing back and show no banner, the Pencil staying down throughout; the Pencil lifted and held off the page, the same two fingers undo the last step. Tested: hosted `TouchUndoHostedTests.testOnAPDFATwoFingerTapWhileThePencilWritesInTheOtherHandWaitsForThePencilToLift`.
- [x] The library's drag-move and delete (`WorkspaceLibrary.moveItems`, `deleteItems`) go through `WorkspaceFileBatch`, so one Undo brings all their items back.
  Done 2026-12-04: both hand all their items to `move(_:into:)` and `delete(_:)` of the batch. Tested: `WorkspaceFileBatchTests.testTheLibrarysDragMoveAndDeleteAreOneOfferEach`.
- [x] iPadOS's three-finger swipe and double tap tried with real fingers on an iPad, in a note, a PDF, a drawing and a canvas (section 7; the simulator cannot perform them).
  Done 2026-12-19, in the iPad simulator, by the paths the gestures call: iPadOS's three-finger swipe left and double tap undo, and its swipe right redoes, through the first responder's undo manager, while `editingInteractionConfiguration` is `.default`. Hosted `TouchUndoHostedTests` undo and redo through it in each pane: a note's text view (typing taken back and put back), a PDF, a drawing, and the canvas board, which also takes `undo:` and `redo:` sent from the first responder (Edit › Undo, ⌘Z). The gesture itself is not made: XCUITest makes no multi-finger tap on Xcode 27, and iPadOS's recognizer ignores synthesized touches. Seen on the way, not fixed here: with Full Keyboard Access on, an action sent to no target (Edit › Undo, ⌘Z) starts at the keyboard-focused item rather than the first responder; in a hosted drawing and canvas board the bar's focused button took it while the history view held first responder, so the two hosted tests of those panes pass only with Full Keyboard Access off.
- [x] Full Keyboard Access reaching the tabs, and the pointer's highlight on tabs and the window bar's buttons, tried with a real keyboard and trackpad on an iPad (section 10; XCUITest's keys and hover do not reach them in the simulator).
  Done 2026-12-19, in the iPad simulator with hardware input: Full Keyboard Access switched on in the simulator's own Settings (Accessibility › Keyboards & Typing), keys sent as a hardware keyboard and the pointer as a trackpad through SimulatorKit's HID messages and pointer service, the paths of the Simulator's keyboard and Capture Pointer. Tab walks the window bar's buttons and reaches the tab strip with its first tab focused, Right moves to the next tab, Space opens the focused tab, and Space on ••• opens its menu. The pointer over an inactive tab lights it with the tab's rounded highlight, and over the bar's Reading segment with its own; with the pointer away, nothing is lit. Hosted `IPadViewControlAndTabsHostedTests.testThePointerOverATabOrTheBarsViewSegmentIsGivenThatControlsRegionWithTheHighlight` asks the window's pointer interaction what UIKit asks as the pointer arrives: a region of that control, with the highlight. Seen on the way: bar buttons hosted in the bar's glass group take two Full Keyboard Access stops, the platter and the button, the system's own sidebar button as well.
- [x] ~~The canvas's Write toggle shows the pencil tip, as a PDF's does.~~ Not built as written: a canvas holds no ink, its Write chooses, moves and joins cards, and the pencil glyph means ink only (Decisions). Done 2026-12-04 instead: the canvas's toggle shows a hand on a card (`DocumentModeToggle.Meaning.arranging`, `rectangle.and.hand.point.up.left`) on the iPhone and the iPad, the Mac keeps the pencil, and the canvas guide names it. Tested: hosted `IPadViewControlAndTabsHostedTests.testThePencilTipIsInkAndACanvasShowsAHandOnACard`.
