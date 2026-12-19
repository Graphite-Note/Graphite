# Moving embeds by touch

Created: 2026-12-06.

## Request

Requested 2026-12-06: "add tap and drag around for embeds to move them around, if you have images or whatever in your
notes on iphone ipad. we need to make it smarter".

## What exists today (2026-12-06)

- A block moves on the iPad and the iPhone only through its handle (`TouchBlockHandles`): a long press in the left
  margin beside the block lifts it, a drag moves it to the start of another block (`BlockHandleEditing.moving`,
  `BlockHandleDrop`), and lifting without moving opens the block's menu. An embed on a line of its own is a paragraph
  block there. Nothing shows that the margin can be pressed, and a picture fills the column, so the margin beside it is
  hard to find.
- On the embed itself, a tap opens a picture (`EmbeddedImageView`) or shows the source, and a long press opens the
  rendered block's menu (`RenderedBlockEditSourceMenu`, a `UIContextMenuInteraction`). Nothing moves it.
- Several picture embeds on one line are drawn side by side (`Docs/Inline-images-todo.md`). The only way to put two
  pictures side by side is to edit the line's text.
- The corner handle of a picture resizes it (`EmbeddedImageResizeHandle`).

## Decisions

- Decided 2026-12-06: the embed itself is the handle, as a photo is in Files, Photos and Notes. A long press lifts it
  under the finger; moving the finger drags it; letting go without moving opens the menu it opens today. A one-finger
  drag that starts without the long press still scrolls the note. The same gesture works for every embed drawn as a
  block: pictures, PDFs, videos, audio, embedded notes and sections, bases, canvases and web pages.
- Decided 2026-12-06: Live Preview only, as the block handles are. Reading view stays read-only and Source mode shows the
  embed's text, which moves as text does.
- Decided 2026-12-06: a move is one edit of the note's Markdown and one Undo. The embed's text is kept as written
  (its size such as `|300`, its alt text, its link form), and the blank lines that set blocks apart stay as
  `BlockHandleEditing` keeps them.

## 1. Long press and drag an embed

