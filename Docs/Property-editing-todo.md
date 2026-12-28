# Property editing on every device

Asked 2026-12-14: "links in properties should be clickable, fix that"; then "evaluate how easy it is to modify the value of a property, delete the value of a property, delete a property, add a property … move them around … on all platforms", and for the order: "press and hold, and then … move up or move down".

## 1. Links in property values (2026-12-14)

Issue: [#421](https://github.com/Graphite-Note/Graphite/issues/421)

Only a value that was one `[[link]]` opened. A web address, a Markdown link (`[Slides](https://…)`) and a link inside other text ("See [[Signals]] and https://…"), in a text value or a list item, were plain text.

- [x] Web addresses, Markdown links and links inside text open from a property's value and from a list's items, on the iPhone, the iPad and the Mac.
  Done 2026-12-14: `LinkLocator.links(in:)` finds a text's wiki links (not embeds), Markdown links and bare web addresses in order; `PropertyLinkedText` draws them underlined in the accent, a Markdown link by its words and a wiki link by its alias or name. On the Mac a click opens a link; on the iPhone and the iPad a value with one link opens it with a tap, one with several opens a menu (Open "…" for each, Edit Text); the Mac's right-click menu and the iPad's have Edit Text. A list item with a link draws the same way (`PropertyItems`). Tests: `LinkLocatorTests.testListsEveryLinkOfATextInOrderWithoutEmbedsOrAddressesInsideLinks`, `PropertyLinkedTextTests` (3). Checked in the iPhone 17 Pro and iPad Pro 11-inch simulators with a made-up note: every kind drawn as a link, the menu of a mixed value, Edit Text opening the field, an address opening Safari, a list item's `[[Welcome]]` opening the note; on the Mac in a separate copy of the app the links drawn and a click on `[[Signals]]` opening the note. A bare `mailto:` stays text (an address needs `://`).
- [x] The phone's reading view draws the same links: seen on an iPhone 2026-12-14, a property holding a web address was plain text there.
  Done 2026-12-14: the phone's reading view shows properties read-only, and a read-only text was drawn as plain text unless it was one `[[link]]`; `PropertyRow.readOnlyText` now leaves any text with a link to `PropertyLinkedText`. Test: `PropertyLinkedTextTests.testTheReadingViewDrawsEveryKindOfLinkAsLinksAndPlainTextAsText`. Checked in the iPhone 17 Pro simulator's reading view: every kind drawn as a link, an address opening Safari, the menu of a value with two links (Open for each, no Edit Text) opening the note. The iPad's reading view keeps its properties editable and drew them already.

## 2. Editing properties on every device (2026-12-14)

Issue: [#422](https://github.com/Graphite-Note/Graphite/issues/422)

Tried on the iPhone and iPad simulators and read in the Mac's code, 2026-12-14:

| | iPhone before | iPad before | Mac before |
|---|---|---|---|
| Change a value | tap the row, then the field | the field | the field |
| Clear a value | the field; a date's chip has Clear | the field; a date could not be emptied | the field; a date could not be emptied |
| Remove a property | tap the name, Remove | not possible in Live Preview (a long press showed only the block's Edit Source) | right click, Remove Property |
| Add a property | Add Property sheet | Add Property field | Add Property field |
| Rename | tap the name, Rename | not possible | not possible |
| Change the type | tap the name, Type in Every Note | not possible in Live Preview | right click, Convert Value (this note only) |
| Reorder | tap the name, Edit Order, drag a grip, Done (or Move Up/Down one step) | not possible | not possible |

Found while trying: on the iPhone a press on the name that slid opened its menu under the finger and released on an entry, which changed the property's type (a text became a list, then a Select).

- [x] A property is moved by pressing and holding its name and dragging it onto another row, which takes it at its place, on the iPhone and the iPad; on the Mac the name is dragged at once. The row under the finger is tinted. Edit Order, its grips and Done are gone.
  Done 2026-12-14: `PropertyRowDragSource` on the name, `PropertyRowReordering` drop targets on every editable panel (the phone's only before), the YAML moved whole as before (`NoteFrontmatterArrangement`). `PropertyRowsMode` lost `.rearranging`, `PropertyEntryRequest` its begin and end, the heading its Done. Checked in the simulators by a held finger: on the iPhone `email` dragged from the last row to the first (the file's YAML in the new order), on the iPad `mixed`, then `source`, to the top with Undo offered. On the Mac, in a separate copy of the app, `mixed` dragged by its name to the top, the row under the pointer tinted.
- [x] One property menu on every device: Rename, Type in Every Note, Move Up and Move Down, Clear Value and Remove, opened by a tap on the type icon on the iPhone, the iPad and the Mac, and by the row's right click on the Mac. A tap on the name renames it. No menu opens from a held name, so a slide can no longer choose an entry.
  Done 2026-12-14: `PropertyNameMenuItems` (PropertyRowControls.swift, `PropertyRowPhoneControls` renamed `PropertyRowControls` as every device has it); the iPad's Live Preview no longer opens the block's Edit Source on a long press over the properties (`LivePreviewWidgets`); the Mac's Convert Value gives way to Type in Every Note, as on the phone and in Obsidian; on the Mac Move Up and Move Down are plain entries (a control group there is a submenu), and a right click over the properties goes to their menu instead of the block's Edit Source (`RenderedBlockHostingView` hands an owned press to SwiftUI's menu). Tests: `PropertyRowMenuTests.testMoveUpAndMoveDownGoToTheShownNeighboursPlaces`, `PhoneNoteHeaderTests`, `UiEditorMacPropertiesTests`. Checked in the simulators: the icon's menu on the iPhone and the iPad, Rename by a tap on the name on the iPhone (`website` renamed `homepage` in the file). On the Mac, in a separate copy of the app: the icon's menu, the right-click menu of `mixed` (Move Up greyed as it is first) and of `due` (Date ticked), Rename by a click on the name (`website` renamed `homepage`).
- [x] Clear Value empties a value and keeps the property: a date on the iPad and the Mac can be emptied, and an emptied date keeps its calendar icon and an Add Date chip on every device (a text field before, outside the phone).
  Done 2026-12-14: `PropertyValue.cleared` (a list keeps its kind, nothing for a checkbox, nested YAML or an empty value), `PropertyRow.emptyDateEditor`, the icon in `typeImage`. Tests: `PropertyRowMenuTests` (Clear Value per kind; the chip and the icon of an emptied date). Checked in the iPad simulator: `due` cleared from its icon's menu, then shown with Add Date.
- [x] Check on the Mac by hand, in a separate copy of the app: a click on a property's link, the icon's menu, the right-click menu, Rename by a click on the name, and dragging a property by its name.
  Done 2026-12-14: each checked as recorded in the items above, in a Debug copy of the Mac app with its own bundle ID and a made-up vault.
- [x] The Mac draws a date as the chip the iPhone and the iPad use ("17 Dec 2026", a calendar with Clear and Done in a popover) instead of AppKit's boxed "17.12.2026" field, and a tag's text sits centred in its chip.
  Done 2026-12-14: `PropertyRow.dateEditor` gives the Mac `PropertyDateChip` (read-only: its text; a date that does not parse: the text field); the chip's calendar has Done as the default button and fits its content on the Mac. A tag chip's × is shown whenever the value is editable, on the Mac too: it was kept hidden until the pointer came over it, and its room stayed empty, so the text sat left of centre. Checked in the Mac copy: the chip, its popover and a date picked (with the pointer, under full control; the file's YAML changed), the chips' text centred.

## 3. Several values in one property (2026-12-26)

Issue: [#591](https://github.com/Graphite-Note/Graphite/issues/591)

Reported 2026-12-26 on an iPhone: a second value, such as a second place or a second pair of coordinates, could only be added in Source mode. A list had a +, but a property with one text, one link, one number or one place offered nothing beside it, on any device, and Pick on Map always replaced the place. The way out was Type in Every Note › List, which changes the name's type in the whole vault.

Decisions:

- The property becomes a list when the second value is added, and not before: leaving the new field empty changes nothing.
- A name the vault types as Text becomes a List in `.obsidian/types.json` with its first second value, as Obsidian has one type for a name and reports a list under a text type as a mismatch. A name typed as a number, a date or a checkbox, a Select or Status, and the note's icon and cover keep one value.
- Several places are written as pairs of numbers in one flat list (`48.8584`, `2.2945`, `46.2044`, `6.1432`), since Obsidian's Maps plugin reads the first two items of a list as latitude and longitude: it shows the first place. A list of `"latitude, longitude"` texts, which that plugin would misread, is read too, and is written as pairs once a place in it changes.
- Outside the vault's place properties, numbers are shown as places only when each has three decimals or more, whether written one by one (`3`, `5`) or as one text (`"3, 5"`): they can as well be a score or a grid square.

- [x] Add Another Value, Add Another Link or Add Another Place beside a property's only value: a + in the iPhone's open row, an entry in the property's menu on every device and in a link's menu on the iPhone and the iPad. Beside a link the notes to link to are listed at once.
  Done 2026-12-27: `PropertyAnotherValue` says which properties take another value and what the command is called; `PropertyRow` shows the list's field beside the only value and writes both once something is added. A bare `[[` listed no notes, in a new Link property either; it lists the recent ones, then the vault's (`filesToSuggest`). On the iPhone Return put the keyboard away and took it back about half a second later in a debug build, so letters typed right after it were lost, in every list: the field is a native one now (`PropertyListItemField`), and a Return pressed before the row is drawn again adds to the items just written. Tests: `PropertyAnotherValueTests`, `PropertyAnotherValueMacTests` (the Mac's right-click menu opened and its commands chosen), `PropertyCompletionTests`, and `PropertyAnotherValueHostedTests` on the iPhone. Checked in the simulators: on the iPhone a second city, a second link and four guests typed without a pause, with the keyboard on screen and with a hardware one; on the iPad from the property's menu and the link's.
- [x] Several places in one property: Pick on Map adds a place, each place is one chip that a tap moves on the map and the × takes away whole, and the vault's map, the sidebar's map and a base's map show a marker for each, which moves alone.
  Done 2026-12-27: `NotePlaceEditing` reads, writes, moves and removes the places of a value, `PropertyPlacesList` shows them as chips, and `PlacedNote.Identifier` tells the markers of one note apart. After a place was added with the keyboard up, the iPhone's bottom bar stayed where the keyboard had been; the field gives the keyboard up before the map opens (`openPlacePick`). Tests: `NotePlaceEditingTests`, `NotePropertiesTests`, `VaultPlacesTests`, `UiMapPinsTests`, `UiMapPlaceGroupsTests`, `MapPinsHostedTests`, `PropertyAnotherValueHostedTests`. Checked in the simulators: on the iPhone a place added, changed by its chip and removed, the YAML in pairs, and the vault's map with a marker for each; on the iPad a place added from the map's popover.
- [x] A list of plain number pairs, such as the scores `"3, 4"` and `"5, 6"`, stays a list outside the place properties: it was drawn as place chips, moving or removing one rewrote the others as single numbers, and a lone `"3, 4"` offered Add Another Place.
  Done 2026-12-28: `NotePlaceEditing.isWrittenAsPlaces` asks for three decimals in every form, and Pick on Map is offered only for one place or for values written as places (`canBePickedOnMap`), as the place chosen would replace every pair. Tests: `NotePlaceEditingTests.testPairsOfPlainNumbersInOneTextArePlacesOnlyInAPlaceProperty`, `PropertyAnotherValueMacTests.testAPairOfPlainNumbersTakesAnotherValueNotAnotherPlace`. Seen in the picture the Mac test draws; not opened in a simulator.

## 4. Choosing a value: every match, and a picture picker (2026-12-29)

Issue: [#609](https://github.com/Graphite-Note/Graphite/issues/609)

Requested 2026-12-29: "you can add a file, usually an image … it's kind of annoying how you cannot scroll after that bunch, and they just look so narrow … when it's empty, you need to show everything, starting with the things already in [that] file … or an option to get something from the photo library".

What was there (2026-12-29, main dea2f614): eight suggestions at most, in a box as wide as the value's column, so photos on an iPhone all read "IMG_482…", the last two behind the keyboard. An empty text property listed nothing until something was typed, and a bare `[[` only notes.

Decisions (2026-12-29):

- The list under a field is as wide as the panel, scrolls through every match, shows a file's folder, and stays above the keyboard. An empty field lists at once: a text or tag property the vault's values, a link the notes linked in this note, then the recent ones, then the rest. Typing a plain value costs no extra tap, and Return on the iPhone still writes what was typed.
- A property that holds pictures opens a picture picker instead: a sheet on the iPhone, a popover on the iPad and the Mac. It has a search field, Photo Library, Files and Paste, then In This Note (in reading order, embedded or linked), then All Pictures, newest first. A single value is chosen with one tap; a list takes several and writes them once, as one Undo.
- A property holds pictures when its value, or each item of its list, links to a picture; when most of the vault's links under that name do; or, without any values yet, when its name is cover, image, photo, picture, poster, thumbnail or banner, or the plural of one. This only chooses what opens: no type is written that Obsidian does not know. Type Instead goes to the text field.
- Pictures only in iCloud show the system's thumbnail. Looking through the picker downloads nothing.

- [ ] Thumbnails of pictures only in iCloud without downloading them.
- [ ] The list under a field: as wide as the panel, scrolling, with folders, above the keyboard, and filled before anything is typed.
- [ ] The picture picker, with this note's pictures first and every picture of the vault after them.
- [ ] Photo Library, Files and Paste into a property.
- [ ] Looked at with real touches on the iPhone, and on the iPad and the Mac.

## 5. Dropping pictures onto a property (2026-12-29)

Issue: [#610](https://github.com/Graphite-Note/Graphite/issues/610)

Requested 2026-12-29: "a photo from outside the app, you can just drop it into the property and it won't be just embedded there". A photo dropped on a property was embedded at the top of the note's text.

Decisions (2026-12-29):

- A picture or file dropped on a property's row is saved where the vault keeps attachments and linked in that property, not embedded in the text. One already in the vault, from the file list or this note, is linked without a copy, and stays where it is in the note.
- A list gets it as its next item. A single value is replaced, and Undo brings it back. Several pictures on one value make a list, but a cover or an icon keeps the first.
- A number, a date, a checkbox, a Select or Status and a place take no picture: the drop goes to the note as before. Moving a property by its name works as before.

- [ ] Pictures and files from other apps dropped on a property, on the iPhone, the iPad and the Mac.
- [ ] Files of the file list and pictures of the note dropped on a property.
- [ ] A real drag tried on the iPad simulator and on the Mac.
