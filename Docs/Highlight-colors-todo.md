# Highlight colours: TODO

Created: 2026-12-19.

Status: built 2026-12-19 on the branch `highlight-colors`; checked in the iPhone and iPad simulators and in a copy of the Mac app. Issue: [#470](https://github.com/Graphite-Note/Graphite/issues/470).

## Request

Requested 2026-12-19: highlights in six colours, written as a colour emoji right after the opening `==`:

| Colour | Written |
| --- | --- |
| Red | `==🔴Important==` |
| Orange | `==🟠Follow up==` |
| Yellow | `==🟡Remember this==` |
| Green | `==🟢Completed==` |
| Blue | `==🔵Reference==` |
| Purple | `==🟣Idea==` |

"Other than color change as now we have colored text but not colored highlighting (dont forget when you impliment that to change in the keyboard too as now the coloring+ highlight is not it)": the text already takes a colour (Obsidian's Colors syntax `~={hex}text=~`), but a highlight does not, and the keyboard's Highlight key and colour keys do not make a coloured highlight.

## Decisions

- The emoji is the colour: the note stays plain Markdown, and in Obsidian (which does not know the syntax) the highlight shows yellow with the emoji at its start. Graphite hides the emoji with the `==`, in Live Preview away from the cursor and in the reading view.
- A highlight without an emoji keeps the theme's highlight colour (yellow without a theme), as now.
- Blue is drawn in the system's light blue (cyan), not in the blue Read Aloud marks the word being read with, so a blue highlight is never taken for the spoken word.
- The colours are the system's red, orange, yellow, green, cyan and purple at the opacity of the plain highlight, so they follow light and dark appearance; a theme's rounded highlight ends apply to every colour.
- Choosing a colour inside a highlight changes its colour; choosing the colour it already has takes the highlight away, as the Highlight key does.
- The iPhone's Highlight key writes the colour chosen last (Default at first), as the text colour key writes the colour chosen last; inside a highlight it takes the highlight away. Its bar and dot show that colour, and the dot's menu ticks the highlight's own colour.
- Highlight Color is a submenu of its own next to Color in the right-click menu and the Format menus, rather than more entries after Highlight, so the menus grow by one line.
- A highlight that is only an emoji (`==🔴==`) stays a plain highlight of the emoji.

## 1. Coloured highlights

Issue: [#470](https://github.com/Graphite-Note/Graphite/issues/470)

- [x] The editor finds the emoji after `==` (`HighlightColor`, `MarkdownStyleScanner`): the `==` and the emoji are one marker that Live Preview hides away from the cursor, and the text is drawn on the colour, on the iPad, the iPhone and the Mac.
  Done 2026-12-19: `MarkdownStyle.coloredHighlight`, `MarkdownTextStyler` (rounded with a theme's radius), `HighlightColorAppearance.swift`. Tests: `HighlightColorTests` (the six emoji, with and without U+FE0F, the marker's range, plain fallbacks), `HighlightColorDrawingTests` (Live Preview's backgrounds; the emoji concealed away from the cursor and shown inside). Seen in the iPhone and iPad simulators: six colours, the source shown with the cursor inside.
- [x] The reading view (and what is made from it: PDF export, printing) draws the highlight in its colour without the emoji.
  Done 2026-12-19: `ReadingMarkers.coloredHighlightStartMarker`, `ReadingInlineMarking`, `ObsidianMarkdownParser.applyHighlightMarkers`. Tests: `HighlightColorTests` (the reading markers, escaping), `HighlightColorDrawingTests` (the colour drawn, no emoji left), `ReadingMarkupLeakTests`. Seen in the iPhone simulator's reading view.
- [x] Read Aloud does not read the emoji.
  Done 2026-12-19: the emoji is part of the opening marker Read Aloud already masks. Test: `HighlightColorTests.testReadAloudDoesNotSayTheColour` (no sound played).
- [x] Editing: a colour wraps the selection or the word in `==🔴…==`, recolours the highlight the cursor is in, or takes it away when it has that colour already; Highlight (⇧⌘H) takes a coloured highlight away too (`HighlightColorEditing`).
  Done 2026-12-19: `HighlightColorEditing`, `EditorCommand.highlightColor`, `MarkdownEditing.togglingWrap`. Tests: `HighlightColorTests` (wrap, recolour, remove, highlights inside a selection joined, the highlight at the cursor). Seen in the iPhone simulator: Orange recoloured to Purple, taken away, the word highlighted again.
- [x] The iPhone's Aa panel: the Highlight key shows the colour it writes and has a colour dot beside it whose menu lists the six colours, the theme's own (Default) and Remove Highlight, as the text colour key and its dot do; the edit menu's Format lists Highlight Color after Highlight.
  Done 2026-12-19: `KeyboardFormatPanel` (the key and the dot), `PhoneKeyboardBar.chosenHighlightColor`, `HighlightColorMenu`, `PhoneEditMenuFormat`. Hosted tests (iPhone 17 Pro simulator, iOS 27.2): `PhoneKeyboardPanelLookHostedTests.testTheHighlightKeyWritesTheColourChosenLastAndTakesTheHighlightAway`, `TextColorMenuHostedTests` (the edit menu's order, the menu's entries and ticks), `PhoneKeyboardBarHostedTests`, `EditingComfortHostedTests`. Seen in the simulator with pictures.
- [x] The iPad's keyboard row: the Highlight button's menu offers the colours.
  Done 2026-12-19: `EditorKeyboardToolbar.addHighlightMenu`, read as the menu opens, so the highlight's colour is ticked and Remove Highlight offered. Hosted tests (iPad Pro 11-inch (M5) simulator): `TextColorMenuHostedTests.testTheIPadRowsHighlightMenuTicksTheHighlightAtTheCursor`, `EditingComfortHostedTests`. Seen in the simulator.
- [x] The Mac and iPad context menu and the Format menu (toolbar and menu bar): a Highlight Color submenu next to Color.
  Done 2026-12-19: `EditorContextMenuContent.highlightColorMenu` (Remove Highlight in the right-click menu), swatches in the UIKit, AppKit and SwiftUI menus. Test: `HighlightColorDrawingTests.testFormatAndTheContextMenuListTheHighlightColours`.
- [x] Checked in the simulator (iPhone and iPad) and in a copy of the Mac app, with pictures.
  Done 2026-12-19 with a generated note: iPhone 17 Pro and iPad Pro 11-inch (M5) simulators of their own (iOS 27.2) in light appearance, Live Preview and the reading view, the Aa panel's key, dot and menu, recolouring and taking away, the iPad row's menu; a re-signed Debug copy of the Mac app (its own bundle ID) in dark appearance, Live Preview and Format › Highlight Color › Blue recolouring a green highlight in the saved file. Not checked: a real device.
