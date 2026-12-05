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

- [ ] A long press on an embed in Live Preview lifts it (a lifted preview under the finger, the system's lift haptic),
  and dragging it shows where it goes (the accent drop line the block handles draw). Letting go puts the embed's line
  there as one edit, one Undo. Letting go without moving opens the embed's menu as today. On the iPhone and the iPad,
  finger and Apple Pencil alike.
- [ ] The note scrolls by itself while the lifted embed is held near the top or bottom of the editor, faster the closer
  to the edge, so an embed can be moved past one screen of text.
- [ ] Taps keep doing what they do today (open the picture, show the source), the corner handle still resizes a
  picture, and scrolling over an embed still scrolls. A drag out of the note (to a PDF page, another app, another pane)
  still works where it did.
- [ ] VoiceOver: an embed offers Move Up and Move Down as actions, which move it past the block before or after it.

## 2. Smarter drops

Issue: [#345](https://github.com/Graphite-Note/Graphite/issues/345)

- [ ] Drops snap to the places a block can go: between blocks, never inside a word or a table. The line jumps to the
  nearest place as the finger moves, with a light haptic at each new place, and the place the embed came from is not
  offered.
- [ ] Letting a picture go on the left or right half of another picture puts both on one line, side by side
  (`Docs/Inline-images-todo.md`), on the side it was let go; dragging one picture out of such a row puts it on its own
  line. The drop line turns into a vertical bar beside the picture while that is what will happen.
- [ ] An embed inside a list item or a callout moves with its line: dropped between list items it becomes an item's
  line at that place, dropped outside it stands on its own line.
- [ ] Checked by real touches on an iPhone 17 Pro and an iPad Pro simulator (a picture, a PDF and a base moved up and
  down past a screen of text, two pictures put side by side and apart, Undo after each), light and dark.
