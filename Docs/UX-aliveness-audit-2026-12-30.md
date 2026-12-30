# Does Graphite feel alive? Motion and interaction audit

Date: 2026-12-30. Code audit of main at 89b2590e by six auditors (scrolling, morphing text and icons, controls, appearing and disappearing, gestures, shape and Mac). The strongest points were re-checked in the source. A filmed pass of the running app in iPhone and iPad simulators is the last part (IDs F1 to F6); the Mac was not filmed. The work it led to is tracked in `Docs/UX-aliveness-todo.md`.

Request: not pretty pixels but behaviour: bounce past the end, words that stretch when an abbreviation expands, toggles, springs instead of straight lines, curvature.

Findings overlap between areas (the same defect can carry two IDs, for example S1, G4 and C5).

---

# Controls answering the finger (prefix T)

Paths are relative to `Sources/GraphiteUI/` in the snapshot. All findings are from reading code; nothing was run or seen on screen.

## Findings, strongest first

### T1. Cards, rows and days in bases give no sign that you touched them
- Platforms: iPhone, iPad, Mac
- Today: they open with `onTapGesture`, so nothing changes under the finger until the note appears. Table row `BaseTableRow.swift:47`, board card `BaseKanbanView.swift:192`, gallery card and list row `BaseCardsAndListViews.swift:169` and `:260`, calendar day and entry `BaseCalendarGrids.swift:248`, `BaseCalendarView.swift:338`. Table rows light under a pointer only (`BaseTableRow.swift:159-165`).
- Should: darken (rows) or sink slightly (cards) at touch-down and ease back, as Notes' gallery and Files do.
- Fix: make each a `Button` with the existing `.pressedRowFeedback` / `.pressedFeedback` styles. Check that dragging cards, in-place cell editing and the context menu still work. M.
- Confidence: seen in code.

### T2. Ticking a checkbox in a table or a property is flat, while ticking a task in a note pops
- Platforms: iPhone, iPad, Mac
- Today: base cell swaps `square` for `checkmark.square.fill` with no transition and no haptic (`BaseValueViews.swift:96-105`); the property checkbox does the same (`PropertyRow.swift:488-499`). Note tasks grow, morph the symbol and tap the finger (`ReadingTaskCheckbox.swift:80-101`).
- Should: one tick behaviour everywhere, as Reminders.
- Fix: share the note task's `contentTransition(.symbolEffect(.replace))`, scale pulse and `HapticMoment.commit`. S.
- Confidence: seen in code.

### T3. Picking a pen, eraser, size or colour makes the highlight teleport
- Platforms: iPad, iPhone
- Today: the tool fill, size-dot fill and colour ring appear and vanish in one frame. `PencilToolButtons.swift` has no animation at all (fill `:219`, size `:92`, ring `:136-137`); shapes/ruler toggle likewise (`PencilToolbar.swift` `toggleButton`, about `:405-425`). The same in the lasso shape tiles (`LassoOptionsPanel.swift:52-70`) and canvas colour dots (`CanvasColorChooser.swift:97-110`). The buttons dim on press (plain style) but the selection itself does not move.
- Should: the chosen tool rises or its backing glides to it with a spring, as Apple's PencilKit tool picker and the note view control already in Graphite.
- Fix: one offset pill per group, as `NoteViewModeControl.swift:137-148` (it avoids matchedGeometryEffect, which crashed in a bar), or at least `.animation(GraphiteMotion.animation(for: .control), value: isInUse)` plus a small lift of the tool symbol. M.
- Confidence: seen in code.

