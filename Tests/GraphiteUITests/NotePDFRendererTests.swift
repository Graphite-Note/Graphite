/**
 * File: NotePDFRendererTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: A note exported to PDF, read back with PDFKit: its text on pages that never cut or repeat a line,
 *              headings kept with their text, the outline, title and links, light colours, and the note untouched; and
 *              a section drawn whole on one page as tall as it, for its picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 31/12/2026
 */

import XCTest
import SwiftUI
import PDFKit
import ImageIO
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NotePDFRendererTests: XCTestCase {
    private var vault: TemporaryVault!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "NotePDFVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    /// A lecture note with what lecture notes hold: math, a folded callout, a table, code, a
    /// picture, a footnote and a web link.
    static let sampleNote = """
        # Signals and Systems

        A signal is sampled at the rate $f_s$, as the [lecture notes](https://example.com/notes) explain.[^1]

        $$
        x[n] = x(nT)
        $$

        > [!note]- Folded remark
        > Folded callouts print open.

        | Rate | Period |
        | --- | --- |
        | 8 kHz | 125 µs |
        | 44.1 kHz | 22.7 µs |

        ```swift
        let rate = 44_100
        ```

        ![](Figure.png)

        ## Aliasing

        Frequencies above half the rate fold back.

        [^1]: Nyquist, 1928.
        """

    private func source(_ text: String, name: String = "Signals") throws -> NotePDFSource {
        NotePDFSource(text: text, path: try VaultPath("\(name).md"), vault: try XCTUnwrap(ReadingVault(vault.root, index, store: VaultStore(root: vault.root))),
                      readingConfiguration: ReadingConfiguration(), title: name,
                      appearance: NotePDFAppearance(typography: .standard, codeColorTheme: .obsidian, accent: .blue))
    }

    private func render(_ text: String, options: NotePDFOptions = NotePDFOptions()) async throws -> PDFDocument {
        let pdf = try await NotePDFRenderer(source: try source(text), options: options).render { _ in }
        let document = try XCTUnwrap(PDFDocument(data: pdf.data))
        XCTAssertEqual(document.pageCount, pdf.pageCount)
        return document
    }

    private func pageTexts(_ document: PDFDocument) -> [String] {
        (0..<document.pageCount).map { pageIndex in document.page(at: pageIndex)?.string ?? "" }
    }

    private func writeFigure() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        try vault.writeFile("Figure.png", data: try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())))
    }

    func testASampleNotePrintsItsTextTitleOutlineAndLinks() async throws {
        try writeFigure()
        let document = try await render(Self.sampleNote)
        let text = pageTexts(document).joined(separator: "\n")
        for expected in ["Signals", "Signals and Systems", "A signal is sampled", "lecture notes", "Folded callouts print open.", "44.1 kHz", "22.7 µs",
                         "let rate = 44_100", "Aliasing", "Frequencies above half the rate fold back.", "Nyquist, 1928."] {
            XCTAssertTrue(text.contains(expected), "The PDF's text has “\(expected)”: \(text)")
        }
        XCTAssertEqual(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, "Signals")
        XCTAssertNil(document.documentAttributes?[PDFDocumentAttribute.authorAttribute], "The author is left empty.")
        let outline = try XCTUnwrap(document.outlineRoot)
        XCTAssertEqual(outline.numberOfChildren, 1)
        XCTAssertEqual(outline.child(at: 0)?.label, "Signals and Systems")
        XCTAssertEqual(outline.child(at: 0)?.child(at: 0)?.label, "Aliasing", "Lower headings sit under the heading above them.")
        let links = (0..<document.pageCount).flatMap { pageIndex in document.page(at: pageIndex)?.annotations ?? [] }.compactMap(\.url)
        XCTAssertEqual(links, [URL(string: "https://example.com/notes")])
        attachPages(of: document, named: "Sample note")
    }

    /// PDFKit writes an outline title that starts with a slash as a name, which reads back as no title.
    func testAHeadingThatStartsWithASlashKeepsItsTitleInTheOutline() async throws {
        let document = try await render("# /usr/local\n\nPrograms installed by hand.")
        XCTAssertEqual(document.outlineRoot?.child(at: 0)?.label, "/usr/local")
    }

    /// A link whose words went on to the next line of the page opened nothing in the PDF (HUNT-644).
    func testALinkWrittenOverTwoLinesOpensItsPage() async throws {
        let address = "https://example.com/documentation"
        let document = try await render("""
            Before the exam, read [the documentation of the portable document format, which says how a page is drawn, how its text is read back, \
            and how a link over several lines is written into a file that every reader opens](\(address)).

            ~={#ff0000}Also=~ [~={#ff0000}the notes=~](https://example.com/notes).
            """)
        let linkAnnotations = try XCTUnwrap(document.page(at: 0)).annotations.filter { annotation in annotation.url?.absoluteString == address }
        XCTAssertGreaterThan(linkAnnotations.count, 1, "One link over each line of its words.")
        XCTAssertTrue(document.page(at: 0)?.annotations.contains { annotation in annotation.url?.absoluteString == "https://example.com/notes" } == true,
                      "A link in a colour opens its page too.")
    }

    /// The PDF's link was laid over the same letters earlier in the text ("There"), and on the second page of a list whose
    /// items each have a link of the same name, every link opened the address of an item of the first page (HUNT-700).
    func testALinkIsOverItsOwnWordsWhenTheSameWordsAreElsewhereInTheBlock() async throws {
        let sentence = try await render("There are slides, and the notes are [here](https://example.com/notes).")
        let page = try XCTUnwrap(sentence.page(at: 0))
        let link = try XCTUnwrap(page.annotations.first { annotation in annotation.url != nil })
        XCTAssertTrue(textOfLine(upTo: link, on: page).contains("the notes are here"), "Not over “There”: \(textOfLine(upTo: link, on: page))")

        let list = try await render((1...120).map { number in "- Paper \(number) of the course, [PDF](https://example.com/\(number))" }.joined(separator: "\n"))
        XCTAssertGreaterThan(list.pageCount, 1)
        var linkedNumbers: [Int] = []
        for pageIndex in 0..<list.pageCount {
            let page = try XCTUnwrap(list.page(at: pageIndex))
            for annotation in page.annotations {
                let number = try XCTUnwrap(annotation.url.flatMap { address in Int(address.lastPathComponent) })
                XCTAssertTrue(textOfLine(upTo: annotation, on: page).contains("Paper \(number) of"), "Page \(pageIndex + 1), link \(number)")
                linkedNumbers.append(number)
            }
        }
        XCTAssertEqual(linkedNumbers.sorted(), Array(1...120))

        let sameAddress = try await render("- [PDF](https://example.com/notes)\n- [PDF](https://example.com/notes)")
        let places = Set(try XCTUnwrap(sameAddress.page(at: 0)).annotations.filter { annotation in annotation.url != nil }.map(\.bounds.minY))
        XCTAssertEqual(places.count, 2, "Two items that link to the same address each have their link.")
    }

    /// The page's text from its left edge to the end of the link.
    private func textOfLine(upTo link: PDFAnnotation, on page: PDFPage) -> String {
        page.selection(for: CGRect(x: 0, y: link.bounds.minY, width: link.bounds.maxX, height: link.bounds.height))?.string ?? ""
    }

    func testPagesEndBetweenLinesAndEveryLineIsPrintedOnce() async throws {
        let paragraphs = (1...30).map { number in "Paragraph \(number) of the lecture, long enough to fill most of a printed line." }
        let items = (1...60).map { number in "- Item \(number) of the list" }
        let rows = (1...40).map { number in "| Row \(number) | \(number * 3) |" }
        let note = paragraphs.joined(separator: "\n\n") + "\n\n## A heading near a break\n\n" + items.joined(separator: "\n")
            + "\n\n| Name | Value |\n| --- | --- |\n" + rows.joined(separator: "\n") + "\n"
        let document = try await render(note)
        XCTAssertGreaterThan(document.pageCount, 3)
        let pages = pageTexts(document)
        let allText = pages.joined(separator: "\n")
        let itemTexts = items.map { item in String(item.dropFirst(2)) }
        let rowNames = (1...40).map { number in "Row \(number) " }
        for line in paragraphs + itemTexts + rowNames {
            XCTAssertEqual(allText.components(separatedBy: line).count - 1, 1, "Printed once: \(line)")
        }
        // The table's header is printed above its rows on every page it spans.
        let pagesWithRows = pages.filter { page in page.contains("Row ") }
        XCTAssertGreaterThan(pagesWithRows.count, 1)
        XCTAssertTrue(pagesWithRows.allSatisfy { page in page.contains("Name") && page.contains("Value") })
        // The list goes on in order from page to page.
        let itemOrder = (1...60).compactMap { number in allText.range(of: "Item \(number) of the list")?.lowerBound }
        XCTAssertEqual(itemOrder, itemOrder.sorted())
        // The heading is on the page of the list's first item.
        let headingPage = pages.firstIndex { page in page.contains("A heading near a break") }
        XCTAssertNotNil(headingPage)
        XCTAssertEqual(headingPage, pages.firstIndex { page in page.contains("Item 1 of the list") })
    }

    func testATextTallerThanAPageIsCutBetweenItsLines() async throws {
        let longParagraph = (1...120).map { number in "Sentence \(number) of one very long paragraph." }.joined(separator: " ")
        var options = NotePDFOptions()
        options.pageSize = .a5
        options.includesFileNameAsTitle = false
        let document = try await render(longParagraph, options: options)
        XCTAssertGreaterThan(document.pageCount, 1)
        // Each page's band shows whole lines: every line read back is a full line of words,
        // and the lines of consecutive pages follow on.
        for pageIndex in 0..<document.pageCount {
            let page = try XCTUnwrap(document.page(at: pageIndex))
            let contentBounds = page.bounds(for: .cropBox).insetBy(dx: options.margins.points, dy: options.margins.points)
            let visibleText = page.selection(for: contentBounds)?.string ?? ""
            XCTAssertFalse(visibleText.isEmpty)
            let lineHeights = (page.selection(for: contentBounds)?.selectionsByLine() ?? []).map { line in line.bounds(for: page).height }
            let tallest = lineHeights.max() ?? 0
            XCTAssertTrue(lineHeights.allSatisfy { height in height > tallest * 0.6 }, "No line is cut short at the page's edge on page \(pageIndex + 1).")
        }
    }

    /// A table that cannot narrow to the column, its columns holding long words, is drawn smaller to fit it: its
    /// last column ran past the column's right edge and was cut at the page's, in a PDF and in a section dropped on
    /// a notebook page (HUNT-404).
    func testATableWiderThanTheColumnIsDrawnSmallerToFitIt() async throws {
        let headers = ["Electroencephalography", "Magnetoencephalography", "Photoplethysmography", "Electrocardiography",
                       "Electromyography", "Ballistocardiography", "Phonocardiography"]
        let table = "| " + headers.joined(separator: " | ") + " |\n|" + String(repeating: " --- |", count: headers.count) + "\n| "
            + headers.map { _ in "Measured" }.joined(separator: " | ") + " |\n"
        let options = NotePDFOptions()
        let document = try await render("Before the table.\n\n" + table + "\nAfter the table.\n", options: options)
        attachPages(of: document, named: "A table wider than the column")
        let page = try XCTUnwrap(document.page(at: 0))
        let pageText = try XCTUnwrap(page.string)
        for header in headers { XCTAssertTrue(pageText.contains(header), "\(header) is printed on the first page") }
        for header in [headers[0], headers[headers.count - 1]] {
            let selection = try XCTUnwrap(document.findString(header, withOptions: []).first)
            let bounds = selection.bounds(for: page)
            XCTAssertGreaterThanOrEqual(bounds.minX, options.contentRect.minX - 1, "\(header) starts inside the column")
            XCTAssertLessThanOrEqual(bounds.maxX, options.contentRect.maxX + 1, "\(header) ends inside the column")
        }
        // Text that fits keeps its size.
        let paragraph = try XCTUnwrap(document.findString("Before the table.", withOptions: []).first).bounds(for: page)
        let header = try XCTUnwrap(document.findString(headers[0], withOptions: []).first).bounds(for: page)
        XCTAssertLessThan(header.height, paragraph.height * 0.9, "The table is drawn smaller than the text around it")
    }

    /// In a callout or an embedded note, a text cut at a page's end was gone on with somewhere else when a table too wide for
    /// the column came after it, and what was in between was on no page.
    func testATextGoesOnWhereItWasCutWhenATooWideTableFollowsInTheSameCallout() async throws {
        let sentences = (1...500).map { number in "Sentence \(number) of a text." }
        let headers = (1...9).map { number in "Photoplethysmography\(number)" }
        let table = ["| " + headers.joined(separator: " | ") + " |", "|" + String(repeating: " --- |", count: headers.count),
                     "| " + headers.map { _ in "Measured" }.joined(separator: " | ") + " |"]
        let callout = ["> [!note] Long", "> " + sentences.joined(separator: " "), ">"] + table.map { line in "> " + line } + [">", "> The end."]
        var options = NotePDFOptions()
        options.pageSize = .a5
        let document = try await render(callout.joined(separator: "\n"), options: options)
        attachPages(of: document, named: "A cut text before a wide table")
        let contentBounds = CGRect(origin: .zero, size: options.pagePointSize).insetBy(dx: options.margins.points, dy: options.margins.points)
        // What a page's band cuts away is outside its text's place, and still in the page's own text.
        let shownText = (0..<document.pageCount).compactMap { pageIndex in document.page(at: pageIndex)?.selection(for: contentBounds)?.string }
            .joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
        let missing = (sentences + headers + ["The end."]).filter { text in !shownText.contains(text) }
        XCTAssertEqual(missing, [], "Every sentence is on a page.")
    }

    /// The places a very tall block can be cut were looked for in a smaller picture of it, whose lines stood elsewhere: a line of
    /// a long table in a callout was cut in half, its upper half on one page and its lower half on the next.
    func testATableOfManyPagesInACalloutIsCutBetweenItsLines() async throws {
        let rows = (1...130).map { number in
            "> | " + (1...4).map { word in "Left\(number)x\(word)" }.joined(separator: " ") + " | " + (1...26).map { word in "Right\(number)x\(word)" }.joined(separator: " ") + " |"
        }
        var options = NotePDFOptions()
        options.pageSize = .a4
        options.includesFileNameAsTitle = false
        let document = try await render((["> [!note] Long", "> | Left | Right |", "> | --- | --- |"] + rows).joined(separator: "\n"), options: options)
        XCTAssertGreaterThan(CGFloat(document.pageCount - 1) * options.layoutPageHeight, 8_192, "The table is taller than one picture of it can be: the test tests nothing otherwise.")
        var pagesByWord: [String: Int] = [:]
        for text in pageTexts(document) {
            for match in text.matches(of: /(?:Left|Right)\d+x\d+/) { pagesByWord[String(match.output), default: 0] += 1 }
        }
        XCTAssertEqual(pagesByWord.count, 130 * 30, "Every word is on a page.")
        XCTAssertEqual(pagesByWord.filter { _, count in count > 1 }.keys.sorted(), [], "A line cut in half is on two pages.")
    }

    /// An outline whose first item holds most of its lines went to the next page whole, and left the page above it empty.
    func testAnOutlineItemBeginsOnThePageOfTheTextAboveIt() async throws {
        let paragraphs = (1...10).map { number in "Paragraph \(number)." }
        let nestedItems = (1...16).map { number in "  - Nested\(number)x" }
        var options = NotePDFOptions()
        options.pageSize = .a5
        let document = try await render((paragraphs + [(["- Outline"] + nestedItems + ["- The end."]).joined(separator: "\n")]).joined(separator: "\n\n"), options: options)
        let texts = pageTexts(document)
        XCTAssertEqual(texts.count, 2)
        XCTAssertTrue(texts[0].contains("Outline"), "The item begins below the paragraphs.")
        for number in 1...16 { XCTAssertEqual(texts.count { text in text.contains("Nested\(number)x") }, 1, "Item \(number) is on one page.") }
    }

    /// A callout as wide as the table in it drew its picture that wide too, taller than the room kept for it: its box began above
    /// its place, over the text before it.
    func testACalloutOfAPictureAndAWideTableStaysBelowTheTextBeforeIt() async throws {
        try writePhoto("Photo.png", width: 300, height: 200, hue: 0.6)
        let headers = (1...9).map { number in "Photoplethysmography\(number)" }
        let callout = ["> [!note] Measured", "> ![[Photo.png]]", ">", "> | " + headers.joined(separator: " | ") + " |",
                       "> |" + String(repeating: " --- |", count: headers.count), "> | " + headers.map { _ in "Value" }.joined(separator: " | ") + " |"]
        let document = try await render("Above the callout.\n\n" + callout.joined(separator: "\n"))
        attachPages(of: document, named: "A picture and a wide table in a callout")
        let above = try XCTUnwrap(document.findString("Above the callout.", withOptions: []).first)
        let title = try XCTUnwrap(document.findString("Measured", withOptions: []).first)
        let page = try XCTUnwrap(above.pages.first)
        XCTAssertEqual(title.pages.first, page)
        XCTAssertLessThan(title.bounds(for: page).maxY, above.bounds(for: page).minY, "The callout begins below the text.")
    }

    /// A code block or list in a callout went to the next page whole, and up to a page before it stayed empty.
    func testACodeBlockInACalloutBeginsOnThePageOfTheTextAboveIt() async throws {
        let codeLines = (1...30).map { number in "let value\(number)x = \(number)" }
        let above = (1...7).map { number in "Paragraph \(number)." }
        let callout = ["> [!tip] Code", "> Text above.", ">", "> ```swift"] + codeLines.map { line in "> " + line } + ["> ```", ">", "> The end."]
        var options = NotePDFOptions()
        options.pageSize = .a5
        let document = try await render(above.joined(separator: "\n\n") + "\n\n" + callout.joined(separator: "\n"), options: options)
        attachPages(of: document, named: "Code in a callout")
        let contentBounds = CGRect(origin: .zero, size: options.pagePointSize).insetBy(dx: options.margins.points, dy: options.margins.points)
        // What a page's band cuts away is outside its text's place, and still in the page's own text.
        let shownTexts = (0..<document.pageCount).map { pageIndex in document.page(at: pageIndex)?.selection(for: contentBounds)?.string ?? "" }
        let firstPageWithCode = try XCTUnwrap(shownTexts.firstIndex { text in text.contains("let value1x") })
        XCTAssertTrue(shownTexts[firstPageWithCode].contains("Text above."), "The code begins below the callout's text.")
        XCTAssertFalse(shownTexts[firstPageWithCode].contains("The end."), "It does not fit the page: the test tests nothing otherwise.")
        for line in codeLines {
            XCTAssertEqual(shownTexts.count { text in text.contains(line) }, 1, "“\(line)” is on one page.")
        }
        XCTAssertTrue(try XCTUnwrap(shownTexts.last).contains("The end."))
    }

    /// A line of seven phone screenshots side by side is taller than a page and is cut between its rows of
    /// pictures. It started on a page of its own, so a section dropped on a notebook page, which shows only the
    /// first page of the section drawn on an A5 page, showed its heading and none of its pictures, and the first
    /// page of a PDF was empty below the text (HUNT-408).
    func testALineOfPicturesTallerThanAPageStartsBelowTheTextBeforeIt() async throws {
        let names = (1...7).map { number in "Screenshot \(number).png" }
        for (offset, name) in names.enumerated() { try writePhoto(name, width: 300, height: 650, hue: CGFloat(offset) / 7) }
        let text = "# Screenshots\n\nBefore the pictures.\n\n" + names.map { name in "![[\(name)|180]]" }.joined(separator: " ") + "\n\nAfter.\n"
        let sectionPDF = try await NotePDFRenderer(source: try source(text), options: SectionPictureRendering.options).render(pageLimit: 1) { _ in }
        let firstPage = try XCTUnwrap(PDFDocument(data: sectionPDF.data)?.page(at: 0))
        let picture = try XCTUnwrap(SectionPictureRendering.croppedPicture(of: firstPage, pixelsPerPoint: 3))
        XCTAssertGreaterThan(CGFloat(picture.height) / 3, 250, "The first page shows the first row of pictures below the text, not only the text")
    }

    /// A section of a line of seven screenshots and seven full-width photos under it, as reported: its picture
    /// showed only what the first A5 page held. It is now drawn on one page as tall as the whole section, with
    /// nothing cut between pages, and with fewer pixels per point when it would hold too many (HUNT-409).
    func testASectionIsDrawnWholeOnOnePageAsTallAsIt() async throws {
        let screenshots = (1...7).map { number in "Screenshot \(number).png" }
        let photos = (1...7).map { number in "Photo \(number).png" }
        for (offset, name) in screenshots.enumerated() { try writePhoto(name, width: 300, height: 650, hue: CGFloat(offset) / 7) }
        for (offset, name) in photos.enumerated() { try writePhoto(name, width: 800, height: 600, hue: CGFloat(offset) / 7) }
        let text = "# Trip\n\nBefore the pictures.\n\n" + screenshots.map { name in "![[\(name)|180]]" }.joined(separator: " ")
            + "\n\n" + photos.map { name in "![[\(name)]]" }.joined(separator: "\n") + "\n\nThe end of the section.\n"
        let options = SectionPictureRendering.options
        let pdf = try await NotePDFRenderer(source: try source(text), options: options).renderOnOnePage { _ in }
        let document = try XCTUnwrap(PDFDocument(data: pdf.data))
        XCTAssertEqual(document.pageCount, 1)
        let page = try XCTUnwrap(document.page(at: 0))
        let pageBox = page.bounds(for: .mediaBox)
        XCTAssertEqual(pageBox.width, options.pagePointSize.width, accuracy: 0.5, "An A5 page's width")
        XCTAssertGreaterThan(pageBox.height, options.pagePointSize.height * 3, "As tall as seven photos, several A5 pages")
        let first = try XCTUnwrap(document.findString("Before the pictures.", withOptions: []).first).bounds(for: page)
        let last = try XCTUnwrap(document.findString("The end of the section.", withOptions: []).first).bounds(for: page)
        XCTAssertGreaterThan(first.minY, last.maxY, "The section's first line above its last, on the same page")
        XCTAssertGreaterThan(last.minY, 0, "The last line is on the page")
        XCTAssertLessThan(last.minY, options.contentRect.minY + 40, "The page ends below the last line, without a blank page's worth of paper")

        let pixelsPerPoint = SectionPictureRendering.pixelsPerPoint(ofPageSize: pageBox.size)
        XCTAssertLessThanOrEqual(pageBox.width * pageBox.height * pixelsPerPoint * pixelsPerPoint, SectionPictureRendering.maximumPixelCount + 1)
        let picture = try XCTUnwrap(SectionPictureRendering.croppedPicture(of: page, pixelsPerPoint: pixelsPerPoint))
        XCTAssertEqual(CGFloat(picture.width) / pixelsPerPoint, options.pagePointSize.width, accuracy: 1)
        XCTAssertGreaterThan(CGFloat(picture.height) / pixelsPerPoint, pageBox.height - 2 * options.margins.points - 1, "The picture holds the whole section")
        // Shown at most 90% of a page's height, it has no more pixels than that shows, and no transparency, which a PDF
        // keeps as a mask of its own: this section was 1,259 by 10,037 pixels with a mask, and is 451 by 3,567 (#414).
        XCTAssertLessThanOrEqual(CGFloat(picture.height), SectionPictureRendering.maximumPixelHeight + 1)
        XCTAssertTrue([CGImageAlphaInfo.noneSkipLast, .noneSkipFirst, .none].contains(picture.alphaInfo), "\(picture.alphaInfo.rawValue)")
        let pngData = try ImageEncoding.pngData(from: picture)
        let encoded = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil).flatMap { source in CGImageSourceCopyPropertiesAtIndex(source, 0, nil) } as? [CFString: Any])
        XCTAssertNotEqual(encoded[kCGImagePropertyHasAlpha] as? Bool, true, "The PNG holds no alpha channel")
        // A picture for a person to look at, when `GRAPHITE_SNAPSHOT_DIRECTORY` names a folder.
        if let directory = ProcessInfo.processInfo.environment["GRAPHITE_SNAPSHOT_DIRECTORY"] {
            try ImageEncoding.pngData(from: picture).write(to: URL(fileURLWithPath: directory).appendingPathComponent("section-whole-trip.png"))
        }
    }

    /// A picture whose rows of pixels all differ, as a photo's do: rows that repeat read as a gap between lines.
    private func writePhoto(_ name: String, width: Int, height: Int, hue: CGFloat) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for row in 0..<height {
            context.setFillColor(CGColor(red: hue, green: 0.3 + 0.4 * CGFloat(row % 97) / 97, blue: 1 - hue, alpha: 1))
            context.fill(CGRect(x: 0, y: row, width: width, height: 1))
        }
        try vault.writeFile(name, data: try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())))
    }

    func testThePDFIsLightInDarkModeAndTheNoteIsNotChanged() async throws {
        let notePath = "Signals.md"
        try vault.writeFile(notePath, text: Self.sampleNote)
        let attributesBefore = try FileManager.default.attributesOfItem(atPath: vault.location(of: notePath).path)
        let filesBefore = try FileManager.default.contentsOfDirectory(atPath: vault.root.path)
        let document = try await withDarkAppearance { try await self.render(Self.sampleNote) }
        let page = try XCTUnwrap(document.page(at: 0))
        let picture = page.thumbnail(of: page.bounds(for: .cropBox).size, for: .cropBox)
        let brightness = try XCTUnwrap(PictureBrightness(picture))
        XCTAssertGreaterThan(brightness.averageLuminance, 0.85, "A white page.")
        XCTAssertLessThan(brightness.darkestLuminance, 0.25, "Dark text.")
        XCTAssertEqual(try vault.readText(at: notePath), Self.sampleNote)
        let attributesAfter = try FileManager.default.attributesOfItem(atPath: vault.location(of: notePath).path)
        XCTAssertEqual(attributesAfter[.modificationDate] as? Date, attributesBefore[.modificationDate] as? Date)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.root.path), filesBefore, "Nothing is written into the vault.")
    }

    func testPropertiesArePrintedOnlyWhenAskedFor() async throws {
        let note = "---\ncourse: EE-330 Digital IC Design\n---\n# Lecture\n\nBody text.\n"
        let withoutProperties = pageTexts(try await render(note)).joined()
        XCTAssertFalse(withoutProperties.contains("EE-330 Digital IC Design"), "Left out by default, as in Obsidian.")
        XCTAssertTrue(withoutProperties.contains("Body text."))
        var options = NotePDFOptions()
        options.includesProperties = true
        let withPropertiesDocument = try await render(note, options: options)
        let withProperties = pageTexts(withPropertiesDocument).joined()
        XCTAssertTrue(withProperties.contains("EE-330 Digital IC Design"), withProperties)
        XCTAssertTrue(withProperties.contains("Body text."), "The text after the properties is printed too.")
    }

    func testCancellingStopsTheExportWithoutAResult() async throws {
        let note = (1...400).map { number in "Paragraph \(number)." }.joined(separator: "\n\n")
        let renderer = NotePDFRenderer(source: try source(note), options: NotePDFOptions())
        let task = Task { try await renderer.render { _ in } }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("A cancelled export gives no PDF.")
        } catch is CancellationError {
        }
    }

    /// A block is drawn again and again until it holds its size, once to be measured and once more where it was drawn; its drawing
    /// is kept for the page now, up to a limit and no longer than its page.
    func testABlocksDrawingIsKeptFromMeasuringToItsPageAndThePagesAreTheSame() async throws {
        try writeFigure()
        let longParagraph = String(repeating: "A signal that is sampled too slowly folds back. ", count: 120)
        let note = Array(repeating: Self.sampleNote + "\n\n" + longParagraph, count: 4).joined(separator: "\n\n")
        func document(_ renderer: NotePDFRenderer) async throws -> PDFDocument {
            let pdf = try await renderer.render { _ in }
            XCTAssertEqual(renderer.keptDrawingCount, 0, "Nothing is kept once the pages are drawn.")
            return try XCTUnwrap(PDFDocument(data: pdf.data))
        }
        let keeping = NotePDFRenderer(source: try source(note), options: NotePDFOptions())
        let limited = NotePDFRenderer(source: try source(note), options: NotePDFOptions(), maximumKeptDrawings: 5)
        let notKeeping = NotePDFRenderer(source: try source(note), options: NotePDFOptions(), maximumKeptDrawings: 0)
        let expected = try await document(notKeeping)
        XCTAssertGreaterThan(expected.pageCount, 4)
        for renderer in [keeping, limited] {
            let drawn = try await document(renderer)
            XCTAssertEqual(pageTexts(drawn), pageTexts(expected))
            for pageIndex in 0..<expected.pageCount {
                let pictures = try [drawn, expected].map { document in try pixels(of: try XCTUnwrap(document.page(at: pageIndex))) }
                XCTAssertEqual(pictures[0], pictures[1], "Page \(pageIndex + 1) looks the same.")
            }
        }
        XCTAssertLessThan(keeping.settlingCount, limited.settlingCount)
        XCTAssertLessThan(limited.settlingCount, notKeeping.settlingCount)
    }

    /// The page as it is drawn, at one pixel per point.
    private func pixels(of page: PDFPage) throws -> Data {
        let size = page.bounds(for: .mediaBox).size, width = Int(size.width), height = Int(size.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        page.draw(with: .mediaBox, to: context)
        return Data(bytes: try XCTUnwrap(context.data), count: width * 4 * height)
    }

    func testAPreviewDrawsOnlyTheFirstPages() async throws {
        let note = (1...200).map { number in "Paragraph \(number) of a long note." }.joined(separator: "\n\n")
        let preview = try await NotePDFRenderer(source: try source(note), options: NotePDFOptions()).render(pageLimit: 2) { _ in }
        XCTAssertEqual(preview.pageCount, 2)
    }

    func testABasePrintsItsCardsWithCoversGroupedAsOnScreen() async throws {
        try await writeRestaurants(count: 30)
        let note = Self.restaurantsBase(type: "cards", name: "By city", extra: "    image: note.cover")
        let document = try await render(note)
        let pages = pageTexts(document)
        let text = pages.joined(separator: "\n")
        XCTAssertGreaterThan(document.pageCount, 1, "Thirty cards with covers fill more than a page.")
        for expected in ["By city", "30 results", "Luzern", "Zürich", "Bern", "Cuisine 7", "After the base."] {
            XCTAssertTrue(text.contains(expected), "The PDF's text has “\(expected)”: \(text)")
        }
        XCTAssertFalse(text.contains("inFolder"), "The base is drawn, not its YAML.")
        for number in 1...30 {
            XCTAssertEqual(try occurrences(of: "Restaurant \(number)", in: text), 1, "Each card printed once, never cut between pages: Restaurant \(number)")
        }
        // The grouping heading counts all of its group's cards, also on a page that shows only some of them.
        for city in ["Luzern", "Zürich", "Bern"] {
            XCTAssertFalse(text.matches(of: try Regex("\(city)\\s*10(?![0-9])")).isEmpty, "\(city)'s heading counts its 10 restaurants: \(text)")
            XCTAssertTrue(text.matches(of: try Regex("\(city)\\s*[0-9](?![0-9])")).isEmpty, "No heading counts only the cards on its page: \(text)")
        }
        let page = try XCTUnwrap(document.page(at: 0))
        let picture = page.thumbnail(of: page.bounds(for: .cropBox).size, for: .cropBox)
        let colours = try XCTUnwrap(PictureBrightness(picture))
        XCTAssertGreaterThan(colours.redFraction, 0.02, "The cards' red covers are drawn.")
        attachPages(of: document, named: "Base of cards")
    }

    func testABaseListAndTablePrintEveryRowOnceInOrder() async throws {
        try await writeRestaurants(count: 90)
        for type in ["list", "table"] {
            let document = try await render(Self.restaurantsBase(type: type, name: "All \(type)", extra: type == "list" ? "    markers: numbers" : ""))
            let pages = pageTexts(document)
            let text = pages.joined(separator: "\n")
            XCTAssertGreaterThan(document.pageCount, 1, "Ninety rows fill more than a page (\(type)).")
            XCTAssertTrue(text.contains("All \(type)"), text)
            XCTAssertFalse(text.contains("inFolder"), "The base is drawn, not its YAML (\(type)).")
            for number in 1...90 {
                XCTAssertEqual(try occurrences(of: "Restaurant \(number)", in: text), 1, "Printed once (\(type)): Restaurant \(number)")
            }
            if type == "table" {
                let pagesWithRows = pages.filter { page in page.contains("Restaurant ") }
                XCTAssertTrue(pagesWithRows.allSatisfy { page in page.contains("cuisine") }, "The header row is printed on every page of the table.")
            } else {
                XCTAssertTrue(text.contains("30."), "Numbers go on across pages to the group's last item.")
            }
            attachPages(of: document, named: "Base \(type)")
        }
    }


    /// Restaurants in three cities, each with the same red cover, and a base of them.
    private func writeRestaurants(count: Int) async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        try vault.writeFile("Cover.png", data: try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())))
        let cities = ["Luzern", "Zürich", "Bern"]
        for number in 1...count {
            try vault.writeFile("Restaurants/Restaurant \(number).md",
                                text: "---\ncity: \(cities[number % 3])\ncuisine: Cuisine \(number)\ncover: \"[[Cover.png]]\"\n---\nA restaurant.\n")
        }
        _ = try await index.reconcile(root: vault.root)
    }

    private static func restaurantsBase(type: String, name: String, extra: String = "") -> String {
        """
        # Restaurants

        ```base
        filters:
          and:
            - file.inFolder("Restaurants")
        views:
          - type: \(type)
            name: \(name)
            groupBy:
              property: city
              direction: ASC
            order:
              - file.name
              - cuisine
        \(extra)
        ```

        After the base.
        """
    }

    /// How often `name` is printed, not counting longer names it begins ("Restaurant 1" in "Restaurant 12").
    private func occurrences(of name: String, in text: String) throws -> Int {
        text.matches(of: try Regex(NSRegularExpression.escapedPattern(for: name) + "(?![0-9])")).count
    }

    // MARK: Helpers

    private func withDarkAppearance<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        #if os(macOS)
        let previous = NSApplication.shared.appearance
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        defer { NSApplication.shared.appearance = previous }
        #endif
        return try await work()
    }

    private func attachPages(of document: PDFDocument, named name: String) {
        let attachment = XCTAttachment(data: document.dataRepresentation() ?? Data(), uniformTypeIdentifier: "com.adobe.pdf")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// How light a picture is, from its pixels.
private struct PictureBrightness {
    let averageLuminance: Double
    let darkestLuminance: Double
    /// The share of pixels that are strongly red.
    let redFraction: Double

    #if os(macOS)
    init?(_ picture: NSImage) {
        guard let image = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        self.init(image)
    }
    #else
    init?(_ picture: UIImage) {
        guard let image = picture.cgImage else { return nil }
        self.init(image)
    }
    #endif

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw, width > 0, height > 0 else { return nil }
        var total = 0.0
        var darkest = 1.0
        var redCount = 0
        for pixelIndex in 0..<(width * height) {
            let offset = pixelIndex * 4
            if pixels[offset] > 180, pixels[offset + 1] < 90, pixels[offset + 2] < 90 { redCount += 1 }
            let luminance = (0.2126 * Double(pixels[offset]) + 0.7152 * Double(pixels[offset + 1]) + 0.0722 * Double(pixels[offset + 2])) / 255
            total += luminance
            darkest = min(darkest, luminance)
        }
        averageLuminance = total / Double(width * height)
        darkestLuminance = darkest
        redFraction = Double(redCount) / Double(width * height)
    }
}
