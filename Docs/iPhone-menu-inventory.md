# Menus and sheets on the iPhone: inventory

Made 2026-12-01 for section 14 of [iPhone-UX-todo.md](iPhone-UX-todo.md): every menu, submenu and sheet a phone reaches, where it opens from, how deep it goes, and how often each entry is likely used. Read from the code of main plus rounds one to three of the iPhone pass, then checked in an iPhone 17 Pro simulator for the note's menu, Settings and the long-press menus.

Depth counts the menu itself as level 1: "2" is one submenu inside it. A titled section of a menu (`Section`, `.displayInline`) and a row of buttons (`ControlGroup`) add no level. Use: **D** daily, **W** weekly, **M** monthly, **R** rarely.

## On screen, no menu needed

| Where | What | Use |
|---|---|---|
| Bottom bar | Links (opens Links and Outline at Backlinks), Find (quick switcher; `>` for commands), tab count, New Note | D |
| Navigation bar of a note | Back (to where the person came from, the file list included; long press: history), Reading / Live Preview / Source, ••• | D |
| Keyboard bar | Add (+), Aa (headings), checklist, the person's own buttons, context button, Undo, Redo, Hide Keyboard | D |
| Under the title | Add Emoji, Add Cover, Add Details | W |
| File list | tabs Files, Tags, Properties, Bookmarks, Daily Notes (each named under its icon); one search field at the bottom (Names, then In Notes) and New Note; swipe: Delete, Move, Bookmark; pull down: search, then New Note | D |

## The note's ••• menu (rebuilt in round three)

One screen without scrolling at the default text size, one level of submenus (`PhoneNoteMoreMenu`, `PhoneNoteMenuLayout`). On an iPhone 17 Pro it ends about a third of the screen above the bottom bar, room for Add Property.