### T4. Holding a paragraph to move it has no "picked up" moment
- Platforms: iPhone, iPad
- Today: the hold only un-hides a six-dot handle, instantly (`TouchBlockHandles.swift:114-129`, view `:357-385`). No haptic anywhere in the file, the paragraph does not lift or tint, and no tick as the drop line moves (`:146-155`). The line itself slides with a spring (good). Moving an embed already ticks (`TouchEmbedMoving.swift:248`).
- Should: a tap in the hand, the block lifts or is tinted, a tick at each new drop place, a settle on drop, as reordering in Notes and Reminders.
- Fix: `HapticPlayer` with `.snap` at lift and `.selection` per destination; spring scale/alpha on the handle and a tinted or snapshot view of the block. Haptic S, lifted block M.
- Confidence: seen in code (a system haptic from the text view's own cancelled press is unlikely but not ruled out).

### T5. Reordering favourite colours and table rows or columns is silent, and the colour jumps as it lifts
- Platforms: iPad, iPhone (table grips also Mac, no haptic expected there)
- Today: a held colour goes to 1.25x in one frame because the only animation is bound to `slide`, not `isDragged` (`PencilColorSwatchRow.swift:111-114`). No haptic at lift or when neighbours make room (none in that file or `PencilColorTouchRecognizers.swift`). Table grip drags have none either (`LivePreviewTableGrips.swift`).
- Should: spring up with a tap felt, a tick per place passed, as the Home Screen and Reminders.
- Fix: animate `value: isDragged`; `HapticPlayer` `.snap` at lift, `.selection` when the destination index changes. S.
- Confidence: seen in code.

### T6. The "+" that adds a table row or column does not react to a finger
- Platforms: iPad, iPhone
- Today: a clear tap area over the strip; the strip highlights only from `onHover` (`LivePreviewTableAddStrips.swift:142-157`), which a finger never triggers.
- Should: the strip fills at touch-down, then the row grows out, as Notes tables' handles.
- Fix: make the tap area a `Button` whose style drives `isHighlighted`. S.
- Confidence: seen in code.

### T7. The split divider's grabber does not respond when you take hold of it
- Platforms: iPad, iPhone
- Today: the capsule keeps one size and tone while dragged and under a pointer (`SplitDivider.swift:40-75`; `dragCursor` does nothing off the Mac, `DragCursor.swift:31-37`). No haptic when double-tap returns to half.
- Should: the grabber thickens or darkens while held and lights under the pointer, as iPadOS Split View's handle.
- Fix: `@GestureState` for held, spring the capsule's size; `.hoverEffect`. S.
- Confidence: seen in code.

### T8. Buttons that switch on and off swap their picture instantly
- Platforms: iPhone, iPad, Mac
- Today: the Write toggle in the tab bar (`DocumentModeToggle.swift:51-70`), shapes and ruler in the Pencil bar, and the Library house button (`LibraryHome.swift:22-33`) change fill, weight and symbol in one frame. Only Library tiles, task boxes and a few others use `contentTransition`.
- Should: symbols morph and the fill fades or grows in, as Safari's and Music's toggles.
- Fix: `.contentTransition(.symbolEffect(.replace))` plus `.animation(..., value: isOn)`; keep Mac command changes instant. S.
- Confidence: seen in code.

### T9. In the phone's Links sheet the blue capsule blinks from tab to tab instead of sliding
- Platforms: iPhone (and the iPad wherever this inspector header is used)
- Today: each tab draws its own background (`NoteLinksInspectorPhone.swift:157-167`); the `withAnimation` can only cross-fade. It has press feedback and a haptic already.
- Should: one capsule that glides and stretches to the chosen tab, as the note view control here and Music's segmented choices.
- Fix: a single capsule behind the row, positioned from the `tabFrames` the view already collects (report them in the non-scrolling row too). M.
- Confidence: seen in code.

### T10. A trackpad pointer passes over several custom controls as if they were pictures
- Platforms: iPad
- Today: no `hoverEffect` or Graphite hover helper in `BaseKanbanView.swift`, `BaseCardsAndListViews.swift`, `CanvasPane.swift` (zoom and add bars, `:337-350`), `LassoOptionsPanel.swift`, `CanvasColorChooser.swift`, `NoteLinksInspectorPhone.swift`, `SplitDivider.swift`.
- Should: the pointer takes the control's shape or the card lifts, as in Files and Freeform.
- Fix: the existing `pointerHoverHighlight(in:)`; `.hoverEffect(.lift)` on cards. S.
- Confidence: seen in code. `Docs/iPad-UX-todo.md:295` still lists "hover effects" as open and says there is no `.hoverEffect` in the app; that sentence is out of date (`PointerHoverHighlight.swift`).

## Open todo items that overlap (not re-reported)
- `Docs/iPad-UX-todo.md:297` Pencil Pro haptics on hardware; `:298` selection toolbar `withDuration` to springs.

## Already good (do not "fix")
- `PressedFeedbackButtonStyle.swift`: instant dim and 0.97 shrink, eased release, Reduce Motion aware; used by chips, days in the calendar panel, cards, media.
- `NoteViewModeControl.swift:112-200`: pill slides at touch-down, haptic only for a real choice.
- Note tasks: reading view pulse, symbol morph and haptic (`ReadingTaskCheckbox.swift`); Live Preview ring burst and haptic (`NativeMarkdownEditor.swift` `handleTap`, `TaskTickAnimation` in `PhoneTapTargets.swift`).
- `.buttonStyle(.plain)` and `.borderless` buttons get the system's press dimming: not missing a pressed state.
- System `Toggle`s and `.segmented` pickers animate themselves.
- Switcher, palette and completion rows (`SuggestionRowButtonStyle.swift`); tab press fill on iPad and press-down selection on Mac (`WorkspaceTabItem.swift:160-205`); bar icon buttons (`QuietIconButtonStyle`).
- Phone bottom bar uses interactive glass (`PhoneBottomBar.swift`); Library grid tiles press and shrink (`LibraryGridCell.swift:236-245`); tab overview cards sink.
- Colour reorder neighbours slide with a spring and settle on release (`PencilColorSwatchRow.swift:114,165-175`).
- Haptics exist for commits, warnings, snaps, alignment and shape recognition (call sites of `HapticMoment`).

---

# A: things coming, going and reordering

Audit of the HEAD snapshot, from code only (nothing was run or seen on screen). Paths are under Sources/GraphiteUI. "Seen in code" means the missing or present API was read; how it looks follows from that.

## Findings, strongest first

### A1. A drawing does not grow out of the note into the editor
- Platforms: iPad, iPhone
- Today: the editor is a plain `.fullScreenCover`, so it slides up from the bottom and slides down on close (GraphiteRootView.swift:300). The app has no `matchedTransitionSource` or `navigationTransition` anywhere. Drawing on a picture from the zoomed viewer closes the viewer and then slides the editor up (GraphiteRootView.swift:1266 onward).
- Should: the drawing lifts from its place, fills the screen, and shrinks back into that place (Notes, Freeform, Photos' Markup).
- Fix: iOS 18 zoom transition. The sources are drawings inside UIKit-hosted blocks, so a SwiftUI `Namespace` will not reach them: present with `UIViewController.preferredTransition = .zoom(sourceViewProvider:)`, finding the view the way the picture viewer does with `PictureAnchorView`. Fall back to today's slide when the source is off screen or the drawing is new. M/L.
- Confidence: seen in code.
- Note: iPad-UX-todo dropped changes to drawing in place; this changes only the way in and out.

### A2. The tab overview fades over the page; the page does not shrink into its card
- Platforms: iPad, iPhone
- Today: opening and closing is opacity plus `.scale(scale: 1.06)` of the whole overview (TabOverview.swift:312-318). Picking a card looks the same as dismissing: the chosen card does not grow into the page.
- Should: Safari. The page shrinks into its own card, and a tapped card expands into the page.
- Fix: thumbnails of the shown sides are already captured (TabOverviewModel.swift:55-61) with their area (`TabThumbnailArea`). Fly that image from the pane's frame to the card's frame and back with the surface spring (`matchedGeometryEffect`, or a UIKit overlay image). M.
- Confidence: seen in code.

### A3. New, deleted and renamed files at the top of the vault blink in and out
- Platforms: iPad, iPhone
- Today: rows inside a folder slide (FileTreeContents.swift:142-145), but any change of the root listing is published without animation: `publishRows(animated: !rootChanged)` (FileTreeContents.swift:187). The sidebar `List` has no `.animation` of its own, so a new note, a delete, an undo or a new sort order at the root snaps. Most small vaults keep many files at the root.
- Should: the row opens a gap or closes it, and on a sort change rows travel to their new places (Files, Notes, Mail).
- Fix: animate when the root had rows before and has rows now; keep the instant path only for first listing and vault switch (`rootEntries` empty before or after). S. Check the 24,000-file case, or animate only when few rows differ.
- Confidence: seen in code (the flag); effect inferred.

### A4. Library tiles jump when something is added, removed, sorted or filtered
- Platforms: iPad, iPhone, Mac
- Today: `dataSource.apply(..., animatingDifferences: false)` for every change after the first listing (LibraryGridController.swift:110-124). A deleted tile vanishes and the rest teleport.
- Should: tiles fade and shrink out and the others slide into place (Files, Photos).
- Fix: `animatingDifferences: !GraphiteMotion.isReduced` within one folder (folder changes already reset the list); on the Mac keep it off for commands if wanted. Check that `layout.measureAgain()` settles first. S.
- Confidence: seen in code.

### A5. Opening a folder or file from the library is a blink, with no sense of going in or coming back
- Platforms: iPad (also iPhone library screens), Mac
- Today: `library.show` empties the tiles and the new ones fade in (LibraryModel.swift:141-160; LibraryView.swift:58, 266). Opening a file calls `library.leaveHome()` and swaps the library for the document with no transition (WorkspacePanes.swift:239-244, 291-296).
- Should: a folder pushes or zooms from its tile and returns into it; a document grows from its thumbnail (Files, Notes, Freeform, Books).
- Fix: for files, zoom from the cell (snapshot the cell and expand it to the pane, or `preferredTransition = .zoom` if the document is presented through UIKit). For folders, a short directional slide or scale keyed to going in or out. M (folders), L (files).
- Confidence: seen in code.

### A6. Base rows, cards and board cards jump when sorted, filtered, edited or moved
- Platforms: iPad, iPhone
- Today: no `animation` or `withAnimation` in BaseTableView.swift, BaseCardsAndListViews.swift or BaseKanbanView.swift. Only the count rolls and another view fades (BaseDocumentView.swift:394, 840). "Move To" on a board card (BaseKanbanView.swift:199) makes it vanish from one column and appear in another.
- Should: the card travels to its new column; rows slide to their new order; filtered rows fade out (Reminders boards, Files sorting).
- Fix: `.animation(GraphiteMotion.animation(for: .control), value: rowIdentifiers)` on the lazy stacks, and `matchedGeometryEffect` by row path for board moves. Skip above a row count (about 200) to protect speed. M.
- Confidence: seen in code.

### A7. Folding a heading or list in the editing view snaps, though the reading view animates
- Platforms: iPad, iPhone
- Today: `toggleFold` changes the folded keys and restyles at once (NativeMarkdownEditor.swift:1935-1973); the chevron image is swapped, not turned (FoldButtonOverlay.swift, `setImage`). The reading view uses the control spring (MarkdownPreview.swift:2392). A callout folded in the editing view animates inside its block, but the text below likely moves in one step when the new height is reserved (LivePreviewRenderedBlocks.swift:365-379).
- Should: lines slide up under the heading and the chevron rotates (Apple Notes collapsible sections).
- Fix: rotate the chevron (`UIView.animate` on its transform, S). For the text, cover with a snapshot of what is below and slide it to its new place with the control spring, as `EmbedDropGap` already does with copies (M). Callouts: same cover when the reserved height changes by a fold (M).
- Confidence: heading fold seen in code; callout text jump inferred. iPhone-UX-todo's 2026-12-01 review listed "editor folds"; only the reading view was built.

### A8. Warning strips above a document appear out of nowhere and shove the page down
- Platforms: iPhone, iPad, Mac
- Today: "changed in another app", save errors, "digitally signed" and "other versions" strips are bare `if` blocks in a `VStack` with no transition or animation (MarkdownPane.swift:274-285, PDFPaneBanner.swift, CanvasPane.swift:184, ConflictVersionsSheet.swift:472-491).
- Should: the strip slides down from under the bar and the page moves with it (Safari and Mail banners). `NoticeBanner` already does this.
- Fix: one shared modifier: `.transition(GraphiteMotion.slide(from: .top).combined(with: .opacity))` plus `.animation(..., value:)` on the container. S. Keep the line being typed from jumping when the editor shrinks.
- Confidence: seen in code.

### A9. Writing tools on a PDF and a canvas pop in when Write is tapped
- Platforms: iPad, iPhone
- Today: the fixed Pencil bar (PDFPane.swift:215-250), the text box bar (PDFPane.swift:258-262) and the canvas's add bar and selection bar (CanvasPane.swift:98-112) are inserted by bare `if`s. `isWriting` is toggled without animation (DocumentModeToggle.swift:54). The drawing editor's and embedded PDF's bars do slide (DrawingEditor.swift:191-200).
- Should: the bar slides in from its edge and out again (Notes' markup tools).
- Fix: `.transition(GraphiteMotion.slide(from: ...))` and `.animation(GraphiteMotion.commandAnimation(for: .control), value: session.isWriting)`. S. Make sure the PDF page does not re-zoom at each frame.
- Confidence: seen in code.

### A10. "Select" swaps the whole file list for another one
- Platforms: iPad, iPhone (the library's choosing header too)
- Today: two different `List` views in an `if/else` (VaultSidebar.swift:638-656). Rows cannot slide aside for the check circles, the bottom bar appears at once, and the new list probably starts at the top. The library swaps its header for the selection header with no transition (LibraryView.swift:101-110).
- Should: Files and Mail. The same list stays put, circles slide in from the left, the bar rises.
- Fix: one `List` whose `editMode` and selection binding change inside `withAnimation`; `.transition` on the header and bar. M.
- Confidence: swap seen in code; scroll jump inferred.

### A11. Import and transcript progress cards, and the video recording preview, appear and vanish instantly
- Platforms: iPhone, iPad, Mac
- Today: `WindowActivityCards` stacks the cards with no transition (WindowActivity.swift:30-38; NotebookImportProgressCard.swift and the transcript card have none). `RecordingPreviewOverlay` inserts its panel bare (RecordingControls.swift:247-262).
- Should: cards drop in from the top and leave the same way; the camera preview scales up from the record control (FaceTime picture in picture).
- Fix: `.transition` plus `.animation(value: isShown)`. S.
- Confidence: seen in code.

### A12. "Open in PDF View" on a PDF inside a note cuts to the full PDF
- Platforms: iPad, iPhone, Mac
- Today: the button calls `openFullPane()`, which saves and opens the pane with no transition (EmbeddedPDFViewer.swift:270, 498 onward). The phone's push may cover it there (inferred).
- Should: the embedded page grows into the full view, at the same page (Files and Mail attachments).
- Fix: same snapshot or zoom helper as A1 and A5. M once that helper exists.
- Confidence: seen in code.

## Already good (do not redo)
- Tree folders unfold with a spring and the chevron rotates (FileTreeContents.swift:197, VaultSidebar.swift:1104-1110).
- Reading view heading and callout folds, heading jumps (MarkdownPreview.swift:1825-1832, 2392, 3688).
- Undo bar, notice banner and plugin notices slide with transitions (FileUndoBar.swift:53-60, MessageAlert.swift:129-158, CommunityPluginPresentation.swift:220-226).
- Completion popup grows from the cursor line (CompletionPopup.swift:40-58); phone palette rises with the keyboard (QuickPalette.swift:471).
- Tabs slide on open, close and move; overview cards close with the others sliding in (WorkspacePanes.swift:517, TabOverview.swift:129-141).
- Pictures zoom from the note and back on iPhone and iPad (ImageZoomOverlay transition is identity on purpose).
- PDF page strip slides (PDFPane.swift:173); iOS find uses the system's find navigator in notes and PDFs.
- Phone bottom bar, properties rows, calendar month, base view change and count, fading picture arrival, delayed spinners.
- No Timer-driven or linear UI motion found that matters: the timers are key repeat and a Mac drag watchdog; the easeIn curves are laser and presentation ink fading.

---

# Direct manipulation audit (prefix G)

Read in the HEAD snapshot (`scratchpad/tree`). Paths are relative to `Sources/GraphiteUI/` unless a module is named. Nothing was run.

## Findings, strongest first

### G1. Swiping back out of Bookmarks, Tags and other lists does not move anything until you let go
- Platforms: iPhone
- Today: the edge swipe is read only when the finger lifts (`FileListPageBackSwipe.swift:100-109`, `guard pan.state == .ended`). Then `leavePhonePage()` changes the panel with no animation (`VaultSidebar.swift:343-353`, `WorkspaceFolderReveal.swift:118-129`). The screen sits still under the finger and then swaps. A note's back swipe, one screen away, follows the finger.
- Should: the list slides off under the finger with the files behind it, can be pulled back, and finishes at the finger's speed (Settings, Files, Mail). Choosing a list from the menu should push in the same way.
- Fix: make these pages real `navigationDestination` pushes (the system gives all of it), or reuse `PhoneBackSlide` as the note does. M (L if the search states resist a push).
- Confidence: seen in code.

### G2. Dragging a table row or column moves nothing but a thin line
- Platforms: iPhone, iPad, Mac
- Today: the grip turns accent-coloured and a 4 pt line marks the target (`LivePreviewTableGrips.swift:104-150`). The row or column itself stays put, and on release the Markdown is rewritten and it appears in the new place (`LivePreviewTableSelection.swift:291-304`). No lift, no gap, no landing, and no haptic while the target changes.
- Should: the row lifts and follows the finger 1:1, neighbours slide apart, it springs into the gap, with a selection tick per slot (Notes and Numbers tables).
- Fix: draw a snapshot of the row or column at the drag offset over the table, offset the others with `MotionRole.control`, `HapticMoment.selection` on target change, spring the snapshot home before committing. M, L if neighbours must move inside the TextKit block.
- Confidence: seen in code.

### G3. The floating camera preview stops dead wherever it is let go
- Platforms: iPhone, iPad, Mac
- Today: the drag sets the position 1:1, hard-clamped at the edges (`RecordingControls.swift:255-260`, `:374`); `onEnded` only forgets the start. No momentum, no corners, no rubber band. The resize corner is clamped too (`:352`).
- Should: a flick sends it to the corner it was heading for, with a small bounce and a snap tick; past an edge it resists and springs back (Picture in Picture, FaceTime).
- Fix: iPhone and iPad: `GestureMotion.projectedPoint` to pick a corner, `GraphiteMotion.thrown(relativeVelocity:)`, `rubberBanded` at the edges, `HapticMoment.snap`. The helpers and the "panel in a corner" haptic case already exist and have no panel using them. S.
- Confidence: seen in code.

### G4. Pinching the graph or a canvas hits a wall at the zoom limits
- Platforms: iPhone, iPad (Mac trackpad too)
- Today: the scale is clamped hard during the pinch (`GraphiteCore/CanvasGeometry.swift:66-68`, `GraphiteCore/GraphViewport.swift:89`; used by `CanvasBoardHost.swift:216`, `GraphCanvas.swift` `magnifyGesture`). The picture just stops while the fingers go on. Panning on the same boards rubber-bands and coasts, and the picture viewer (a UIScrollView) bounces on zoom.
- Should: it gives a little past the limit and springs back on release (Photos, Maps, Freeform).
- Fix: let the live scale run past the limit through `GestureMotion.rubberBand` on the log of the scale, and spring back to the clamped value on `.ended` around the same point. M.
- Confidence: seen in code.

### G5. Swiping the command palette down throws your speed away
- Platforms: iPhone
- Today: the panel follows the finger, but on a closing release `close()` is called where it is (`QuickPalettePhoneChrome.swift:73-79`) and it fades and shrinks on the spot (`QuickPalette.swift:144`, `:471`). A flick does not carry it down. A release that does not close springs back from rest.
- Should: it leaves downward at the finger's speed, or returns with it (any iOS sheet).
- Fix: in `onEnded`, pass `value.velocity` to `GraphiteMotion.thrown` for both outcomes: animate `offset` off the bottom and close in the completion, as `TabOverviewCard.swipeEnded` already does. S.
- Confidence: seen in code.

### G6. Banners and the Undo bar cannot be flicked away
- Platforms: iPhone, iPad (Mac keeps the button)
- Today: the notice has an X button and a timer (`MessageAlert.swift:98-160`); the Undo bar leaves by timer or list scroll (`FileUndoBar.swift:17-70`). Neither has any drag, though both slide in from an edge.
- Should: push the banner up, or the bar down, and it goes back the way it came (notifications, Mail's undo pill).
- Fix: one small `swipeToDismiss(edge:)` modifier: follow 1:1 toward the edge, rubber-band away from it, decide with `projectedDistance`, settle with `thrown`. S.
- Confidence: seen in code.

### G7. A card dropped on a board column or calendar day jumps there
- Platforms: iPhone, iPad, Mac
- Today: the lift is the system's, but the drop calls `moves.move` with no animation (`BaseKanbanView.swift:121`, `:234-243`; `BaseCalendarView.swift:406`). Neither file has a single `withAnimation` or `.animation`, so the card vanishes from one column and appears in the other after the save, and neighbours do not slide.
- Should: the card settles into the column and the others make room (Reminders, Freeform).
- Fix: animate the result change keyed on the row paths per group (`.animation(GraphiteMotion.animation(for: .control), value:)`), with `matchedGeometryEffect` by path across columns, or move it optimistically before the save. M.
- Confidence: seen in code; the visible jump is inferred.

### G8. Library tiles teleport after a move, delete or sort
- Platforms: iPhone, iPad
- Today: every change after the first listing is applied with `animatingDifferences: false` (`LibraryGridController.swift:123`). A file dropped into a folder disappears and the rest jump into new places.
- Should: the dropped tile shrinks into the folder and the others slide up (Files, Photos).
- Fix: `animatingDifferences: true` for moves, deletes and sorts in the same folder (false under Reduce Motion and on folder change), checking the `layout.measureAgain()` interaction. S to M.
- Confidence: seen in code.

### G9. The graph's "fit" and "centre on note" probably jump instead of gliding
- Platforms: iPhone, iPad, Mac
- Today: `GraphCanvas.swift:358-360` wraps `viewport = newViewport` in `withAnimation`, but the viewport is plain state read by a `Canvas`, and nothing in the graph is `Animatable`, so there is nothing to interpolate. The canvas board has its own frame-by-frame animation (`CanvasSession.swift:615-640`); the graph has none.
- Should: the camera flies there, and a finger can catch it (Maps).
- Fix: move the camera in the existing `TimelineView` with a spring (as `PanGlide` does), or make the drawing view `Animatable` over offset and scale. S to M.
- Confidence: inferred from code; check on screen first.

### G10. Turning between notes on a map card shows one page at a time and ignores speed
- Platforms: iPhone, iPad
- Today: a custom `DragGesture` offsets only the current page, a third of the way at the ends; the neighbour is not beside it, it arrives by a transition after release, and the finger's speed is not handed on (`MapPlaceCards.swift:70-85`).
- Should: the next card is attached to the current one and can be caught mid-turn (Maps, Weather).
- Fix: horizontal `ScrollView` with `.scrollTargetBehavior(.paging)` and `.scrollPosition(id:)`; all of this comes free. S.
- Confidence: seen in code.

### G11. The audio bar in a note gives no sign that you are holding it
- Platforms: iPhone, iPad
- Today: a 4 pt bar with no knob; `DragGesture(minimumDistance: 0)` seeks to the touched point at once (`EmbeddedAudioPlayer.swift:106-130`). It does not grow or react. Being in a note, a scroll that starts on it can seek or be swallowed.
- Should: the bar thickens under the finger, scrubs relative to where you took it, ticks at the ends; a vertical swipe scrolls the note (Music, Podcasts).
- Fix: a horizontal-only UIKit pan (as `SidewaysPanGesture` in `TabOverviewCard.swift`) plus a tap, and animate the height while held. Or a system `Slider`. S.
- Confidence: seen in code; the scroll conflict is inferred.

### G12. Bookmark rows do not swipe, the file rows next to them do
- Platforms: iPhone, iPad
- Today: `FileRowSwipeActions` is applied only to the file tree's rows (`VaultSidebar.swift:972`). Bookmark rows, in the Bookmarks list and above the phone's files, offer Remove only by long press (`VaultSidebarPanels.swift:393-394`).
- Should: swipe left to remove, with the Undo bar (Safari and Books bookmarks).
- Fix: `.swipeActions` on `BookmarkRow` calling the same remove as the menu. S.
- Confidence: seen in code.

### G13. Resizing and repositioning stop like a wall
- Platforms: iPhone, iPad
- Today: hard `min`/`max` while dragging for picture width (`EmbeddedImageResizeHandle.swift`, `width(from:horizontalTranslation:columnWidth:)`), cover position (`CoverRepositionKeys.swift:25-27`) and base column width (`BaseTableView.swift:449-452`). No give, and no tick at the limit. The split divider on the same screen already rubber-bands.
- Should: a little give past the limit, then spring back (Photos crop, iPad split view).
- Fix: `GestureMotion.rubberBanded` for the live value, commit the clamped one with `thrown`. Mac stays clamped. S each.
- Confidence: seen in code.

## Already good (do not "fix")
- Note back swipe on the phone: 1:1, projected end, velocity handed to the spring, catchable while settling, rubber-free by design like the system's (`PhoneBackSwipe.swift`, `PhoneBackSlide.swift`).
- Picture viewer on phone and iPad: pull down follows, shrinks, rubber-bands up, decides from projection, snap haptic, zooms back into the note, pages catchable (`PictureDismissDrag.swift`, `PictureGalleryView.swift`); zoom is UIScrollView's.
- Split divider on iPad and phone: rubber band, projected snap to third/half/two thirds, thrown spring, flick to close a side (`SplitDividerDrag.swift`, `SplitDividerRelease.swift`, `WorkspacePanes.swift`).
- Graph and canvas panning on iPhone and iPad: rubber band, coast, spring back, catchable (`PanGlide.swift`). The "Later: graph and canvas momentum on iPad" line in `Docs/iPad-UX-todo.md` looks already built.
- Tab overview cards: horizontal swipe to close with velocity, neighbours slide, drag to reorder, press scale (`TabOverviewCard.swift`, `TabOverview.swift`).
- File rows: system swipe actions with full swipe; pull down to search or new note with stages and haptic (`FileListPhone.swift`, `FileListPullDown.swift`).
- Canvas card drags: 1:1 with snap guides and alignment haptic; rotation snap the same (`CanvasBoardHost.swift`, `SelectionFrameView.swift`).
- Tabs, sidebar files, PDF pages, property rows: system drag lifts, insertion marks and spring-loaded folders. Sidebar and inspector are the system's split view.

---

# Scrolling physics and limits (prefix S)

Code audit of the HEAD snapshot. Nothing was run or seen on screen. Paths are under `Sources/`.

## Findings, strongest first

### S1. Pinching a canvas or the graph to its zoom limit hits a wall
- Platforms: iPhone, iPad
- Today: every pinch step is clamped. `GraphiteCore/CanvasGeometry.swift:33-35,66-70` (`clampedScale`, 0.01 to 4) is called from `GraphiteUI/CanvasBoardHost.swift:216-226`; the graph does the same in `GraphiteCore/GraphViewport.swift:87-89` from `GraphiteUI/GraphCanvas.swift` (`magnifyGesture`). Nothing gives past the limit and nothing springs back, although panning the same two boards does rubber-band (`PanGlide.swift`).
- Should: stretch a little past the limit, resisting more the further you pinch, then spring back. Photos, Maps, Freeform. Graphite's own picture viewer already gets this from `UIScrollView`.
- Fix: keep an unclamped pinch scale during the gesture, draw it through `GestureMotion.rubberBanded` (in log scale), and on release spring to the clamped value around the pinch point with `GraphiteMotion.thrown`. M
- Confidence: seen in code

### S2. Tapping a heading in the Outline glides in Reading view but teleports while editing
- Platforms: iPhone, iPad
- Today: Live Preview and Source set the offset with no animation (`GraphiteUI/NativeMarkdownEditor.swift:2298-2302` into `scroll(to:)` and `scrollToTop`, `setContentOffset(..., animated: false)` near line 2438). Reading view scrolls the same jump with the surface spring (`MarkdownPreview.swift:1821-1836`; `Docs/iPhone-UX-todo.md:344-345`, which covered the reading view only). The default editing view is the one that cuts.
- Should: the same glide in both views, so you see which way you went. Notes and Books do this for in-document jumps.
- Fix: for a user-asked jump in a note already on screen, start about one screen before the target (as Reading's `approach` does) and animate the last stretch with `UIView.animate(springDuration:bounce: 0, options: .allowUserInteraction)`, as `moveSelection` already does at line 1273. Keep opening, restoring and width changes instant. M (TextKit 2 estimated heights must settle first)
- Confidence: seen in code

### S3. Canvas Zoom In, Zoom Out, Zoom to Fit use a hand-made timed animation
- Platforms: iPhone, iPad, Mac
- Today: `GraphiteUI/CanvasSession.swift:610-642` is a 260 ms cubic ease-out stepped by `Task.sleep(8 ms)`. It is not a spring, not tied to the display's frames, and a second press restarts from standstill. It never checks Reduce Motion, and `zoom(by:)`, `zoomToFit()`, `resetZoom()` default to animated (`CanvasPane.swift:241-242,314-322`, `CanvasBoardMenu.swift:43-44`), so it also animates on the Mac, against the rule in `GraphiteMotion.commandAnimation`.
- Should: a spring that keeps its speed when retargeted (tap + three times quickly and it flows), still under Reduce Motion, instant on the Mac. Freeform, Maps.
- Fix: run the viewport through a critically damped spring on the existing `CADisplayLink` (the same pattern as `PanGlide`), or make the viewport `Animatable` with `GraphiteMotion.commandAnimation(for: .surface)`. M
- Confidence: seen in code

### S4. The graph's "Show All" and "center on this note" most likely just jump
- Platforms: iPhone, iPad
- Today: `GraphiteUI/GraphCanvas.swift` `show(_:animated:)` wraps a `@State viewport` change in `withAnimation`, but the graph is drawn inside a `Canvas`, and `GraphViewport` is not `Animatable` (the only `animatableData` in the sources is `SplitSidesLayout.swift:25`). SwiftUI cannot interpolate that, so the drawing should cut to the new zoom.
- Should: the graph flies to the fitted view so you keep your bearings, as Maps does when it recenters.
- Fix: make a wrapper view around the `Canvas` `Animatable` over scale and offset, or drive the move from the `TimelineView` that already runs the glide. S/M
- Confidence: inferred from code (check on screen)

### S5. Calendar months cannot be swiped, and they swap in place
- Platforms: iPhone, iPad (both the Calendar panel and a base's calendar view)
- Today: only the chevrons and Today change month (`GraphiteUI/CalendarPanelView.swift:120-126`, `CalendarPanelModel.swift:107-108` assigns the month with no animation). Neither the panel nor `BaseCalendarView.swift` has a drag gesture or a transition.
- Should: drag the grid, the next month follows the finger and snaps; a chevron slides the same way. Apple Calendar.
- Fix: a horizontal `ScrollView` with `.scrollTargetBehavior(.paging)` and `scrollPosition(id:)` over previous, shown and next month, or the drag-plus-`move` transition `MapPlaceCards` already uses. Watch the clash with drag-to-move entries and side-panel gestures. M
- Confidence: seen in code

### S6. Empty screens are rigid: nothing moves when you pull them
- Platforms: iPhone, iPad
- Today: an empty library folder shows a bare `ContentUnavailableView` instead of the grid (`GraphiteUI/LibraryView.swift:252-262`), while the grid always bounces (`LibraryGridController.swift:50`). Same pattern: board without columns (`BaseKanbanView.swift:79-85`), no PDF highlights (`PDFTextMarksPanel.swift:90-92`).
- Should: the empty state still rubber-bands, so the app feels awake. Contacts and Files do.
- Fix: put each in a `ScrollView` with `.containerRelativeFrame` to keep it centered and `.scrollBounceBehavior(.always)`; one shared modifier. Keep the drop target and context menu. S
- Confidence: seen in code

### S7. The floating camera preview stops dead at the edges and cannot be flicked
- Platforms: iPhone, iPad (rubber band and throw); Mac keeps a hard stop
- Today: the drag writes a position clamped to 0...1 (`GraphiteUI/RecordingControls.swift`, `RecordingPreviewLayout.position(_:movedBy:)`, about line 388); the gesture's `onEnded` only forgets the start (lines 255-260). Resizing is clamped the same way (`clampedWidth`).
- Should: give past the edge, keep the throw on release and settle in the nearest corner. FaceTime and Picture in Picture.
- Fix: `GestureMotion.rubberBanded` while dragging, `projectedPoint` to choose the corner, `GraphiteMotion.thrown(relativeVelocity:)` to land. All three helpers exist. S
- Confidence: seen in code

### S8. Swiping notes on a map card: the next note is not under your finger
- Platforms: iPhone, iPad
- Today: only the current page follows the drag; the next one appears after release (`GraphiteUI/MapPlaceCards.swift:40-48`). The end resistance is a straight divide by 3, not the rubber-band curve, and the release uses the control spring, dropping the flick's speed (lines 70-86).
- Should: pages side by side, like the place cards in Apple Maps or Photos.
- Fix: keep neighbors in the `ZStack` offset by one width, `GestureMotion.rubberBanded` at the ends, `GraphiteMotion.thrown` with the drag velocity. The file's comment explains why a paging `ScrollView` was rejected. S/M
- Confidence: seen in code

### S9. Repositioning a cover picture hits a hard stop at top and bottom
- Platforms: iPhone, iPad
- Today: `GraphiteUI/CoverRepositionKeys.swift:25-28` clamps to 0...1; the drag is `NotePageHeader.swift:218-227`.
- Should: pull a little past and spring back on release, as when cropping in Photos.
- Fix: show the finger's position through `GestureMotion.rubberBanded` during the drag, spring to the clamped value in `onEnded`. S
- Confidence: seen in code

## Already good (do not "fix")
- Graph and canvas panning: rubber band, momentum, spring back, catch mid-glide, Reduce Motion (`PanGlide.swift`, `CanvasSessionPanGlide.swift`, `GraphCanvas.swift` "Gliding pans"). Built per `Docs/Premium-feel-todo.md:69`; the open line `Docs/iPad-UX-todo.md:299` in the Desktop checkout is stale.
- Short notes bounce: editor `alwaysBounceVertical` (`NativeMarkdownEditor.swift:88`); Reading is a SwiftUI `ScrollView` with default bounce (`MarkdownPreview.swift:1596`). Drawing editor too (`DrawingEditor.swift:1337`).
- Library grid bounces with few items (`LibraryGridController.swift:50`).
- PDF pages: rubber band with pull past the end to add a page (`PDFPullToAddPageController.swift:83`).
- Kanban columns snap (`BaseKanbanView.swift:91-95`); picture gallery pages natively (`PictureGalleryView.swift:70`).
- Phone list pull down for Search or New Note, with hysteresis and haptic (`FileListPullDown.swift`).
- Picture dismiss, tab card swipe, quick palette swipe and split divider use projection, rubber band or velocity handoff.
- `.scrollBounceBehavior(.basedOnSize)` on small popups and cards (`LinkPreviewCard.swift:64`, `PlaceSearchField.swift:136`) is what system menus do.
- Excalidraw/plugin web view with `bounces = false` is deliberate, so the page never moves under a stroke (`CommunityPluginHost.swift:624-626`).
- Scroll edge effects under the phone's bars (`GraphiteTheme.swift:279`, `NativeMarkdownEditor.swift:89`).
- Inline (not large) title on the phone's file list is a stated decision to save a row (`VaultSidebar.swift:188-193`).

---

# Area M: content that changes in place

Paths are under `Sources/GraphiteUI/`. Every finding is from reading code; nothing was run or seen on screen.

## What actually morphs (SwiftUI)
- `.contentTransition(.interpolate)`: for Text, Apple says it interpolates when the strings are identical (size, colour, position, weight). Anything it cannot interpolate fades. So it does **not** stretch "3" into "3 notes" or one word into another. https://developer.apple.com/documentation/swiftui/contenttransition/interpolate
- `.contentTransition(.numericText(value:))`: rolls the characters that change. Right for counts and timers, wrong for words.
- `.contentTransition(.symbolEffect(.replace))`: SF Symbol swap with scale. It prefers Magic Replace (shared parts stay) where the pair of symbols allows, otherwise replaces the whole symbol. Needs an animated change.
- `matchedGeometryEffect`: moves and resizes one view to another. It morphs shared letters only if you split the string yourself into shared and new runs.
- `TextRenderer`: draws the glyphs of one Text layout (can reveal new glyphs one by one). It does not match letters between two strings.

**Recipe for the "stretch the word" effect:** `HStack(spacing: 0) { Text(shared); Text(rest) }`, with `rest` kept in the tree and animated from width 0 (`.frame(width: isLong ? nil : 0, alignment: .leading).clipped().opacity(...)`, `.fixedSize()`, control spring). The shared letters are the same view, so they stay and slide; the new ones are uncovered. Letters missing from the middle of an abbreviation need one Text per run.

**Two limits already found in this repo:** `matchedGeometryEffect` in a bar `ToolbarItem` aborted the iPad app (comment at `NoteViewModeControl.swift`, "One pill behind the three"), and the system's own toolbar buttons show no symbol effect (`Docs/Premium-feel-todo.md` IOS-12).

## Findings, strongest first

### M1. Long wording and short wording snap into each other
- Platforms: iPhone, iPad, Mac
- Today: a base's count picks "3 results" / "3", or "3 notes" / "3" / nothing, with `ViewThatFits` (`BaseDocumentView.swift` countLabel, about l. 835; `BasePhoneToolbar.swift:98-110`). The "New" button does the same between "+ New" and "+" (`BasePhoneToolbar`, `ViewThatFits`). The digits roll, but the noun vanishes or appears in one frame when the width changes (sidebar, rotation, split).
- Should: the number stays put and the word grows out of it or folds back, like Dynamic Island content.
- Fix: the stretch recipe above, choosing `isLong` from the measured width (`onGeometryChange`) in place of `ViewThatFits`. S/M.
- Confidence: seen in code.

### M2. "Pull to Add a Page" is erased and rewritten as "Release to Add a Page"
- Platforms: iPhone, iPad
- Today: `label.text = ...` and a symbol image assigned directly (`PDFPullToAddPageController.swift`, `PDFPullToAddPageHint.show`, about l. 190-196). Only the first word differs; the capsule changes width in a jump.
- Should: "to Add a Page" stays and slides, only the first word changes, the plus fills in. This is the clearest place for the user's example.
- Fix: two labels in the capsule's stack (verb + fixed rest), cross-dissolve the verb with `UIView.transition`, animate the capsule's width on the surface spring (only when `addsPage` flips, not on every scroll frame), and `symbolView.setSymbolImage(_, contentTransition: .replace)`. S.
- Confidence: seen in code.

### M3. Choosing items: the top bar blinks and the count jumps
- Platforms: iPhone, iPad, Mac (bar swap); PDF page list too
- Today: Library swaps the folder row for the selection row with a plain `if` and `selection.begin()` / `end()` are not animated (`LibraryView.swift:102-110, 216`, `LibraryViewSelection.swift:31,79`). "Select Items" becomes "1 Selected", "2 Selected" as a plain `Text` (`LibrarySelectionHeader.swift:38-45, 71`). The PDF page list swaps "Select" for "Done" and "3 Selected" the same way (`PDFPagesSidebar.swift:209-233`). The tiles' checkmarks already animate, so the bar lags behind them in quality.
- Should: as Files and Photos: the bar cross-fades/slides into selection mode, Done grows in, the number rolls.
- Fix: animate on `value: selection.isSelecting` with `.transition(.opacity)` (or blur-replace) on both rows; `.contentTransition(.numericText(value: Double(chosenCount)))` on the title. S.
- Confidence: seen in code.

### M4. Play and Pause swap in one frame
- Platforms: iPhone, iPad, Mac
- Today: the embedded audio button (`EmbeddedAudioPlayer.swift`, `buttonSymbol`/`playButton`, about l. 74-95) and the recording replay bar (`InkReplayPlayerBar.swift:80` and `barButton`) change the SF Symbol with no content transition. So do download → play.
- Should: the triangle turns into the two bars, as in Music and Podcasts.
- Fix: `.contentTransition(.symbolEffect(.replace))` plus `.animation(GraphiteMotion.animation(for: .control), value: buttonSymbol)`. S.
- Confidence: seen in code.

### M5. The fold arrow turns in reading view but jumps in the editor
- Platforms: iPhone, iPad
- Today: reading view, sidebar and callouts rotate one chevron (`FirstLetterSide.swift:114-119`). Live Preview calls `setImage` with a different symbol (`FoldButtonOverlay.swift:52-53, 133`). Same control, two behaviours.
- Should: the arrow turns, as the disclosure arrows in Notes and Files do.
- Fix: keep `chevron.right` and animate `buttons.chevron.imageView.transform` to 90° when `isFolded` changes (not on first layout or button reuse), or `setSymbolImage(_, contentTransition: .replace)`. Not under Reduce Motion. S.
- Confidence: seen in code.

### M6. The note's name does not travel to the bar when you scroll past it
- Platforms: iPhone
- Today: with the inline title on, the bar's title is always empty (`DocumentTitle.swift:55-62`, `compactTitle`), so halfway down a note nothing names it. "Name shows once" was decided (`Docs/iPhone-UX-todo.md:339`); this keeps that rule.
- Should: as a large title in Contacts or Settings: when the title leaves the screen, the name fades up into the bar; scrolling back, it returns.
- Fix: one Bool from the editor's and reading view's scroll offset (changes only at the threshold), driving the principal title's opacity/offset on the control spring. M.
- Confidence: seen in code.

### M7. Checkboxes in properties and bases snap; checkboxes in notes animate
- Platforms: iPhone, iPad, Mac
- Today: `PropertyRow.swift:488-497` and `BaseValueViews.swift:96-105` swap `square` / `checkmark.square.fill` with no transition. The reading-view task box uses symbol replace and a small grow (`ReadingTaskCheckbox.swift:83,140`).
- Should: the same tick everywhere (Reminders).
- Fix: `.contentTransition(.symbolEffect(.replace))` and `.animation(..., value: isChecked)`. S.
- Confidence: seen in code.

### M8. Starting a recording cuts the mic button to a dot and a timer, and the digits jump
- Platforms: iPhone, iPad, Mac
- Today: two different `Menu`s in an `if/else` (`RecordingControls.swift`, `control`, about l. 100-150); "Starting…", the time and "Saving…" replace each other; the time is a plain `Text` in a `TimelineView` (about l. 137).
- Should: as Voice Memos and the Dynamic Island: the mic becomes the red dot, the capsule widens to make room for the time, digits roll.
- Fix: first, the S part: `.contentTransition(.numericText(countsDown: false))` with `.animation(value: elapsedSeconds)` on the time. Then one persistent Menu whose label morphs (M). The bar may not animate a custom label, so check it in a simulator; do not use `matchedGeometryEffect` there.
- Confidence: seen in code (that a toolbar will animate it: inferred).

### M9. Copy Code's tick replaces the copy symbol in one frame
- Platforms: iPhone, iPad, Mac
- Today: `ReadingCodeCopyButton.swift:124` swaps `doc.on.doc` / `checkmark`, both ways, with no transition.
- Should: the symbol morphs into the tick and back.
- Fix: `.contentTransition(.symbolEffect(.replace))` with `.animation(value: didCopy)`. S.
- Confidence: seen in code.

### M10. Page numbers, filter chips and save status change like a slideshow
- Platforms: iPhone, iPad (page button, status); base chips iPhone and narrow layouts, plus wherever `BaseControlRow` shows
- Today: the PDF page button "3/12" is plain text (`PDFPagesListButton.swift:43`); "Sort" becomes "Sort 2" and the capsule jumps wider (`BaseControlRow.swift:55-67`); "Edited" / "Saving…" appear, swap and vanish in an embedded PDF's bar (`EmbeddedPDFViewer.swift:246-248`).
- Should: digits roll, the chip stretches to take the number, the status fades.
- Fix: `.numericText(value:)` on the page number; in the chip, `Text(title)` + a count Text that grows from zero width; `.transition(.opacity)` and an animation on the status. S.
- Confidence: seen in code.

## Already good (do not redo)
- Base result counts roll (`BaseDocumentView.swift` countLabel, `BasePhoneToolbar.swift:107`); calendar capture line too (`CalendarPanelView.swift:149`).
- The note view-mode control's pill slides and answers at touch-down (`NoteViewModeControl.swift`).
- Reading-view task boxes replace and grow (`ReadingTaskCheckbox.swift:83,140`); Live Preview adds a ring on tick (`PhoneTapTargets.swift:102-121`).
- Chevrons rotate in reading view, callouts, outline, file tree, tags, Move sheet (`FirstLetterSide.swift:117`, `NoteOutlineSection.swift:112`, `VaultSidebar.swift:1110`, `VaultTagsList.swift:88`, `MoveSheet.swift:255`).
- Library selection marks use symbol replace (`LibraryTile.swift:156`, `LibraryGridCell.swift:323`).
- Month and base-view changes fade rather than cut (`FadeInOnChange.swift`); the note cover folds with a spring (`ReadingCover.swift:190`).
- Word count and "Page N of M" subtitles are drawn by the system (`navigationSubtitle`); replacing them to animate is not worth the toolbar rebuild cost documented in `NoteWordCountDisplay.swift:44-49`.

---

# Shape and the Mac (prefix C)

Paths are under `Sources/GraphiteUI/` unless stated. Everything comes from reading HEAD. Nothing was run or seen on screen. Open items in Docs/Premium-feel-todo.md, Mac-UX-todo.md and iPad-interaction-todo.md were searched: none covers these.

## Findings, strongest first

### C1. On the Mac the pointer stays a plain arrow over the board's and the graph's handles
- Platforms: Mac
- Today: In Write, a canvas card has resize handles and connection dots (CanvasBoardView.swift:420-421) that the mouse drags (CanvasBoardMacInput.swift:63, CanvasInteraction.swift:94-111). No Canvas*.swift or Graph*.swift file sets a cursor (no NSCursor, pointerStyle or dragCursor). Graph nodes can be clicked and dragged and light up on hover, but the pointer does not change. Mac-UX-todo section 3 says the canvas "has no resize handles on the Mac"; section 12, built the next day, added them.
- Should: Resize arrows over a handle, open hand over a movable card and empty board, closed hand while dragging, crosshair or link pointer on a connection dot, pointing hand on a graph node. Freeform and Keynote do this.
- Fix: `.onContinuousHover` with the session's existing hit test, then `.pointerStyle(...)` through `DragCursor` (add `.link`). S/M
- Confidence: seen in code

### C2. The board's zoom moves on a fixed curve, not a spring, and ignores Reduce Motion
- Platforms: iPhone, iPad, Mac
- Today: `CanvasSession.setViewport` runs its own 260 ms cubic ease-out in a `Task` that sleeps 8 ms a step (CanvasSession.swift:614-642), not tied to the display. A second press restarts from zero speed. Zoom In, Out, to Fit, to Selection and Actual Size call it with `animated: true` by default and no Reduce Motion check (CanvasPane.swift:241-242, 314-322; CanvasBoardMenu.swift:43-56). Only two other callers check it (lines 362, 691). On the Mac these are commands, which GraphiteMotion says should not move, or at least be short and bounce-free.
- Should: A spring that keeps its speed when retargeted; instant under Reduce Motion.
- Fix: Drive it with SwiftUI `Spring` values stepped from the `TimelineView` that already runs the pan glide; take timing from `GraphiteMotion`; check `isReduced` inside `setViewport`. M
- Confidence: seen in code

### C3. Dragging a block on the Mac lifts nothing: only a blue line jumps
- Platforms: Mac
- Today: `dragMoved` only places a 2 pt line (MacBlockHandles.swift:151-164, 204-216). The block stays as it was, no picture follows the pointer, the line jumps from place to place, and Escape or drop just hides it (line 186).
- Should: A translucent picture of the block follows the pointer and settles into its new place (or slides back on Escape), with the original dimmed, as Notes, Finder and Keynote do with a dragged item.
- Fix: An AppKit `NSDraggingSession` with a snapshot of the block's rect (its slide-back is free), or a snapshot layer moved by the handle's tracking. M
- Confidence: seen in code

### C4. Cards and rows in a base give no answer to the pointer or the press
- Platforms: Mac mostly; also iPhone, iPad
- Today: Gallery cards, list rows and Kanban cards open a note through a bare `.onTapGesture` (BaseCardsAndListViews.swift:169, 260; BaseKanbanView.swift:192), with no hover and no pressed state. Table rows do have hover (BaseTableRow.swift:165).
- Should: The card dims or presses in the moment the button goes down and, on the Mac, answers hover, as Music and App Store cards do.
- Fix: Make each a `Button` with a shared `ButtonStyle` (pressed scale or dim with `GraphiteMotion`), plus `pointerHoverHighlight(in:)`. Keep drag and context menu. S
- Confidence: seen in code

### C5. Pinch zoom on the board and graph stops dead at its limit
- Platforms: iPhone, iPad, Mac
- Today: Scale is clamped outright (Sources/GraphiteCore/CanvasGeometry.swift:33-36, 66-70; Sources/GraphiteCore/GraphViewport.swift:89). Pans on touch rubber-band (`PanGlide`); zoom does not.
- Should: A little past the limit with rising resistance, then a spring back on release, as Photos, Freeform and Preview do. The app's own picture viewer already gets this from NSScrollView.
- Fix: `GestureMotion.rubberBanded` on the logarithm of the scale during `MagnifyGesture`, spring back in `onEnded`. M
- Confidence: seen in code

### C6. "Fit graph" and "show this note in the graph" probably jump instead of gliding
- Platforms: iPhone, iPad, Mac
- Today: `show(_:animated:)` wraps the change in `withAnimation` (GraphCanvas.swift:358-361), but the viewport is read inside a `Canvas` closure and nothing in the graph is `Animatable`, so SwiftUI has nothing to interpolate.
- Should: The camera travels there, so you see where the note sits, as Maps flies to a pin.
- Fix: Step the viewport with a spring on the existing `TimelineView`, or wrap the Canvas in an `Animatable` view. Share with C2. S/M
- Confidence: inferred from code; check in the running app first

### C7. Kanban cards' corners do not follow their column's corners
- Platforms: iPhone, iPad, Mac
- Today: Column radius 12, padding 10, card radius 10 (BaseKanbanView.swift:112-119, 188-189). Concentric would be an inner radius of 2, so the gap bulges at each corner. The property suggestion list is slightly off too (outer 8, padding 4, row 6: PropertySuggestionList.swift:126, 173, 185).
- Should: Inner radius = outer minus inset (iOS 26 widgets, Settings).
- Fix: Column 20 with cards 10, or `.containerShape(.rect(cornerRadius: 20))` and `ConcentricRectangle` on the cards; suggestion list outer 10. S
- Confidence: seen in code

### C8. Things embedded in one note each round their corners differently
- Platforms: iPhone, iPad, Mac
- Today: Single picture 0, square (EmbeddedImageView.swift:292); picture grid 6 (PictureGrid.swift:143); code block 4 (CodeSyntaxColors.swift:100); callout 8 (MarkdownPreview.swift:3625); PDF part picture 8 (PDFEmbed.swift:100); PDF viewer 10 (EmbeddedPDFViewer.swift:156); video, audio 10; link preview, document card 12.
- Should: One radius for "a block in a note" (about 10), pictures included, as Notes does for attachments. Theme overrides stay.
- Fix: `GraphiteChrome.blockCornerRadius`, used by these. S. Rounding a lone picture is a taste call for the owner (Obsidian keeps it square); at least match the grid.
- Confidence: seen in code

### C9. Floating panels of the same kind have six different roundnesses
- Platforms: iPhone, iPad, Mac
- Today: Property suggestions and math preview 8 (PropertySuggestionList.swift:173, MathSnippetPreview.swift:238); place search 10 (PlaceSearchField.swift:137); completion list and alerts 12 (CompletionPopup.swift:152, MessageAlert.swift:153); map, import and export cards 14; quick switcher 16 (QuickPalette.swift:140); scan card 18.
- Should: Two sizes (menu-like about 14, palette-like about 20), in line with the rounder OS 26 menus. Bars stay capsules.
- Fix: Two constants in `GraphiteChrome`; keep row radius = panel radius minus padding. S
- Confidence: seen in code

### C10. On the Mac the board and graph scroll away into nothing
- Platforms: Mac
- Today: Trackpad scroll moves the viewport with no bounds (CanvasBoardMacInput.swift:271-281; GraphCanvas.swift:87-93); the rubber band is for touch only (`glidesPans`, GraphCanvas.swift:266). A mouse drag stops with no bounce either. Momentum itself does work.
- Should: Past the content, resistance and a gentle return, as a Mac scroll view does. Freeform is endless, so this is weaker for the board than for the graph. Owner's call.
- Fix: Reuse `PanGlide.range` and rubber-band the trackpad's deltas, spring back when the gesture's phase ends. M
- Confidence: seen in code

### C11. A code block's corners change shape between writing and reading (minor)
- Platforms: mainly Mac
- Today: The editor draws with circular arcs (CodeBlockBoxDrawing.swift:57-99); the reading view uses `.continuous` (MarkdownPreview.swift:3298). Visible only with a theme that sets a large radius.
- Fix: Build the path from `UnevenRoundedRectangle(style: .continuous)`. S
- Confidence: seen in code

## Already good: do not "fix"
- SwiftUI's default corner style is `.continuous` (SDK swiftinterface: `RoundedRectangle(cornerRadius:style: = .continuous)`, same for `.rect` and `Path(roundedRect:)`). The many calls without `style:` are fine. No code asks for `.circular`.
- Completion list is concentric: 12 outer, 4 padding, 8 rows (CompletionPopup.swift:136-152, SuggestionRowButtonStyle.swift:32).
- The larger layer-based pieces set `cornerCurve = .continuous` (library grid, hint card, undo banner, selection toolbar); phone keyboard bar uses `.capsule()`.
- Mac hover fill under Graphite's own buttons, tabs and panel rows (PointerHoverHighlight.swift); tooltips with shortcuts; resize and hand cursors on split divider, table grips, column edges, embed resize, block handle.
- Mac trackpad on board and graph carries momentum (MacScrollGesture.swift); note editor keeps responsive scrolling and so native elasticity (MarkdownMacTextView.swift:186).
- Picture viewer on the Mac: native elastic magnification, double-click zoom, Reduce Motion honoured (MagnifyingImageScrollView.swift).
- Mac split divider stopping at its range is deliberate and matches AppKit (SplitDividerDrag.swift:58-61).
- Short, bounce-free Mac springs and unanimated commands (GraphiteMotion.swift).

---

# Film audit (prefix F): the running app, frame by frame

Build of HEAD in iOS 27.2 simulators (iPhone 17 Pro, iPad Pro 11-inch M5, portrait), Guide vault, Debug build. Taps and drags by XCUITest. Frame strips were kept outside the repository. The Mac was not filmed.

## Findings, strongest first

### F1. Opening a folder prints two lists on top of each other
- Platforms: iPhone (seen); iPad (same code, inferred)
- Today: for about 0.4 s the folder's notes fade in over the folders below, which fade out where they stand. "2 What Graphite can do" and "Practice" are unreadable on the same line. Nothing slides. Strip: `iphone-folder-unfold-overprint.png`. The rows are published with `withAnimation` (`FileTreeContents.swift:194-198`) into a `List` cut into one `Section` per block (`VaultSidebar.swift:942-946`, `FileTreeRowBlocks.swift:28-42`).
- Should: rows below move down and the new rows come out from under the folder, as in Files and Notes folders.
- Fix: find why the collection view deletes and inserts instead of moving. My guess is that rows change section when a block boundary appears. Try one section for lists under a few hundred rows and animate the same unfold again. Effort M.
- Confidence: seen on screen (cause inferred)

### F2. Folding a heading in Live Preview jumps in one frame
- Platforms: iPhone, iPad
- Today: a fold or unfold replaces the whole page between two frames; only one frame differs on both devices. Strip: `ipad-heading-fold-is-a-cut.png`. `toggleFold` calls `applyFolds` with no animation (`NativeMarkdownEditor.swift:1970-1973`). Reading view folds do animate (`MarkdownPreview.swift:2392`, `:3688`), so the two views disagree.
- Should: the text below slides up to the heading and back, as Notes collapses a section.
- Fix: snapshot the text below the heading, apply the fold, and move the snapshot with `GraphiteMotion` (`.control`), fading the hidden part. None under Reduce Motion. Effort M.
- Confidence: seen on screen and in code

### F3. After a tag search, the search field is left hanging in the middle of the screen
- Platforms: iPhone
- Today: with search open and the keyboard up, going to Tags removes the keyboard but the "Search Notes" capsule stays at keyboard height over the new list for about 0.7 s, then drops to the bottom. A spinner shows alone first. Strip: `iphone-search-field-stranded.png`.
- Should: the field rides down with the keyboard in the same motion, as in Mail and Settings search.
- Fix: end the field's editing and let the keyboard safe area move it before the page is replaced, or keep the bar in the keyboard's transition (`FileListPhoneNavigation.swift` around lines 90-140). Effort S to M.
- Confidence: seen on screen, once

### F4. The tab overview fades in instead of the page shrinking into its card
- Platforms: iPad (seen); iPhone (same code, inferred)
- Today: the card appears already near its final size and the note fades away behind it. Strip: `ipad-tab-overview-open.png`. The whole overlay uses `.opacity.combined(with: .scale(scale: 1.06))` (`TabOverview.swift`, `TabOverviewOverlay.transition`), although its comment says it zooms out of the page.
- Should: the open page itself shrinks into its place in the grid, and a tapped card grows back into the page (Safari).
- Fix: fly the thumbnail (already captured in `TabOverviewModel.present`) from the pane's frame to the card's frame in an overlay, with the surface spring. Avoid matched geometry in a toolbar item, which crashed before. Effort M.
- Confidence: seen on screen and in code

### F5. Find Note does not grow out of the button you tapped
- Platforms: iPhone
- Today: the keyboard pushes the bottom bar's "Find Note" capsule up while a second search panel fades in over it. For several frames two search fields overlap. Strip: `iphone-find-note-palette.png`. The palette uses a fade with 0.96 scale from the bottom (`QuickPalette.swift:470-471`).
- Should: the capsule itself becomes the search field, as Safari's address bar does.
- Fix: hide the bar's capsule the moment the palette opens (smallest change, S), or morph one into the other with `glassEffectID` in a `GlassEffectContainer` (M).
- Confidence: seen on screen

### F6. After renaming a new note, the outline panel's "No headings" box blinks
- Platforms: iPad
- Today: as the title changes from Untitled to the new name, the box in the Outline panel vanishes for a few frames and returns. Strip: `ipad-outline-box-blinks-on-rename.png`.
- Should: the panel stays still, since its content did not change.
- Fix: keep the outline's identity across a rename, and show the old outline until the new one is read. Effort S.
- Confidence: seen on screen, once

## Already good (do not "fix")
- Phone: open a note and go back are sliding pushes that settle like springs; toolbar glass morphs; the bottom bar fades in once the note rests (deliberate, `PhoneNoteArrival.swift`).
- Pulling down the file list rubber-bands and says "Pull to Search", "Release to Search", "Release for a New Note" (`iphone-pull-to-search-good.png`).
- Notes scroll past the end and bounce back.
- Switches stretch and spring (system). Settings and Rename sheets spring up. The ••• menu morphs from its button and back (system glass).
- The view switcher's pill slides. The page itself changes as a cut on purpose (`NoteViewModeControl.swift`, comment in `select`); not reported.
- iPad sidebar and inspector slide; rotation is the system's.

## Not filmed
The build slots were busy for long stretches and my last batch never started. No film of: ticking a task, opening and closing the picture viewer, deleting a file, closing the tab overview, the iPad command palette, a very short note's bounce, a slow back swipe. Judge these from code or on a device.

## To check on a device
In one run, opening a note highlighted the row and started the slide about 0.75 s later. This was a Debug build in the simulator; the open smoothness item in `Docs/iPhone-UX-todo.md` covers measuring it.

---

# Round 2 motion audit: sheets, search, progress, plugins, scanning, drops

Read from code; nothing was built, run or seen on screen. Paths are under `Sources/GraphiteUI/`. Strongest first.

### R1. Sidebar search blinks between "No matches" and a spinning "Searching…" on each letter
- Platforms: iPhone, iPad, Mac
- Today: while there are no results, `isSearching` is `searchedQuery != query` (`VaultSidebar.swift:755-757`), true from the keystroke until the typing pause and the search end. The row becomes a spinner with "Searching…" at once (`SidebarSearchEmptyState.swift:30`, `:50`), then "No matches" again. On the phone the whole no-results block with its wider-search rows is swapped out too (`SidebarSearchSuggestionList.swift:118-124`).
- Should: the last answer stays while the next is found; the spinner shows only when a search is really slow.
- Fix: keep the last settled state until the new search ends, and switch to `.searching` only after `DelayedAppearance.delaySeconds`. S.

### R2. A picture or file dropped on a note being read gives no sign at all
- Platforms: iPad, Mac, iPhone
- Today: `.onDrop(..., isTargeted: nil)` (`MarkdownPane.swift:159`), so nothing lights while the drag is held. The item is added at the end of the note (`WorkspaceMovesAndDrops.swift:49-64`), usually off screen, with no scroll, notice or haptic. It looks as if the drop failed.
- Should: the page shows it will take the item ("Add to end of note"), and afterwards shows where it went.
- Fix: bind `isTargeted` to a ring or bottom label; after insertion scroll to the end or show a notice with a commit haptic. S to M.

### R3. A plugin block collapses to a hairline, then jumps to its height
- Platforms: iPhone, iPad, Mac (Reading view and embedded views)
- Today: the "drawing" row is at least 44 pt, then `.drawn` uses `.frame(height: max(height, 1))` (`CommunityPluginReadingBlocks.swift:382`, `:428`). On a first drawing `height` is 0 until the web view measures (`:193`, `:197`), so the text below jumps up and then down.
- Should: the placeholder keeps its room until the height is known, then the block grows once.
- Fix: keep the spinner row, or `minimumTarget` height, while `height == 0`; fade the content in and animate the height with `.control`. S.

### R4. The "Preparing the scan…" cover cuts in and cuts away
- Platforms: iPhone, iPad
- Today: a bare `if processing.isProcessing` over the note, with no transition or animation (`DocumentScanPresentation.swift:50`, `:60`). The dim and card appear in one frame as the scanner closes and vanish in one frame as the PDF embed lands. The New button also swaps to a spinner instantly (`NewItemPicker.swift:298`). No haptic on finishing.
- Should: the dim fades, the card scales in, and both leave the same way, with a light tap when the page arrives.
- Fix: `.transition(.opacity.combined(with: .scale(scale: 0.96)))` and `.animation(GraphiteMotion.animation(for: .surface), value: processing.isProcessing)`. S.

### R5. Community plugin list moves under your finger while it loads
- Platforms: iPhone, iPad, Mac
- Today: the loading spinner is the first row of the list (`CommunityPluginSettings.swift:361`). Graphite's own plugins appear below it first (`:415`), and when Obsidian's directory arrives the spinner row is removed, so every row, with its Install button, jumps up one.
- Should: rows already shown do not move.
- Fix: put the spinner in the "Obsidian's Community Plugins" section, where its rows will arrive. S.

### R6. Installing a plugin: the button blinks to a spinner and comes back as "Update"
- Platforms: iPhone, iPad, Mac
- Today: `installButton` swaps `ProgressView` for the button with no motion (`CommunityPluginSettings.swift:398-406`). On success it reads "Update", as if something newer were waiting; the only confirmation is a caption that appears under the description.
- Should: the button stretches into progress, ticks ("Installed" with a check), then settles; a success haptic.
- Fix: one button view with `contentTransition(.symbolEffect(.replace))` and a brief installed state; `HapticMoment.commit`. S.

### R7. The quick switcher's panel snaps to a new height as you type, on the phone sometimes twice
- Platforms: iPhone most, iPad, Mac
- Today: the height is `min(max(resultsHeight, 52), max)` with no animation (`QuickPalette.swift:276`), so the panel's edge jumps with each result count. On the phone, files are stored first and headings later (`QuickSwitcher.swift:58`, `:63`), and until then the previous query's headings stay listed (`QuickSwitcherHeadings.swift:50-52`).
- Should: the panel grows and shrinks with a short spring, once per query.
- Fix: animate the frame height keyed on row ids (touch only, none under Reduce Motion); drop or publish headings together with the files. S.

### R8. Holding a drag over a folder in the library never opens it, and its highlight snaps
- Platforms: iPad, iPhone, Mac
- Today: the file tree spring-opens a folder held under a drag (`FolderRowDrops.swift:48-55`); the library grid and tiles have no spring loading anywhere. The target mark is an instant `isHidden` toggle (`LibraryGridCell.swift:69`, `LibraryGridDragAndDrop.swift:119-123`, `LibraryTile.swift:89-91`).
- Should: as in Files, the folder swells a little, and after a rest it opens so deeper folders can be reached.
- Fix: spring the highlight and scale the artwork to about 1.06; a timed open using `FolderSpringLoading.delay`. S for the highlight, M for opening.

### R9. Spinners flash in sheets for waits too short to notice
- Platforms: iPhone, iPad, Mac
- Today: undelayed spinners in Move (`MoveSheet.swift:90`), Versions (`ConflictVersionsSheet.swift:113`, `:266`), the PDF export preview (`NotePDFExportSheet.swift:164`) and Share (`NoteShareSheet.swift:81`). They blink while the sheet is still rising. The app already has `appearsAfterDelay()`.
- Should: nothing for the first 0.3 s, then a fade.
- Fix: add `.appearsAfterDelay()` to each. S.

### R10. "New Folder" in the Move sheet makes the tree jump
- Platforms: iPhone, iPad, Mac
- Today: `askForNewFolder` opens the parent and inserts the name field without animation (`MoveSheet.swift:161-166`), and cancel removes it the same way (`:157`). The chevron beside it does animate the same opening.
- Should: the rows part and the field slides out from under its folder.
- Fix: wrap both in `withAnimation(GraphiteMotion.animation(for: .control))`. S.

### R11. A finished transcript card changes in one frame
- Platforms: iPhone, iPad, Mac
- Today: the card animates only when it appears or leaves (`WindowActivity.swift:41`). From "Transcribing" to saved or failed, the bar vanishes, Cancel becomes Open and a cross, and the card's height changes, all as a cut with no haptic (`RecordingTranscriptSheet.swift:100-150`).
- Should: the card resizes with a spring, the buttons cross-fade, and a tick is felt when it is saved.
- Fix: `.animation(..., value: transcript.stage` kind`)` on the card, not on the progress fraction; success feedback on `.saved`. S.

### R12. The PDF export preview flickers with each option
- Platforms: iPhone, iPad, Mac
- Today: each option change redraws (`NotePDFExport.swift:49`); the preview drops to half opacity in one frame (`NotePDFExportSheet.swift:177`) and the new pages replace the old as a cut. Tapping the Downscale stepper strobes it.
- Should: the old pages stay, dim only if the wait is long, and cross-fade to the new ones; a change of orientation reshapes the page.
- Fix: delay the dim by 0.3 s and animate opacity and `previewPages` with `.control`. S.

### R13. Choosing another app in Import swaps the whole form as a cut
- Platforms: iPhone, iPad, Mac
- Today: the "From" picker switches between export steps, the Notion token form and the Airtable form with no animation (`NoteAppImportSheet.swift:43`, `:49`, `:72`).
- Should: the old sections fade out and the new ones settle in.
- Fix: a `Binding.animation(GraphiteMotion.animation(for: .control))` on the picker. S.

---

# Round 2: editor, reading blocks, PDF, presentation

Read-only audit of the tree with round 1 built, from the code; nothing was built or run. Strongest first.
Paths are under `Sources/GraphiteUI/`.

## E1. The suggestion list jumps from above the line to below it while you type
- Platforms: iPhone, iPad, Mac
- Today: `CompletionPopup.swift:141` picks the side again at every keystroke from the current `itemCount`. Near the bottom of the screen (the usual place, above the keyboard) a long list opens above the cursor. As the query narrows to one or two results it "fits below" and jumps across the line, under the finger reaching for it. Nothing animates the move (`:65` animates `isVisible` only).
- Should: the side is chosen once, when the list opens, and kept until it closes. The height changes from the edge at the cursor.
- Fix: keep `opensAbove` with the open list (in `CompletionModel` or overlay state, reset when `isVisible` goes false) and pass it to `CompletionPopupPlacement` as a preference. Drop it only if that side has no room for one row. Test with the placement struct.
- Effort: S

## E2. The suggestion list slides right with every letter typed
- Platforms: iPad, Mac (the iPhone's list fills the width)
- Today: the editors pass the live caret (`NativeMarkdownEditor.swift:1201`, `NativeMarkdownEditorMac.swift:1168`), and `CompletionPopup.swift:137` sets `x = caret.minX - 12`. The whole list, names included, moves one glyph per keystroke and leaps left when the line wraps.
- Should: it stays where the query starts (`[[`, `#`, `/`), as Obsidian and Xcode do.
- Fix: keep the first caret x of the open list (same place as E1); or ask for the caret rect of the context's replacement start. It still follows scrolling in y.
- Effort: S

## E3. Slides cut from one to the next, and a swipe does not follow the finger
- Platforms: iPad, iPhone, Mac, external display
- Today: `NoteSlideView.swift:35` swaps the content with no transition; `PresentationTouchSurface.swift:122-134` uses `UISwipeGestureRecognizer`, so nothing moves until the finger has finished and then the slide is replaced. The later parts of a tall slide cut the same way instead of scrolling.
- Should: the next slide comes from the right and the previous from the left, the drag carries the slide with it and keeps its speed, and it springs back if let go early. The first and last slides give a little. Parts of a tall slide glide up. Reduce Motion gives a short fade.
- Fix: a direction-aware transition keyed on the slide index for keys, taps and the audience screen; replace the swipes with a pan that offsets the slide (one finger, or two while fingers draw). The Pencil's marks must move with their slide.
- Effort: M (transition alone: S)

## E4. PDF page thumbnails repaint in place when pages are moved, deleted or added
- Platforms: iPad, iPhone, Mac
- Today: rows are identified by page number (`PDFPagesSidebar.swift:81`, `ForEach(..., id: \.self)`) and no page command animates (`PDFPane.swift:728-757`). After a drag, Move Up or Down, Delete, Duplicate or Undo, the pictures in the rows just change, so you cannot see where the page went. During a drag only a blue line shows (`PDFPageListDrop.swift:368`); the dragged row stays at full strength and no room opens.
- Should: the moved page travels to its place, deleted pages shrink away and the rest close up, new pages grow in. The dragged row dims and neighbours part at the insertion line.
- Fix: identify rows by the page object (still lazy), animate on `pageListVersion` with `GraphiteMotion`, offset rows around `insertionIndex`.
- Effort: M

## E5. An embedded part of a PDF page shoves the text down when it arrives, again on each scroll back
- Platforms: all, Reading view (Live Preview already keeps the block's height)
- Today: `PDFEmbed.swift:120-121` holds 60 points with a spinner, then puts in the picture at its full height. `picture` is `@State` and the cache is in an actor (`PDFRegionPictures.swift`), so a view the lazy stack builds again starts at 60 points even when the picture is cached. The text under the finger jumps.
- Should: the room is the picture's size before it is drawn, and the picture fades in, as image embeds do (`MarkdownPreview.swift:4362-4391`).
- Fix: remember each place's part size and page width in a main-actor table (as `ReadingPictureShapes`), lay the placeholder out with `PDFRegionPictureLayout`, and fade in.
- Effort: S

## E6. The floating selection bar springs in but vanishes in one frame
- Platforms: iPad, iPhone (lasso, pictures, shapes, on PDF pages and drawings)
- Today: `FloatingSelectionToolbar.swift:96-105` scales and fades in; `hide()` at `:129-133` sets `isHidden` and `alpha = 0` at once. Tapping away or tapping the selection again cuts it.
- Should: it shrinks and fades back with the same spring. Hiding while the selection is dragged or scrolled off can stay quick.
- Fix: animate alpha and scale in `dismiss` with `.beginFromCurrentState`, set `isHidden` on completion, and keep `isShown` false as soon as hiding starts.
- Effort: S

## E7. The iPhone's Aa and block panels replace the keyboard in one frame
- Platforms: iPhone
- Today: `MarkdownTextViewKeyboardPanels.swift:36-42` sets `inputView` and calls `reloadInputViews()`; `PhoneKeyboardBar.swift:247` asks for no motion on first showing. Keys become panel, and panel becomes keys, as a cut.
- Should: the panel rises from the bar over the keys and sinks again when the keyboard comes back.
- Fix: after the reload, spring the panel's content up from a small offset with a fade (and fade out before restoring the keyboard). Nothing under Reduce Motion beyond the fade. Check on screen that the keyboard height does not move the note.
- Effort: M

## E8. A diagram in Live Preview and a PDF part pop in, while pictures fade
- Platforms: all
- Today: `LivePreviewDiagram.swift:39-55` goes from `Color.clear` to the drawn diagram with no animation; `PDFEmbed.swift:100-122` does the same from the spinner.
- Should: the same fade into the kept room that pictures have. A diagram redrawn for an edit or a text size change does not fade again.
- Fix: `withAnimation(GraphiteMotion.spring(for: .control))` on the first preparation only.
- Effort: S

## E9. The presentation's corner controls never brighten
- Platforms: iPad, iPhone, Mac
- Today: `NotePresentationScreen.swift:145-166` says "Faint until touched" but the opacity is a fixed 0.55, so a hovering pointer or Pencil, or a finger on End, gets only the button's own press on a faint button.
- Should: full strength on hover or touch, fading back after a moment.
- Fix: a hover and press state on the `HStack`, animated.
- Effort: S
