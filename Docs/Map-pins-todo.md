# Map pins: pick a note's place on a map, and make a note from a pin: TODO

Created: 2026-12-12.

Status: sections 1 and 2 built 2026-12-12; section 4 is partly checked (the Mac app and some steps are open); section 3 is for later. Issues: #404 to #407, one per section, linked under each heading.

## Request

Asked 2026-12-12: "when choosing coordinates for a note we want to have an option to pin on the map, also on the map already we can add a pin that will create a note ... small UX improvements like that (these changes should be of course on all platforms)."

## What exists (2026-12-12, main b1863afb)

- A note is placed by the first of the vault's place properties that reads as a coordinate (`PlacedNote.propertyNames`): the one the Geocoding Properties plugin writes, `location` when the Map View plugin is installed, then `coordinates`, which Bases' map view and Obsidian's Maps plugin read. `BaseCoordinate(value:)` reads `[lat, lng]` (numbers or numeric text) and `"lat, lng"`.
- The vault's map (`VaultMapScreen`) and the sidebar's map (`LocalMapPanel`) draw placed notes with `NotesMapView` (MapKit's map view): a marker opens its note, its context menu has Open Note and Icon… (`Docs/Map-view-todo.md` section 2).
- Nothing picks a place. The coordinates are typed by hand in the Properties panel, where `coordinates` is an ordinary list or text row (`PropertyRow`).
- Nothing on a map makes a note. The vault's map with no placed note shows "No Places" instead of a map, so there is nowhere to point at.
- A base's map (`BaseMapView`, `BaseTiledMapView`) has New in the base's toolbar (`BaseDocumentModel.createNewItem`), which knows nothing of the map's place.

## Decisions (defaults, 2026-12-12)

1. **Which property is written.** Pick on Map writes the row's own property. A note given a place from a map (a new note, Place This Note, Move Pin) gets it in the first of its place properties that already holds a coordinate, else in the first of the vault's place properties (`PlacedNote.propertyNames`), so a vault set up for Map View gets `location`, any other `coordinates`.
2. **The form written.** A value already written as text (`"48.8584, 2.2945"`) stays text; otherwise, and for an empty value, a list of the two numbers, written as Obsidian writes a list property and as its Maps plugin documents (`coordinates:` then `- "48.8584"` and `- "2.2945"`). An empty property the vault types as text gets text. Six decimals (about 0.1 m), written with a point whatever the region's number format.
3. **The picker is a popover at the row on the iPad and the Mac, a sheet on the iPhone.** A map with one pin: a tap (a click on the Mac) moves the pin there, the pin can be dragged, and Done writes the place; Cancel writes nothing. It opens on the value's place, else on the vault's placed notes, else on MapKit's own opening region; it never asks for the device's location.
4. **A pin on the map becomes a note through a card, not a centered dialog.** A long press on the map (iOS and iPadOS), a right-click and New Note Here (Mac), or the map's New Note Here button (every platform, at the middle of the map, also for VoiceOver) drops a pin in the accent colour that can be dragged, with a card at the bottom of the map: a name field ("Untitled" when left empty), the place, Create and Cancel. Create makes the note in the vault's folder for new notes, with the place in its properties, and opens it. A long press on a marker keeps the marker's own menu.
5. **The vault's map always shows the map.** With no placed note it shows the map with a line saying how to add one, instead of "No Places". A filter that matches nothing keeps "No Matches".
6. **The sidebar's map offers Place This Note.** With no place for the open note and its links, the sidebar's "No Places" offers Place This Note, which opens the picker and writes the open note's place.
7. **A marker's menu offers Move Pin.** It opens the picker on the note's place and writes the new one into that note (through its editor when it is open, else revision-checked, as Icon… writes).

## 1. Pick on Map for a note's place

Issue: [#404](https://github.com/Graphite-Note/Graphite/issues/404)

- [x] A place property's row (one of the vault's place properties, or any value that reads as a coordinate) has a Pick on Map button after its value, on the iPad, the iPhone and the Mac. Done 2026-12-12: `PropertyPlacePickButton` after the row's value (`PropertyRow.valueColumn`), the place properties read through `PropertySuggestionLookup.placePropertyNames`. Seen on an iPad simulator with a made-up vault.
- [x] The picker: a map with one pin, a tap or click moves it, the pin can be dragged, the place is shown under the map, Done writes it in the row's form (decision 2), Cancel writes nothing; it opens on the value's place, else the vault's placed notes. Done 2026-12-12: `PlacePicker` with `PlacePickerMapView`; the placed notes are read when the picker opens (`placedCoordinates`) and framed when they arrive, one place with a few kilometres around it. Tests: `UiMapPinsTests` (the pin sets the place; the placed notes framed late), `MapPinsHostedTests` (the tap recognizer and the pin's move on an iPad simulator). A tap and Done writing the list seen on the iPad simulator.
- [x] A place property just added (Add Property with a place property's name) opens the picker at once, as a Select opens its choices. Done 2026-12-12: when the panel asks for an empty property's value, the row asks the vault's place properties first and opens the picker instead of the keyboard for one of them (a focused list field would have removed the empty property as the sheet took the focus). Seen on an iPhone simulator: Add Property, `coordinates`, the picker framed on the vault's notes, Done wrote the list. Not covered by a test of its own.
- [x] Move Pin in a marker's menu (vault map, sidebar map; long press on iOS, right-click on the Mac, a VoiceOver action) and Place This Note in the sidebar map's "No Places" open the same picker and write the note's place (decision 1). Done 2026-12-12: `PlacedNoteMenuActions.movePin`, the menu entry on both platforms and the VoiceOver action, `WorkspaceModel.setPlace(_:ofNoteAt:)`. Tests: `UiMapPinsTests` (the Mac menu, a closed and an open note written), `MapPinsHostedTests` (the iOS action). Not used by hand in the app.
- [x] Tests: the value written for each form and an empty value, the property chosen for a note with and without a place, the edit of an open and a closed note, the row's button only on place properties, the picker's tap and Done in a hosted iPad test. Done 2026-12-12: `NotePlaceEditingTests` (6), `UiMapPinsTests` (6), `MapPinsHostedTests` (3). The button shown only on place properties was checked by hand, not by a test.

## 2. A pin on the map makes a note

Issue: [#405](https://github.com/Graphite-Note/Graphite/issues/405)

- [x] A long press on the vault's or the sidebar's map (iOS, iPadOS) drops a new-note pin where the finger is; a long press on a marker keeps the marker's menu. Done 2026-12-12: `NotesMapView.Coordinator.mapWasLongPressed`, skipped on a marker (`isOnMarker`). Tests: `MapPinsHostedTests`. Seen on the iPad simulator.
- [x] On the Mac a right-click on the map offers New Note Here, which drops the pin where the pointer is. Done 2026-12-12: `mapWasRightClicked` and `newNoteMenu(at:on:)`. Tests: `UiMapPinsTests`. Not used by hand in the Mac app.
- [x] New Note Here in the vault map's toolbar and in the sidebar map's header drops the pin at the middle of the map (every platform). Done 2026-12-12: the button asks the map for its centre (`NotesMapNewNotePin.centerRequest`). The vault map's toolbar button seen on the iPad simulator.
- [x] The pin can be dragged; the card at the bottom of the map has the name field, the place, Create and Cancel; Create makes the note with the place (decisions 1 and 2) in the folder for new notes and opens it; a taken name gets a number; a name a file cannot have is explained under the field. Done 2026-12-12: `NewNoteAtPlaceCard`, `WorkspaceModel.createNote(named:placedAt:)`. Tests: `UiMapPinsTests` (numbered, Untitled, a refused name), `MapPinsHostedTests`. A note made by name and opened on the iPad simulator.
- [x] The vault's map shows the map, with a line on how to add a place, when no note has one. Done 2026-12-12: `NotesMapAddPlaceHint`. Tests: `MapPinsHostedTests` (an empty vault's map takes a long press).
- [x] Tests: the new note's text (properties, folder, unique name), the card's Create and Cancel, the long press dropping a pin in a hosted iPad test, the Mac's right-click menu in a package test. Done 2026-12-12: `NotePlaceEditingTests`, `UiMapPinsTests`, `MapPinsHostedTests`.

## 3. Later: other small map gaps found

Issue: [#406](https://github.com/Graphite-Note/Graphite/issues/406)

- [ ] Search for a place by name in the picker (MapKit's local search), so a place can be found without panning.
- [ ] New Note Here on a base's map: a pin on a base's map makes the note New makes (the base's folder, template and the values its filters imply), with the place in the property the map view reads.
- [ ] Show on Map from a place property's row and from a note's More menu: opens the vault's map on that note.
- [ ] A marker's menu offers Copy Coordinates and Open in Maps (Apple Maps at the note's place).
- [ ] Dragging a marker on the vault's map moves the note's place (as Move Pin does, without the picker), with undo.

## 4. Checked on the iPad, the iPhone and the Mac

Issue: [#407](https://github.com/Graphite-Note/Graphite/issues/407)

- [ ] In the iPad and iPhone simulators with a made-up vault: Pick on Map from a row, Move Pin, Place This Note, a long press making a note, the toolbar's New Note Here, the empty vault map; screenshots of each step. 2026-12-12: seen on an iPad Pro 11-inch simulator (Pick on Map from a row, a long press making a note, the toolbar's New Note Here) and an iPhone 17 Pro simulator (Pick on Map from a row, Add Property opening it), iOS 27.2, with screenshots; Move Pin, Place This Note, the empty vault map and the iPhone's maps not yet used by hand.
- [ ] In a separate Debug copy of the Mac app with a made-up vault: Pick on Map, the right-click New Note Here and its card.
