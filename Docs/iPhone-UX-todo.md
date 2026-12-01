# How the iPhone looks and feels: implementation TODO

Created: 2026-12-01.

Status: research done 2026-12-01 (principles, a review of main 47113297 in an iPhone simulator, a survey of the iPhone code). Nothing built yet. Issues: [#292](https://github.com/Graphite-Note/Graphite/issues/292) to [#302](https://github.com/Graphite-Note/Graphite/issues/302), one per section, linked under each heading.

## Request

Requested 2026-12-01: "we need to start working on the UI and Ux, animation etc. how the app looks and feels. like to be usable for anyone at any level." The reference is Justin Sun's short videos on why iOS feels good to use (@justinbuilds.mov on [TikTok](https://www.tiktok.com/@justinbuilds.mov) and [Instagram](https://www.instagram.com/reel/De5oNXKteqU/)): "this is what makes the app nice to use". The iPhone, the iPad and the Mac each get their own curated experience, not one layout stretched across three devices. The iPhone comes first, one UI and UX feature at a time.

The same day, two parts of today's iPhone app were singled out as mediocre: the bottom bar (back and forward, quick switcher, new note, tabs, command palette) and the toolbar above the keyboard.

## Decisions

- Decided 2026-12-01: the iPhone first, then the iPad, then the Mac, each with its own TODO file.
- Decided 2026-12-01: one feature at a time, in the order of the sections below. The bottom bar and the keyboard toolbar come first because they are on screen almost all the time and were the two pieces called mediocre. The motion and haptics rules (section 1) come before them, so that every later section uses the same springs and the same haptics.
- The iPhone is "Obsidian in Swift": notes, files, search and speed first. Drawing and PDFs come last on the phone.
- Every section is checked in an iPhone simulator built from the current `origin/main`, with the Graphite Guide vault (`Guide/Graphite Guide`), in light and dark mode and at the largest text size, before its items are ticked.

## Principles

These come from the reference videos, which describe iOS 27's own code as decompiled by their author, so the exact numbers are not verified. Apple's WWDC18 talk "Designing Fluid Interfaces" and the WWDC23 talk ["Animate with springs"](https://developer.apple.com/videos/play/wwdc2023/10158/) teach the same ideas.

| Principle | The iOS example | What it means for Graphite |
|---|---|---|
| Springs, not timers | An animation grabbed halfway keeps its speed instead of restarting from zero. SwiftUI's presets are all springs with more or less damping. | Every animation can be interrupted and continues from where it is, with the velocity it had. No `easeInOut(duration:)` on anything a finger can touch. |
| Predict where the finger was going | The shutdown slider projects the finger 0.3 s past the release, so a quick flick counts as much as a full drag. | Swipe to close a picture, swipe actions on files, sheets and the bar's hide on scroll decide from the projected end, not from where the finger stopped. |
| Rubber band with a ceiling | Pulling past the end gives less the further the finger goes, `(1 − 1/(x·c/d + 1))·d`, and never more than one screen. | Graphite's own pans (graph, canvas, picture viewer, any custom drag) use the same curve at their edges. |
| Read intent from motion | The home bar averages the finger's speed over the last 1/24 s: a fast flick goes home, a pause opens the app switcher, and the pause threshold rises the longer the finger hesitates. | Thresholds with hysteresis for full swipes and pull-down actions, so a slow drag never fires them by accident and a deliberate one always does. |
| Calm haptics | Each tap is a 15 ms waveform with an intensity and a sharpness, at most 25 per second. Felt thousands of times, never noticed. | A haptic only where something commits or snaps (a task ticked, a file deleted, a detent reached), rate-limited, never on plain navigation. |
| Certainty matches the cost of a mistake | Shake to undo acts loosely because Cancel fixes it. Crash detection needs near-proof because a wrong call reaches emergency services. | Actions that can be undone happen at once and offer Undo. Only lasting ones (emptying the trash, removing a vault) ask first. |
| Frecency | The emoji keyboard scores each use with a six-minute half-life, so it feels predictive without predicting anything. | The quick switcher, the command palette, link and tag suggestions and recent files rank by frequency and recency together. |
| Invisible hit targets that follow intent | The key autocorrect expects grows its tap area, up to twice the distance to the key actually hit. | A checkbox, a link or a small tag chip accepts a tap a little outside its drawing. A tap between a link and plain text goes to what the user most likely meant. |
| Acceleration | The space-bar trackpad moves 1:1 when slow and with a square root when fast. | Scrubbing through a long note, the scroll indicator and cursor moves follow the same curve. |
| Organic, unsynchronised motion | App icons jiggle on three axes with different periods and random phases, so no two move together. | Any looping animation (a selection mode, a waiting state) never runs in lockstep across items. |
| Jakob's Law | People spend most of their time in other apps and expect yours to work like them. | Behave like Notes, Files, Mail and Obsidian mobile: swipe to delete, pull down to search, edge-swipe back, no ⌘ on a phone. |

## Review of 2026-12-01

Method: `origin/main` at 47113297, built for an iPhone 17 Pro simulator (iOS 27.2), with the Graphite Guide vault, plus a survey of the code paths that apply to a compact width. An earlier pass the same day ran on an older checkout (747b79ef, 465 commits behind) and is kept only where main shows the same thing.

### What works

- Motion is mostly springs (`.snappy`, `.smooth`) through `GraphiteMotion`, which turns animation off under Reduce Motion.
- The file list is clean and readable, with the vault name as its title and a segmented picker for Files, Tags, Properties, Bookmarks and the calendar.
- The reading view of the Guide's dashboards looks good on a phone: the cover, the icon, emoji link lists, coloured headings, callouts and the Recipes gallery base.
- Note text follows the system text size, and the keyboard toolbar keeps Find and Hide Keyboard pinned at its end.
- Settings is a standard grouped list.

### Problems seen on screen

1. Launch lands on a blank "No file is open" page (a back arrow, five blue links) instead of the file list or the last note.
2. The welcome tour has eleven pages. Its first page talks about Apple Pencil handwriting and lecture recordings, which a phone does not have, and shows an iPad screenshot shrunk to fit, unreadable on a phone. The next feature row is cut off below it.
3. A note opens on its Properties box, with a remove × on every tag. That stays the same in the reading view. The Guide's dashboards show `icon` and `banner` as raw properties in Live Preview.
4. The note's title in the navigation bar keeps `.md` ("Start here.md", "Recipes.md").
5. The pencil button shows a state (filled blue while editing) but reads as an action. Reading and editing look almost the same apart from the properties box.
6. With the keyboard hidden while editing, no Undo or Redo is on screen. Only shaking the phone undoes.
7. Settings opened twice without being asked (General, then Appearance) right after the Campus Courier dashboard was opened by a link. The cause was not found.
8. The command palette uses desktop words ("Toggle left sidebar", "Quick switcher: Open quick switcher") and ranks commands by last use only (`QuickPalette.swift`, eight recent identifiers).
9. **The bottom bar** (`compactBottomBar` in `GraphiteRootView.swift`) is five separate glass circles of equal weight: a back and forward capsule whose forward chevron is usually greyed out, a page with a magnifier (the quick switcher), a new note, a "1" in a square (the tabs), and ⌘ (the command palette). Nothing is primary. The icons need explaining, ⌘ means nothing to most iPhone users, and its back means history while the back arrow at the top means the file list. The bar stays on screen while reading, and text runs behind it.
10. **The keyboard toolbar** (`EditorKeyboardToolbar.swift`) is a full-width, flat grey strip (`systemChromeMaterial` with a hairline on top and hairline dividers) with square corners, set on top of iOS 27's rounded, floating keyboard. Their shape, colour and margins do not match. The 16 pt symbols are `secondaryLabel` grey, so every button looks disabled. The trailing fade dims the sixth button (the tag) until it reads as broken rather than as "more". "AA" for headings is unclear. Bold and Italic show no state when the selection is already bold or italic. The order is fixed and cannot be changed (Obsidian mobile lets it be changed).

### Problems found in the code

- Haptics: three call sites in the whole app, all in drawing tools (`SelectionFrameView.swift`, `HistoryCanvasView.swift`, `CanvasBoardHost.swift`). Ticking a task, deleting, moving and closing a tab give no feedback.
- The file list has no swipe actions and no pull-down action. Delete and move ask first through `confirmationDialog` and offer no undo afterwards. `NoticeBanner` has no action button to hold an Undo.
- Several things appear with no animation: link and tag suggestions (`CompletionPopupOverlay`, a `.transition(.opacity)` that nothing animates), `NoticeBanner`, reading-view heading folds (callout folds animate), editor folds, heading jumps, and the bottom bar when the keyboard moves.
- The picture viewer (`ImageZoomOverlay.swift`) fades in with `.easeOut(duration: 0.15)` instead of zooming from the picture, and has no swipe down to close.
- Pans without momentum or rubber band: the graph (`GraphCanvas.swift`) and the canvas.
- iPad-sized pieces on the phone: the suggestions box is a fixed 360 pt wide (`EditorCompletion.swift`), the graph's settings popover becomes a full sheet, the Links and Outline inspector sheet has no detents, and the Settings text names features the iPhone lacks (HUNT-248).
- Touch targets under 44 pt: the Tab Overview close button (28 pt), the picture viewer's buttons (36 pt), the welcome tour's dots (about 19 pt), the reading view's heading fold (28 pt), the undo history scrubber (26 pt).
- Two "New" flows: the bottom bar opens a plain name form, the file list's New opens the full picker.
- The room below the text is a fixed 160 pt on iOS and half the visible height on the Mac.

## 1. Motion and haptics rules

Issue: [#292](https://github.com/Graphite-Note/Graphite/issues/292)

- [ ] One set of named springs in `GraphiteMotion` (for example a quick one for small controls, a smooth one for sheets and overlays, a bouncier one for things the finger throws), used everywhere instead of ad hoc durations.
- [ ] A rule and a helper for gestures that end in an animation: hand the gesture's velocity to the spring and decide from the projected end point (`predictedEndTranslation`, or the 0.3 s projection) rather than the release point.
- [ ] A shared rubber-band function with a ceiling for Graphite's own pans.
- [ ] A short haptic vocabulary (commit, snap, warning, selection tick), rate-limited, through `.sensoryFeedback` in SwiftUI and the feedback generators in UIKit, and the list of moments that get one.
- [ ] Everything still respects Reduce Motion, and haptics follow the system's setting.

## 2. The bottom bar and getting around

Issue: [#293](https://github.com/Graphite-Note/Graphite/issues/293)

- [ ] Redesign the bar on the iPhone: fewer, grouped glass controls with one primary action, following how Apple's own apps lay out an iOS 26 and later bottom bar, checked against a sketch before building.
- [ ] No ⌘ on the phone: the command palette is reached in a way an iPhone user expects.
- [ ] One meaning for "back": history back and forward move out of the bar's prime spot (for example a long press on the navigation bar's back button, or an edge swipe), and the bar shows no greyed-out chevron.
- [ ] The tabs control shows only when there is more than one tab, or moves elsewhere.
- [ ] The bar gets out of the way while reading (it shrinks or hides on scroll down and comes back on scroll up, decided from the scroll's velocity), and text no longer runs visibly behind it.
- [ ] The bar's hide and show with the keyboard animate with the keyboard.

## 3. The keyboard toolbar

Issue: [#294](https://github.com/Graphite-Note/Graphite/issues/294)

- [ ] The toolbar floats like the keyboard under it: no full-width grey strip, rounded glass with the keyboard's side margins and corner radius, in light and dark mode.
- [ ] Buttons in the label colour, with a visible state for marks already applied to the selection (bold, italic, a heading level, a list).
- [ ] A clear hint that the row continues, which does not make the last visible button look disabled.
- [ ] A heading control that says what it does.
- [ ] The buttons can be reordered and hidden (Obsidian mobile's "Mobile toolbar" setting).
- [ ] The toolbar follows the context: list buttons in a list, table buttons in a table, link buttons in a link.
- [ ] Toolbar taps give the keyboard's own click and haptic (`UIDevice.playInputClick` with `enableInputClicksWhenVisible`).

## 4. Launch, the welcome tour and home

Issue: [#295](https://github.com/Graphite-Note/Graphite/issues/295)

- [ ] Launch opens the file list, or the last note when one was open, never "No file is open".
- [ ] A welcome for the iPhone: a few pages, iPhone screenshots, no Pencil or recording pages, nothing cut off.
- [ ] Empty states (an empty vault, no results, no recent files) written for the phone.
- [ ] Find why Settings opened by itself twice after a dashboard was opened by a link, and fix it.

## 5. Opening and reading a note

Issue: [#296](https://github.com/Graphite-Note/Graphite/issues/296)

- [ ] The Properties box is folded by default on the phone, and the reading view shows properties read-only (no remove × on tags).
- [ ] The note's title without `.md`, shown once.
- [ ] Decide what a note opens in on the phone (reading or editing) and make the switch say its state clearly.
- [ ] Opening a note from the list uses the system push, and back returns to the same scroll place in the list.
- [ ] Heading folds animate in the reading view as callout folds do, and jumps to a heading scroll there instead of cutting.

## 6. Writing a note

Issue: [#297](https://github.com/Graphite-Note/Graphite/issues/297)

- [ ] Undo and Redo are reachable while editing with the keyboard hidden.
- [ ] More of the note visible above the keyboard (check what the navigation bar and the toolbar take on the smallest current iPhone).
- [ ] Link and tag suggestions sized for the phone's width, animated in and out, ranked by frecency.
- [ ] Ticking a task animates the checkbox and gives a haptic, in Live Preview and in the reading view.
- [ ] The tap areas of checkboxes, fold chevrons and links are larger than their drawing.

## 7. The file list

Issue: [#298](https://github.com/Graphite-Note/Graphite/issues/298)

- [ ] File and folder icons, and names without `.md` by default, as Obsidian mobile shows them.
- [ ] Swipe actions on files and folders (delete, move, bookmark), with a full swipe decided by the projected end and a haptic at the threshold.
- [ ] Deleting and moving act at once and offer Undo in a banner. Only permanent deletion asks first.
- [ ] Pull down on the list for search or a new note, with a threshold that cannot fire by accident.
- [ ] One "New" flow from the bar and from the list.

## 8. Search, the quick switcher and the command palette

Issue: [#299](https://github.com/Graphite-Note/Graphite/issues/299)

- [ ] Ranking by frecency (frequency and recency with a half-life) in the quick switcher and the command palette.
- [ ] Phone wording for commands: no "left sidebar", no "Open quick switcher" prefix.
- [ ] The palette and the switcher open within reach of the thumb and animate as one surface with the keyboard.

## 9. Pictures

Issue: [#300](https://github.com/Graphite-Note/Graphite/issues/300)

- [ ] Opening a picture zooms it from where it sits in the note, and closing zooms it back.
- [ ] Swipe down to close, following the finger with a rubber band, deciding from the projected end, and fading the background with the distance.
- [ ] Buttons at least 44 pt.

## 10. Accessibility on the phone

Issue: [#301](https://github.com/Graphite-Note/Graphite/issues/301)

- [ ] Every control at least 44 by 44 pt of touch area (the list in the review above).
- [ ] Every screen checked at the largest accessibility text size.
- [ ] Every new animation checked with Reduce Motion on, and every new haptic with system haptics off.

## 11. PDFs, bases and drawings on the phone

Issue: [#302](https://github.com/Graphite-Note/Graphite/issues/302)

- [ ] The embedded PDF's toolbar and the base header (truncated "Gal…" with four icon buttons) laid out for the phone's width.
- [ ] The graph's settings as a sheet with detents, the Links and Outline inspector with detents.
- [ ] Graph and canvas pans with momentum and the shared rubber band.
- [ ] The drawing editor's arrangement bar fits a 390 pt wide phone.
