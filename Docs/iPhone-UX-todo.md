# How the iPhone looks and feels: implementation TODO

Created: 2026-12-01.

Status: research done 2026-12-01 (principles, a review of main 47113297 in an iPhone simulator, a survey of the iPhone code, then a second pass on properties, icons, covers, Bases and menus on main 2f494e3f). Nothing built yet. Issues: [#292](https://github.com/Graphite-Note/Graphite/issues/292) to [#305](https://github.com/Graphite-Note/Graphite/issues/305), one per section, linked under each heading.

## Request

Requested 2026-12-01: "we need to start working on the UI and Ux, animation etc. how the app looks and feels. like to be usable for anyone at any level." The reference is Justin Sun's short videos on why iOS feels good to use (@justinbuilds.mov on [TikTok](https://www.tiktok.com/@justinbuilds.mov) and [Instagram](https://www.instagram.com/reel/De5oNXKteqU/)): "this is what makes the app nice to use". The iPhone, the iPad and the Mac each get their own curated experience, not one layout stretched across three devices. The iPhone comes first, one UI and UX feature at a time.

The same day, two parts of today's iPhone app were singled out as mediocre: the bottom bar (back and forward, quick switcher, new note, tabs, command palette) and the toolbar above the keyboard.

Later the same day: "how difficult it is to add a icon banner, or any property, how difficult it is to add these things delete them modify them … we need to think this properly and rethink it as this is very important. we need to keep hunting for things to improve", "also BASES, it is rn extreamly difficult to do anything with them or to set them up. completly counter intuitif here specially on iphone", and "live preview could be a icon, reading could be a book and source like the code icon … it needs to change not just the blue icon. these menu in menu in menu items that are super hard to find also need to change. adding the property section for example should not be this difficult".

## Decisions

- Decided 2026-12-01: the iPhone first, then the iPad, then the Mac, each with its own TODO file.
- Decided 2026-12-01: one feature at a time, in the order of the sections below. The bottom bar and the keyboard toolbar come first because they are on screen almost all the time and were the two pieces called mediocre. The motion and haptics rules (section 1) come before them, so that every later section uses the same springs and the same haptics.
- Decided 2026-12-01: properties (section 12) and Bases (section 13) are among the most important work. They come right after the keyboard toolbar, before section 4, and the menu depth rule (section 14) applies to every section from then on.
- Decided 2026-12-01: the note's view is chosen with a visible three-way control (a book for Reading, an eye for Live Preview, `</>` for Source), not a single blue pencil toggle (section 5).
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
| No syntax for everyday work | Reminders, Shortcuts and Notion build conditions from pickers (property, condition, value), never from typed code. | Adding a property, setting an icon or a cover and filtering a base never require typing YAML, a path or an expression. Typed expressions stay available as an advanced option. |
| Edit in place, see the result live | Settings toggles act at once, Photos edits preview as the slider moves. | A property, a base cell, a filter or a sort changes where it is shown and the result updates while editing, with Undo instead of Cancel and Save. |
| One level of menu | Apple's guidelines keep submenus to one level and put frequent actions one tap away. | Frequent actions are on screen or one tap away. A menu inside a menu inside a menu is never the only path to something people do every week. |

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

### Properties, icons and covers, seen on screen

Second pass the same day, on main 2f494e3f, trying each task as a new user would.

1. A new note starts with a name sheet, then a blank white page: no title, no placeholder, and nothing that offers an icon, a cover or a property.
2. Neither the note's ••• menu nor its Insert submenu offers Add Property, a cover or a base. The ••• menu has "Icon…" (64 symbols, or an emoji through the emoji keyboard), but so low that it needs a scroll and was missed in this pass. In the command palette, "property" finds no command (Obsidian has "Add file property").
3. Add Property, on a note that already has properties, asks for a name with suggestions ranked by how many notes use each name, which works well. The keyboard hides all but two suggestions. No type is offered. Choosing `icon` adds a text row, the keyboard goes away, a blank gap opens above the new row, and a second tap is needed to type the value.
4. The icon is a plain text field: an emoji needs the emoji keyboard by hand, and a picture icon needs its path typed. The cover (`banner`, `cover`) is a typed file name. A property left empty stays in the file.
5. In Live Preview, a long press on a property's name offered only Edit Source, the menu of the whole block, although the panel has its own row menu (Change Type, Remove Property, `PropertiesPanel.swift:276-291`). Tapping the type icon does nothing. Renaming a property, changing its type or removing it is not in reach where people look (Obsidian opens that menu from the type icon).
6. The Properties box folds by tapping its title ("Properties 7") with no chevron to say so.
7. `status` is plain text: no list of choices such as "to read", "reading", "done" with colours, as Notion's Select and Status types have.
8. In Live Preview, `icon` and `banner` are raw rows (a tiny picture and a file name). The cover is drawn only in the reading view, and on a phone only after Settings › Appearance › Covers on iPhone is turned on.

### Bases, seen on screen

1. A base is created from the command palette ("Bases: Create new base") or the New picker, with a name sheet only. The new base shows every file of the vault (172 results, pictures included) in one "file name" column half the screen wide. Nothing asks what the base should show.
2. The view's name ("Table") is drawn as a button but does nothing while the base has one view.
3. The sliders button opens a menu (Edit View…, Add Rollup…, New Note Settings…, Copy Embed Link, New View ›, Duplicate View, Delete View…). Filter, Sort and Columns are not on it by name. "Rollup" is jargon.
4. Edit View (`BaseViewEditorSheet.swift`) is one long modal form with Cancel and Save, so nothing changes until Save. Its order is name, layout, limit, properties, sort, group, and filters last, although choosing which notes to show is the first thing a new base needs. Columns move with up and down arrow buttons instead of a drag.
5. Add Filter adds a raw expression field with the placeholder `status == "done"` (`BaseViewEditorSheet.swift:384`): a filter has to be typed as code on a phone keyboard. Its help text mentions "filters that apply to every view", which this sheet does not show.
6. Show Property opens a long menu of entries such as "aliases (note.aliases)", with words broken across lines ("desti-nation"), no search and no type icons.
7. On a cards view, tapping a value opens the note. A value cannot be changed in place.
8. In the command palette, "base" also matches "Bookmark current file", and no command puts a base into the current note.

### Properties and Bases, found in the code

Tap counts read from the code, not measured on a device.

- No Properties panel edit can be undone, removals included: the panel writes through `replaceProperties`, which sets the text directly (`MarkdownSessionCommands.swift:26-28`) instead of the undoable `apply(_:)`. Remove Property has no confirmation either. Base cell edits are written to the note with no undo (`BaseDocumentModel.swift:638-663`).
- Return always accepts the first suggestion, and suggestions are sorted by use (`PropertySuggestionList.swift:20-37`, `PropertiesPanel.swift:137`). On a phone keyboard a new name that is part of an existing one ("due" beside "due_date") cannot be added, and typing "ml" in tags then Return can add "html".
- The type is chosen only after the property exists, through a long press. Two different type actions exist: Change Type in a note converts that note's value and leaves `types.json` alone, Property Type in the sidebar's Properties pane writes `types.json` and converts nothing.
- No rename and no reorder inside one note (Source mode only). Renaming across the vault sits in a long-press menu of the sidebar's Properties pane, behind an icon-only segment.
- The number keypad has no minus key and no Return. A date cannot be cleared from its picker. The ✕ on a chip is small, the field for a new list item is 60 to 160 pt wide and loses focus after each item, and the panel's folded state is not remembered.
- Covers have no picker or repositioning: `banner` is a typed link, path or URL, and the crop is a hand-typed `banner_y` (0 to 1) or `banner-y` (0 to 100). A picture icon is a typed `[[file]]`. Frontmatter that is not valid YAML makes the panel disappear silently in the reading view.
- A new base is `views: [type: table, name: Table]` with no filter (`WorkspaceModel.swift:1209-1221`). Putting a base in a note takes Copy Embed Link, going back and pasting, or `![[]]` with `#View` typed by hand.
- Filters are AND only. "Any" and "none" groups, filters for every view, formulas (apart from Add Rollup), summaries and column display names can only be edited in the YAML, and a `.base` file's YAML cannot be opened as text on the phone. A ```` ```base ```` block in a note has no View Options at all (`BaseDocumentModel.swift:430-433`).
- Editing a cell is long press, Edit, a sheet, Save, and only in Table view. Cards and List only open the note. The name column cannot rename the note.
- Limit Results is a stepper (+1 to 20, then +10, from 50): about 45 taps to reach 500, with no field to type a number. New Note Settings takes a folder and a template as typed paths.
- Everything after the result count in a base's bar is an unlabelled icon (Reset Sort, +, View Options, Open Base, Reload).

### Menus

- The note's view (Reading, Live Preview, Source) is a three-way control with a book, an eye and `</>`, but it sits inside the ••• menu. The bar shows a single blue pencil instead, which flips between two of the three and does not say which one is showing.
- Frequent actions sit two or three levels deep: ••• › Insert › Table, ••• › Format › …, the sliders menu › Edit View › Add Filter, the sliders menu › New View › a layout.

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
- [ ] Decide what a note opens in on the phone (reading or editing), and replace the blue pencil with a visible three-way control: a book for Reading, an eye for Live Preview, `</>` for Source, with the current one selected (the control that today sits inside the ••• menu).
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

## 12. Properties, icons and covers

Issue: [#303](https://github.com/Graphite-Note/Graphite/issues/303)

- [ ] An empty note offers its title and, near it, Add Icon, Add Cover and Add Property, as Notion does above a page's title, without any menu.
- [ ] Add Property is also in the note's menu at the first level and in the command palette ("Add property"), and opens the new row with the keyboard on its name.
- [ ] The name suggestions stay above the keyboard. Choosing a name sets its type from the vault (`.obsidian/types.json`) and puts the keyboard on the value at once, with no gap and no second tap.
- [ ] A new property offers its type with icons (text, list, number, checkbox, date, date and time, tags, links), and a type can be changed later.
- [ ] Tapping a property's name or type icon opens its menu: Rename, Change Type, Remove. Remove acts at once with Undo, and every edit made in the panel is one undo step.
- [ ] An icon is chosen from an emoji picker with search and recent emoji, or a picture from the vault, Photos or Files. A cover is chosen from the vault, Photos or Files, and can be moved up and down. Remove and Change sit on the icon and the cover themselves.
- [ ] Choices for a property (a Select or Status type with coloured values), stored so Obsidian still reads the file as ordinary text.
- [ ] The cover and the icon are drawn the same way in Live Preview and in the reading view, and covers show on the iPhone without a setting.
- [ ] The Properties box shows a chevron when it can fold, remembers whether it is folded, and a property left empty is removed when it loses focus.
- [ ] What was typed wins: Return adds the exact name or value typed, a suggestion is taken only when tapped or highlighted by moving through the list, and the list shows "Add "due"" when the typed text is new.
- [ ] Properties can be reordered by dragging and renamed inside one note.
- [ ] One clear meaning for a property's type: the note-level and vault-level type actions are merged or named so the difference is plain.
- [ ] Better value inputs: a number keypad with a minus key and Done, a date that can be cleared, the field for a list item keeps the keyboard for the next item, and chip remove buttons with a 44 pt touch area.
- [ ] Frontmatter that is not valid YAML shows a message in the reading view too, instead of the panel disappearing.

## 13. Bases on the iPhone

Issue: [#304](https://github.com/Graphite-Note/Graphite/issues/304)

- [ ] Creating a base asks what it should show first, with plain choices: the notes in a folder, the notes with a tag, the notes that have a property, or every note. It then shows a sensible first table (the name and the properties those notes share), not every file of the vault.
- [ ] Filter, Sort, Group and Columns are separate buttons in the base's bar, each opening a small sheet with detents, and each change shows in the base at once with Undo, without Cancel and Save.
- [ ] A filter is built from pickers (property, condition, value, with "all of", "any of" and "none of" groups) in words people use. A typed expression stays as an advanced option, with checking and suggestions.
- [ ] The property pickers show the property's name and type icon, a search field and recently used properties first, never `note.` identifiers.
- [ ] Columns are reordered by dragging and resized by dragging their edge.
- [ ] A value in a table cell or on a card can be changed in place (text, number, checkbox, date, choice), with a haptic on commit.
- [ ] New (+) creates a note in the base's folder with the base's filter values already set, and opens it with its name ready to type.
- [ ] The view name is a real menu of views only when there is more than one view, and New View lives next to it.
- [ ] Inserting a base into the current note is one command and one Insert entry.
- [ ] Plain words for jargon: "Rollup", "New Note Settings" and "filters that apply to every view" are renamed or explained where they appear.
- [ ] Fields on Cards and List views can be edited in place as in a table, and a cell edits on a tap rather than long press, Edit, sheet and Save. Base edits are undoable.
- [ ] The base's bar labels its main controls (Filter, Sort, New) where the width allows, as Notion does, instead of a row of unlabelled icons.
- [ ] Limit Results takes a typed number. New Note Settings picks the folder and the template from the vault instead of typed paths.
- [ ] A ```` ```base ```` block in a note gets the same view controls as a `.base` file, or a one-tap "Make a base file", and a `.base` file's YAML can be opened as text on the phone.
- [ ] Filters for every view, "any" and "none" groups, summaries and column display names can be edited without the YAML.

## 14. Menus no deeper than one level

Issue: [#305](https://github.com/Graphite-Note/Graphite/issues/305)

- [ ] An inventory of every menu, submenu and sheet reachable on the iPhone, with how often each entry is likely used.
- [ ] Every action used daily or weekly is on screen or one tap away. Submenus stay at one level, and a submenu is never the only way to something frequent.
- [ ] The note's ••• menu is rebuilt from that inventory: Format and Insert move to the keyboard toolbar, the view control moves to the bar (section 5), and what remains fits on one screen without scrolling.
- [ ] Long press on any object (a property, a base cell, a picture, a link, a file) opens a menu for that object, never only the block's Edit Source.
