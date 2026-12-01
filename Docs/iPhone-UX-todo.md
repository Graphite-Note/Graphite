# How the iPhone looks and feels: implementation TODO

Created: 2026-12-01.

Status: section 1 built 2026-12-01; later the same day the view control (section 5), the Add menu and pictures dropped from other apps (section 6), the quick switcher before typing (sections 2 and 8) and adding an emoji, a cover and properties from under the title (sections 5 and 12) were built; research done 2026-12-01 (principles, a review of main 47113297 in an iPhone simulator, a survey of the iPhone code, then a second pass on properties, icons, covers, Bases and menus on main 2f494e3f, and a third on search, writing, files, links, Settings, dark mode and the largest text size on main c6cf45c1). Issues: [#292](https://github.com/Graphite-Note/Graphite/issues/292) to [#307](https://github.com/Graphite-Note/Graphite/issues/307), one per section, linked under each heading.

## Request

Requested 2026-12-01: "we need to start working on the UI and Ux, animation etc. how the app looks and feels. like to be usable for anyone at any level." The reference is Justin Sun's short videos on why iOS feels good to use (@justinbuilds.mov on [TikTok](https://www.tiktok.com/@justinbuilds.mov) and [Instagram](https://www.instagram.com/reel/De5oNXKteqU/)): "this is what makes the app nice to use". The iPhone, the iPad and the Mac each get their own curated experience, not one layout stretched across three devices. The iPhone comes first, one UI and UX feature at a time.

The same day, two parts of today's iPhone app were singled out as mediocre: the bottom bar (back and forward, quick switcher, new note, tabs, command palette) and the toolbar above the keyboard.

Later the same day: "how difficult it is to add a icon banner, or any property, how difficult it is to add these things delete them modify them … we need to think this properly and rethink it as this is very important. we need to keep hunting for things to improve", "also BASES, it is rn extreamly difficult to do anything with them or to set them up. completly counter intuitif here specially on iphone", and "live preview could be a icon, reading could be a book and source like the code icon … it needs to change not just the blue icon. these menu in menu in menu items that are super hard to find also need to change. adding the property section for example should not be this difficult", then "keep hunting, and writing down the findings", and about pictures: "clicking on one and giving you the ability to swipe to the next one would be really nice … when you exit … where the last image you closed is at".

Then, on a first sketch of the bar and the keyboard toolbar: "It should be usable by someone like your grandma … your non-tech person that you know, your mom, but also by your tech bros. … a UI simple enough, precise enough, and good enough", "adding an image is difficult, which is something someone might add often enough. Adding a document like from like files on iPhone is difficult", and "I selected a bunch of pictures from messages and dragged and dropped them on my notes, and it was just like a path to something internally on iOS".

## Decisions

- Decided 2026-12-01: the iPhone first, then the iPad, then the Mac, each with its own TODO file.
- Decided 2026-12-01: one feature at a time, in the order of the sections below. The bottom bar and the keyboard toolbar come first because they are on screen almost all the time and were the two pieces called mediocre. The motion and haptics rules (section 1) come before them, so that every later section uses the same springs and the same haptics.
- Decided 2026-12-01: properties (section 12) and Bases (section 13) are among the most important work. They come right after the keyboard toolbar, before section 4, and the menu depth rule (section 14) applies to every section from then on.
- Decided 2026-12-01: the note's view is chosen with a visible three-way control (a book for Reading, an eye for Live Preview, `</>` for Source), not a single blue pencil toggle (section 5).
- Decided 2026-12-01: every screen is designed for two people at once, someone who has never heard of Markdown and someone who has used Obsidian for years. What a newcomer needs has a word next to it and is one tap away. What an expert uses (Markdown, `/` commands, YAML, the source) stays, one step further in and never in the way. The first sketch of the bar (a search pill and a compose button) was turned down for only moving buttons around. The direction being reviewed is the clickable draft [Graphite iPhone Note](https://claude.ai/code/artifact/80009fcb-bdbf-40d8-a802-0402a6add999): one labelled Add button for photos, camera, scan, files, checklist, table, link, drawing, icon, cover and property, a keyboard bar of six visible buttons (Add, Aa, Checklist, Camera, Undo, Done), Read, Edit and Source as three visible buttons, Add icon, Add cover and Add property under an empty note's title, and Undo banners instead of confirmations.
- Decided 2026-12-01, after the four reviews of the draft: the three view buttons stay (a book, an eye, `</>`), rather than the reviewers' Edit and Done. Tapping the text puts the cursor where the finger was only in Live Preview and Source; the reading view stays for reading. Choosing Live Preview or Source does not bring up the keyboard by itself: only a tap in the text does. Approved from the draft as drawn: properties ("details") shown as chips by their type and saved in Obsidian's own formats, Add as one menu of one level over iOS's own pickers, and the find field listing Today's Note, New from Template and pinned and recent notes before anything is typed, with `>` for commands.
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

### Third pass, seen on screen

Third pass the same day, on main c6cf45c1, in the same simulator and vault.

What works:
- Search jumps to the match in the note and highlights it, and results show the folder and a snippet with the match marked.
- Link suggestions after `[[` close the brackets, and show an icon, the folder and the matched letters for each note.
- Lists and tasks continue on Return, and tasks draw as checkboxes as soon as the line is left.
- Rename from the file list's menu edits the name in the row with the name selected, and the list sorts at once.
- The Links and Outline sheet lists backlinks with a snippet per note and the link marked, and has Unlinked mentions.
- In dark mode at the largest text size, note text grows and stays readable.

Problems:
1. The file list has two search fields, "Filter" at the top and "Search" at the bottom, with nothing saying that one filters file names and the other searches inside notes.
2. A tap on a search result's snippet does nothing. Only the file name above it opens the note.
3. Going back from a note to the file list brings back the last search with the keyboard up.
4. With the keyboard up, the first tap on the back button only hides the keyboard. Leaving a note takes two taps.
5. A swipe across a row of the file list behaves like a tap (it opened a folder). Rows have no swipe actions.
6. The file's long-press menu has 13 entries and needs a scroll: Open to the Right (the phone has no split), Copy Vault Path and Copy Graphite URL (developer words), Export to PDF and Start Presentation are above the fold, and Delete is below it.
7. The rename field in the row sits partly under the keyboard.
8. Insert › Table puts raw `| Column | Column |` lines under a list with the first word selected, and the table is drawn only once the cursor leaves it. The table's controls (+ for a row, + for a column, drag handles) appear only on a tap inside a cell.
9. The note's ••• menu changes with the mode: in reading mode it shows Narrow and Wide (page width, with no label saying so), Icon… higher up, and no Format or Insert.
10. Backlinks are three taps away (••• › Links and Outline › the second icon). The sheet's seven tabs are unlabelled icons (outline, ↩ backlinks, ↗ outgoing links, # tags, A¹ footnotes, graph, map), and the sheet covers the whole note with no half height. Snippets show raw Markdown (`[[Recipes]]`, table pipes).
11. Reading and editing look almost the same: the Properties panel, its × on tags and Add Property are there in both.
12. Settings on the phone lists Pencil Drawings, has a "Core Plugins" page and a "Core Plugins" section on the same screen, and the Editor page explains itself with paragraphs about `.obsidian/app.json` and three overlapping view settings (Default View for New Notes, Default Editing Mode, Remember View).
13. At the largest text size the Properties panel takes several screens before the note's text: each tag on its own line, Add Property wrapped, the cover's file name in letters 70 pt tall. The bottom bar's buttons do not grow.
14. Settings opened again during this pass after two quick taps on the back button, the second landing on the file list's gear once the first had gone back. The earlier "Settings opened by itself" may have the same cause.

### Settings, files, search, tabs and links, found in the code

A survey of the code on main, tap counts read from the code, not measured on a device.

- "Open to the Right" is offered in the long-press menus of files, search results and the quick switcher on the phone, which never shows a split. The file goes to a hidden second side that later shows as "Left" and "Right" in the tab overview (`VaultSidebar.swift:973`, `VaultEntryAction.swift:64`, `WorkspacePanes.swift:106`, `TabOverview.swift:254`).
- The file list never marks the open note on a phone, and Reveal Current File (Back, the icon-only "…", Reveal) scrolls to it without marking it.
- Rename, move, duplicate, delete and new folder have no undo. "Automatically update internal links" is off by default, so every rename or move of a linked note asks "Update links?" with four buttons. Delete asks first, then goes to the system's Recently Deleted with no way back inside the app.
- The same pencil-on-square icon is New Note with a name sheet in the note's bottom bar and the New picker with an inline name in the file list. Today's daily note is only in the list's New picker, the calendar panel or the command palette.
- There is no "copy link" to a note (a wikilink or a Markdown link). Only Copy Graphite URL (a `graphite://` address) and Copy Vault Path exist.
- Sort order is Back, "…", Sort Order, a choice: four taps, two menu levels.
- Settings opens only from the file list's gear or the command palette, never from a note's ••• menu. On a page, Done closes all of Settings instead of going back. From a note: font size is three taps and about two screens of scrolling down Appearance (below the app icon grid), light or dark is five taps, the default view five.
- Settings text written for developers or for other devices: `.obsidian/app.json` six times, `appearance.json`, Moment.js tokens, "the .trash folder", `~={#hex}text=~`, "disposable cache", "GitHub repository, owner/name". Core Plugin summaries mention Apple Pencil, a pointer, an external display and "the left sidebar". Colors talks about "the Pencil tools". The New picker offers "PDF pages for Apple Pencil".
- Core Plugins is 28 toggles in no group and no alphabetical order. "Core Plugins" and "Community Plugins" are each both a row and a section heading on the root list. Two settings are called Theme (Base Color Scheme, which is light or dark, and the Obsidian theme). Voice Credits is in two places. The Drawings page repeats Spacing, Line Color and Line Strength.
- Every folder in Settings is a typed path (templates, daily notes, new notes, attachments, calendar), with no folder picker.
- General's first row is "Your Name", the author of PDF annotations.
- Search shows eleven operators (`path:`, `task-todo:`, `[`) before anything is typed, keeps no recent searches, and says only "No matches" when nothing is found.
- The quick switcher boosts the ten most recent files by a fixed amount (not frecency), lists headings only after `#` is typed, and a long press offers Open to the Right.
- Tabs: a tap on a link always replaces the current note (a new tab needs ⌘-tap on a hardware keyboard), tabs cannot be reordered or swiped away, a pinned tab's × is replaced by a pin so it needs a long press to close, there is no Close All, and "Toggle stacked tabs" does nothing on a phone.
- The Links and Outline sheet has no detents. A tap on a heading in the outline or on a backlink acts behind the sheet, which stays open. "Unlinked mentions" and "Linked Mentions" use different capitals. The command palette calls this panel "Toggle right sidebar".
- Insert Template needs editing mode and ••• › Insert › Template… (four to five taps from reading). The palette's command is out of reach while typing, as the bottom bar hides with the keyboard. The keyboard toolbar has no template button.
- Switching vaults is the vault name's title menu in the file list, marked only by a small chevron, three taps from a note. A new vault defaults to "On My iPhone", which does not sync, and iCloud Drive is explained only in a footer of the New Vault form.

### Pictures and files, found in the code

- Photos dragged from Messages onto a note insert a `file:///private/var/mobile/...` path instead of the pictures. The editor sorts each dropped item into text or file, and an item that offers a file address (`public.file-url`) without an image type UIImage reads counts as text (`MarkdownTextView.swift:611-613`, `LibraryDropReader.swift:128` drops every type conforming to `public.url`). The text items go to UIKit's own paste (`MarkdownTextView.swift:557-558`), and the paste delegate's `setDefaultResult()` (`MarkdownEditorTextMove.swift:58`) inserts their URL string. The library's drop reader already reads file addresses (`LibraryDropReader.fileAddress`); the editor never uses it. The editor's drop from other apps was never tried with a real drag (Docs/Drag-and-drop-todo.md, line 29). Several copied photos paste as one, since the image paste reads only the pasteboard's first item (`MarkdownTextView.swift:527-532`).
- Adding a file from the Files app takes the keyboard toolbar's paperclip, past a sideways scroll, then Choose File, about four taps and a swipe, and one file at a time. Photos take the same paperclip, then Photo Library (up to ten). Neither is in the reading view.

### Review of the prototype, 2026-12-01

Four separate reviews of version 4 of the clickable draft: a non-technical person in their sixties who uses Apple Notes, a heavy Obsidian mobile user, an Apple Human Interface Guidelines reviewer, and a comparison with Apple Notes, Notion, Bear, Craft, Obsidian mobile and Google Keep. What three or four of them found:

1. Opening every note in Read and requiring the pencil before writing costs a tap for everyone. Apple Notes and Craft are always editable, Bear makes read-only an opt-in per note, Pages has an Edit button, Obsidian opens in editing by default. Proposed: a note opens editable, a tap in the text puts the cursor there, Read stays a choice (per note or as the default in Settings), the top bar shows a text button (Edit in Read, Done while editing), and Source moves into ••• as "Show Markdown". This replaces the three-icon control decided earlier the same day.
2. The keyboard bar's buttons must not move. The cursor's tools pushed the person's own buttons off screen in a list, and the rotated label has no iOS precedent. Proposed: fixed slots; formatting a selection goes in the system's selection menu (Format) as in Notes and Bear; at most one context slot; customising moves to Settings (or a long press) with drag to reorder, and the list of buttons includes every command and template.
3. The undo toast is not an iOS pattern: it times out (3.2 s, too fast, never announced to VoiceOver), covers the keyboard, and fires for trivial edits. Proposed: no banner for edits inside the note (the change and a haptic are the feedback, Undo and Redo sit in the keyboard bar and on a long press); for vault actions (delete, move) a status in the bottom bar that does not time out, as Mail's Undo Send, announced to VoiceOver.
4. Properties must write Obsidian's own formats: ISO dates, tags as a list, a number for a rating, links as `"[[Note]]"`, the vault's property names with their `types.json` types and "Add "x"" for a new one, and a real image file (or nothing) for a cover. The draft wrote `14 March 2027`, `tags: travel`, `★★★★☆` and a link to a file that does not exist.
5. The draft lost things today's app has: the command palette, back and forward history, tabs. Proposed: the find pill doubles as the command palette (type `>`), the back button names the previous note after a link and a long press lists the history, the tab count shows in the pill only with two or more tabs.
6. Add as a grid of coloured tiles mixes three kinds of thing and reads as Android or Notion. Proposed: a one-level menu (Photos, Camera, Scan in a top row, then File, then Insert and About this note sections), the searchable list kept for `/`, and the system pickers (PHPicker, the document camera, the document picker with several files) instead of custom ones.
7. Words: no `</>`, Source, Property, Callout, Vault, Attachments, Bases or Obsidian in everyday sheets. "Icon" reads as app icons (Emoji), "Property" as nothing (Details), the Camera button should be Photos by default or a menu of Choose Photo, Take Photo, Scan.
8. Touch targets under 44 pt (the checkbox, the title's chips, the toast's Undo, reorder arrows), fixed text sizes, hard-coded light colours in dark mode, checkboxes without a toggle trait.

Also raised: an icon and a cover cannot be changed or removed once set; nothing shows in the find pill before typing (recent and pinned notes); no Today or New from Template; ••• lacks Rename, Duplicate, Delete, Pin, Copy Link and Settings, and reuses icons (compose for Share, tag for Bookmark); no `[[` picker behind Link to a note; no capture from outside the app (share extension, widget); the draft's Source view showed a `#` heading the file does not have, while Graphite's title is the file name.

### Menus

- The note's view (Reading, Live Preview, Source) is a three-way control with a book, an eye and `</>`, but it sits inside the ••• menu. The bar shows a single blue pencil instead, which flips between two of the three and does not say which one is showing.
- Frequent actions sit two or three levels deep: ••• › Insert › Table, ••• › Format › …, the sliders menu › Edit View › Add Filter, the sliders menu › New View › a layout.

## 1. Motion and haptics rules

Issue: [#292](https://github.com/Graphite-Note/Graphite/issues/292)

- [x] One set of named springs in `GraphiteMotion` (for example a quick one for small controls, a smooth one for sheets and overlays, a bouncier one for things the finger throws), used everywhere instead of ad hoc durations.
  Done 2026-12-01: `MotionRole` (control, surface, thrown) and `GraphiteMotion.animation(for:)`, `spring(for:)` in GraphiteMotion.swift; every `GraphiteMotion.animation(…)` call and every timed curve of the UI (the picture viewer's 0.15 s ease-out, the palette's 0.18 s, the tab overview's 0.3 s, notices, the welcome tour, pen colours) now names a role, and the untyped `animation(_:)` is gone. Tested: `GestureMotionTests.testEveryRoleIsASpringAndReduceMotionTurnsThemOff`.
- [x] A rule and a helper for gestures that end in an animation: hand the gesture's velocity to the spring and decide from the projected end point (`predictedEndTranslation`, or the 0.3 s projection) rather than the release point.
  Done 2026-12-01: `GestureMotion.projectedDistance`, `projectedPoint` (Apple's deceleration projection) and `relativeVelocity`, with `GraphiteMotion.thrown(relativeVelocity:)`. First user: the Read Aloud player, flicked to the place it was heading for and settling with the flick's speed (`ReadAloudPlayerPlacement.thrown`); before, a drop in its own place snapped back with no animation. Tested: `GestureMotionTests` (projection, relative speed, the player's throw).
- [x] A shared rubber-band function with a ceiling for Graphite's own pans.
  Done 2026-12-01: `GestureMotion.rubberBand` and `rubberBanded` (`(1 − 1/(x·0.55/d + 1))·d`), used by the Read Aloud player past the window's edges (`ReadAloudPlayerPlacement.followedOffset`, ceiling 48 pt). Tested: `GestureMotionTests` (less with each further point, never the ceiling, both directions, the player inside and past the edges).
- [x] A short haptic vocabulary (commit, snap, warning, selection tick), rate-limited, through `.sensoryFeedback` in SwiftUI and the feedback generators in UIKit, and the list of moments that get one.
  Done 2026-12-01: `HapticMoment`, `HapticPacing` (25 a second) and `HapticPlayer` in HapticMoment.swift. The moments: commit when something changes in the note or vault (a task ticked, built now in Live Preview and the reading view; an item removed, moved or added, with the sections that build them), snap when something the finger moved settles (the Read Aloud player, built now; a full swipe's threshold and a sheet's detent, with sections 7 and 9), selection while a finger slides through choices, warning when something did not happen as asked. Navigation gets none. Tested: `GestureMotionTests.testHapticsPlayAtMostTwentyFiveTimesASecond`. Not felt on a device yet: the simulator plays no haptics.
- [x] Everything still respects Reduce Motion, and haptics follow the system's setting.
  Done 2026-12-01: every role returns no animation under Reduce Motion, the thrown spring too, and the Read Aloud player keeps its own Reduce Motion check; haptics go through the system's generators and `sensoryFeedback`, which System Haptics turns off. Checked: the Mac package suite (5,549 tests, Read Aloud, speech, dictation, audio, video and voice left out; Core and Index rerun alone after two flaky parallel reports, 1,996 passing), rules, sizes, imports, test registration and the iOS app build. Not checked: Reduce Motion by hand, a device.

## 2. The bottom bar and getting around

Issue: [#293](https://github.com/Graphite-Note/Graphite/issues/293)

- [ ] Redesign the bar on the iPhone: fewer, grouped glass controls with one primary action, following how Apple's own apps lay out an iOS 26 and later bottom bar, checked against a sketch before building.
- [x] No ⌘ on the phone: the command palette is reached in a way an iPhone user expects.
  Done 2026-12-01: a first `>` in the find field (the quick switcher of the bottom bar) turns it into the command palette, filtered by what follows; deleting the `>` goes back to finding notes; the ⌘ button is gone from the compact bottom bar (the iPad's and the Mac's entry points are unchanged, and the More menu still lists Command Palette…). `FindFieldMode` and `CommandPaletteItems` (shared with the palette itself); tests in `QuickFindStartRowsTests`. Checked in an iPhone 17 Pro simulator with a real keyboard through a throwaway UI-test bundle: `>` lists the commands, `>new` filters them, in light and dark mode and at the largest text size. Not checked: VoiceOver.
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
- [ ] Leaving a note takes one tap on Back even while the keyboard is up, and going back to the file list does not bring back the last search with the keyboard raised.
- [ ] Two quick taps on Back never land on the file list's gear (check whether this explains Settings opening by itself, then fix the cause).
- [ ] Switching vaults is visible in the file list (the vault name reads as a button), a new vault explains in one line where it will live and that iCloud Drive syncs it, and the welcome screen says where vaults live.

## 5. Opening and reading a note

Issue: [#296](https://github.com/Graphite-Note/Graphite/issues/296)

- [x] The Properties box is folded by default on the phone, and the reading view shows properties read-only (no remove × on tags).
  Done 2026-12-01: on the phone the panel starts folded in Live Preview (`PropertiesPanel.startsFolded`, with a chevron on its heading) and the reading view passes no update, so tags have no ×, values are text and there is no Add Property (`MarkdownPane.readingViewPropertyUpdate`, `PropertyRow.readOnlyText`). The reading view itself shows the panel open. Tests: NoteAdditionsTests.testReadOnlyValuesShowAsText. Checked in an iPhone 17 Pro simulator (folded Live Preview, read-only reading view).
- [ ] The note's title without `.md`, shown once.
- [x] Decide what a note opens in on the phone (reading or editing), and replace the blue pencil with a visible three-way control: a book for Reading, an eye for Live Preview, `</>` for Source, with the current one selected (the control that today sits inside the ••• menu).
  Done 2026-12-01: a note still opens in its remembered view, else in Settings › Editor › Default view for new notes, which is Editing (Live Preview) until changed; that default is unchanged and still to be decided. `NoteViewModeControl` (new, `NoteViewModeControl.swift`) sits in the phone's navigation bar beside the ••• button in place of the pencil: three buttons of 44 × 44 points (book `book`, eye `eye`, `chevron.left.forwardslash.chevron.right`) with VoiceOver labels Reading, Live Preview and Source, the current one with the selected trait and an accent pill that slides to the one chosen with `GraphiteMotion.animation(for: .control)`, and a `selection` haptic on change. The View entries left the ••• menu on the phone (its line width choice stays in Reading); the iPad and the Mac keep the Write toggle and the menu's picker. Writing is not started by a switch: a note made while it opened in Reading kept its request to start editing and raised the keyboard when Live Preview was chosen later, so a switch of view now ends that request (`MarkdownSession.viewMode`); a brand-new note typed into at once, a block inserted from the menu and a tap on a rendered block still take the keyboard on purpose. Tests: `NoteViewModeControlTests` (6), `NoteViewSwitchKeyboardRequestTests` (4). Checked in an iPhone 17 Pro simulator with an XCUITest probe: Reading, Live Preview and Source each in turn showed no keyboard, a tap in Live Preview raised it with the cursor at the tap, a tap in Reading edited nothing, opening a note from the list and by link raised none, and the bug above reproduced before the fix and not after it; the ••• menu opens with Format, Insert, Draw, Links and Outline, folding, File, Icon and Bookmark and no view row, and the control looks right in light and dark. Not checked: the control on a device, at the largest text size, and with Reduce Motion on.
- [ ] Opening a note from the list uses the system push, and back returns to the same scroll place in the list.
- [ ] Heading folds animate in the reading view as callout folds do, and jumps to a heading scroll there instead of cutting.
- [ ] The note's ••• menu keeps the same entries in reading and editing (Format and Insert greyed rather than gone), and Narrow and Wide are named "Page Width".
- [ ] At the largest text sizes the Properties panel stays compact (tags wrap side by side, values are not set in the text's size), so the note's text starts on the first screen.

## 6. Writing a note

Issue: [#297](https://github.com/Graphite-Note/Graphite/issues/297)

- [ ] Undo and Redo are reachable while editing with the keyboard hidden.
- [ ] More of the note visible above the keyboard (check what the navigation bar and the toolbar take on the smallest current iPhone).
- [ ] Link and tag suggestions sized for the phone's width, animated in and out, ranked by frecency.
- [ ] Ticking a task animates the checkbox and gives a haptic, in Live Preview and in the reading view.
- [ ] The tap areas of checkboxes, fold chevrons and links are larger than their drawing.
- [ ] Insert › Table puts a blank line before the table when needed and shows the table as a grid at once, with its row and column controls visible while the cursor is in it.
- [ ] Templates are one tap from the keyboard toolbar, and Insert Template works from reading mode by switching to editing.
- [x] One Add button, first in the keyboard bar and tinted as its primary action, opens one menu of one level that uses iOS's own pickers: Photos, Take Photo, Scan Document, Files, a divider, then Link to Note, Table and Drawing. Approved instead of a sheet of named tiles with a search field (review of the prototype, point 6).
  Done 2026-12-01: `NoteAddMenu.swift` (`NoteAddMenuEntry.sections`, the button and its `UIMenu` of inline sections, order fixed so Photos stays on top) replaces the paperclip Attach menu and the trailing Draw button of the phone's keyboard bar, pinned before the scrolling row; the iPad keeps its paperclip. Photos opens the system photo picker with no limit, in the order picked; Take Photo the camera and Scan Document the document camera (both left out where there is no camera, as in the simulator); Files the document picker with several files; Link to Note types `[[` for the link suggestions; Table runs the new `EditorCommand.insertTable` (the same block as More › Insert › Table) with the commit haptic; Drawing starts a drawing. The pickers moved from `MarkdownPane` to `NoteAttachmentImport.swift`, which plays the commit haptic once picked items are in the note (iPad and Mac pickers now also take several files and any number of photos). New Notebook is no longer in the phone's bar (still in More › Insert). Tests: `PastedContentClassifierTests` (menu order, entries without a camera, Table edit), `NoteAddMenuHostedTests` (first in the bar, 44 pt, tinted, inline sections only, iPad unchanged, picture of the bar). Not checked: the menu opened by a finger in the running app and the pickers on a device (the simulator tool was not available to this run).
- [ ] The same Add in the reading view, and typing `/` in the note opening the same list.
- [x] Photos and files can be added several at a time, saved in the vault's attachments folder and embedded one after another in the order picked or dropped.
  Done 2026-12-01: Photos has no selection limit and keeps the order picked, Files takes several files of any type, drops and pastes take every item (see the next item). Tests: `NoteDroppedPicturesHostedTests`, `PastedContentClassifierTests`.
- [ ] Several photos land side by side in a grid, and a document lands as a card with its name, size and an Open button.
- [x] Pictures dropped or pasted from another app (Messages, Photos, Safari, Files) become pictures in the note, several at a time, never a path or a URL: file addresses are read as files, image types are loaded before any text form, and the paste delegate sends images and files to the attachment path instead of UIKit's default.
  Done 2026-12-01: `PastedContentClassifier` decides each item (vault item, picture before any text or address, file by its type, file offered only by its address as Messages offers photos, text; web links and selections stay text); `PastedContentImporter` reads every item at once, the file at an address with its access, HEIC as JPEG, and returns them in order, each saved through `saveAttachmentInOrder` and embedded one after another; a paste of several copied pictures takes every item; the paste delegate's `transform` saves a file at a file address instead of inserting the address. Tests: `PastedContentClassifierTests` (8), `NoteDroppedPicturesHostedTests` (three photos dropped by address and by type land as `IMG_0001.jpg`, `IMG_0002.png`, `IMG_0003.jpg` in order with no `file:` text; two copied PNGs paste as two pictures in order; a web link stays a link), `EditorTextMoveHostedTests` still pass, in the iPhone 17 Pro simulator.
- [ ] Checked with a real drag of several photos from Messages on a device.

## 7. The file list

Issue: [#298](https://github.com/Graphite-Note/Graphite/issues/298)

- [ ] File and folder icons, and names without `.md` by default, as Obsidian mobile shows them.
- [ ] Swipe actions on files and folders (delete, move, bookmark), with a full swipe decided by the projected end and a haptic at the threshold.
- [ ] Deleting and moving act at once and offer Undo in a banner. Only permanent deletion asks first.
- [ ] Pull down on the list for search or a new note, with a threshold that cannot fire by accident.
- [ ] One "New" flow from the bar and from the list.
- [ ] The open note is marked in the file list, and the list scrolls to it when it opens.
- [ ] "Automatically update internal links" is on by default on the phone (one Undo instead of a four-button question on every rename or move).
- [ ] A file's long-press menu fits without scrolling: no Open to the Right on the phone, Copy Link (a wikilink) in place of Copy Graphite URL and Copy Vault Path, Delete reachable without scrolling.
- [ ] Sort order is one tap from the file list.
- [ ] The rename field stays above the keyboard.

## 8. Search, the quick switcher and the command palette

Issue: [#299](https://github.com/Graphite-Note/Graphite/issues/299)

- [x] The quick switcher on the phone before anything is typed: placeholder "Find or type > for commands"; a Quick group with Today's Note (hidden while Daily notes is off) and New from Template (hidden without a Templates folder or templates; it lists the templates and makes a new note filled from the chosen one); a Pinned and Recent group with the bookmarked notes first (at most 4) and then the notes opened last, eight in all; rows at least 44 pt tall; tapping a row opens it as a result does.
  Done 2026-12-01: `QuickFindStartRows` (the rows and their caps, pure), `QuickSwitcherPhone` (the rows, the `>` switch), `TemplatePicker(createsNewNote:)` and `WorkspaceModel.createNote(fromTemplate:)`, section headings in `QuickPalette` (`PaletteItem.sectionTitle`). Tests: `QuickFindStartRowsTests` (14: the field's mode, the rows and caps, hidden rows, sections, commands filtering and recents, a new note made from a template). Checked in an iPhone 17 Pro simulator with a demo vault (notes, a Templates folder, daily notes, two bookmarks): the empty state, a typed name, `>` and `>new`, in light and dark mode and at the largest text size; Today's Note made `Journal/<date>.md` and New from Template made an `Untitled` note with the template's text. Not checked: VoiceOver, a vault with thousands of templates.
- [ ] Ranking by frecency (frequency and recency with a half-life) in the quick switcher and the command palette.
- [ ] Phone wording for commands: no "left sidebar", no "Open quick switcher" prefix.
- [ ] The palette and the switcher open within reach of the thumb and animate as one surface with the keyboard.
- [ ] One clear place to find things: the Filter field (file names) and the Search field (inside notes) are merged or labelled so the difference is plain, and a tap on a search result's snippet opens the note at that line.
- [ ] Search shows recent searches before typing, not eleven operators, and a no-results state that suggests what to try. Operators stay one tap away.
- [ ] The quick switcher lists matching headings without typing `#`.

## 9. Pictures

Issue: [#300](https://github.com/Graphite-Note/Graphite/issues/300)

- [ ] Opening a picture zooms it from where it sits in the note, and closing zooms it back.
- [ ] Swipe down to close, following the finger with a rubber band, deciding from the projected end, and fading the background with the distance.
- [ ] Buttons at least 44 pt.
- [ ] Swipe left and right through every picture of the note in reading order (block pictures, pictures in tables, callouts and inline), with "3 of 7" shown and the neighbours loaded ahead. A zoomed picture pans to its edge first, then the next swipe turns the page, as in Photos.
- [ ] Closing on a different picture than the one opened brings the note to that picture: the note scrolls only as far as needed to show it, and the picture zooms back into its place, so the jump reads as "this is where it lives". A picture inside a folded section or callout unfolds it first. In editing mode the cursor does not move.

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

- [x] An empty note offers its title and, near it, Add Icon, Add Cover and Add Property, as Notion does above a page's title, without any menu.
  Done 2026-12-01: under the title in Live Preview and Source mode, a row of Add Emoji, Add Cover and Add Details for what the note lacks, shown for an empty note or while the keyboard is up at the note's start, then kept until everything is added (`NoteTitleAddRow`, hosted in the text view under the title by `MarkdownTextView.titleAccessory`; never in Reading). Add Emoji opens the icon picker, Add Cover is a one-level menu (Photos, Files, From Vault) whose picture is saved in the attachment folder and written as `banner: "[[path]]"`, Add Details opens the panel's name field with the keyboard (Live Preview) or a new YAML line (Source). Tests: NoteAdditionsTests (offers, when the row shows), NoteFrontmatterEditTests. Checked in the simulator: empty note, emoji, cover from the vault, Add Details in both views, light, dark and a large text size. Photos and Files pickers were not driven in the simulator.
- [ ] Add Property is also in the note's menu at the first level and in the command palette ("Add property"), and opens the new row with the keyboard on its name.
- [ ] The name suggestions stay above the keyboard. Choosing a name sets its type from the vault (`.obsidian/types.json`) and puts the keyboard on the value at once, with no gap and no second tap.
  Partly done 2026-12-01 on the phone: a chosen or typed name takes the vault's type and the keyboard goes to the new value (`PropertyEntryRequest`), checked in the simulator. Open: the suggestions above the keyboard.
- [ ] A new property offers its type with icons (text, list, number, checkbox, date, date and time, tags, links), and a type can be changed later.
- [x] Tapping a property's name or type icon opens its menu: Rename, Change Type, Remove. Remove acts at once with Undo, and every edit made in the panel is one undo step.
  Done 2026-12-01 on the phone: one tap on the name or icon opens Rename (renamed where it is written, `NoteFrontmatterEdit.renamingProperty`), the types it can change to with their icons inline, and Remove (`PropertyNameMenu`). On iOS every panel edit is one undo step of the note's text view, written in its text storage so `---` stays intact, with the editor kept where it is scrolled (`MarkdownSession.replaceProperties`, `NativeMarkdownEditor.Coordinator.replaceText`). Tests: NoteFrontmatterEditTests, PropertyFrontmatterEditHostedTests. Checked in the simulator: the menu, Rename, Remove of the cover undone with the keyboard bar's Undo.
- [ ] An icon is chosen from an emoji picker with search and recent emoji, or a picture from the vault, Photos or Files. A cover is chosen from the vault, Photos or Files, and can be moved up and down. Remove and Change sit on the icon and the cover themselves.
  Partly done 2026-12-01: a cover is chosen from Photos, Files or the vault (`NoteCoverPicking`, `WorkspaceNoteCover`), and on the phone the icon's and the cover's rows open Change and Remove (`PropertyPageLookValue`); the emoji comes from the system's emoji keyboard (search, recents). Open: a picture as an icon, moving the cover up and down. Checked in the simulator: cover from the vault, Change and Remove on the cover row.
- [ ] Choices for a property (a Select or Status type with coloured values), stored so Obsidian still reads the file as ordinary text.
- [ ] The cover and the icon are drawn the same way in Live Preview and in the reading view, and covers show on the iPhone without a setting.
- [ ] The Properties box shows a chevron when it can fold, remembers whether it is folded, and a property left empty is removed when it loses focus.
  Partly done 2026-12-01: the phone's heading has a chevron. Open: remembering the fold, removing an empty property.
- [ ] What was typed wins: Return adds the exact name or value typed, a suggestion is taken only when tapped or highlighted by moving through the list, and the list shows "Add "due"" when the typed text is new.
- [ ] Properties can be reordered by dragging and renamed inside one note.
- [ ] One clear meaning for a property's type: the note-level and vault-level type actions are merged or named so the difference is plain.
- [x] Better value inputs: a number keypad with a minus key and Done, a date that can be cleared, the field for a list item keeps the keyboard for the next item, and chip remove buttons with a 44 pt touch area.
  Done 2026-12-01 on the phone: numbers take the digits-and-punctuation keyboard (minus and Return), a date is a chip ("14 Mar 2027") opening a calendar with Clear and Done (`PropertyDateChip`, stored as `2027-03-14`), a list's + opens a field that keeps the keyboard after Return, chip × buttons take 44 points, checkboxes are switches. Tests: NoteAdditionsTests (date shown and stored). Checked in the simulator: each control, the file afterwards.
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

## 15. Settings on the iPhone

Issue: [#306](https://github.com/Graphite-Note/Graphite/issues/306)

- [ ] Settings is reachable from a note's ••• menu, and Done on a page goes back to the list instead of closing Settings.
- [ ] Phone text only: no Apple Pencil, pointer, external display or sidebar wording on the phone, no file names such as `.obsidian/app.json`, `appearance.json` or `.trash`, no Moment.js tokens or colour syntax in footers. Where a setting is shared with Obsidian, one short plain line says so.
- [ ] Settings people change often (text size, light or dark, the default view) are near the top, above the app icon grid.
- [ ] Core Plugins grouped by what they do (writing, organising, viewing, media) with plain summaries, and the root list without rows that repeat its section headings.
- [ ] One name per setting: Appearance (light, dark, automatic) apart from the Obsidian theme, one default view setting instead of three overlapping ones, Voice Credits in one place, no repeated labels on the Drawings page.
- [ ] Every folder setting picks a folder from the vault instead of a typed path.
- [ ] Plain names for toggles that need explaining today (Strict Line Breaks, Auto Pair Markdown Syntax, Smart Indent Lists, Format Code Blocks), and the annotation author's name moves out of the top of General.

## 16. Tabs, links and backlinks

Issue: [#307](https://github.com/Graphite-Note/Graphite/issues/307)

- [ ] No Open to the Right on the phone (files, search results, the quick switcher), and no Left and Right sections in the tab overview.
- [ ] A link can open in a new tab by touch (long press › Open in New Tab), and the tab overview supports swipe to close, drag to reorder, Close All, and closing a pinned tab from its menu.
- [ ] Commands that do nothing on a phone (Toggle stacked tabs, the sidebar toggles) are hidden there, and the links panel's command is named as in its menu.
- [ ] The Links and Outline sheet opens at half height with detents, its tabs carry labels (Outline, Backlinks, Links, Tags, Footnotes), backlinks are one tap from the note, and a tap on a heading or a backlink closes the sheet before jumping.
- [ ] Backlink snippets are drawn as text (links as link text, no raw `[[ ]]` or table pipes), and "Linked mentions" and "Unlinked mentions" use the same capitals.
