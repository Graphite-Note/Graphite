# Formatting in the reading view: TODO

Created: 2026-12-24.

## Request

Requested on 2026-12-24 in [#548](https://github.com/Graphite-Note/Graphite/issues/548): select text in the reading view and highlight it in different colours, or make it bold or code, without going to the editor first.

## Decisions

- The menu of selected text (held or double-tapped on the iPhone and iPad, a right click on the Mac) gets Highlight, Highlight Color and Format after Copy. Share, Look Up and the rest stay.
- Highlight writes the colour chosen last in that note's reading view, the theme's own at first, as the Aa panel's key does in the editor. Inside a highlight it is Remove Highlight.
- Highlight Color has the theme's colour, the six colours of [Highlight-colors-todo.md](Highlight-colors-todo.md) and Remove Highlight. Format has Bold, Italic, Strikethrough and Code. The same command again takes the markup away.
- The note is written as the editor writes it (`==🟢text==`, `**text**`), by the editor's own commands, and is saved like any other edit. The view stays where it is, and in the reading view.
- The selected words are looked for in the block of the note they are shown in; the words around them tell the same words at two places apart. Where that is not certain the menu has only the system's items: a wrong edit is worse than none. This holds for an embedded note's text, a formula and a block of code.
- A selection stays within one block, as before: a paragraph, a list, a table or one text of a callout. There is one at a time in a note, on the iPhone and iPad too, and a tap elsewhere ends it.
- Once a colour or a format is chosen the selection ends, so that the change is seen, as in Books and Preview.

## 1. Highlighting and formatting selected text

Issue: [#548](https://github.com/Graphite-Note/Graphite/issues/548)

- [x] The selected words are found in the note (`Sources/GraphiteCore/ReadingSelectionSource.swift`). Done 2026-12-24: links, tags, tables, lists, callouts and the same words at two places; formulas, code and text of several cells of a table are declined. Tests: `ReadingSelectionSourceTests`.
- [x] The menu's entries and what they write (`Sources/GraphiteUI/ReadingSelectionFormatting.swift`), on the iPhone, the iPad and the Mac (Textual patch 59). Done 2026-12-24. Tests: `ReadingSelectionFormattingTests`; in the app's own window `ReadingSelectionMenuMacTests` (a double click and the right-click menu on the Mac) and `ReadingTasksAndEquationsTests.testSelectedTextIsHighlightedAndFormattedFromItsMenu` (iPhone and iPad simulators).
- [x] Seen in the simulator. Done 2026-12-24: on an iPhone simulator (iOS 27.2) a held word in a paragraph, a callout and a list was highlighted from the menu, in green and in the theme's color, and the file held the markup; a second selection ended the first, and so did a tap on empty space. On the Mac the menu was opened and used by a test in the app's window, not looked at.
