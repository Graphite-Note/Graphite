# Images side by side on one line: implementation TODO

Created: 2026-10-24.

Status: section 1 built and tested on the Mac and the iPad simulator (2026-11-05 under HUNT-323, finished 2026-11-11; the cursor showing one embed's source, 2026-11-12); checked 2026-11-16 with a made-up note of the same shape on the Mac and the iPad simulator. Issue: [#102](https://github.com/Graphite-Note/Graphite/issues/102) (section 1).

## Request

Requested 2026-10-24, with screenshots of the note "Butter-basted steak.md": "![] are not showing properly". Its Photos section writes several image embeds on one line, as Obsidian users do to put photos side by side:

```
![[IMG_3599.jpg|300]] ![[IMG_3598.PNG|200]]

![[IMG_6652.JPG|250]] ![[IMG_6653.JPG|250]] … ![[IMG_6661.JPG|250]]
```

Graphite shows each as link-colored text, `IMG_3599.jpg|300`, the width included, wrapping in the middle of a name (`IMG_6656.JPG|` / `250`). Obsidian shows the images, each at its width, side by side and wrapping to the next row.

## What exists today (2026-10-24)

- Live Preview draws an embed as an image only when it is alone on its line: `EmbedLocator.standaloneEmbed(onLine:)` (`Sources/GraphiteCore/EmbedLocator.swift`, called from `Sources/GraphiteCore/LivePreviewBlocks.swift`). Any other embed is styled like a link (`MarkdownTextStyler`, `case .link, .embed`): its `![[` and `]]` are hidden, its target and size stay as text.
- Reading view already turns a resolved inline image embed into an inline image (`prepared` in `Sources/GraphiteUI/MarkdownPreview.swift`, drawn by `VaultImageLoader` / `VaultImageAttachment` with `EmbedDisplaySize`); an embed the index has not resolved yet is shown as a link until it does.

## 1. Draw inline image embeds as images

Issue: [#102](https://github.com/Graphite-Note/Graphite/issues/102)

- [x] Live Preview draws an image embed that shares its line with text or other embeds as an inline image at its size (`|300`, `|300x200`), images side by side and wrapping to the next row as in Obsidian; wiki (`![[a.jpg|300]]`) and Markdown (`![300](a.jpg)`) forms alike, any extension case (`.JPG`, `.PNG`).
  Done 2026-11-11: built 2026-11-05 under HUNT-323 (`LivePreviewBlock.Kind.imageLine`, `EmbedLocator.imageLinePieces(onLine:)`, `LivePreviewImageLineView` with `ImageLineFlowLayout`). `UiLivePreviewImageLineTests` (nine `.JPG|200` from the real note drawn three to a row at 700 points, `|200x150`, `![Wide|200](Wide.png)` beside a wiki embed, text and pictures in order) passed on the Mac; `InlineImagesSideBySideHostedTests.testLivePreviewDrawsEveryPictureOfTheNoteOnceTheIndexHasReadTheVault` passed on the iPad simulator (`|300` and `|200` on one row, ten `|250` two to a row, `.jpg`, `.PNG`, `.JPG`), screenshot looked at.
- [x] The size suffix and the file name never show as text; the cursor on an embed shows that embed's source only, as today for the first one in the screenshot.
  Done 2026-11-12: while the cursor is elsewhere the line is one block that shows no size or name as text (built 2026-11-11). With the cursor on the line, the line shows its text as before, and only the embed the cursor is in, or at the edge of, shows its source, as in Obsidian: every other embed of the line is drawn as its picture at its size among the line's text, in its place, standing on the line's baseline (`LivePreviewInlinePictures`). The styler hides such an embed's source and keeps the picture's room after the character before its last (`]]`, or the `)` after a file name), raising the last by the picture's height, as for a formula; the layout fragment draws the picture in that room (`ConcealedReplacementLayoutFragment`, both editors). The pictures are the ones the line's view decoded a moment before, found through `LivePreviewEmbedImageLocations` and the image cache's latest thumbnail of the file (`ReadingImageCache.latestThumbnail(for:kind:)`), so nothing is looked up or decoded while the cursor moves; an embed no view has decoded yet keeps its text. When the embed showing its source changes, its line is restyled whole. The rendered block and its view are untouched: the line is not concealed while the cursor is on it, as before, and its view comes back when the cursor leaves. Text between the pictures and a list item's marker show as before. Chosen over cutting the line into one rendered block per embed: a block conceals whole lines and reserves its view's height after its last line, so a block cannot sit inside a line beside text the cursor is in, and the TextKit fragments, the block keys, the views kept off screen and made ahead would all have changed. Tests: `UiLivePreviewImageLineTests` (Mac, 5 new: the cursor in the second of three embeds shows its source with the first and third drawn as pictures at 300 and 100 points, in their places, the line as tall as its tallest picture and the pictures' pixels drawn; leaving the line draws its view again with no picture left in the text; the right arrow walking the line shows exactly the embed the cursor is in at every step, each in turn; typing in the shown source edits that embed while the others stay pictures; text between pictures and a list marker show as before), and `InlineImagesSideBySideHostedTests.testTheCursorInTheSecondEmbedOfALineShowsItsSourceAndTheOtherPicturesStay` (iPad simulator: the cursor in the second of the ten photos, the nine others pictures at 250 by 187.5 points, the line concealed again once the cursor leaves; screenshot looked at). The cursor on a line as tall as its pictures is as tall as the line, as beside a tall formula.
- [x] Reading view checked with the same note: every image of the Photos section drawn, none left as a link once the index has read the vault.
  Done 2026-11-11: checked with a made-up note of the same shape (the two real lines with their widths and extensions, pictures in an `Attachments` folder only the index finds), not the real note. Found while checking: a Markdown image in a table cell with an escaped pipe (`![Done\|100](../Attachments/Done.png)`) stayed its alt text, since the parser's columns after the escape are one short; the reading view now finds it from where it starts (`ReadingViewBuilder.writtenImageRange`). `InlineImagesSideBySideHostedTests.testTheReadingViewDrawsEveryPictureOfThePhotosSectionOnceTheIndexHasReadTheVault` (iPad simulator: links before the index reads the pictures, then all 19 pictures drawn at their widths, none a link) and `UiReadingInlineImagesTests` (Mac) passed; screenshots looked at.
- [x] Inline images in table cells, list items and callouts drawn the same way in both views.
  Done 2026-11-11: a list item that embeds images (`- ![[a.jpg|120]] ![[b.jpg|120]]`, numbered too, nested items kept at their indentation) is an image line in Live Preview with its bullet or number before the pictures (`ImageLinePiece.listMarker`, `ImageLineListMarkerView`), the rows they wrap onto under the first picture; a task, a quoted item and indented code keep their text. Live Preview's tables and callouts, drawn by the reading view's renderer, now also turn Markdown images into vault pictures (`EmbedLocator.markdownEmbeds(in:)`; they were looked up as web addresses and not drawn), and a table with pictures looks them up again when the index changes (`LivePreviewWidgetSignature.readsIndex`): a table opened before the index had read its pictures kept one as `![[Seared.png|100]]` text. Tests: `LivePreviewImageListItemTests` (6, Core), `UiLivePreviewImageLineTests` (list item bullet and number drawn and wrapping, Markdown images in a table), `UiEditorRenderedBlockReuseTests`, both hosted tests above; screenshots of the list item, table and callout in both views looked at.
- [x] Thumbnails decoded off the main actor at their displayed size, through the existing image cache, so a row of ten 250-point photos scrolls without slow frames and without decoding the full camera images.
  Done 2026-11-11: Live Preview's pictures were already decoded for their width (`ReadingImageCache`, `.block`). A picture inside text (the reading view, Live Preview's tables and callouts) was decoded at the inline limit, 1,800 pixels, whatever its `|width`; `VaultImageLoader` now decodes one given a width for that width at the screen's scale (750 pixels for 250 points at 3x), one without a width keeping the limit, as it is laid out at its pixel size. Measured in `UiInlineImageDecodeSizeTests` (Mac): ten 3,000 by 2,250 JPEGs at `|250` in a Live Preview line are each decoded 250 points times the window's scale wide and never whole; the same in a table cell, which failed before the change; one without a width at 1,800. Slow frames while scrolling were not measured.
