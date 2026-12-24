# Links to a highlight in a PDF: TODO

Created: 2026-12-21.

Status: built 2026-12-21, tested in the Mac package and looked at in the iPad and iPhone simulators. What is left is under Later. One issue for the whole scope: [#403](https://github.com/Graphite-Note/Graphite/issues/403).

## Request

Issue [#403](https://github.com/Graphite-Note/Graphite/issues/403), from a user of the app: highlight PDFs and take notes in the same app and the same folder, and make highlights "linkable, similar to the PDF++ plugin. It would be great to link to a specific highlight from a note, or show a live preview of it, the way note sections work now."

Highlighting is built (`Docs/PDF-annotation-todo.md`, sections 4 to 7). What was missing: only a link to a page could be copied (Copy Link to Page), and an embed of a PDF always showed the whole page.

## What the result must be

- **An ordinary link.** The link is a Wikilink (or a Markdown link, as the vault is set) to the PDF with a fragment Obsidian accepts. In Obsidian it opens the PDF at the right page and height, with no plugin; with PDF++ it also marks the place, and its embed shows the same region.
- **The PDF is not changed to copy a link.** No name, key or annotation is written, and there is no sidecar.
- **Following it shows the highlight**: the page opens with the highlight in view and marks it for a moment, as a search hit opened in a note is marked.
- **A link never fails because of its place.** When the highlight is gone the page opens; when the page is gone the PDF opens.

## What other apps write (read 2026-12-21)

| Fragment | Written by | Meaning |
| --- | --- | --- |
| `page=3` | Obsidian, PDF++ | The page, counted from 1. Obsidian ignores the other parameters without it. |
| `offset=72,540,0` | Obsidian (its outline's links) | Left, top and zoom in the page's points, measured from the bottom left. A zoom of 0 keeps the zoom; without a zoom the page is fitted to the width. |
| `selection=12,0,14,30` | Obsidian, PDF++ | First and last text item of PDF.js's text layer, with character offsets in them. |
| `annotation=42R` | Obsidian, PDF++ | The annotation with object number 42 in the file (`42R1` with generation 1). |
| `rect=72,520,300,540` | PDF++ | Left, bottom, right and top of a rectangle in the page's points. PDF++ marks it when followed and shows only that part when embedded. Obsidian ignores it. |
| `color=yellow` | PDF++ | The colour PDF++ paints the link's place in. |

Sources: Obsidian 1.15.1's own code as installed, and PDF++'s source (MIT, `src/lib/copy-link.ts`, `src/patchers/pdf-internals.ts`, `src/pdf-cropped-embed.ts`).

## Decisions

1. **The link is `page`, `offset` and `rect`**: `[[Paper.pdf#page=3&offset=72,560,0&rect=72,520,300,540|quoted text]]`. The rectangle is the highlight's own `/Rect`, rounded outward to whole points, and the offset is a little above it. Effect in other apps: Obsidian opens the page with the highlight at the top of the view and does not mark it; PDF++ marks it, and shows only that part in an embed.
2. **No `selection`.** Its numbers count the pieces PDF.js cuts a page's text into, which depend on PDF.js's own reading of fonts, gaps and drawing order. PDFKit does not give them, and a number that is off by one marks other text in Obsidian. A link without a mark is better than one that marks the wrong words.
3. **No `annotation`.** PDFKit does not tell an annotation's object number, and PDFKit numbers all objects again each time it writes the file, so every save in Graphite or Preview would make such a link point at something else.
4. **No name written.** `/NM` would identify a highlight for good, but another application's highlight may have none, and neither Obsidian nor PDF++ reads it in a link. The rectangle finds a highlight as long as it is where it was; recolouring keeps it, and so does a change of its note. A highlight extended later keeps its links working at the old rectangle.
5. **Copy as Quote and Quote in a note link to the selection too**, as Obsidian's own Copy as Quote does. Their text stays "Paper, p.3".
6. **`selection` links written elsewhere open their page.** They are not guessed at (decision 2). **`annotation` links** are read: the object is found in the file, and its rectangle is used if the page still has an annotation there. After Graphite or Preview has saved the PDF the number usually no longer fits (decision 3), and the page opens.
7. **An embed shows the region as a picture**, with the text around a highlight, and opens the PDF there when tapped. A rectangle with no mark on it (PDF++'s crop of a figure) is shown as it was cropped. A link with only a page, an offset or a `selection` keeps the scrolling viewer.
8. **`#height` does not apply to a region**, which has a height of its own.

## 1. Copying a link

Issue: [#403](https://github.com/Graphite-Note/Graphite/issues/403)

- [x] Reading and writing the fragments in Core: `page`, `offset`, `rect` and `annotation`, with unknown and damaged parameters ignored. Done 2026-12-21: `PDFLinkPlace` and `PDFCitation.placeLink`. Tests: PDFLinkPlaceTests, PDFCitationTests.
- [x] Copy Link to Highlight (Underline, Strikethrough) in a mark's menu on the Mac and the iPad, and in the selection menu of text inside a mark while a PDF is only read, as on the iPhone. Done 2026-12-21: `PDFLinkActions.menuElement(for:)` and the Mac's mark menu. Tests: MacPDFMarkupInteractionTests (the Mac's menu). Checked in the simulator: the menus of a highlight and an underline on the iPad, and of text inside a highlight on the iPhone; the copied links name the highlight. A strikethrough's menu was not opened there, nor the Mac app looked at.
- [x] Copy Link to Selection for selected text on the Mac, the iPad and the iPhone, beside Copy Link to Page. Done 2026-12-21. Tests: MacPDFMarkupInteractionTests. Checked in the iPad and iPhone simulators.
- [x] Copy as Quote and Quote in a note link to the quoted text. Done 2026-12-21. Tests: PDFLinkedTextTests (the place). Checked in the iPad simulator: the quote copied, and the quote written into the note beside the PDF.

## 2. Following a link

Issue: [#403](https://github.com/Graphite-Note/Graphite/issues/403)

- [x] The PDF opens with the place in view and marks it for a moment. Done 2026-12-21: `PDFLinkedPlacePresenter`; the mark goes after about two seconds. Tests: PDFHighlightLinkTests (the Mac's view). Checked in the simulator: a first opening on the iPad and the iPhone, and scrolling to the highlight in landscape on the iPad.
- [x] The same for a PDF already open in another tab or on the other side. Done 2026-12-22: the open PDF is brought to the front, not opened a second time, and its view shows and marks the place. Tests: PDFHighlightLinkTests.testALinkToAPDFOpenInAnotherTabShowsThePlaceThere (the Mac's view, another tab). Not tried by hand, nor with the PDF on the other side.
- [x] A link whose highlight is gone opens the page where the highlight was; a rectangle outside the page opens the page. Done 2026-12-21. Tests: PDFHighlightLinkTests, PDFLinkedTextTests.
- [x] Links with `annotation` and `offset` written by Obsidian and PDF++. Done 2026-12-21: `PDFAnnotationObjectLookup` finds the annotation's rectangle. Tests: PDFLinkPlaceTests, PDFLinkedTextTests, on made-up files. Not tried with a link copied in Obsidian or PDF++.

## 3. Embedding a highlight

Issue: [#403](https://github.com/Graphite-Note/Graphite/issues/403)

- [x] `![[Paper.pdf#page=3&rect=…]]` shows the part of the page around the highlight in the reading view and Live Preview. Done 2026-12-21: `PDFEmbed` and `PDFRegionPictures`. Tests: PDFHighlightLinkTests (the picture). Checked in the iPad simulator in both views and in Live Preview on the iPhone.
- [x] The part is drawn again when the PDF changes, whether another application or Graphite itself changed it. Done 2026-12-22: `EmbeddedFileChanges.recordSave(of:)` counts what Graphite saves to a PDF, as its own writes send no notice, and `PDFEmbed` draws its picture again when the count grows. Tests: PDFHighlightLinkTests.testAnEmbeddedPartFollowsWhatGraphiteSavesToThePDF. Not looked at again in the simulator, nor tried with another application's change.
- [x] A tap opens the PDF at the highlight. Done 2026-12-21. Checked in the iPad simulator from both views and in the iPhone simulator from Live Preview; no test.
- [x] A note exported to PDF prints the same part, at the page's scale. It is a picture: a page cut to the part would leave the whole page's text hidden in the PDF, for whoever gets it. Done 2026-12-21. Tests: PDFHighlightLinkTests.testANotesPDFPrintsThePartOfThePageAndHidesNoOtherTextInIt.

## Later

- [ ] Marks for `selection` links written by Obsidian and PDF++. This needs the text pieces of PDF.js, checked against PDF.js itself on many PDFs (decision 2).
- [x] The highlights of a PDF as a list, with the notes that link to each. Done 2026-12-22: Marks, the third choice of the page sidebar beside Pages and Outline. `PDFTextMarkListTests` (6) pass on macOS. Seen on an iPhone simulator (iOS 27.2) on 2026-12-24: the marks stand under their pages with their colours.
