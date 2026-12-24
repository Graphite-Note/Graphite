/**
 * File: NoteSlideViewRenderingTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Slides of a presented note drawn as the screen draws them and read back from the pictures: text,
 *              display math, a Mermaid diagram and an image, light and dark, a slide a little too tall drawn
 *              smaller to fit, and one far too tall shown at full size a part at a time. With GRAPHITE_SLIDE_PICTURES set to
 *              a folder, the pictures are also written there to look at.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteSlideViewRenderingTests: XCTestCase {
    private var vault: TemporaryVault!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "NoteSlideRenderingVault", for: self)
        index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
    }

    override func tearDown() async throws {
        index = nil
        try? FileManager.default.removeItem(at: vault.cacheDirectory) // Best-effort removal of a temporary folder.
    }

    /// A short lecture of four slides: text, a formula, a diagram, and a picture.
    private static let lecture = """
    # Sampling a signal

    A continuous signal is read every **T** seconds, at the sampling rate $f_s = 1/T$.

    - Too slow, and high frequencies fold over
    - Fast enough, and nothing is lost

    ---

    ## Nyquist

    $$
    f_s > 2 f_{max}
    $$

    ---

    ```mermaid
    flowchart LR
        Signal --> Sampler --> Quantizer --> Bits
    ```

    ---

    ![[Spectrum.png]]

    """

    private func builtSlides(of text: String) async throws -> NotePresentation {
        let path = try VaultPath("Sampling.md")
        _ = try vault.writeFile(path.rawValue, text: text)
        let source = NotePresentationSource(text: text, path: path, vault: try XCTUnwrap(ReadingVault(vault.root, index)), configuration: ReadingConfiguration())
        let presentation = NotePresentation.started(from: source, clock: ManualClock(),
                                                    pencil: PresentationPencilChoices(tool: .laser, inkColor: .red, laserStyle: .dot))
        try await waitUntil("every slide is built") {
            presentation.slides.allSatisfy { content in if case .built = content { true } else { false } }
        }
        return presentation
    }

    /// A blue picture, as a drawing or a figure would be.
    private func writePicture(named name: String = "Spectrum.png", width: Int = 480, height: Int = 240) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.05, green: 0.1, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        _ = try vault.writeFile(name, data: try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage())))
    }

    /// The slide drawn at the canvas's size until its drawing stops changing (Textual and the fit settle over
    /// several drawings).
    private func picture(of content: PresentedSlideContent, root: URL, colorScheme: ColorScheme, part: Int = 0,
                         recordParts: ((SlideParts) -> Void)? = nil) async throws -> SlidePicture {
        let renderer = renderer(of: content, root: root, colorScheme: colorScheme, part: part, recordParts: recordParts)
        var previous: SlidePicture?
        for drawing in 1...40 {
            let image = try XCTUnwrap(renderer.cgImage)
            let picture = try XCTUnwrap(SlidePicture(image))
            if drawing >= 6, let previous, previous.inkBounds == picture.inkBounds { return picture }
            previous = picture
            await Task.yield()
        }
        return try XCTUnwrap(previous)
    }

    private func renderer(of content: PresentedSlideContent, root: URL, colorScheme: ColorScheme, part: Int = 0,
                          recordParts: ((SlideParts) -> Void)? = nil) -> ImageRenderer<some View> {
        let appearance = PresentationAppearance(noteTheme: nil, typography: .standard, codeColorTheme: .obsidian, accent: .blue, colorScheme: colorScheme)
        let canvasSize = NotePresentation.canvasSize
        let renderer = ImageRenderer(content: NoteSlideView(content: content, root: root, part: part, recordParts: recordParts)
            .frame(width: canvasSize.width, height: canvasSize.height)
            .presentationEnvironment(appearance))
        renderer.proposedSize = ProposedViewSize(canvasSize)
        renderer.scale = 1
        return renderer
    }

    private func keep(_ picture: SlidePicture, named name: String) throws {
        let data = try ImageEncoding.pngData(from: picture.image)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["GRAPHITE_SLIDE_PICTURES"] {
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
    }

    func testTheSlidesDrawTheirTextMathDiagramAndPictureInLightAndDark() async throws {
        try writePicture()
        let presentation = try await builtSlides(of: Self.lecture)
        XCTAssertEqual(presentation.slides.count, 4)
        for colorScheme in [ColorScheme.light, .dark] {
            let name = colorScheme == .dark ? "dark" : "light"
            var pictures: [SlidePicture] = []
            for (slideIndex, content) in presentation.slides.enumerated() {
                let picture = try await picture(of: content, root: vault.root, colorScheme: colorScheme)
                try keep(picture, named: "Slide \(slideIndex + 1) \(name)")
                pictures.append(picture)
            }
            for (slideIndex, picture) in pictures.enumerated() {
                let ink = try XCTUnwrap(picture.inkBounds, "Slide \(slideIndex + 1) (\(name)) draws something.")
                XCTAssertGreaterThanOrEqual(ink.minX, NoteSlideCanvas.horizontalMargin - 2, "Inside the margins: \(ink)")
                XCTAssertLessThanOrEqual(ink.maxY, NotePresentation.canvasSize.height - NoteSlideCanvas.verticalMargin + 2, "Nothing cut off: \(ink)")
            }
            XCTAssertEqual(pictures[0].isDarkBackground, colorScheme == .dark, "The slide follows the app's appearance.")
            // The text slide is centred on the canvas, not drawn from its top.
            let textInk = try XCTUnwrap(pictures[0].inkBounds)
            XCTAssertEqual(textInk.midY, NotePresentation.canvasSize.height / 2, accuracy: 60, "\(textInk)")
            XCTAssertGreaterThan(try XCTUnwrap(pictures[1].inkBounds).width, 120, "The formula is drawn, not left as text.")
            XCTAssertGreaterThan(try XCTUnwrap(pictures[2].inkBounds).width, 400, "The diagram's four boxes are drawn in a row.")
            XCTAssertGreaterThan(pictures[3].blueFraction, 0.05, "The picture is drawn.")
        }
    }

    func testASlideALittleTooTallIsDrawnSmallerToFitTheScreen() async throws {
        let lines = (1...12).map { number in "Line \(number) of a slide a little too long for one screen." }
        let presentation = try await builtSlides(of: lines.joined(separator: "\n\n") + "\n")
        var recorded: SlideParts?
        let picture = try await picture(of: try XCTUnwrap(presentation.currentSlide), root: vault.root, colorScheme: .light,
                                        recordParts: { parts in recorded = parts })
        try keep(picture, named: "Slide a little too tall")
        let parts = try XCTUnwrap(recorded)
        XCTAssertGreaterThan(parts.contentHeight, NoteSlideCanvas.columnHeight, "Twelve lines are taller than the column.")
        XCTAssertEqual(parts.count, 1, "Drawn smaller, in one part: \(parts)")
        let ink = try XCTUnwrap(picture.inkBounds)
        XCTAssertGreaterThanOrEqual(ink.minY, NoteSlideCanvas.verticalMargin - 2, "The first line is on the slide: \(ink)")
        XCTAssertLessThanOrEqual(ink.maxY, NotePresentation.canvasSize.height - NoteSlideCanvas.verticalMargin + 2, "The last line is too: \(ink)")
        XCTAssertGreaterThan(ink.height, NoteSlideCanvas.columnHeight * 0.85, "Shrunk to fill the column, not further: \(ink)")
    }

    /// A photo held upright, as wide as the slide, was more than twice as high as it and was shown in three pieces.
    func testAnUprightPictureUnderATitleIsShownWholeOnItsSlide() async throws {
        try writePicture(named: "Tower.png", width: 300, height: 400)
        // Decoded beforehand, so every drawing of the slide has it.
        _ = try await ReadingImageCache.shared.thumbnail(for: vault.root.appendingPathComponent("Tower.png"), kind: .block,
                                                         displayPixelWidth: Int(NotePresentation.canvasSize.width - 2 * NoteSlideCanvas.horizontalMargin))
        let presentation = try await builtSlides(of: "# The tower\n\n![[Tower.png]]\n")
        var recorded: SlideParts?
        let picture = try await picture(of: try XCTUnwrap(presentation.currentSlide), root: vault.root, colorScheme: .light,
                                        recordParts: { parts in recorded = parts })
        try keep(picture, named: "Upright picture")
        XCTAssertEqual(try XCTUnwrap(recorded).count, 1, "One part: \(String(describing: recorded))")
        XCTAssertGreaterThan(picture.blueFraction, 0.1, "The picture is drawn.")
        let ink = try XCTUnwrap(picture.inkBounds)
        XCTAssertLessThanOrEqual(ink.maxY, NotePresentation.canvasSize.height - NoteSlideCanvas.verticalMargin + 2, "Its foot is on the slide: \(ink)")
    }

    /// A table of many columns ran past the slide's right edge, and nothing on a slide scrolls: its last columns could
    /// not be seen. It is drawn smaller, as in Export to PDF, and the title over it at its own size.
    func testATableTooWideForTheSlideIsDrawnSmallerWithItsLastColumn() async throws {
        let columnCount = 18
        func row(_ cells: (Int) -> String) -> String { "| " + (1...columnCount).map(cells).joined(separator: " | ") + " |\n" }
        let table = row { column in "Column\(column)" } + row { _ in "---" }
            + row { column in column == columnCount ? "<span style=\"color:#1020ee\">█████</span>" : "Value\(column)" }
        let presentation = try await builtSlides(of: "# The table\n\n" + table)
        let picture = try await picture(of: try XCTUnwrap(presentation.currentSlide), root: vault.root, colorScheme: .light)
        try keep(picture, named: "Wide table")
        XCTAssertGreaterThan(picture.blueFraction, 0, "The last column is on the slide.")
        let ink = try XCTUnwrap(picture.inkBounds)
        XCTAssertLessThanOrEqual(ink.maxX, NotePresentation.canvasSize.width - NoteSlideCanvas.horizontalMargin + 2, "Inside the margins: \(ink)")
    }

    /// The paragraphs beside a wide table were drawn as small as the table, too small to read.
    func testTheTextBesideAWideTableKeepsItsSize() async throws {
        let columnCount = 18
        func row(_ cells: (Int) -> String) -> String { "| " + (1...columnCount).map(cells).joined(separator: " | ") + " |\n" }
        let text = "<span style=\"color:#1020ee\">█████</span> before the table\n\n"
        let table = row { column in "Column\(column)" } + row { _ in "---" } + row { column in "Value\(column)" }
        let withoutTable = try await builtSlides(of: text + "After\n"), withTable = try await builtSlides(of: text + table + "\nAfter\n")
        let alone = try await picture(of: try XCTUnwrap(withoutTable.currentSlide), root: vault.root, colorScheme: .light)
        let beside = try await picture(of: try XCTUnwrap(withTable.currentSlide), root: vault.root, colorScheme: .light)
        try keep(beside, named: "Text beside a wide table")
        XCTAssertGreaterThan(alone.blueFraction, 0)
        XCTAssertEqual(beside.blueFraction, alone.blueFraction, accuracy: alone.blueFraction * 0.05)
    }

    /// An upright page of a PDF was shown in the viewer of a note, bar and buttons included: taller than the slide, so in parts.
    func testAnUprightPageOfAPDFIsShownWhole() async throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(vault.root.appendingPathComponent("Paper.pdf") as CFURL, mediaBox: &mediaBox, nil))
        for _ in 1...2 {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(red: 0.06, green: 0.12, blue: 0.93, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 595, height: 30))
            context.fill(CGRect(x: 0, y: 812, width: 595, height: 30))
            context.endPDFPage()
        }
        context.closePDF()
        let presentation = try await builtSlides(of: "![[Paper.pdf#page=2]]")
        var recorded: SlideParts?
        let renderer = renderer(of: try XCTUnwrap(presentation.currentSlide), root: vault.root, colorScheme: .light,
                                recordParts: { parts in recorded = parts })
        var drawnPicture: SlidePicture?
        try await waitUntil("the page is read") {
            drawnPicture = renderer.cgImage.flatMap(SlidePicture.init)
            return (drawnPicture?.blueFraction ?? 0) > 0
        }
        let picture = try XCTUnwrap(drawnPicture)
        try keep(picture, named: "Upright PDF page")
        XCTAssertEqual(recorded?.count, 1, "On one slide.")
        let ink = try XCTUnwrap(picture.inkBounds)
        XCTAssertEqual(ink.height, NoteSlideCanvas.columnHeight, accuracy: 4, "From the page's top edge to its bottom one: \(ink)")
        XCTAssertEqual(ink.width, NoteSlideCanvas.columnHeight * 595 / 842, accuracy: 4, "In its shape, with no bar over it: \(ink)")
    }

    /// A slide of a PDF page after another one showed the page of the slide before it until its own was read.
    func testAPDFPageDoesNotShowThePageOfTheSlideBeforeIt() async throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(vault.root.appendingPathComponent("Paper.pdf") as CFURL, mediaBox: &mediaBox, nil))
        for color in [CGColor(red: 0.06, green: 0.12, blue: 0.93, alpha: 1), CGColor(gray: 0.5, alpha: 1)] {
            context.beginPDFPage(nil)
            context.setFillColor(color)
            context.fill(mediaBox)
            context.endPDFPage()
        }
        context.closePDF()
        let presentation = try await builtSlides(of: "![[Paper.pdf#page=1]]\n\n---\n\n![[Paper.pdf#page=2]]\n\nText under the page.")
        let appearance = PresentationAppearance(noteTheme: nil, typography: .standard, codeColorTheme: .obsidian, accent: .blue, colorScheme: .light)
        let canvasSize = NotePresentation.canvasSize
        let renderer = ImageRenderer(content: AudienceSlideView(presentation: presentation).frame(width: canvasSize.width, height: canvasSize.height)
            .presentationEnvironment(appearance))
        renderer.proposedSize = ProposedViewSize(canvasSize)
        renderer.scale = 1
        var firstSlide: SlidePicture?
        try await waitUntil("the first page is read") {
            firstSlide = renderer.cgImage.flatMap(SlidePicture.init)
            return (firstSlide?.blueFraction ?? 0) > 0
        }
        presentation.move(.next)
        XCTAssertEqual(presentation.position.index, 1)
        var secondSlide: SlidePicture?
        try await waitUntil("the second slide is drawn, its page read or not") {
            secondSlide = renderer.cgImage.flatMap(SlidePicture.init)
            return secondSlide?.inkBounds != firstSlide?.inkBounds
        }
        XCTAssertEqual(secondSlide?.blueFraction, 0, "Nothing of the first page is left.")
    }

    /// A note with no separator, one long slide, as a recipe or a lecture written without slides in mind: it is
    /// no longer shrunk out of sight, but shown at a readable size a column at a time.
    func testASlideFarTooTallIsShownAPartAtATimeAtAReadableSize() async throws {
        let lines = (1...40).map { number in "Line \(number) of a slide far too long for one screen." }
        let presentation = try await builtSlides(of: lines.joined(separator: "\n\n") + "\n")
        let content = try XCTUnwrap(presentation.currentSlide)
        var recorded: SlideParts?
        let first = try await picture(of: content, root: vault.root, colorScheme: .light, recordParts: { parts in recorded = parts })
        let parts = try XCTUnwrap(recorded)
        XCTAssertEqual(parts.scale, 1, "Drawn at full size: \(parts)")
        XCTAssertGreaterThanOrEqual(parts.count, 3, "\(parts)")
        let last = try await picture(of: content, root: vault.root, colorScheme: .light, part: parts.count - 1)
        try keep(first, named: "Slide far too tall, first part")
        try keep(last, named: "Slide far too tall, last part")
        for (name, picture) in [("first", first), ("last", last)] {
            let ink = try XCTUnwrap(picture.inkBounds, "The \(name) part draws its lines.")
            XCTAssertGreaterThanOrEqual(ink.minY, NoteSlideCanvas.verticalMargin - 2, "The \(name) part stays in the column: \(ink)")
            XCTAssertLessThanOrEqual(ink.maxY, NotePresentation.canvasSize.height - NoteSlideCanvas.verticalMargin + 2, "\(name): \(ink)")
            XCTAssertGreaterThan(ink.height, NoteSlideCanvas.columnHeight * 0.85, "The \(name) part fills the column: \(ink)")
        }
        XCTAssertEqual(try XCTUnwrap(first.inkBounds).minY, NoteSlideCanvas.verticalMargin, accuracy: 24, "The first part starts at the slide's first line.")
        XCTAssertEqual(try XCTUnwrap(first.inkBounds).minX, NoteSlideCanvas.horizontalMargin, accuracy: 8, "Full size, from the margin.")
        XCTAssertNotEqual(first.image.dataProvider?.data as Data?, last.image.dataProvider?.data as Data?, "The last part shows other lines.")
    }

    /// Two tall slides of the same height: the second one's parts were never recorded, so a move forward skipped them.
    func testASlideAsTallAsTheOneBeforeItIsShownInItsPartsToo() async throws {
        func slide(_ name: String) -> String { (1...40).map { number in "Line \(number) of \(name)." }.joined(separator: "\n\n") }
        let presentation = try await builtSlides(of: slide("one") + "\n\n---\n\n" + slide("two") + "\n")
        let appearance = PresentationAppearance(noteTheme: nil, typography: .standard, codeColorTheme: .obsidian, accent: .blue, colorScheme: .light)
        let canvasSize = NotePresentation.canvasSize
        let renderer = ImageRenderer(content: AudienceSlideView(presentation: presentation).frame(width: canvasSize.width, height: canvasSize.height)
            .presentationEnvironment(appearance))
        renderer.proposedSize = ProposedViewSize(canvasSize)
        renderer.scale = 1
        /// The parts of the shown slide, once the drawing has settled.
        func settledPartCount() async -> Int {
            for _ in 1...10 {
                _ = renderer.cgImage
                await Task.yield()
            }
            return presentation.partCount
        }
        let firstSlidePartCount = await settledPartCount()
        XCTAssertGreaterThan(firstSlidePartCount, 1)
        for _ in 0..<firstSlidePartCount { presentation.move(.next) }
        XCTAssertEqual(presentation.position.index, 1)
        let secondSlidePartCount = await settledPartCount()
        XCTAssertEqual(secondSlidePartCount, firstSlidePartCount)
        presentation.move(.next)
        XCTAssertEqual(presentation.shownPart, 1, "The second slide's next part, not past it.")
    }
}

/// A slide's picture, read for where something is drawn on its background and which colours it has.
private struct SlidePicture {
    let image: CGImage
    /// The rectangle, in the canvas's points from its top left, holding every pixel that differs from the
    /// background (the top left corner's colour); nil when nothing is drawn.
    let inkBounds: CGRect?
    let blueFraction: Double
    let isDarkBackground: Bool

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw, width > 0, height > 0 else { return nil }
        self.image = image
        let background = (Int(pixels[0]), Int(pixels[1]), Int(pixels[2]))
        isDarkBackground = background.0 + background.1 + background.2 < 3 * 100
        var minimumColumn = width, maximumColumn = -1, minimumRow = height, maximumRow = -1, blueCount = 0
        for row in 0..<height {
            for column in 0..<width {
                let offset = (row * width + column) * 4
                let red = Int(pixels[offset]), green = Int(pixels[offset + 1]), blue = Int(pixels[offset + 2])
                if blue > 180, red < 90, green < 90 { blueCount += 1 }
                guard abs(red - background.0) + abs(green - background.1) + abs(blue - background.2) > 60 else { continue }
                minimumColumn = min(minimumColumn, column); maximumColumn = max(maximumColumn, column)
                minimumRow = min(minimumRow, row); maximumRow = max(maximumRow, row)
            }
        }
        blueFraction = Double(blueCount) / Double(width * height)
        inkBounds = maximumColumn < 0 ? nil
            : CGRect(x: minimumColumn, y: minimumRow, width: maximumColumn - minimumColumn + 1, height: maximumRow - minimumRow + 1)
    }
}
