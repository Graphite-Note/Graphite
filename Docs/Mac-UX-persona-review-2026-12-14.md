# The Mac beside the iPhone and the iPad: a persona review

Created: 2026-12-14.

The defects found here are the items of section 15 of [Mac-UX-todo.md](Mac-UX-todo.md). This file keeps the walk, the scores and what each persona met. The screenshots are kept outside the repository and are named here by file name.

## Method

- Build: main 63822c5f, a Release build of the Mac app copied and re-signed under its own bundle identifier, and a Debug build of the iOS app in an iPhone 17 Pro simulator and an iPad Pro 11-inch simulator (iOS 27.2, dark appearance).
- Vault: the same made-up vault "Study" on all three: course notes on Signals and Circuits with properties, math, a callout and a picture, two study-spot notes with coordinates, a lecture PDF and a circuit picture. No personal notes.
- Flows walked on the Mac with the mouse and the keyboard, then on the iPhone and the iPad by touch:
  - A: make a new note and title it
  - B: add, type, edit and remove properties
  - C: make a base and set its filters, sorting, grouping and views
  - D: make a note from inside a base
  - E: embed a base in a note and choose its view
  - F: switch between Reading, Live Preview and Source
  - G: give a note a banner and an icon
  - H: links, tags, the inspector, search, the sidebar, tabs and right-click menus
- Screenshots: 35 of the Mac (`mac-00` to `mac-34`), 18 of the iPhone (`iphone-00` to `iphone-17`) and 12 of the iPad (`ipad-01` to `ipad-11`).
- Panel: eleven personas, run as four independent reviewers. Each reviewer had every screenshot and a written account of every step, scored each flow from 1 to 10, and named each place it hesitated, got lost or met something un-Mac-like:
  - an Obsidian power user
  - a long-time Mac user who knows Apple Notes, Obsidian and Xcode well
  - a product designer who reviews against Apple's guidelines
  - an electrical engineering student
  - a PhD student
  - a researcher
  - a business student who lives in Apple Notes
  - a busy parent
  - a high-schooler
  - an accessibility consultant
  - a grandmother of 76
- Verification: every finding shared by two reviewers or more was checked against its screenshot. Some claims had no picture behind them: a word count lagging after typing, and the type icon beside a property doing nothing. Those were dropped.
- Not covered: tabs and splits beyond opening a note in a new tab, the quick switcher's own window, right-click menus on links, tags and tabs, and keyboard focus rings.

## Scores

The average of the eleven personas, from 1 (lost) to 10 (effortless).

| Flow | Mac | Lowest | Highest |
| --- | --- | --- | --- |
| A. New note and title | 6.2 | 5 (grandmother, high-schooler) | 7 (Obsidian user, students) |
| B. Properties | 3.0 | 2 (business student, parent, grandmother) | 4 (designer, EE student, researcher) |
| C. A base, its filters and views | 3.2 | 2 (grandmother) | 4 (Obsidian user, Mac user, high-schooler) |
| D. A note from a base | 5.2 | 4 (designer, accessibility) | 6 (five personas) |
| E. A base embedded in a note | 2.7 | 2 (researcher, Notes user, parent, grandmother) | 4 (designer) |
| F. Reading, Live Preview, Source | 4.7 | 3 (grandmother) | 6 (parent) |
| G. Banner and icon | 2.8 | 2 (Obsidian user, Notes user, high-schooler) | 4 (parent) |
| H. Links, inspector, search, menus | 4.8 | 3 (grandmother) | 6 (Mac user, EE student) |

Flows E, G, B and C score lowest. On those four, the iPhone already offers what the Mac lacks.

## Findings by flow

### A. A new note

- The Mac names a new note in the sidebar's tree while the editor keeps the previous note until Return (`mac-02`, `mac-03`). The iPhone opens the note at once with "Untitled" selected as its title (`iphone-02`). This was fixed on main after the build reviewed (7ea53dd4, "New Note opens the new note at once on every device"), so section 15 has no item for it.
- A new note shows no Add Property control (`mac-03`). The iPhone shows "+ Add Property" under the title of every note (`iphone-03`).

