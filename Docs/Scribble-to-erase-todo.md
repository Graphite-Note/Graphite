# Scribble to Erase: TODO

Created: 2026-12-18.

Status: built and checked in the iPad simulator 2026-12-19. Issue: [#438](https://github.com/Graphite-Note/Graphite/issues/438).

## Request

Requested 2026-12-18: scribble to delete with Apple Pencil. Scribbling quickly back and forth over ink with a drawing tool erases the strokes under the scribble, as in Goodnotes, without switching to the eraser.

## Decisions

- Every Graphite canvas gets it at once: PDF pages, PDFs embedded in notes, the drawing editor and the drawings of notes. They are all `HistoryCanvasView`, and the scribble is looked for where a stroke just drawn becomes its shape (`drawingAfterShapeRecognition`), so the erase is one step of the document's history: one Undo brings the strokes back, without the scribble (default, 2026-12-18).
- A scribble is a stroke that goes back and forth along one direction: at least four sharp turns back, most of its runs along a common axis, and much longer than the area it covers. Its thresholds are in points on the screen, so it reads the same at any zoom. Handwriting such as "mmm" can look like that; a scribble therefore erases only strokes it covers for the most part (at least 60 % of a stroke's length inside the scribble's area), and a scribble over no ink stays as drawn, as the zigzag it is (default, 2026-12-18).
- The pens, pencils and other inks erase by scribbling; the highlighter does not, as scribbling with it over text is highlighting. It works with a finger too where fingers draw. A stroke held at its end to become a shape is never a scribble (default, 2026-12-18).
- On unless turned off in Settings › Pencil Drawings › Erasing › Scribble to Erase, as Goodnotes has it (default, 2026-12-18).
- Only ink strokes are erased. Text boxes, pictures and PDF annotations other than ink stay; the lasso and the eraser handle those (default, 2026-12-18).

## 1. Scribbling over ink erases it

Issue: [#438](https://github.com/Graphite-Note/Graphite/issues/438)

- [x] `ScribbleEraseRecognizer` (GraphiteCore): whether a stroke's points are a scribble at the canvas's zoom, the area it covers, and whether another stroke's points lie inside that area for the most part. Done 2026-12-19: `Sources/GraphiteCore/ScribbleEraseRecognizer.swift` (points every 2 screen points, four sharp turns back or more, runs nearly straight and along one axis, 2.5 times longer than its diagonal; the convex hull with a 4-point margin; 60 % of a stroke inside). `ScribbleEraseRecognizerTests` (10, Mac).
- [x] `PencilScribbleErase` (GraphiteApple): the drawing without the stroke just drawn and the strokes it covers, or nil when the stroke is no scribble, is a highlighter stroke, or covers no stroke. Done 2026-12-19: `Sources/GraphiteApple/PencilScribbleErase.swift`; the stroke alone is looked at first, so an ordinary stroke costs about one read of the drawing's strokes. `PencilScribbleEraseTests` (7, Mac), with a page of 2,000 strokes: a scribble over a word erased it in 15 ms and an ordinary stroke was passed over in 0.24 ms, debug build on a loaded Mac.
- [x] `HistoryCanvasView.drawingAfterShapeRecognition` erases before looking for a shape, shows the drawing at once and plays a haptic on Apple Pencil Pro; the PDF pages and the drawing editor record it as one change. Done 2026-12-19: `HistoryCanvasView.drawingErasingScribble` in `Sources/GraphiteUI/HistoryCanvasScribbleErase.swift`, `HapticMoment.scribbleErased`. Hosted `HistoryCanvasScribbleEraseHostedTests` (2, passed on an iPad Pro 11-inch (M5) simulator, iOS 27.2). The haptic is not felt: no Apple Pencil Pro here.
- [x] Settings › Pencil Drawings › Erasing › Scribble to Erase, on by default, and a line in the Apple Pencil guide. Done 2026-12-19: `GraphitePreferences.erasesByScribbling` (`ScribbleErasePreference`, key `GraphiteErasesByScribbling`), the guide's Your Pencil Tools topic. `GraphitePreferencesPersistedKeysTests`, `GuideContentTests` (Mac); the toggle seen and turned off in the simulator.
- [x] Tests: recognizer (zigzags of several sizes and zooms, handwriting, lines, circles, spirals, a scribble over a word, a scribble beside one), the PencilKit step (strokes removed, order kept, highlighter left alone), the canvas's one recorded change and its undo. Done 2026-12-19: the classes named above. The preference turned off on the canvas is checked in the simulator, not by a test: the canvas reads the standard defaults, which tests may not touch (`user-defaults-standard-in-tests`).
- [x] Checked in an iPad simulator: a word scribbled out on a PDF page and in a drawing, Undo brings it back, a scribble on empty paper stays. Done 2026-12-19, iPad Pro 11-inch (M5), iOS 27.2, made-up vault, strokes drawn by finger (`touch_path`): on a PDF page "Wave" scribbled out went at the lift with the line under it kept, one Undo gave it back without the scribble, a zigzag on empty paper stayed, the erase was still there after closing and reopening the PDF; in a new drawing a circle scribbled out went with the line kept, and Undo gave it back; with the setting off, a scribble over the line stayed and the line with it. Not checked: a real Apple Pencil on a physical iPad.
