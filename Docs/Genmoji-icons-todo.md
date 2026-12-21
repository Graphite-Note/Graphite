# Genmoji and sticker icons: TODO

Created: 2026-12-21.

Issue: [#471](https://github.com/Graphite-Note/Graphite/issues/471)

## Request

Genmoji you made on iOS, iPadOS or macOS, and the stickers and Memoji in the emoji keyboard, are good note and folder icons. The Emoji button of a note's Icon… sheet and of a folder's look popover took only plain emoji. It should also take a Genmoji you made or one you create in the keyboard right there, and any sticker.

## What the result must be

- **The keyboard offers them.** The Emoji button's hidden field turns on `supportsAdaptiveImageGlyph`, so the emoji keyboard on iPhone and iPad shows Genmoji creation, your Genmoji, stickers and Memoji, and the Mac's Character Viewer shows them too. All of these arrive as one `NSAdaptiveImageGlyph`.
- **Ordinary files, nothing new.** A note's Genmoji is saved as a PNG in the note's attachment folder, named as a picked icon picture is ("Trip to Lisbon icon.png"), and the note gets `icon: "[[…png]]"`, the picture icon Graphite already reads (Notion's importer writes the same). A folder's Genmoji is a folder picture (`.obsidian/graphite-folder-icons`, drawn on the folder as an emoji is). Obsidian shows the PNG as an ordinary attachment.
- **Chosen at once, as an emoji is.** No extra step: the first Genmoji or sticker inserted is the choice, and the sheet closes.

## Decisions

1. **PNG, not the glyph's HEIC.** The glyph's image content is a HEIC with several sizes. Graphite keeps the largest, at most 512 px, as PNG, so every Markdown app and Windows can show it.
2. **The plain emoji keeps working as before.** A typed emoji is still written as text (`icon: 🍋`).
3. **The vault's and the sidebar's maps take them too**, saving the PNG beside that note; the marker still draws only symbols and emoji, so it shows no picture. A base's map does not: its Icon… writes the view's marker property, which Obsidian's Maps plugin reads as a Lucide name, so a picture has no place there.

## Scope

- [x] The Emoji button's field takes adaptive image glyphs on iOS (`UITextField.supportsAdaptiveImageGlyph`) and on the Mac (rich-text field editor), hands a Genmoji or sticker over as its image content and description, and plain emoji as before. Done 2026-12-21: `EmojiInputField`, `EmojiFieldInput` (EmojiInputButton.swift); the Mac field is cleared after the field editor's change, as clearing it inside the change unbalanced its undo grouping. `EmojiInputFieldTests` (6, Mac: a test Genmoji inserted through the field editor is handed over, a plain field's editor offers none), `EmojiInputFieldHostedTests` (2, iPad Pro 11-inch (M5) simulator, iOS 27.2: a Genmoji inserted through UITextInput and a typed emoji). The test Genmoji is a HEIC with its identifier in the TIFF DocumentName field (`TestStickerContent`), the form `NSAdaptiveImageGlyph(imageContent:)` accepts; the system's own format is not documented.
- [x] `StickerPicture` turns a glyph's image content into a PNG of its largest size (at most 512 px, alpha kept) and a square picture for folders. Done 2026-12-21: `StickerPicture` (Apple). A HEIC's thumbnail is always made from its first picture, so the largest size is decoded itself and scaled. `StickerPictureTests` (5).
- [x] A note's Icon… sheet saves a chosen Genmoji or sticker as "<note> icon.png" in the note's attachment folder and writes `icon: "[[path]]"`, from the note's page and from the vault's and the sidebar's maps. Done 2026-12-21: `WorkspaceModel.saveStickerIcon` (WorkspaceNoteCover.swift) through `setIcon(_:ofNoteAt:)`, wired in `MarkdownPane` and `MapNoteIconPicker`. `StickerIconSavingTests` (4: a closed note's file, an open note's session, a second sticker under a free name, content without a picture saving nothing). ~~From a base's map~~: dropped, see decision 3.
- [x] A folder's look popover makes a chosen Genmoji or sticker the folder's picture, drawn on the folder. Done 2026-12-21: `FolderCustomizationPopover.applySticker`: `StickerPicture.squarePicture` (512 px, transparent around the sticker) saved through the popover's `applyPicture` with `FolderPictureLayout.onFolder` and the folder's colour. `LibraryModelTests.testAStickerFromTheEmojiButtonIsSavedAsAPictureOnTheFolder` (with the library's own `setPicture`, as `LibraryTile` wires it) and `testAStickerWithoutAPictureLeavesTheFolderAsItWas`. The folder tile with a sticker was not looked at.
- [x] Checked in the running app, as far as the simulator goes: a Genmoji or sticker chosen from the keyboard (iPad or iPhone simulator) and from the Character Viewer (Mac) becomes the note's and the folder's icon. Checked 2026-12-21 on the iPad Pro 11-inch (M5) simulator, iOS 27.2, with a throwaway XCUITest probe: the Icon… sheet's Emoji button now brings up the emoji keyboard with its Stickers panel, which the sheet's search field (no glyphs) does not show; a note whose `icon` is a sticker PNG made by `StickerPicture` shows it above the title and in its tab. Not checked: inserting a real sticker or Genmoji (the simulator has no stickers and no Apple Intelligence), the Mac's Character Viewer (no computer use on this Mac), a folder tile. Closed 2026-12-21 by decision with those three unchecked; the TestFlight build of the same day is where they get tried.