### B. Properties

- Nothing in the note's ••• menu, the Insert menu or the File menu adds a property (`mac-05`, `mac-06`, `mac-33`). The command palette's "Add file property" (⇧⌘P) is the only way while a note has none (`mac-08`). Every persona looked in ••• first. The grandmother and the business student would never have found it.
- The name field suggests the vault's properties with their types (`mac-09`). A new name gets no type: it is added as Text with the value "Empty" (`mac-10`, `mac-11`). The iPhone asks for the kind first, as chips: Text, List, Tags, Number, Checkbox, Date, Date & Time, Link, Select, Status, with Icon and Cover rows (`iphone-04`, `iphone-05`). A date property gets a date chip (`iphone-06`), and the property's name opens Rename, Type and Remove (`iphone-07`).
- The iPad's ••• menu holds Format and Insert as well (`ipad-05`) but has no Add Property either.

### C. A base

- File › New Base names the base in the tree, then lists every file of the vault, the base itself, the picture and the PDF included, as "11 results" (`mac-12`). The iPhone starts with "What should this base show?" and choices of a folder, a tag, a property or every note (`iphone-10`).
- The base's three controls (+, a sliders symbol, refresh) have no labels (`mac-12`). The sliders menu (`mac-13`) holds Edit View…, Add Rollup…, New Note Settings…, Copy Embed Link, New View ›, Duplicate View and Delete View…. New View lists Table, Cards, List, Kanban, Map and Calendar without symbols (`mac-14`). The iPhone's list shows each layout's symbol (`iphone-13`).
- Choosing Cards switches to it. Each card holds only the file's name, and the picture's card shows no picture (`mac-15`).
- The view's name opens a list of the views with no checkmark on the current one, no Rename and no New View (`mac-16`).
- Renaming, sorting, grouping and filtering all happen in one centred Edit View sheet with Cancel and Save (`mac-17`). The iPhone keeps a bar of Filter, Sort, Group and Properties over the base (`iphone-11`) and writes filters as sentences with pickers (`iphone-12`).
- Add Filter gives a typed expression row. Its sample `status == "done"` stands on the left like a value, and the typed text appears right-aligned beside it (`mac-18`). Nothing suggests a property's values. A filter on `course == "Signals"`, where the notes say "Signals and Systems", gave "No Results. No files match this view's filters." with no word on which filter or value (`mac-19`).
- The iPad shows the same base screens as the Mac (`ipad-06` to `ipad-10`): the starter and the filter bar are the iPhone's alone (`BasePhoneLayout.applies` holds only for a compact phone).

### D. A note from a base

- The base's + opens a centred New Note sheet that says "The note gets the properties "Course cards" shows, and opens in a new tab." (`mac-20`). The iPhone's sheet names the folder and each value the note gets ("In the vault's top folder, course: empty", `iphone-16`). The note opened in a new tab with `course: Signals` set (`mac-21`).
- After that new tab opened, the toolbar's "Show All Tabs (⇧⌘\)" tooltip stayed on screen with no pointer over it (`mac-21`).

### E. A base in a note

- Insert › Base (`mac-33`) does not embed an existing base. It writes a new inline base, a `base` code block with one table view, which lists every file of the vault (`mac-22`, `mac-23`).
- Typing `![[Cours` suggests Courses.base, and typing `#` after it suggests none of its views (`mac-24`).
- The embedded Courses.base shows its first view (`mac-25`). The embed's sliders menu edits the base file itself (Edit View…, New View, Delete View…) and offers no "show this view here" (`mac-34`). The researcher read this as a trap: a change made in one note changes every note that embeds the base.

### F. Reading, Live Preview and Source

- The three modes are icon-only buttons in the toolbar. The View menu has Read Note (⌘E) and Use Source Mode but no item named Live Preview (`mac-07`). The grandmother could not tell which symbol reads and which edits.
- In Reading view the toolbar's buttons move: Aa and the paperclip go and ••• jumps left (`mac-28` beside `mac-29`).
- The iPhone and the iPad show the same three symbols grouped together (`iphone-17`, `ipad-11`).