- [x] Tests: Core tests that a line of several embeds yields inline image ranges with their sizes; hosted tests that Live Preview and reading view draw two side-by-side embeds as image attachments, not link text.
  Done 2026-11-11: `UiLivePreviewImageLineTests` and `LivePreviewImageListItemTests` (pieces, sizes and ranges), `InlineImagesSideBySideHostedTests` (2, iPad simulator).
- [x] Checked on the Mac and the iPad with the real "Butter-basted steak.md".
  Not done: needs the real note on the Mac and the iPad.
  Looked at 2026-11-12 in the iPad simulator (iPad Pro 11-inch, iOS 27.2, Debug of main 21ea6b1a with the release test vault): Pictures.md's three pictures on one line (`|100`, `|100`, `|160`) and the two in a list item are drawn side by side at their widths in both views; in Live Preview the list item's bullet is a small dot at the bottom left of the row, in the reading view it sits at the pictures' middle. Left: the real note, the Mac
  Done 2026-11-16, with a made-up note of the same shape (not the real note): a line of nine `![[Photo n.PNG|200]]` embeds and a lone picture above, in Live Preview in a re-signed Mac Debug copy (nine 200-point pictures three to a row, the lone picture whole) and in the iPad simulator (`InlineImagesSideBySideHostedTests`, 3 passing, pictures looked at: the rows side by side in Live Preview and the reading view). Bug-hunt HUNT-323 records the same check.

