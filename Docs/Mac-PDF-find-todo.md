# Finding text in a PDF on the Mac: TODO

Created: 2026-11-29.

Status: 2026-12-01, built and tested in the package; the field was seen in the toolbar of a Debug copy of the Mac app, and typing in it there is not yet checked by hand (issue [#291](https://github.com/Graphite-Note/Graphite/issues/291)). Planned 2026-11-29. The iPad finds text in a PDF with the system's find bar (`UIFindInteraction` of PDFKit's view, the toolbar's Find in PDF button). The Mac had nothing: ⌘F was Edit › Find in Note, dimmed while a PDF was in front, the Find in PDF button was built for UIKit only, and PDFKit's Mac view has no find interface of its own.

## Request

Requested 2026-11-29: "why can i not command + f in a pdf???". The proposal accepted the same day: a search field in the PDF's toolbar as Preview has, every match highlighted, ⌘G and ⇧⌘G to step through them, and Edit › Find (⌘F) reaching the PDF while a PDF is in front.

## What the result must be

- **A Mac interface, as in Preview.** A search field at the end of the PDF's toolbar, searching as the text is typed, the matches highlighted on the pages, and the keyboard and the menu bar to move between them.
- **Nothing written.** Finding changes neither the PDF nor its undo history. A found match is an ordinary text selection, so Tools › Annotate can mark it.
- **Off costs nothing.** No search, observer or highlight exists until text is typed in the field.
- **Responsive on long PDFs.** The search never holds the main thread for the whole document.

## Decisions

1. **PDFKit's asynchronous find** (`PDFDocument.beginFindString`), not a search of Graphite's own over each page's text. Measured 2026-11-29 on a generated PDF of 200 pages: it runs on the main thread in short slices and posts each match as it is found (8,000 matches in 0.18 s), and `cancelFindString` ends it at once, posting the end of the find before it returns, with no match of the cancelled search arriving later. Case and accents are ignored ("cafe" finds "café"), as Preview does.
2. **⇧⌘G stays Graph View.** It has been Graphite's Open Graph View shortcut. Find Previous has no default shortcut. Shift-Return in the field and the field's previous button go back, and Settings › Keyboard Shortcuts can give Find Previous a key.
3. **⌘F keeps one menu item.** Edit's first item is Find in PDF… while a PDF is in front and Find in Note… otherwise, both on the shortcut of Search current file, so the two never compete for one key.
4. **Out of scope:** PDFs embedded in a note, which have no toolbar of their own, and the text of text boxes and notes added as annotations, which PDFKit's find does not read (the iPad's find does not read it either).

## 1. Find in a PDF on the Mac

Issue: [#291](https://github.com/Graphite-Note/Graphite/issues/291)

- [x] A search field at the end of the PDF's toolbar: typing searches the PDF, every match is highlighted, the first match on or after the page in view is selected and scrolled to, and the field shows which match is shown of how many, or that none was found. Done 2026-12-01: `PDFFindToolbarControls`, `PDFFindSearchField` (prompt "Find in PDF", since the vault's own search can sit beside it), `MacPDFTextFinder`, `PDFFindNavigation` (Core). Tests: `MacPDFTextFinderTests` (every match highlighted, the first on or after the page in view selected, the PDF unchanged with no undo step, case and accents ignored, "Not found", a new text replacing a running search, every match of a single letter), `PDFFindNavigationTests`.
- [x] Return and the next button go to the next match, Shift-Return and the previous button to the one before, wrapping at both ends. Escape clears the search and its highlights and gives the keyboard back to the pages. Done 2026-12-01: `MacPDFTextFinderTests.testNextAndPreviousMoveThroughTheMatchesAndWrapAtBothEnds`, `testTheFieldsReturnGoesForwardShiftReturnGoesBackAndEscapeClears`, `testClearingEndsTheSearchAndTakesItsHighlightsOff`.
- [x] Edit › Find in PDF… (⌘F) puts the keyboard in the field while a PDF is in front. Edit › Find Next (⌘G) and Find Previous (decision 2) step through the matches. Both are commands of the PDF group in Settings › Keyboard Shortcuts. Done 2026-12-01: `PDFFindMenuItems` in place of Find in Note while a PDF pane is focused (the focused value `pdfTextFinder`), `GraphiteCommand.findNextInPDF` and `.findPreviousInPDF` (Mac only). Tests: `GraphiteCommandTests.testFindNextInAPDFIsCommandGOnTheMacAndFindPreviousLeavesShiftCommandGToTheGraph`, the field taking the keyboard in `MacPDFTextFinderTests`. The menu items themselves were not chosen in the running app.
- [x] The search runs again when pages are added, removed, moved or turned, and stops when the PDF's pane closes. Done 2026-12-01: the pane calls `MacPDFTextFinder.documentTextDidChange` on `PDFSession.readingTextVersion` and `clear` on disappearing. Test: `MacPDFTextFinderTests.testTheSearchRunsAgainWhenThePagesTextChanges` (the pane's wiring itself is not tested).
- [ ] Checked by hand in a separate Debug copy of the Mac app with a generated PDF. 2026-12-01, in part: the field shows at the end of the PDF's toolbar, beside the vault's search, which then folds into a button. Typing, the highlights, Return, Escape and the Edit menu items are not yet tried in the app.