### G. Banner and icon

- ••• › Icon… opens a centred grid of symbols with a search field, Remove Icon and Emoji (`mac-26`). Choosing Σ adds a property row that reads `icon: LiSigma` as plain text. The icon appears in the tab and the tree but not above the title (`mac-27`).
- No menu sets a banner or a cover. With `banner: "[[Inverting amplifier.png]]"` written in the file, Live Preview shows only a thumbnail in the property row: no banner over the page and no icon above the title (`mac-28`). The page header is built for iOS only (`MarkdownTextViewPageHeader.swift` is `#if canImport(UIKit)`).
- Reading view draws the banner and the icon, and the banner's lower edge cuts the icon off (`mac-29`). Reading view also shows "+ Add Property".
- The iPhone and the iPad draw in Live Preview a full-width banner, the icon under it, the title, a folded "Properties 5 ›" row and fold chevrons on headings (`iphone-17`, `ipad-11`). Mac Live Preview has no heading fold chevrons (`mac-30`).

### H. Links, inspector, search, sidebar and menus

- The inspector's Outline, Backlinks (with Unlinked Mentions) and Outgoing Links work (`mac-30`). Its seven panels are symbols without names, as are the sidebar's Files, Tags, Properties, Bookmarks and Calendar (`mac-02`). The iPhone names its panels (`iphone-09`).
- A search typed in the toolbar's field at the top right shows its results in the left sidebar in place of the file tree, and the snippets show raw math such as `$f_s/2$` (`mac-32`).
- The tree's right-click menu is complete (`mac-31`). The same actions carry different names across menus: "Make a Copy" in the right-click menu and "Duplicate" in the File menu, "Delete" in the ••• File submenu and "Move to Trash" elsewhere (`mac-06`, `mac-31`). The note's ••• menu has no Share and no Rename (`mac-05`). The iPhone's has both (`iphone-08`).
- ⌘P prints. The command palette is ⇧⌘P, where Obsidian uses ⌘P. Pressing ⌘P on a Mac with no printer raises the system's "set up a printer" notice. Kept as is: ⌘P is Print on every Mac app, and Settings › Keyboard Shortcuts can move the palette.
- Clicking a note in the tree replaces the current tab's note. This matches Obsidian. The right-click menu opens one in a new tab.

## The Mac beside the iPhone

| Flow | The iPhone offers | The Mac offers |
| --- | --- | --- |
| A | "+ Add Property" under every title | nothing until a property exists |
| B | a kind for every new property, Rename, Type, Remove on its name | Text "Empty", reached through ⇧⌘P |
| C | a starter, a Filter / Sort / Group bar, filters in words | every file, one Edit View sheet, typed expressions |
| D | the folder and each value the note gets | "the properties "Course cards" shows" |
| G | banner, icon, folded properties in Live Preview, Icon and Cover in Add Property | neither in Live Preview, no cover command |
| H | named panels | symbols only |

The iPad keeps the Mac's base screens and its ••• menu, and draws the banner and the icon as the iPhone does.

## Seen on the iPhone in passing

- The base starter's second step reads "Notes inside it are shown, subfolders included." under "Which tag?" and "Which property?", a line written for the folder step (`BaseStarterView.subheading`).
- A Cards view added from the view bar's add button did not become the shown view until it was chosen from the view menu, and that menu marks no current view (`iphone-14`, `iphone-15`).

## Panel notes worth keeping

- The accessibility consultant: the toolbar's symbols are grey on near-black and unlabelled, and the window's subtitle is about 11 points. Reading view's white banner glares in dark appearance.
- The long-time Mac user: menus and the right-click menu are the Mac's strength. Each of the base's and the note's missing commands should be in a menu as well as in the page.
- The HIG designer: centred sheets for small tasks (Edit View, New Note in a base, the icon grid) suit a phone. On the Mac they belong in a popover or the inspector.
- The grandmother: "Edit View", "Add Rollup" and "Group By: None" are jargon, and "Move to Trash" next to "Share…" frightens.