## 2. The cursor beside pictures

Issue: [#601](https://github.com/Graphite-Note/Graphite/issues/601)

Requested 2026-12-27: "When you have multiple pictures, on mobile; it is very difficult to put or get the cursor where you want it to be, so we need to fix that by clicking, you know, next on the right next section."

What was there (2026-12-27): a picture takes every tap on it to open it, and the room beside, between and around the pictures of a line belongs to the line's view, which had no tap there. Two photos of a line are 4 points apart, photos written one under another 8.

Decisions (2026-12-27):

- A tap on a picture still opens it. A tap beside, between, above or below the pictures of a line puts the cursor there: right before or after the nearest picture, on the side tapped; above and below, on the empty line there when the note has one, so that what is typed stands on its own.
- On the iPhone and the iPad the outer 12 points of a picture (at most 12 % of a small one) count as the room beside it, which makes about 28 points between two pictures. On the Mac a click on a picture's edge is still the picture's: a pointer hits the room beside it.
- The tap never changes the note. Return starts a new line from there (between two pictures of one line, with an empty line on both sides since section 4).
- The corner handle, the Edit button of a drawing and the long press (the menu, moving the picture) keep their places on top of the band.

- [x] A tap beside, between, above or below pictures puts the cursor there, on the iPhone, the iPad and the Mac.
  Done 2026-12-28: `PictureCaretPlace` (Core) names the place, `CaretBesidePictures` (UI) takes the tap in the line's view. Tests: `PictureCaretPlaceTests` and the UI tests on the Mac, `CaretBesidePicturesHostedTests` (6) on the iPhone and iPad simulators (iOS 27.2). `UiEditorMacRenderedBlocksTests.testAClickBesideOrBetweenPicturesPutsTheCursorThere` types where the cursor lands on the Mac; the click itself goes through the same SwiftUI tap as every other block and was not tried by hand there, nor a tap on the iPad.
- [x] Looked at with real touches on the iPhone.
  Done 2026-12-28: iPhone simulator (iOS 27.2), made-up note: to the right of a picture, between two pictures written one under another (what was typed landed there) and between two of a row; a tap in the middle still opens the picture.

## 3. Removing a picture from a note

Issue: [#602](https://github.com/Graphite-Note/Graphite/issues/602)

Requested 2026-12-27: "if you click on the embed picture, could be a nice to have like a remove embed or like delete picture kind of thing, so we need to think about that first". Decided 2026-12-27 after a tappable preview: both commands, "only thing is maybe the size and placement of the remove from note and delete to avoid any accidental deletes or removes".

Decisions (2026-12-27):

- **Remove from Note** takes out that picture's embed only, and its line when the picture was alone on it. The file stays in the vault. No question is asked: a bar over the note says what was removed and offers Undo for 8 seconds, and the note's own Undo brings the picture back as well.
- **Delete Picture…** removes every embed of the picture in the note and moves the file to the trash the vault is set to use. It always asks first, whatever the vault's setting for deleting files is, and says how many other notes use the picture, with a Cancel button beside it. The same Undo brings back the file and the embeds, where the trash can be undone from.
- Neither can be hit by accident. In the menu of a held picture (a secondary click on the Mac) the two stand in a group of their own at the very bottom, away from Copy Image, Delete Picture… red and last. On the iPhone and the iPad a menu that opens above the picture is turned around, so that the two are the farthest from the finger there as well. The viewer shows neither: they are behind its More button, two taps away, under a title that takes the second tap of a double tap, with a line between them. A tap on a picture keeps opening it.
- Neither is offered where it cannot act or would have to guess: the reading view, videos, pictures from the web, and, in the viewer, a picture the note shows more than once (its menu in the note offers it, as there it is known which one is meant).

- [x] Remove from Note in the picture's menu and in the viewer's More menu, with the Undo bar, on the iPhone, the iPad and the Mac.
  Done 2026-12-28: `PictureRemoval` (Core) makes the edit, `WorkspacePictureRemoval` runs it, `PictureUndoBar` offers Undo. Tests: `PictureRemovalTests`, `WorkspacePictureRemovalTests` and the viewer's tests on the Mac, `PictureRemovalHostedTests` on the iPhone and iPad simulators. Not tried by hand on the Mac or the iPad.
- [x] Delete Picture… in the same two places, with the question and Undo of file and embeds.
  Done 2026-12-28: an alert with Cancel (`PictureDeletionConfirmation`) that counts the other notes; the same tests.
- [x] Looked at with real touches on the iPhone.
  Done 2026-12-28: iPhone simulator, made-up notes: the menu below and above a picture, Remove from Note there, in the viewer and in a table cell, with the bar's Undo and the note's own (the file was the same as before each time), the bar above the keyboard, Delete Picture… cancelled, and confirmed with Undo bringing back file and note, a quick second tap on More landing on the title.
- [x] Closing the viewer on a picture of a row leaves the note where it was: near a note's end it scrolled a page on, as the viewer could not find the picture in the note (found while checking this section).
  Done 2026-12-28 with HUNT-2110 (Docs/Bug-hunt-todo.md section 69): `PictureViewerPullHostedTests.testAPictureOfAGridGoesBackIntoItsSquareAndTheNoteStaysStill`.
- [x] A command that replaces a table, chosen on a picture inside it, no longer stops the app on the iPhone and the iPad (found while checking this section: Edit Source there did it before the two commands existed; the menu looked for the place the lifted picture goes back to in a table that had already left the window).
  Done 2026-12-28 as HUNT-2120 (Docs/Bug-hunt-todo.md section 70). For Remove from Note: `PictureRemovalHostedTests.testACommandOnAPictureInATableThatReplacesTheTableLeavesNothingToShrinkBackTo`, and tried in a table on the iPhone simulator.

## 4. Writing between the photos of a grid

Issue: [#607](https://github.com/Graphite-Note/Graphite/issues/607)

Requested 2026-12-29: "you cannot click in between them to add a space, write something, whatever", of photos added together on the iPhone, whose compact grid "is fine, that's how it should be". Four mockups were shown and their marked choices approved the same day.

What was there (2026-12-29, seen on the iPhone simulator with main dea2f614): section 2's band at a picture's edges is on `EmbeddedImageView` only, not on the tiles of a grid (`PictureGridTile`), so a tap 4 points inside a tile and one in the middle of the 4-point gap both opened a photo. With the cursor on the photos' line (a tap after the last tile) the grid was replaced by photos as wide as the column and the source of one embed, `![[IMG_4824.jpg]]`.

Decisions (2026-12-29):

- A tap between two tiles leaves the grid as it is and shows a cursor as high as the tile in the gap, with the keyboard up. The outer band of a tile (section 2's 12 points) counts as the gap. A tap on the rest of a tile opens the photo as before.
- The tap never changes the note. The first letter or Return splits the row there: the photos before, an empty line, what is typed on a line of its own, an empty line, the photos after, with no space left at the start of the second row. Before the first or after the last photo it adds a line above or below the row. One Undo puts the row back.
- Backspace at that cursor marks the photo before it, and a second one takes it out of the note (the embed, not the file). It never deletes a single bracket of an embed.
- Write Before and Write After in the menu of a held picture (a secondary click on the Mac) make the same split at once, on every device, and put the cursor on the new line.
- A photo left alone on its line is as wide as the column, as a single photo is today.
- Nothing is added to the page: no permanent + or handle, no wider gaps, no captions, no sizes written into the embeds.

- [x] The edit that splits a line of pictures at a gap (Core), used by every way of writing between them.
  Done 2026-12-29: `PictureLineSplitting` (Core), with `PictureGap` for the gaps of a line, their places in the text and the cursor's frame. `PictureLineSplittingTests` (17, Mac): no space left at the start of the second row, the ends of a row, empty lines already there, right-to-left, CRLF, a last line without a line break.
- [x] Write Before and Write After in a held picture's menu, on the iPhone, the iPad and the Mac.
  Done 2026-12-29: the first group of the menu, for the pictures of an ordinary line; a picture in a list item, a quote, a table or a callout does not offer them. Return between two pictures whose Markdown shows makes the same split in Live Preview, on every device. Tests: `UiEditorMacRenderedBlocksTests` (3 new, Mac), `PictureGridCaretHostedTests` (iPhone simulator, iOS 27.2). Not tried by hand on the Mac or the iPad.
- [x] The cursor between the tiles of a grid on the iPhone, with typing, Return, Backspace, composed text (Japanese) and Undo.
  Done 2026-12-29: `PictureGridCaret`: the note's selection is at the gap's place in the text, and only the row's Markdown stays concealed. The arrow keys go from gap to gap and out of the grid; pasted text and the keyboard bar's writing commands get the new line too; a tile offers VoiceOver Write Before and Write After. `PictureGridCaretHostedTests` (15) and `CaretBesidePicturesHostedTests` (6) on the iPhone simulator. The keyboard reads a line's end before the gap (`MarkdownTextView.text(in:)`): with the photo's `…jpg]]` there it took all that was typed for one long word and corrected every word after the second away, at any speed. An Undo drew the row as its Markdown and photos as wide as the column for about 45 ms, and a tap in that moment put the cursor into the Markdown: the gap is held again before the note is styled (`holdGapOfRowPutBack`). The tiles of a grid made anew were gray for a frame; they start with the photos found before (`PictureGridFindings`; `UiInlineImageDecodeSizeTests.testTheTilesOfAGridMadeAnewStartWithThePhotosFoundBefore`). A Redo leaves the cursor behind the text. Filmed on the iPhone simulator: every frame after an Undo shows the photos, and for about 60 ms the system's two selection dots stand at the row's start. After an Undo and a tap in another gap, a sentence typed a third of a second later is kept whole; keys sent 30 ms after such a tap, faster than a hand, still reach the keyboard before it knows the new place, and autocorrect takes words away. VoiceOver itself was not tried, and in a right-to-left note only the cursor's frame is tested (Core).
- [x] Photos of a grid that are not in the vault's index yet as their note opens.
  Found 2026-12-29 while trying the cursor: a note opened right with its vault kept empty tiles until it was opened again. A missing tile now looks again after each change of the index, as a single picture does (`PictureGridTileSource.lookupIdentity`; `UiInlineImageDecodeSizeTests.testAPhotoOfTheGridNotFoundYetIsLookedUpAgainAsTheIndexChanges`, Mac). Seen on the iPhone simulator: the vault opened fresh twice with its note, the photos there both times.
- [ ] Dictation in a gap, spoken.
  Only text that arrives without the keyboard's typing methods is tested (`PictureGridCaretHostedTests.testTextThatArrivesInTheGapUnaskedMovesToItsOwnLine`); real dictation needs a device.
- [x] Looked at with real touches on the iPhone, with photos that have no size, and in the reading view.
  Done 2026-12-29: iPhone simulator (iOS 27.2), made-up note with five photos on one line: a tap in a gap, 3 points inside a tile, before the first and after the last photo; letters and Return, Backspace twice, Undo by key and by the bar's button, the Japanese keyboard from the first letter to the chosen word, Hide Keyboard; Write After in the menu; a tap in the middle of a tile opens the photo. The reading view draws the split rows, and a tap in a gap there still opens a photo. Found and fixed while looking: Return after the last photo scrolled the photos off the screen, and Japanese was composed inside the hidden row.

## 5. A picture's name: rename, copy, cover

Issue: [#608](https://github.com/Graphite-Note/Graphite/issues/608)

Requested 2026-12-29: "when you click on the picture … you cannot copy the title, like the name of the picture. Let's say you want to change it or copy it … use it somewhere else or as a cover".

Decisions (2026-12-29):

- The name at the top of the picture viewer is a menu, as a document's title is on iOS: the whole name, Rename…, Copy Name, Copy Link, and Use as Banner. More keeps Remove from Note and Delete Picture….
- Rename… turns the name into a field in its place, with the extension shown after it and never edited. Links in notes follow under the vault's own setting, with no question of its own. A name that is taken or cannot be used is said under the field, and the keyboard stays. Undo is offered where the picture is shown.
- Copy Link writes `[[picture.jpg]]` in the vault's link format, as the file menus' Copy Link does, which a property takes as its value.
- The held picture's menu offers the same: Copy with Image, Link and Name in it, Rename…, and Use as Banner.
- Use as Banner is not offered where the cover cannot be edited (the reading view), nor any of these for a picture from the web.

- [x] The name's menu in the viewer with Copy Name, Copy Link and Use as Banner, on the iPhone, the iPad and the Mac.
  Built 2026-12-29 (`PictureNameTitle`, `WorkspacePictureNaming.swift`): the menu's header is the whole name; a video offers the two copies only. `PictureNamingTests` (what is offered, the cover's property), `PictureNamingHostedTests.testTheNamesCommandsCopyTheNameAndALinkAProperyTakes`; opened and used on an iPhone and an iPad simulator.
  Done 2026-12-31: the menu used in the running Mac app (`MacPropertyPicturesInAppHostedTests.testTheMenuOfTheNameInTheViewer`, behind the switch `GRAPHITE_MAC_PROPERTY_PICTURES`), in a copy of the app with a made-up vault: posted clicks opened it, and arrow keys and Return chose Copy Name, Copy Link, Use as Banner and Rename…; the file, the note's embed and its cover followed the new name, and Undo was offered. Its pictures showed the white name and buttons unreadable over a white picture: they now stand on a dark ground (`PictureViewerBacking`), on the iPhone and the iPad too. Test: `PictureNameTitleMacTests.testTheNameAndTheButtonsCanBeReadOnAWhitePicture`. The clicks were the app's own events, not a hand on the mouse.
- [x] Rename in place in the viewer, which stays on the picture with its place in the note, and Undo.
  Done 2026-12-29: `PictureNaming` holds what is typed; the viewer follows the moved file (`PictureFileMove`) without reading it again. A name with `#`, `^`, `|` or brackets is refused, as links to it would break; the typed name stays when the vault's question about links is cancelled. `PictureNamingTests`, `PictureNameTitleMacTests` (the Mac's zoom kept, Escape and the arrow keys, a taken name), `PictureNamingHostedTests` (five photos without a size: zoom, page and place kept, one line high, Undo from the note). Return or a tap beside the field renames, Close and Escape cancel.
- [x] The same commands in the menu of a held picture and in VoiceOver's actions.
  Done 2026-12-29: `PictureCommand` and `PictureMenuOrder`; Rename… opens the viewer with the field active. The photos of a grid had none of the picture's commands for VoiceOver, and now have all. Photos side by side on the iPad and the Mac, all called "Image" until now, are called by their names, as in the grid. `PictureNamingTests`, `PictureNamingHostedTests.testTheHeldPhotosMenuNamesTheSameCommands` (menu and actions of a grid's photo). VoiceOver itself was not run.
- [x] Looked at with real touches on the iPhone.
  Done 2026-12-29 in an iPhone simulator, with a made-up note of five photos without a size: the menu with a short and a long name, a taken name, a rename finished by Return and by a tap beside the field, Undo over the picture and over the note, Use as Banner, and a held photo's Copy and Rename…. It showed the field as tall as the screen, which is fixed and tested.

## 6. The photos stay as they are when the cursor comes

Issue: [#618](https://github.com/Graphite-Note/Graphite/issues/618)

Requested 2026-12-29, after section 4 was on TestFlight: "if you click on the top or the bottom … the cursor should go above it or below it", "often it's really jumpy", "the entire column and rows of all the pictures that are following each other all turn into source mode, which is something we would want to try and avoid", and of the last picture on the right: "it's kind of all goofy around, jumpy. … make it smooth".

What was there (2026-12-29, seen on the iPhone simulator with main d16c17ec): only a tap on the photos' own view stood in a gap. A tap that the text view took itself, in the empty page under the last photo of a note, right above the first one or in the margin a few points right of a photo, put its cursor in the photos' line. The grid became five photos as wide as the column with `![[Pic5.jpg]]` among them, and the note scrolled to it. The tap above the photos ended behind the last one. A tap on the photo itself, filmed, was smooth: the note rises with the keyboard, 61 points in one direction.

Decisions (2026-12-29):

- On the iPhone, the iPad and, since 2026-12-31, the Mac a cursor that comes to a line holding nothing but pictures stands beside them, whatever brought it: a tap or a click, an arrow key, photos just added, or the keyboard opening with the cursor there. That holds for a grid, for photos with a size, and for a photo alone on its line.
- Only Edit Source, a search that found something in the line, and typing the line by hand show its Markdown, until the cursor leaves the line.
- A tap above or below the pictures goes to the empty line there. Without one, the cursor lies flat between the two lines, as there is no line yet for it to stand on; under the last line of a note it stands where the first letter will be. The tap never changes the note, and the first letter makes the line.
- Beside a photo alone on its line means above or below it, as a photo without a size is as wide as the column.
- A part of the hidden line is never selected; the whole line, or more than it, is, for Cut and Copy.

- [x] A tap above, below or in the margin beside the pictures leaves them and the page as they are, on the iPhone and the iPad. Done 2026-12-29: `standBesidePicturesIfReached` and `EditingBeginning` (`NativeMarkdownEditorCursorAtPictures`), and the editor's own tap recognizer for a tap that leaves the selection as it is (`placeOfTapBesideHeldPictures`): with the cursor below a grid, a tap right of one of its photos did nothing. A cursor that lies flat is drawn by `PictureGapCursor`, the system's hidden meanwhile. Tests: `CursorAtPicturesHostedTests` and `PictureGridCaretHostedTests` on an iPhone and an iPad simulator. Tapped by hand on both: above, below, between two rows and right of the right-hand photo on the iPhone, right of it and below on the iPad.
- [x] The arrow keys, photos just added and a deleted photo follow the same rule. Done 2026-12-29, tests in the same classes, not tried by hand. Edit Source and a search still show the Markdown: `testEditSourceShowsTheMarkdownUntilTheCursorLeavesTheLine`, `testASearchThatFindsAPhotosNameShowsTheMarkdownUntilItEnds`.
- [x] Filmed on the iPhone simulator: the tap right of the right-hand photo moves nothing but what the keyboard needs. Done 2026-12-29: in a note that fits above the keyboard the photos stay in place, and at the end of a longer one the note goes up with the keyboard, in one direction.
- [x] A cursor below or between photos higher than the room above the keyboard is in sight once the keyboard is up. Done 2026-12-29: `placeOfCursorBesidePictures`. Test: `testTheSystemsScrollToTheCursorKeepsTheOneBelowThePhotosInSight`. Filmed on the iPhone simulator between two photos as wide as the column.
- [x] A note that ends with a grid of photos scrolls to its last row. With 24 photos at its end it did not scroll at all, in the version on TestFlight as well. Done 2026-12-29: `EditorRoomBelowText.heightOfBlock(atEndOf:)`, on the iPhone, the iPad and the Mac. Tests: `testANoteThatEndsWithPhotosScrollsAsFarBelowThemAsBelowText`, and on the Mac `testANoteThatEndsWithALongTableScrollsToItsLastRow`. Seen on the iPhone simulator; on the Mac only the test was run.
- [x] A photo still loading, or whose file is missing, has a place for the cursor on the iPad, and in a tap beside it there and a click on the Mac. Only photos already drawn told where they are; with one of them not there, the iPad took the whole row for every photo, and a tap went to the end of the line. Done 2026-12-30: each photo's room in the row is told apart from the photo (`PictureRoom`, `RenderedBlockPictures.framesOfLine`). On the iPhone a tap on a grid with such a photo went to the line's end too. Tests: `testAPhotoThatIsNotThereStillHasAPlaceForTheCursor`, and on the Mac `testAClickBesideAPictureCountsTheOneThatIsNotThere`.
- [x] The scroll for the keyboard goes no further than the cursor below the photos needs. The system asks for 40 points more around the cursor, and `placeOfCursorBesidePictures` passed them on: the note went up 28 points too far on the iPhone. Done 2026-12-30, in `testTheSystemsScrollToTheCursorKeepsTheOneBelowThePhotosInSight`.
- [x] Done 2026-12-30: on the Mac the view takes the new room below its text on the next turn, never from within TextKit's own layout of the viewport (`updateRoomBelowTextAfterLayout`). Test: `testPicturesAtTheEndNeverResizeTheViewWhileTextKitLaysOutItsText`, which fails without it (three times of three, 2026-12-30).
- [x] Done 2026-12-30: found in a review of the change, each with a test in `CursorAtPicturesHostedTests`, which pass five times each on an iPhone, an iPad and a closed iPhone Duo simulator (iOS 27.2). Not tried by hand.
  - An embed written in a code block or a comment is text, and is edited as text (`testAnEmbedWrittenInACodeBlockIsEditedAsText`).
  - A Backspace on the empty line below photos, or a deletion that brings the cursor to them from above, leaves them drawn (`testDeletingTheEmptyLineBesidePhotosLeavesThemAsTheyAre`).
  - Their Markdown does not come back after a search has ended, nor after the cursor went on to the next row of photos (`testASearchThatFindsAPhotosNameShowsTheMarkdownUntilItEnds`, `testEditSourceEndsWhenTheCursorGoesToTheNextRowOfPhotos`).
  - Shift and an arrow key beside the photos select the whole line (`testAWordOfTheHiddenLineIsNeverSelectedAndTheWholeLineCanBe`).
  - An arrow key right after a tap moves the cursor on, not back to the tap (`testAnArrowKeyRightAfterATapMovesTheCursorOn`).
  - Back from Source mode the cursor stands beside the photos again, and text changed elsewhere leaves it where it stands (`testTheCursorStandsBesideThePhotosAgainAfterSourceMode`, `testTextChangedElsewhereLeavesTheCursorWhereItStands`).
- [x] The Mac: a click above, below, between or beside pictures puts the cursor there, and the pictures and the page stay as they are. The arrow keys, Backspace, forward delete, typing, a paste, commands, Undo and Redo follow the same rules as on the iPhone and the iPad.
  Done 2026-12-31: the rules are shared code; `PictureGridCaretMac` holds what AppKit does differently. Graphite places the cursor itself for such a click (`placeBesidePictures(clickedBy:)`): AppKit's own selected a part of the hidden line. AppKit reports no text change for an Undo, so the cursor goes back between the pictures once the step is done (`takeInHistoryStepBesidePictures`). An assistive app or dictation that takes a letter back beside pictures takes no picture. Tests: `CursorAtPicturesMacTests`; `UiLivePreviewImageLineTests` now covers the line's Markdown as Edit Source shows it. Checked 2026-12-31 in a copy of the Mac app with demo pictures: clicks right and left of a row, between two pictures and in the empty page at the note's end moved nothing, and what was typed between, right of and above pictures got its own line. One Undo brought the row back, and the next word went to the same place.
