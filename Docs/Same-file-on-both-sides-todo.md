# The same file on both sides of a split: TODO

Created: 2026-12-15.

Status: 2026-12-15, built and checked (iPad simulator, Mac app copy); pictures and page changes on the Mac not yet checked by hand. Issues: [#424](https://github.com/Graphite-Note/Graphite/issues/424) to [#426](https://github.com/Graphite-Note/Graphite/issues/426), one per section.

## Request

Asked 2026-12-15: "Why can I not open the same PDF or file in general side by side? This is often helpful if you want to look at two different pages at the same time of the same file." And then: "I want to view the same PDF. You don't need to clone the PDF. You just need to view different parts of it or the same part side by side. And since the same PDF, when edited, one should affect the other."

Until now a file was open in at most one tab of a window (`TabLayout`: "so two editors never save over each other"), so opening a file that the other side showed only switched to that side.

## What the result must be

- **One file, two views.** A note or a PDF can show on both sides of a split, each side scrolled to its own place: two pages of one lecture side by side, or a figure beside the page that explains it.
- **Not a copy.** Both sides show the same open document: one text for a note (`OpenNoteFiles`), one `PDFSession` for a PDF, with one undo history and one save. Nothing can save over the other side.
- **An edit on one side shows on the other.** Typing shows at once (a note is one text). Ink, marks, pictures, text boxes and page changes in a PDF show on the other side too: at once where both sides draw from the PDF itself, and within a moment on the iPad, whose Pencil canvases read the page's ink again.
- **Each side its own place.** Page number, the Go to Page field, the page list, Copy Link to This Page, Read This Page and the place remembered for the next time act on the side they belong to.
- **Nothing else changes for one view.** A PDF shown once behaves as before, with the same speed and memory.

## Decisions

1. **Once per side, not once per tab.** A file opens at most once on each side of the split; opening it again on the same side still switches to its tab. Two tabs of one file side by side are the point; two tabs of it on one side would be clutter.
2. **When a second view opens.** "Open to the Right" (or Left), a side whose shown tab is empty (as after Split Right), and Split Right itself. Split Right shows the focused tab's note or PDF on the new side, as Obsidian's Split right does; it gave an empty tab before. A link tapped in a note still shows a file already open on the other side there, so a lecture's page links can be followed one after another, and choosing a file in a full tab of the side also still switches to the side that has it.
3. **Notes and PDFs only.** Canvases (`.canvas`), bases and the other kinds keep one tab per window: their editors keep their own copy of the file and could save over each other. Split Right from one of them opens an empty side, as before.
4. **One session, a viewer per side.** A PDF's place belongs to the view that shows it (`PDFSessionViewer`): its page, the place it was left at, its PDFKit view and, on the iPad, its Pencil canvases. The session's own `currentPageIndex`, `keptPlace`, `pdfView` and `inkCanvasProvider` are those of the viewer in use, the side last focused, so every command that acts on "this page" acts on the side the person is using.

## 1. Opening a file on both sides

Issue: [#424](https://github.com/Graphite-Note/Graphite/issues/424)

- [x] `TabLayout` keeps a file once per side: `tabID(showing:inGroup:)`, restoring a saved layout keeps one tab of each file per side, and moving or reopening tabs follows the same rule. Done 2026-12-15: `TabLayout` keeps a file once per side (`TabLayoutFileTabs.swift`: `tabID(showing:)` prefers the focused side, `tabID(showing:inGroup:)`, `tabIDs(showing:)`); a saved layout keeps one tab of a file per side; moving a tab onto the side that has its file closes that side's other tab of it. Tests: `TabLayoutTests.testAFileShowsOnceOnEachSide`, `testSavedLayoutsRestoreWithoutMissingFilesOrAFileRepeatedOnASide`, `SameFileOnBothSidesTests.testMovingATabToTheSideThatShowsItsFileLeavesOneTabThere`.
- [x] Opening a note or PDF to the other side, or into an empty tab of a side, shows it there even when the other side shows it; a link tap and a choice into a full tab still switch to the side that shows it. Going back and forward in a tab's history follows the same rule. Done 2026-12-15: `WorkspaceSameFileOnBothSides.swift` (`opensOnBothSides`, `tabAlreadyShowing`, `tabKeeping`), used by opening and by `load`, which Back and Forward go through too. Tests: `SameFileOnBothSidesTests.testALinkGoesToTheSideThatShowsTheFileAndAnEmptyTabTakesIt`, `testOpeningToTheRightAtAPageLeavesTheFirstSideWhereItIs`, `testGoingBackShowsTheTabsEarlierFileThoughTheOtherSideShowsIt`.
- [x] Split Right (and Split Down) shows the focused tab's note or PDF on the new side. Done 2026-12-15: `splitRight()` and `splitDown()` show the focused tab's note or PDF on the new side; a picture or other kind gives an empty side. Tests: `SameFileOnBothSidesTests.testSplitRightShowsThePDFOnTheNewSideAsOneSession`, `testAFileOfAnotherKindKeepsOneTab`, `SplitDownTests`; the hosted tests that need an empty new side split the layout directly. Seen in the iPad simulator and in a separate copy of the Mac app.
- [x] A note on both sides is one text: typing on one side shows on the other, and one save writes it. Done 2026-12-15: both tabs hold the one `OpenNoteFiles` text. Test: `SameFileOnBothSidesTests.testANoteOnBothSidesIsOneText` (typing on each side, one save).
- [x] The guide's Split Right step and `Docs/Architecture.md` say a file can show on both sides. Done 2026-12-15: the guide's step (`GuideCopyOrganizing`) and the tabs paragraph of `Docs/Architecture.md` say so; invariant N-04 corrected.

## 2. One PDF, two views

Issue: [#425](https://github.com/Graphite-Note/Graphite/issues/425)

- [x] A PDF on both sides is one `PDFSession`: the tab that opens it second takes the first tab's session instead of reading the file again; a reload after another app changed the file, a conflict's resolution and letting go of a hidden tab's PDF treat both tabs together. Done 2026-12-15: `pdfSessionOfAnotherTab`, `openPDFSessions` and `documents(holding:)` in `WorkspaceSameFileOnBothSides.swift`; reloads, conflicts, hidden PDFs and drafts go through `openPDFSessions`. Tests: `SameFileOnBothSidesTests.testSplitRightShowsThePDFOnTheNewSideAsOneSession`, `testAPDFChangedElsewhereIsReadAgainOnBothSides`, `testClosingOneSideLeavesThePDFOnTheOther`.
- [x] Each side keeps its own page and place (`PDFSessionViewer`): its page number, page list, Go to Page, the page commands, and the place remembered when the tab is closed or hidden. The side in use is the one focused. Done 2026-12-15: `PDFSessionViewer` per tab; the session's page, kept place, view and canvases are the side in use's, the side focused or written on last; `rememberPlacesOfOpenDocuments` writes the side used last. Tests: `SameFileOnBothSidesTests.testEachSideKeepsItsOwnPage`. Seen in the iPad simulator (left at pages 1 and 2, right at 7 and 8) and on the Mac.
- [x] Opening a PDF to the other side at a page (a link's `#page=`) shows that page there without moving the first side. Done 2026-12-15: the second tab's viewer is prepared at the link's page (`pdfSessionOfAnotherTab(showing:besides:atPage:)`). Test: `SameFileOnBothSidesTests.testOpeningToTheRightAtAPageLeavesTheFirstSideWhereItIs`.
- [x] A kept view of a hidden tab (`HiddenPDFViews`) comes back only in its own tab. Done 2026-12-15: `HiddenPDFViews` keeps views per viewer, so a kept view comes back only in its own tab. Tests: the hidden-PDF tests of the full Mac package suite, and `EmbeddedPDFViewerReloadPlaceTests`.
- [x] On the Mac, marks, ink and text boxes made on one side show on the other. Done 2026-12-15: checked by hand in a separate copy of the Mac app with a demo PDF on both sides: a highlight, an ink stroke and a text box made on the right side showed on the left side's page at once, and Edit › Undo and Redo took them from and gave them back to both sides.
- [ ] On the Mac, pictures and page changes (rotating, moving, inserting, deleting pages) made on one side show on the other, checked by hand. They take the same path as the marks (one document, `session.changeVersion`, each view laying its pages out again), but the page commands sit in menus a check in the background could not open.

## 3. Ink on both sides on the iPad

Issue: [#426](https://github.com/Graphite-Note/Graphite/issues/426)

- [x] Ink written on one side shows on the other side's canvas of that page within a moment, and the other side's canvas then edits the page with that ink (no stroke of either side lost or brought back). Undo and redo on either side reach both. Done 2026-12-15: `PDFInkSides` tells the other side's canvases, which read the page's ink again 250 ms later (`PDFAnnotationCoordinatorOtherSide.swift`); the side written on becomes the side in use, whose canvases undo. Found on the way: PencilKit's archive gives monoline ink back as pen ink, so a stroke read in no longer matched its undo step; the stroke's annotation now says it is monoline (`GraphiteInkMonoline`) and reading the page gives it monoline ink again. Tests: `SameFileOnBothSidesInkHostedTests` (iPad simulator: a stroke on each side, undo and redo of both from either side), `PDFMonolineInkTests`, `PDFAnnotationKeyRegistryTests`.
- [x] A page's ink annotations stay hidden while a canvas of either side shows the page's ink, and show again only when no canvas does, so strokes are never drawn twice. Done 2026-12-15: `PDFInkSides.canvas(of:showsInkOf:_:)` counts the views whose canvas shows a page's ink. Test: `SameFileOnBothSidesInkHostedTests` (hidden under both canvases, and under the left one after the right side closes).
- [x] Checked in an iPad simulator, finger drawing: a PDF on both sides, written on each side, undone, saved, reopened. Done 2026-12-15: in the "Graphite Same File iPad" simulator with a generated 8-page lecture PDF, finger drawing: strokes on each side showed on the other, Undo three times and Redo three times reached both, closing one side kept the ink once on the other, and the saved file's three /Ink annotations drew in Quick Look.
