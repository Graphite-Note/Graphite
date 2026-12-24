/**
 * File: VaultFromRightToLeftTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Obsidian's "Right-to-left" setting wherever a note is shown: the reading view, a link's and a file's preview,
 *              a canvas card, a slide and the PDF start what has no letter from the right, and the note's properties and
 *              bases are laid out from the right with their first column kept in sight.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import PDFKit
import SwiftUI
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI
@testable import Textual

@MainActor
final class VaultFromRightToLeftTests: XCTestCase {
    private let width: CGFloat = 500
    private let root = URL(filePath: "/Right to left vault")
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    private func blocks(_ blocks: [RenderedBlock]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ReadingBlocksView(blocks: blocks, root: root, textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in }, updateProperties: nil)
        }
    }

    // MARK: Pictures

    /// Nil where nothing is drawn.
    private func columnsWithInk(in bitmap: NSBitmapImageRep) -> ClosedRange<CGFloat>? {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        func hasInk(_ column: Int) -> Bool {
            (0..<bitmap.pixelsHigh).contains { row in
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5 else { return false }
                return 0.3 * color.redComponent + 0.6 * color.greenComponent + 0.1 * color.blueComponent < 0.6
            }
        }
        guard let first = (0..<bitmap.pixelsWide).first(where: hasInk) else { return nil }
        return CGFloat(first) / scale...CGFloat((0..<bitmap.pixelsWide).last(where: hasInk) ?? first) / scale
    }

    /// From where to where `view` has something drawn, across `drawnWidth` of white paper.
    private func inkExtent(of view: some View, drawnWidth: CGFloat = 500) async throws -> ClosedRange<CGFloat> {
        let renderer = ImageRenderer(content: view.frame(width: drawnWidth, alignment: .leading).background(.white).environment(\.colorScheme, .light))
        renderer.scale = drawnWidth > 500 ? 0.5 : 1
        // Textual's texts are parsed in the first drawing and drawn in the next.
        for _ in 0..<4 {
            _ = renderer.cgImage
            await Task.yield()
        }
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        bitmap.size = CGSize(width: CGFloat(bitmap.pixelsWide) / renderer.scale, height: CGFloat(bitmap.pixelsHigh) / renderer.scale)
        return try XCTUnwrap(columnsWithInk(in: bitmap), "Nothing is drawn")
    }

    private func assertAtTheRight(_ extent: ClosedRange<CGFloat>, of drawnWidth: CGFloat = 500, _ message: String, line: UInt = #line) {
        XCTAssertGreaterThan(extent.lowerBound, drawnWidth / 2, message, line: line)
    }

    private func assertAtTheLeft(_ extent: ClosedRange<CGFloat>, of drawnWidth: CGFloat = 500, _ message: String, line: UInt = #line) {
        XCTAssertLessThan(extent.upperBound, drawnWidth / 2, message, line: line)
    }

    private func show(_ view: some View, size: CGSize) -> NSView {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let hostingView = NSHostingView(rootView: view)
        window.contentView = hostingView
        window.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
        window.showInvisibly()
        windows.append(window)
        hostingView.layoutSubtreeIfNeeded()
        return hostingView
    }

    private func descendants<Kind: NSView>(_ kind: Kind.Type, of view: NSView) -> [Kind] {
        view.subviews.flatMap { subview in ((subview as? Kind).map { found in [found] } ?? []) + descendants(kind, of: subview) }
    }

    /// The library's tiles and the tab overview's cards drew every note from the left.
    func testANotesPageInTheLibraryStartsFromTheVaultsSide() async throws {
        func extent(of block: NotePreviewSummary.Block, inVaultFrom side: LayoutDirection) async throws -> ClosedRange<CGFloat> {
            let summary = NotePreviewSummary(blocks: [block], firstPictureTarget: nil)
            return try await inkExtent(of: LibraryNotePage(summary: summary, picture: nil, displayScale: 1).environment(\.vaultSide, side))
        }
        let numbers: [NotePreviewSummary.Block] = [
            .heading(level: 1, text: "12"), .paragraph("123"), .listItem(marker: "•", depth: 1, text: "4"), .task(isDone: false, depth: 0, text: "5"), .quote("6")
        ]
        for block in numbers {
            assertAtTheLeft(try await extent(of: block, inVaultFrom: .leftToRight), "\(block)")
            assertAtTheRight(try await extent(of: block, inVaultFrom: .rightToLeft), "\(block)")
        }
        for side in [LayoutDirection.leftToRight, .rightToLeft] {
            assertAtTheLeft(try await extent(of: .paragraph("Text"), inVaultFrom: side), "A block starts from its first letter's side.")
            assertAtTheRight(try await extent(of: .paragraph("مرحبا"), inVaultFrom: side), "A block starts from its first letter's side.")
            assertAtTheLeft(try await extent(of: .code("1 + 2"), inVaultFrom: side), "Code runs from the left.")
        }
    }

    // MARK: The order of a text without letters

    private final class LayoutReceiver {
        var layoutCollection: (any TextLayoutCollection)?

        func receive(_ layoutCollection: any TextLayoutCollection) -> Color {
            (layoutCollection as? LiveTextLayoutCollection)?.resolvePlaces()
            self.layoutCollection = layoutCollection
            return .clear
        }
    }

    private func horizontalPlace(of word: String, inTextOf view: some View) throws -> CGFloat {
        let receiver = LayoutReceiver()
        let hostingView = NSHostingView(rootView: view.overlayTextLayoutCollection { layoutCollection in receiver.receive(layoutCollection) }.frame(width: width, alignment: .leading))
        hostingView.frame = CGRect(x: 0, y: 0, width: width, height: 300)
        hostingView.layoutSubtreeIfNeeded()
        let layoutCollection = try XCTUnwrap(receiver.layoutCollection)
        let ranges = layoutCollection.layouts.map { layout in (layout.attributedString.string as NSString).range(of: word) }
        let layoutIndex = try XCTUnwrap(ranges.firstIndex { range in range.location != NSNotFound }, "No text holds \(word)")
        let start = try XCTUnwrap(layoutCollection.position(at: layoutIndex, localCharacterIndex: ranges[layoutIndex].location))
        let end = try XCTUnwrap(layoutCollection.position(at: layoutIndex, localCharacterIndex: NSMaxRange(ranges[layoutIndex])))
        return layoutCollection.selectionRects(for: Textual.TextRange(start: start, end: end)).map(\.rect).reduce(CGRect.null) { union, rect in union.union(rect) }.midX
    }

    /// Obsidian and the editor draw `123 + 456` as `456 + 123` in such a vault.
    func testNumbersWithoutLettersReadFromTheRight() throws {
        let sum = blocks([.markdown(id: 1, text: "123 + 456")])
        XCTAssertGreaterThan(try horizontalPlace(of: "123", inTextOf: sum.laidOutFromTheRight(true)), try horizontalPlace(of: "456", inTextOf: sum.laidOutFromTheRight(true)))
        XCTAssertLessThan(try horizontalPlace(of: "123", inTextOf: sum.laidOutFromTheRight(false)), try horizontalPlace(of: "456", inTextOf: sum.laidOutFromTheRight(false)))
        let sentence = blocks([.markdown(id: 1, text: "Sum 123 + 456")])
        XCTAssertLessThan(try horizontalPlace(of: "123", inTextOf: sentence.laidOutFromTheRight(true)), try horizontalPlace(of: "456", inTextOf: sentence.laidOutFromTheRight(true)))
    }

    /// Edit View, a property's date and New are forms of the app's own: opened from a note laid out from the right they had
    /// their English labels at the right.
    func testAPanelOpenedFromANoteStartsFromTheLeft() {
        struct SideReader: View {
            @Environment(\.layoutDirection) private var layoutDirection
            @Environment(\.vaultSide) private var vaultSide
            let report: (LayoutDirection, LayoutDirection) -> Void
            var body: some View {
                report(layoutDirection, vaultSide)
                return Text("Name")
            }
        }
        var inNote: [LayoutDirection] = [], inPanel: [LayoutDirection] = []
        let views = VStack {
            SideReader { layout, vault in inNote = [layout, vault] }
            SideReader { layout, vault in inPanel = [layout, vault] }.laidOutAsAPanel()
        }
        let hostingView = NSHostingView(rootView: views.laidOutFromTheRight(true))
        hostingView.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
        hostingView.layoutSubtreeIfNeeded()
        XCTAssertEqual(inNote, [.rightToLeft, .rightToLeft])
        XCTAssertEqual(inPanel, [.leftToRight, .leftToRight])
    }

    func testATitlesFirstLetterDecidesItsSideAndTheVaultWithoutOne() {
        XCTAssertEqual(FirstLetterDirection(ofTitle: "2026", inVaultFromRightToLeft: true), .rightToLeft)
        XCTAssertEqual(FirstLetterDirection(ofTitle: "2026", inVaultFromRightToLeft: false), .leftToRight)
        XCTAssertEqual(FirstLetterDirection(ofTitle: "12 Plan", inVaultFromRightToLeft: true), .leftToRight)
        XCTAssertEqual(FirstLetterDirection(ofTitle: "12 خطة", inVaultFromRightToLeft: false), .rightToLeft)
    }

    // MARK: Everywhere a note is shown

    func testALinksPreviewAndAFilesPreviewStartFromTheVaultsSide() async throws {
        let block = RenderedBlock.transclusion(id: 1, path: try VaultPath("Note.md"), heading: nil, body: [.markdown(id: 2, text: "123")])
        for runsFromRightToLeft in [false, true] {
            let content = try XCTUnwrap(LinkPreviewContent(embedPreview: block, runsFromRightToLeft: runsFromRightToLeft))
            let card = LinkPreviewBlocks(content: content, root: root, textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in })
            let extent = try await inkExtent(of: card)
            if runsFromRightToLeft { assertAtTheRight(extent, "A link's preview") } else { assertAtTheLeft(extent, "A link's preview") }
        }
    }

    func testAPreviewReadsTheSettingOfItsVault() async throws {
        let reading = try await LinkPreviewTestVault.reading(for: self)
        var configuration = reading.configuration
        configuration.runsFromRightToLeft = true
        let readingFromTheRight = LinkPreviewReading(vault: reading.vault, configuration: configuration)
        let request = LinkPreviewRequest(target: "Other", isWiki: true, sourceNote: try VaultPath("Note.md"), anchor: .zero, trigger: .hover, source: .editor)
        let content = await reading.content(for: request), contentFromTheRight = await readingFromTheRight.content(for: request)
        XCTAssertEqual(content?.runsFromRightToLeft, false)
        XCTAssertEqual(contentFromTheRight?.runsFromRightToLeft, true)
        let filePreview = await TabFilePreview.content(of: try VaultPath("Other.md"), reading: readingFromTheRight)
        XCTAssertEqual(filePreview?.runsFromRightToLeft, true)
    }

    func testPaperAndSlidesReadTheSettingOfTheirVault() throws {
        let preferences = try IsolatedDeviceState.make(prefix: "VaultFromRightToLeftTests", for: self).preferences
        let settings = try ObsidianSettings(applicationConfigurationData: Data(#"{"rightToLeft": true}"#.utf8))
        XCTAssertTrue(ReadingConfiguration.paperAndSlides(vaultSettings: settings, preferences: GraphitePreferences(defaults: preferences)).runsFromRightToLeft)
        let settingsWithoutIt = try ObsidianSettings(applicationConfigurationData: Data("{}".utf8))
        XCTAssertFalse(ReadingConfiguration.paperAndSlides(vaultSettings: settingsWithoutIt, preferences: GraphitePreferences(defaults: preferences)).runsFromRightToLeft)
    }

    /// A slide a little taller than its canvas is drawn smaller, and stays at the edge its text starts from.
    func testASlideStartsFromTheVaultsSide() async throws {
        let canvasSize = NotePresentation.canvasSize
        func extent(_ lines: Int, runsFromRightToLeft: Bool) async throws -> ClosedRange<CGFloat> {
            let slide = PresentedSlideContent.built([.markdown(id: 1, text: Array(repeating: "123", count: lines).joined(separator: "\n\n"))])
            return try await inkExtent(of: NoteSlideView(content: slide, root: root, runsFromRightToLeft: runsFromRightToLeft).frame(width: canvasSize.width, height: canvasSize.height),
                                       drawnWidth: canvasSize.width)
        }
        for lines in [1, 12] {
            let fromTheRight = try await extent(lines, runsFromRightToLeft: true), fromTheLeft = try await extent(lines, runsFromRightToLeft: false)
            XCTAssertEqual(fromTheRight.upperBound, canvasSize.width - NoteSlideCanvas.horizontalMargin, accuracy: 4, "\(lines) lines")
            XCTAssertEqual(fromTheLeft.lowerBound, NoteSlideCanvas.horizontalMargin, accuracy: 4, "\(lines) lines")
        }
    }

    func testThePDFStartsFromTheVaultsSide() async throws {
        let vault = try TemporaryVault.make(prefix: "RightToLeftPDF", for: self)
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        func place(of word: String, runsFromRightToLeft: Bool) async throws -> CGFloat {
            var configuration = ReadingConfiguration()
            configuration.runsFromRightToLeft = runsFromRightToLeft
            let source = NotePDFSource(text: "123\n\nWords", path: try VaultPath("Note.md"), vault: try XCTUnwrap(ReadingVault(vault.root, index, store: VaultStore(root: vault.root))),
                                       readingConfiguration: configuration, title: "2026", appearance: NotePDFAppearance(typography: .standard, codeColorTheme: .obsidian, accent: .blue))
            let pdf = try await NotePDFRenderer(source: source, options: NotePDFOptions()).render { _ in }
            let document = try XCTUnwrap(PDFDocument(data: pdf.data))
            let page = try XCTUnwrap(document.page(at: 0))
            let found = try XCTUnwrap(document.findString(word, withOptions: .literal).first, word)
            return found.bounds(for: page).midX / page.bounds(for: .mediaBox).width
        }
        for word in ["2026", "123"] {
            let fromTheRight = try await place(of: word, runsFromRightToLeft: true), fromTheLeft = try await place(of: word, runsFromRightToLeft: false)
            XCTAssertGreaterThan(fromTheRight, 0.7, word)
            XCTAssertLessThan(fromTheLeft, 0.3, word)
        }
        let words = try await place(of: "Words", runsFromRightToLeft: true)
        XCTAssertLessThan(words, 0.3, "What has a letter keeps its own side.")
    }

    func testATextCardStartsFromTheVaultsSide() async throws {
        let vault = try TemporaryVault.make(prefix: "RightToLeftCanvas", for: self)
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        let canvasPath = try VaultPath("Board.canvas")
        for runsFromRightToLeft in [false, true] {
            var configuration = ReadingConfiguration()
            configuration.runsFromRightToLeft = runsFromRightToLeft
            let cache = CanvasCardRenderCache()
            let environment = CanvasCardEnvironment(canvasPath: canvasPath, root: vault.root, index: index, configuration: configuration, renderCache: cache,
                                                    follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in }, baseContext: nil, imageActions: nil)
            let key = ReadingBuildKey(source: "123", path: canvasPath, root: vault.root, configuration: configuration, dependsOnIndex: false)
            cache.keep(CanvasCardRenderCache.Build(key: key, blocks: [.markdown(id: 1, text: "123")], hasMissingEmbeds: false), of: "123", sourcePath: canvasPath)
            let extent = try await inkExtent(of: CanvasMarkdownContent(source: "123", sourcePath: canvasPath, environment: environment))
            if runsFromRightToLeft { assertAtTheRight(extent, "A text card") } else { assertAtTheLeft(extent, "A text card") }
        }
    }

    /// The card's text jumped from the left to the right as the typing in it ended.
    func testATextCardStartsFromTheVaultsSideWhileItIsTyped() async throws {
        let vault = try TemporaryVault.make(prefix: "RightToLeftCanvas", for: self)
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        let canvasPath = try VaultPath("Board.canvas"), store = VaultStore(root: vault.root)
        let board = #"{"nodes":[{"id":"t","type":"text","text":"123","x":0,"y":0,"width":300,"height":100}],"edges":[]}"#
        try Data(board.utf8).write(to: vault.root.appendingPathComponent(canvasPath.rawValue))
        for runsFromRightToLeft in [false, true] {
            var configuration = ReadingConfiguration()
            configuration.runsFromRightToLeft = runsFromRightToLeft
            let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                            deviceDefaults: try IsolatedDeviceState.make(prefix: "RightToLeftCanvas", for: self).preferences) { _ in }
            session.isWriting = true
            session.beginEditingText(of: "t")
            let environment = CanvasCardEnvironment(canvasPath: canvasPath, root: vault.root, index: index, configuration: configuration,
                                                    renderCache: CanvasCardRenderCache(), follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in },
                                                    baseContext: nil, imageActions: nil)
            let node = try XCTUnwrap(session.file.node(withIdentifier: "t"))
            let view = show(CanvasCardView(node: node, session: session, environment: environment, isWriting: true, isEdited: true, isFocused: false),
                            size: CGSize(width: 300, height: 100))
            try await waitUntil("the card's text is shown") { self.descendants(NSTextView.self, of: view).first?.string == "123" }
            let textView = try XCTUnwrap(descendants(NSTextView.self, of: view).first)
            func startOfText() -> CGFloat {
                textView.convert(textView.window?.convertFromScreen(textView.firstRect(forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)) ?? .zero, from: nil).minX
            }
            if runsFromRightToLeft { XCTAssertGreaterThan(startOfText(), 200) } else { XCTAssertLessThan(startOfText(), 50) }
            session.updateTextEdit("123 words")
            try await waitUntil("its first letter decides") { textView.string == "123 words" && startOfText() < 50 }
            XCTAssertTrue(descendants(NSTextView.self, of: view).first === textView, "The cursor stays.")
        }
    }

    // MARK: Properties and bases

    private let properties = RenderedBlock.properties([NoteProperty(key: "author", value: .text("Sara")), NoteProperty(key: "year", value: .number(2026))], hiddenKeys: [])

    /// The vault decides for them, not the callout around them nor the letters in them, as in Obsidian.
    func testPropertiesAreLaidOutFromTheVaultsSide() async throws {
        func extent(_ blocksShown: [RenderedBlock], fromTheRight: Bool) async throws -> ClosedRange<CGFloat> {
            try await inkExtent(of: blocks(blocksShown).laidOutFromTheRight(fromTheRight))
        }
        let fromTheLeft = try await extent([properties], fromTheRight: false), fromTheRight = try await extent([properties], fromTheRight: true)
        XCTAssertLessThan(fromTheLeft.lowerBound, 20)
        XCTAssertGreaterThan(fromTheRight.upperBound, width - 20)
        XCTAssertGreaterThan(fromTheRight.lowerBound, 60, "What stands beside the names is on their left, not across the panel.")
        let inACalloutFromTheRight = try await inkExtent(of: blocks([properties]).environment(\.layoutDirection, .rightToLeft))
        XCTAssertLessThan(inACalloutFromTheRight.lowerBound, 20, "The vault's side counts, not that of a callout around them.")
    }

    /// A text field on the Mac kept its words at the left of the mirrored panel.
    func testAPropertysTextStandsBesideItsName() async throws {
        for (fromTheRight, alignment) in [(true, NSTextAlignment.right), (false, .natural)] {
            let editableBlocks = ReadingBlocksView(blocks: [properties], root: root, textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in }) { _ in }
            let view = show(VStack(alignment: .leading) { editableBlocks }.laidOutFromTheRight(fromTheRight).frame(maxHeight: .infinity, alignment: .top), size: CGSize(width: width, height: 300))
            try await waitUntil("the property's field is shown") { self.descendants(NSTextField.self, of: view).contains { field in field.stringValue == "Sara" } }
            let field = try XCTUnwrap(descendants(NSTextField.self, of: view).first { field in field.stringValue == "Sara" })
            XCTAssertEqual(field.alignment, alignment, fromTheRight ? "from the right" : "from the left")
        }
    }

    private func wideTable() throws -> BaseTableView {
        let definition = try BaseDefinition.parse("views:\n  - type: table\n    name: Table\n    order: [file.name, note.a, note.b, note.c, note.d]\n")
        let records = [BaseFileRecord(path: try VaultPath("1984.md"), size: 1, createdDate: .now, modifiedDate: .now, properties: [])]
        let result = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
        let actions = BaseViewActions(openPath: { _ in }, openLink: { _ in }, editRequest: { _, _, _ in nil }, beginEditing: { _ in }, toggleCheckbox: { _, _ in },
                                      requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(), vaultRoot: root, contentVersion: 0) // No picture is read.
        return BaseTableView(result: result, sortKeys: [], actions: actions, sort: { _, _ in })
    }

    /// Scrolled sideways, a wide table keeps its first column at the edge it starts from.
    func testAWideTableKeepsItsFirstColumnInSight() async throws {
        for fromTheRight in [false, true] {
            let view = show(try wideTable().laidOutFromTheRight(fromTheRight).frame(width: width, height: 90), size: CGSize(width: width, height: 90))
            func wideScrollView() -> NSScrollView? {
                descendants(NSScrollView.self, of: view).first { scrollView in (scrollView.documentView?.frame.width ?? 0) > scrollView.contentView.bounds.width + 100 }
            }
            try await waitUntil("the table is laid out") { wideScrollView() != nil }
            let scrollView = try XCTUnwrap(wideScrollView())
            let furthest = try XCTUnwrap(scrollView.documentView).frame.width - scrollView.contentView.bounds.width
            XCTAssertEqual(scrollView.contentView.bounds.minX, fromTheRight ? furthest : 0, accuracy: 1, "It starts at its first column.")
            scrollView.contentView.scroll(to: CGPoint(x: fromTheRight ? furthest - 200 : 200, y: scrollView.contentView.bounds.minY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            // Between the edge and the end of the name, below the header: only the first column's cell draws there.
            let nameArea = CGRect(x: fromTheRight ? width - 80 : 0, y: 32, width: 80, height: 26)
            func nameIsInSight() -> Bool {
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: nameArea) else { return false }
                view.cacheDisplay(in: nameArea, to: bitmap)
                return columnsWithInk(in: bitmap) != nil
            }
            try await waitUntil("the name stays in sight, from the \(fromTheRight ? "right" : "left")") { nameIsInSight() }
        }
    }
}
#endif