| Row | Entries | Depth | Use |
|---|---|---|---|
| 1 | Share · Copy Link · Bookmark (one row of three) | 1 | W |
| 2 | Format › · Insert › · Emoji (one row of three; Format's Color and Paragraph are sections of Format; while reading, Format and Insert hold one greyed line) | 2 | D (also in the keyboard bar and the selection menu) |
| 3 | View › Line Width (Narrow, Wide), Fold All, Unfold All, Graph | 2 | M |
| 5 | Rename · Move · Delete (one row of three) | 1 | W |
| 6 | File › Set as Opening Note (or Remove as Opening Note), Make a Copy, Export to PDF…, Print…, Start Presentation, File Recovery…, Save Now, Plugin Actions… | 2 | M |
| 7 | Settings | 1 | W |

Links and Outline left the menu: the bottom bar's Links opens it in one tap.

## Other menus

| Opens from | Entries | Deepest | Use |
|---|---|---|---|
| Selection's edit menu | Cut, Copy, Paste, Format › (Bold, Italic, Strikethrough, Highlight, Code, Math, Link to Note, Comment), Add Link, Color ›, Paragraph ›, Insert ›, Read from Here | 2 | D |
| Keyboard bar, Add (+) | Photos, Take Photo, Scan Document, Files, Link to Note, Table, Drawing | 1 | D |
| Keyboard bar, Aa | Body, Heading 1 to 6 | 1 | D |
| Keyboard bar, context button | list: Indent, Outdent, Move Line Up/Down, list kinds; table: row and column sections, sorts; link: Open, Open in New Tab, Remove Link | 1 | D |
| `/` at a line's start | one flat searchable list of blocks, then commands | 1 | D |
| Long press, left margin (block handle) | Turn Into › (H1 to H3, Body, Quote, Callout, Task), Duplicate, Delete | 2 | W |
| Long press, link (Live Preview, Source) | Open, Open in New Tab | 1 | W |
| Long press, link (reading view) | the system's link menu (Open, Copy, Share) | 1 | M |
| Long press, picture (both views) | Edit Drawing or Draw on Image, Zoom In, Open in New Tab, Copy Image (then Edit Source in Live Preview) | 1 | W |
| Long press, property (Live Preview) | Change Type ›, Edit Link, Remove Property (round three: no longer covered by the block's Edit Source) | 2 | W |
| Tap, property name | Rename, Change Type (inline), Remove | 1 | W |
| Long press, table cell (Live Preview) | Row ›, Column ›, sorts; with cells selected Cut, Copy, Paste, Align, Clear, Delete; then Edit Source | 2 | W |
| Long press, base cell (a base file) | Open, Edit "column"… (table); Open (cards, list); Open, Move To › (kanban) | 2 | W |
| Long press, file or folder row | file: Open in New Tab, Rename…, Move to…, Make a Copy, Share…, Copy Link, Export to PDF…, Start Presentation, Bookmark, Plugin Actions…, Delete; folder: New Note, Notebook, Base, Course, Canvas, Folder, Rename…, Move to…, Make a Copy, Copy Vault Path, Show in Graph, Bookmark, Delete | 1 | W |
| Back button, long press | earlier notes, Forward section | 1 | W |
| Home button (house, beside Back) | no menu: the file list at the vault's root, scrolled to the top | 0 | W |
| Tab overview | card: Close, Close Other Tabs, Close All, Pin; Done: Close All Tabs | 1 | W |
| File list title | the vaults, Manage Vaults… | 1 | M |
| File list ••• | Files: Calendar, Tags, Properties and community plugins' views as one group, New…, New Bookmark Group…, the sort orders (inline), Reveal Current File, Collapse All; Tags: Sort Order ›, Show Nested Tags; Properties: Sort Order ›; Calendar: Today; each of the last three ends with New… (the tabs above the list left on 2026-12-24; since 2026-12-02 the sort button beside the name filter left with the filter, and the top bar's New moved here) | 2 | M |
| File list ••• › New… | Notebook, Note, Canvas, Base, Today's Daily Note, Scan, Photos, Camera, Import, Import from Notion, Folder | 1 | W |
| Search results | header: Sort, Bookmark This Search; row: Open in New Tab | 1 | W |
| Base, view title | the base's views | 1 | W |
| Base, New View | Table, Cards, List, Kanban, Map, Calendar | 1 | M |
| Base, More | View Settings…, Duplicate View, Delete View…, Where New Notes Go…, Add Column from Linked Notes…, Copy Link to Show in a Note, Edit as Text…, Open Base, Reload | 1 | M |
| PDF ••• | Replay Recording (a PDF whose ink was written during a recording), Pages, Go to Page…, Find, Add Page › (After and Before This Page as sections since round three), Rename…, Copy Link to This Page, New Linked Note, drawing toggles, Writing Guides ›, Add Image › (Photo Library…, Choose File…, Sticker… since 2026-12-22, Paste Image), the page's ink and page commands | 2 | W |
| PDF text selection, annotating | Highlight › (colours, Other Color…, Remove a Color as a section on a phone since round three), Underline, Strikethrough | 2 | W |
| Drawing editor ••• | Show Tools, Draw with Finger, Draw Shapes, Fit to Width, Paper › (Paper, Line Spacing, Line Color, Line Strength as sections on a phone since round three), Preview as in the Note, Add Image › (Photo Library…, Choose File…, Sticker… since 2026-12-22, Paste Image), Move or Resize Images, Export a Copy › | 2 | M |
| Canvas ••• | Zoom to Fit, Actual Size, Rename…, Select All, Snap to Grid, Snap to Objects, Save Now, Copy Graphite URL, Bookmark | 1 | M |

## Sheets and full-screen views

| Sheet | Opens from | Use |
|---|---|---|
| Settings (list, then a page) | file list gear, ••• › Settings, `>` Settings | W |
| Links and Outline (half height) | bottom bar Links, ••• › View › Graph | D |
| Quick switcher and command palette | bottom bar Find | D |
| New note name, New picker | bottom bar New Note, file list New Note, file list ••• › New… | D |
| Rename, Move, New Folder, Update Links?, Delete? | file and note menus | W |
| Picture gallery (full screen) | a tap on a picture | D |
| Link to Note picker, template list, emoji picker, cover picker | Insert, Add, under the title | W |
| Base sheets: Filter, Sort, Group, Columns, Edit as Text, View Settings, cell editor | base toolbar | W |
| Export to PDF, File Recovery, conflict versions, What's New | menus | M |
| Camera, document scanner, presentation, map | Add, New, File, Links | M |

## What changed in round three

- No menu reachable on a phone has a submenu inside a submenu: ••• › Format's Color and Paragraph, PDF › Add Page › Before This Page, Drawing Options › Paper › Lines and PDF Highlight › Remove a Color are sections there now.
- The note's ••• menu fits one screen with every plugin on and Add Property; Settings, Rename, Delete, Share and Copy Link are one tap from a note.
- Long press on a property in Live Preview opens the property's own menu.