Issue: [#344](https://github.com/Graphite-Note/Graphite/issues/344)

- [x] A long press on an embed in Live Preview lifts it (a lifted preview under the finger, the system's lift haptic),
  and dragging it shows where it goes (the accent drop line the block handles draw). Letting go puts the embed's line
  there as one edit, one Undo. Letting go without moving opens the embed's menu as today. On the iPhone and the iPad,
  finger and Apple Pencil alike.
  Done 2026-12-06: each Live Preview embed view (picture, PDF, video, audio, embedded note or section, base, canvas,
  web page: `LivePreviewBlock.Kind.isMovedByTouch`, plus a callout's pictures) gets a `UIDragInteraction`
  (`EmbedDragInteraction`, enabled on the iPhone too, holding the block's key) beside its menu's
  `UIContextMenuInteraction`, as Files and Photos do. A long press lifts it (the system's lift and haptic; a picture
  is lifted alone, without the empty column beside it), dragging shows the block handles' accent drop line
  (`TouchBlockHandles.showInsertionMark`), and letting go makes one edit through the coordinator's `perform`, so one
  Undo takes it back. The drag carries a private type (`com.graphite.study.embed-move`, own process, restricted to the
  app), and a `UIDropInteraction` on the note's text view takes it; the text view's own text drop leaves it alone.
  Held still, the long press opens the embed's menu as before; once the menu shows, sliding the finger toward it
  chooses an item (UIKit's press-slide-release), and moving the finger before the menu appears or away from it starts
  the drag. Types: `TouchEmbedMoving`, `EmbedDragInteraction`, `EmbedMoveEditing` (Core). Tests:
  `EmbedMovingHostedTests` (drag and menu on every embed's view, a picture moved between blocks and back by one Undo),
  `EmbedMoveEditingTests`. Checked by real touches on the iPhone 17 Pro and iPad Pro 11-inch (M5) simulators, light
  and dark: a picture, a PDF and a base lifted, dragged and dropped, each file compared byte for byte with the
  original after one Undo; a long press held still on the iPad shows the picture's menu (Draw on Image, Zoom In, Open
  in New Tab, Open to the Right, Copy Image, Edit Source). A PDF lifts from its toolbar row: a press on its pages
  stays PDFKit's (scrolling the pages, selecting text). Apple Pencil was not tried: the simulator gives no Pencil, and
  `UIDragInteraction` takes Pencil touches as it takes a finger's.
- [x] The note scrolls by itself while the lifted embed is held near the top or bottom of the editor, faster the closer
  to the edge, so an embed can be moved past one screen of text.
  Done 2026-12-06: `EmbedDragAutoscroll` (speed growing with the square of how far into a 72 pt edge zone the finger
  is, up to 1,400 pt/s) and a display-link scroller in `TouchEmbedMoving`; the drop line is found again at each step.
  Found by real touches: dragged to the top of the iPhone screen, the finger ends on the floating toolbar, which hides
  the text view from the drop, and the scrolling stopped there; the drag's own `sessionDidMove` now keeps the note
  scrolling while the finger is over a bar (nothing is dropped there; letting go over a bar cancels). Tests:
  `EmbedDragAutoscrollTests` (3, Mac package). Checked by real touches: a picture moved down a screen and up to the
  note's top on the iPhone (light and dark), a PDF up to the top and down to the end, a base up to the top and down to
  the end, a picture down a screen and a base up to the top on the iPad, a PDF down a screen on the iPad in dark;
  mid-drag screenshots show the scrolling and the drop line.
- [x] Taps keep doing what they do today (open the picture, show the source), the corner handle still resizes a
  picture, and scrolling over an embed still scrolls. A drag out of the note (to a PDF page, another app, another pane)
  still works where it did.
  Done 2026-12-06: a tap on a picture still opens it (checked on the iPad); a swipe that starts on a picture still
  scrolls the note and lifts nothing (hosted `testASwipeOverAPictureStillScrollsTheNote`, and by real touches on the
  iPhone in dark). The corner resize handle was not touched by this change and was not tried by touch (in Later). No
  embed had a drag out of the note before (no drag interaction or `.draggable` on embed views); the lift is restricted
  to the app, so nothing new leaves it, and text selection drags are the text view's as before.
- [x] VoiceOver: an embed offers Move Up and Move Down as actions, which move it past the block before or after it.
  Done 2026-12-06: `RenderedBlockAccessibilityActions` gives an embed's view, on the iPhone and the iPad, Move Up and
  Move Down beside Edit Source; they move it past the block before or after it
  (`EmbedMoveEditing.movingPastNeighbour`; a line of its own passes a list whole) and announce "Moved up" or "Moved
  down". Tests: `EmbedMovingHostedTests.testVoiceOversMoveDownPassesTheNextBlock`,
  `EmbedMoveEditingTests.testMoveUpAndDownPassOneBlockAndALineOfItsOwnPassesAListWhole`. Not tried with VoiceOver
  running.

## 2. Smarter drops

Issue: [#345](https://github.com/Graphite-Note/Graphite/issues/345)

- [x] Drops snap to the places a block can go: between blocks, never inside a word or a table. The line jumps to the
  nearest place as the finger moves, with a light haptic at each new place, and the place the embed came from is not
  offered.
  Done 2026-12-06: `EmbedMoveEditing.places(for:in:text:)` lists the starts of blocks outside the lifted one and the
  note's end (an item that follows another item is a list place); the place the embed came from and the one just after
  it are left out, as letting go there changes nothing. `BlockHandleDrop.nearest` picks the place nearest the finger
  among those within half a screen of the visible text, and `HapticPlayer`'s selection moment plays at each new place.
  Tests: `EmbedMoveEditingTests` (places, own place, CRLF kept). Checked in the mid-drag screenshots: the line stands
  only between blocks.
- [x] Letting a picture go on the left or right half of another picture puts both on one line, side by side
  (`Docs/Inline-images-todo.md`), on the side it was let go; dragging one picture out of such a row puts it on its own
  line. The drop line turns into a vertical bar beside the picture while that is what will happen.
  Done 2026-12-06: over the middle 60 % of another picture's height, a lifted single picture shows a 2 pt vertical bar
  at that picture's left or right edge, and letting go puts it on that line on that side with one space
  (`EmbedMoveEditing.placing(_:beside:on:in:)`: `![[Forest.png|150]] ![[Ocean.png|150]]`); the top and bottom fifths
  stay places between blocks. A finger on one picture of a row lifts that picture alone (`MovedEmbed.pictureInRow`),
  and letting it go between blocks puts it on its own line, the row keeping the others. Tests:
  `EmbedMoveEditingTests`,
  `EmbedMovingHostedTests.testAPictureJoinsAnotherPicturesRowOnTheHalfItIsLetGoAndLeavesItAgain` and
  `testAPictureJoinsAnotherAfterAnEarlierMove`. Checked by real touches on the iPhone (light and dark) and the iPad:
  two pictures put side by side, then one pulled out after the list, one Undo putting the row back and a second the
  original, the file compared with the original.
- [x] An embed inside a list item or a callout moves with its line: dropped between list items it becomes an item's
  line at that place, dropped outside it stands on its own line.
  Done 2026-12-06: let go between a list's items, an embed becomes an item with that item's marker and indentation; an
  item's embed let go outside the list stands on its own line, set apart by blank lines; a picture of a list item's
  row moves out without the marker. An embed alone on a line of a callout's body, or one picture of a callout's line,
  lifts alone and moves out onto its own line. Decided while building: a callout offers no places between its own
  lines, because Live Preview draws a callout as one view without line positions; an embed goes into a callout through
  Source mode. Tests: `EmbedMoveEditingTests` (into a list, out of a list, within a list re-indented, a callout's line
  out, a callout one place), `EmbedMovingHostedTests.testAPictureLetGoBetweenListItemsBecomesAnItem`. The callout lift
  was not tried by touch (the test note has no callout).
- [x] Checked by real touches on an iPhone 17 Pro and an iPad Pro simulator (a picture, a PDF and a base moved up and
  down past a screen of text, two pictures put side by side and apart, Undo after each), light and dark.
  Done 2026-12-06: iPhone 17 Pro, light: a picture down a screen and up to the top, a PDF down to the end and up to
  the top, a base up to the top and down to the end, two pictures side by side and apart, Undo after each (one Undo
  restored the file byte for byte each time). iPhone dark: a swipe over a picture, a picture down past the PDF and the
  base, then two pictures side by side, two Undos. iPad Pro 11-inch (M5), light: a picture down a screen, a base up to
  the top, two pictures side by side and apart, Undo after each; dark: a PDF down a screen, a tap and a still long
  press on a picture. The PDF up and a picture up on the iPad were done on 2026-12-07, after the drop fix. The note no
  longer moves after a drop (fixed 2026-12-07): the line above the drop place, or the screen's first line for an embed
  from below the screen, keeps its height on the screen, the drop does not scroll to the cursor, and
  `MarkdownTextView.holdContentOffset(_:for:)` holds the scroll offset for a second against UIKit's own scrolling;
  `EmbedMovingHostedTests` compares the window's rows before and after a drop (10 tests on both simulators).

## 3. Rows of photos and photos written one under another

Issue: [#348](https://github.com/Graphite-Note/Graphite/issues/348)

Requested 2026-12-07: drag and drop did not work well with a row of seven photos on one line
(`![[IMG_7446.jpeg|180]] ![[IMG_7447.jpeg|180]] …`) and with seven full-width photos written one under another with no
blank line between them.

- [x] A photo of a stack written one under another, with no blank lines, lifts alone and goes between the others; lines
  of text in such a paragraph stay together.
  Done 2026-12-07: Markdown makes such a stack one paragraph, so it was one block and lifted whole.
  `EmbedMoveEditing.movableBlocks(_:in:)` splits a paragraph at its lines that hold only an embed or only pictures,
  keeping its lines of text together; such a line's place is `EmbedDropPlace.Container.paragraphLine`, and a photo let
  go there is put on its own line with no blank line added. A photo set apart by blank lines joins a stack the same
  way, and VoiceOver's Move Up and Move Down pass one line of the stack at a time. Tests:
  `EmbedMoveEditingTests` (`testEachLineOfAStackOfPicturesIsABlockOfItsOwnAndTextLinesStayTogether`,
  `testOnePictureOfAStackMovesAloneBetweenTheOthersWithoutBlankLines`,
  `testTheLastPictureOfAStackMovesUpAndAPictureSetApartJoinsAStack`,
  `testVoiceOverMovesAPictureOfAStackOneLineAtATime`),
  `EmbedMovingHostedTests.testOnePictureOfAStackWrittenWithoutBlankLinesMovesAloneBetweenTheOthers`. Checked by real
  touches on the iPhone 17 Pro simulator with the stack of seven full-width photos: the fifth moved above the fourth,
  the file's lines read in the new order with no blank line added.
- [x] Over a row of photos, the drop goes to the gap nearest the finger, also where the iPhone draws the row one photo
  per line.
  Done 2026-12-07: over a row of two or more pictures, `TouchEmbedMoving` takes the picture nearest the finger with no
  edge band (a single picture keeps its middle 60 %), and nothing is offered over the lifted photo's own place. Where
  the row is drawn one picture per line (seven photos at `|180` on the iPhone), the upper or lower half of a picture
  chooses the gap before or after it, shown by a line across the picture's top or bottom instead of a vertical bar.
  The view's frame is taken with the pictures it draws, which reach below it while the view's height catches up after
  the photos load; before, the lower photos of a tall row offered no gap. Test:
  `EmbedMovingHostedTests.testAPhotoOfARowOfSevenMovesToTheGapNearestTheFinger` (iPhone and iPad). Checked by real
  touches on the iPhone simulator: a photo of the row of seven moved to another gap of the row, and one dragged out
  of the row stood on its own line.
- [x] A dragged photo is small under the finger, the row it came from stays drawn while one of its photos is lifted,
  and a long press shows only the pressed photo above its menu.
  Done 2026-12-07: once the lift turns into a drag, the photo is dragged at 220 points on its longest side with its
  shape kept (`TouchEmbedMoving.draggedPreview(of:)`), so the drop line and the text stay in sight. A photo of a row
  lifts from a snapshot of that photo alone, so the rest of the row stays drawn; before, the whole row's view was
  lifted. The menu's preview is the pressed photo (`RenderedBlockEditSourceMenu.pressedPicturePreview(in:for:)`),
  not the row. Holding still until the menu opens and then sliding onto it still chooses a menu item, as section 1
  says. Test: `EmbedMovingHostedTests.testAWidePhotoIsDraggedSmall`. Checked in screenshots taken during real-touch
  drags on the iPhone simulator.
- [x] After a drop within a stack of full-width photos, the note stays where it was.
  Done 2026-12-07: with real touches on the iPhone simulator, a photo of the stack moved above the one before it on the
  screen left the file right but the note two photos further on. The scroll offset had stayed: the drop's restyle of
  the stack left the photo lines above the screen at TextKit's estimate, no height, so the lines on the screen moved
  up by two photos. On iOS, `layOutRestyledText(in:)` now lays out the restyled lines above the text UIKit lays out
  for the screen, as the Mac already did after each restyle. Tests:
  `EmbedMovingHostedTests.testRestyledPhotoLinesAboveTheScreenKeepTheirHeight` (fails without the change: the lines
  above the screen measure 0 points) and `testAPhotoOfAStackMovedUpOnTheScreenLandsAtTheDropLine`. Checked by real
  touches on the iPhone simulator: the photo above the drop stays at the screen's top and the moved photo is under it.

- [x] Where a dragged embed will land shows at a glance, as the rows of a list make room for a dragged row: the
  pictures on each side of the drop place slide apart, the drop line starts with a ring and slides from one place to
  the next, and the embed being moved fades where it was.
  Requested 2026-12-07: "We need it to intutuf and understand where it will land either by seing it push the others or
  the cursor or both".
  Done 2026-12-07: `EmbedDropGap` opens a gap of 24 points on each side of a drop line: a rendered block's view the
  line crosses is cut there, and the run of views touching it above and below (photos written one under another)
  moves with it, up to a line of text between views or the screen's edge. A bar beside a picture moves the picture
  10 points aside when its view holds one line of pictures. A view is never moved itself, as TextKit places it and the
  drag finds blocks and pictures by its frame: two clipped copies of it slide while it is hidden, and slide back when
  the finger leaves the place, at once on a drop. The drop line (`TouchBlockHandles.showInsertionMark`, also the block
  handles') is 3 points thick, starts with a ring, and slides to each new place; with Reduce Motion everything moves
  without animation. Once the drag begins, a cover in the background colour fades the lifted picture, or the whole
  embed, where it was. Found while checking by real touches: the image dragged under the finger came out blank once
  its view was faded or hidden, as the system hides a lifted view on the screen (on the iPad as soon as the drag
  begins), so a picture's image is drawn from its view's layers. Tests: `EmbedMovingHostedTests`
  (`testThePhotosOnEachSideOfTheDropPlaceSlideApartAndBack`, `testADropLineMovesTheRunOfViewsTouchingIt`, the row of
  seven opening between its photos on the iPhone), 17 tests on the iPhone and iPad simulators. Checked by real touches
  on the iPhone 17 Pro simulator, with screenshots during the drag: a photo of the stack held over the place above the
  photo before it (the two photos apart, the lifted one faded and moved down with its run, the dragged image the
  photo), and a photo of the row of seven held between two others of the row; each dropped where the gap was. On the
  iPad Pro simulator by real touches: the dragged image of a full-width photo; its gap only in the hosted tests.
  Fixed 2026-12-07: on an iPhone the note went black around the drop line while photos were moved apart: their
  copies, snapshots of the screen, came out empty on the device, taken once the views were hidden (the simulator took
  them before). The copies are now drawn from each view's layers (`EmbedDropGap.layerImage(of:in:scale:)`), as the
  dragged image already was; `testThePhotosOnEachSideOfTheDropPlaceSlideApartAndBack` checks a copy shows its photo.
- [x] Putting a photo beside another one alone on its line shows the two side by side before the drop: the photo under
  the finger takes its place in the pair and a slot with a plus opens on the side the dragged photo will take.
  Requested 2026-12-07: "No visual indicator for putting them side by side?" Until now only a 2-point bar at the
  photo's edge showed it, at the screen's edge for a full-width photo.
  Done 2026-12-07: over the middle 60 % of a picture alone on its line, `EmbedBesidePreview` replaces the bar and the
  gap. A cover in the note's background colour hides the picture, a copy of it slides to its place in the pair and an
  accent slot with a plus grows on the side the dragged picture takes; moving to the other half swaps them, and
  leaving the picture slides it back. The pair is laid out as the line of two will be: the phone's grid of two
  squares, or on the iPad both at the picture's size, scaled down together when they do not fit; it is never taller
  than the picture, so the text under it stays visible. The dragged picture settles into the slot when let go, and the
  preview goes once the drop ends. Rows of two or more pictures keep their bar or line. Tests:
  `EmbedMovingHostedTests.testAPictureOverAnotherAloneOnItsLinePreviewsTheTwoSideBySide` (slot on each side, gone away
  from the picture and after the drop, the line written with the dragged picture first) and
  `testThePreviewOfTwoPicturesSideBySideLaysThemOutAsTheirLineWill`; 19 tests on the iPhone 17 Pro and iPad Pro
  simulators. Checked in the tests' screenshots on both, after the animation settles. Not checked by real touches.

## Later

Issue: [#347](https://github.com/Graphite-Note/Graphite/issues/347)

- [x] Checked on a device: an embed lifted and moved with Apple Pencil, Move Up and Move Down with VoiceOver running, a
  callout's picture lifted out by touch, and a picture's corner handle still resizing it.
  Done 2026-12-19, in the iPad Pro 11-inch (M5) simulator (iOS 27.2) instead of a device (decided 2026-12-18), each
  by the closest route that sends the input itself. Apple Pencil: a long press of touches marked as Apple Pencil's,
  sent through UIKit's event path, lifts the picture through the embed's own `UIDragInteraction`; the system's drag
  session follows only the screen's touches, so the move to the place before the last paragraph is driven through
  the mover while the Pencil is still down, and one Undo restores the note
  (`EmbedMovingInputHostedTests.testApplePencilLiftsAPictureAndMovesItBetweenBlocks`). VoiceOver: found broken and
  fixed. The note's text view is one accessibility element and VoiceOver never goes inside an element, so no embed's
  actions (Move Up, Move Down, Edit Source, Draw on Image, the resize handle) could be reached on the iPhone or the
  iPad. `MarkdownEditorContainerView` now lists the text view, then the rendered blocks' views from top to bottom, as
  its accessibility elements. With the accessibility runtime on, a walk of the elements as VoiceOver makes it, stopping
  at each element, finds the picture's element, and its Move Down and Move Up move it past the next block and back
  (`testVoiceOverReachesAnEmbedAndItsMoveDownAndMoveUpMoveIt`, which finds no such element without the change); the
  installed app's accessibility tree, read by XCUITest, lists each picture and its Resize Image after the text view.
  A callout's picture: a finger's long press lifts that picture alone (`testAFingerLiftsACalloutsPictureOutOntoALineOfItsOwn`),
  and by real touches (an XCUITest press-and-drag in the installed app with a made-up note) it left the callout for
  its own line before the paragraph above, one Undo putting it back; a picture moved before the last paragraph the
  same way, the drop line and the faded picture shown mid-drag. Held for 0.7 s before moving, the press opens the
  picture's menu and the slide goes onto it, as section 1 decided. The corner handle: a finger's drag widens the
  picture (`|200` to `|265`) and lifts nothing, in the hosted test (`testAFingerOnAPicturesCornerHandleStillResizesIt`)
  and by real touches, one Undo giving back its width. Also passing: the 19 `EmbedMovingHostedTests` and
  `EditingContinuityTests` with the change. Not checked: VoiceOver's own speech and gestures, which the simulator does
  not run; the iPhone simulator, which shares the change.
