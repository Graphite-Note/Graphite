/**
 * File: ReadingSelectionMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: On the Mac a text of the reading view that only moves is not laid out again for its selection (Textual
 *              patch 60), and its selection still follows what the text shows, its width and the pointer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
@testable import Textual
import GraphiteTestSupport

@MainActor
final class ReadingSelectionMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.orderOut(nil)
        }
        windows = []
        try await super.tearDown()
    }

    /// SwiftUI gives whoever reads a text's layouts new ones in every frame the text moves in, a table's once per cell.
    func testATextThatIsScrolledIsNotLaidOutAgainForItsSelection() async throws {
        let root = try TemporaryVault.make(prefix: "ReadingSelection", for: self).root
        let paragraphs = (1...60).map { number in "Paragraph \(number) of the note, which the pointer selects." }.joined(separator: "\n\n")
        let hosted = show(ScrollView {
            ObsidianMarkdownText(markdown: paragraphs, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in }).frame(width: 340)
        })
        try await waitUntilItsTextRests(in: hosted)
        let scrollView = try XCTUnwrap(Self.views(in: hosted) { view in view is NSScrollView }.first as? NSScrollView)
        let models = Self.selectionModels(in: hosted)
        let takenBefore = models.map(\.takenLayoutsCount)
        var frame = 0
        try await waitUntil("the text was scrolled") {
            frame += 1
            scrollView.contentView.scroll(to: CGPoint(x: 0, y: frame * 12))
            hosted.layoutSubtreeIfNeeded()
            return frame == 30
        }
        XCTAssertGreaterThan(scrollView.contentView.bounds.minY, 300, "The text was scrolled.")
        XCTAssertEqual(models.map(\.takenLayoutsCount), takenBefore, "No layouts were read while the text only moved.")
    }

    /// The selection and the links of a text follow what it shows: its layouts are read again when its text or its width changes.
    func testTheSelectionFollowsATextWhoseContentOrWidthChanges() async throws {
        let root = try TemporaryVault.make(prefix: "ReadingSelection", for: self).root
        let shown = ShownText()
        let hosted = show(ShownTextView(shown: shown, root: root))
        try await waitUntil("the first text can be selected") { Self.hasReadItsText(in: hosted) && Self.selectableText(in: hosted).contains("The first words") }
        shown.markdown = "The other words of the paragraph, as many as before."
        try await waitUntil("the changed text can be selected") {
            hosted.layoutSubtreeIfNeeded()
            return Self.hasReadItsText(in: hosted) && Self.selectableText(in: hosted).contains("The other words")
        }
        let wideHeight = try XCTUnwrap(Self.selectedHeight(in: hosted))
        shown.width = 110
        try await waitUntil("the selection reaches the narrow text's last line") {
            hosted.layoutSubtreeIfNeeded()
            guard let selectionHeight = Self.selectedHeight(in: hosted), let view = Self.selectionViews(in: hosted).first else { return false }
            return selectionHeight > wideHeight * 1.8 && abs(selectionHeight - view.bounds.height) < 4
        }
    }

    /// While a window is resized every text gets a new size in each frame; its layouts are read once it rests, not at every step.
    func testATextIsReadOnceAfterResizingAndNotAtEveryStep() async throws {
        let root = try TemporaryVault.make(prefix: "ReadingSelection", for: self).root
        let shown = ShownText()
        let hosted = show(ShownTextView(shown: shown, root: root))
        try await waitUntilItsTextRests(in: hosted)
        let model = try XCTUnwrap(Self.selectionModels(in: hosted).first)
        let takenBefore = model.takenLayoutsCount
        let stepCount = 40
        for step in 1...stepCount {
            shown.width = 340 - CGFloat(step) * 5
            hosted.layoutSubtreeIfNeeded()
            await Task.yield()
        }
        XCTAssertLessThan(model.takenLayoutsCount - takenBefore, stepCount / 4, "Hardly any layouts were read while the size changed.")
        try await waitUntil("the layouts are read once the text rests") {
            hosted.layoutSubtreeIfNeeded()
            guard let selectionHeight = Self.selectedHeight(in: hosted), let view = Self.selectionViews(in: hosted).first else { return false }
            return model.takenLayoutsCount > takenBefore && abs(selectionHeight - view.bounds.height) < 4
        }
    }

    /// A double click on a text that was scrolled selects the word under the pointer, and the word is drawn as selected.
    func testADoubleClickAfterAScrollSelectsAndMarksTheWordUnderThePointer() async throws {
        let root = try TemporaryVault.make(prefix: "ReadingSelection", for: self).root
        let paragraphs = (1...40).map { number in "Wonderful\(number) begins this paragraph." }.joined(separator: "\n\n")
        let hosted = show(ScrollView {
            ObsidianMarkdownText(markdown: paragraphs, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in }).frame(width: 340)
        })
        try await waitUntilItsTextRests(in: hosted)
        let scrollView = try XCTUnwrap(Self.views(in: hosted) { view in view is NSScrollView }.first as? NSScrollView)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: 400))
        hosted.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(Self.selectionViews(in: hosted).first)
        let model = view.model
        let unselected = try picture(of: hosted)
        let word = try XCTUnwrap((model.text(in: TextRange(start: model.startPosition, end: model.endPosition)) as NSString?)?.range(of: "Wonderful20").location)
        let start = try XCTUnwrap(model.position(from: model.startPosition, offset: word + 2))
        let place = model.caretRect(for: start)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: view.convert(CGPoint(x: place.midX, y: place.midY), to: nil), modifierFlags: [],
                                                     timestamp: 0, windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
        view.mouseDown(with: click)
        XCTAssertEqual(try model.text(in: XCTUnwrap(model.selectedRange)), "Wonderful20")
        try await waitUntil("the selected word is marked") {
            hosted.layoutSubtreeIfNeeded()
            return try picture(of: hosted) != unselected
        }
    }

    /// While every text of a note is selected each one is marked, also one that was not on screen when it was selected, and
    /// the marks go with the selection.
    func testSelectAllMarksEveryTextAlsoOneScrolledToLater() async throws {
        let paragraphs = ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(0..<120, id: \.self) { number in StructuredText(markdown: "Paragraph \(number) of the note.") }
            }
            .textual.selectsAllTexts(copying: { CopiedText(plainText: "", html: "") })
        }
        .textual.textSelection(.enabled)
        let hosted = show(paragraphs)
        try await waitUntil("the paragraphs are laid out") { Self.hasReadItsText(in: hosted) }
        let unselected = try picture(of: hosted)
        let coordinator = try XCTUnwrap(Self.selectionModels(in: hosted).first?.coordinator)
        XCTAssertTrue(coordinator.selectAllTexts())
        try await waitUntil("the paragraphs are marked") { hosted.layoutSubtreeIfNeeded(); return try picture(of: hosted) != unselected }
        let scrollView = try XCTUnwrap(Self.views(in: hosted) { view in view is NSScrollView }.first as? NSScrollView)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: 2_000))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        try await waitUntil("the paragraphs further down are laid out") { hosted.layoutSubtreeIfNeeded(); return Self.hasReadItsText(in: hosted) }
        var marked = try picture(of: hosted)
        try await waitUntil("the picture no longer changes") {
            hosted.layoutSubtreeIfNeeded()
            let last = marked
            marked = try picture(of: hosted)
            return marked == last
        }
        coordinator.endSelectionOfAllTexts()
        try await waitUntil("the marks are gone") { hosted.layoutSubtreeIfNeeded(); return try picture(of: hosted) != marked }
    }

    // MARK: Helpers

    private func show(_ view: some View) -> NSView {
        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = NSRect(x: 0, y: 0, width: 420, height: 500)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = hostingView
        window.showInvisibly()
        hostingView.layoutSubtreeIfNeeded()
        return hostingView
    }

    private func picture(of view: NSView) throws -> Data {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.tiffRepresentation)
    }

    /// A text whose size changed is read once more a tenth of a second later, and until then it says that nothing is read. So
    /// the text rests once nothing was read in twenty looks in a row, which are 0.4 seconds or more.
    private func waitUntilItsTextRests(in root: NSView) async throws {
        var countsAtTheLastLook: [Int] = []
        var quietLooks = 0
        try await waitUntil("the text is laid out and its layouts are no longer read") {
            let counts = Self.selectionModels(in: root).map(\.takenLayoutsCount)
            quietLooks = Self.hasReadItsText(in: root) && counts == countsAtTheLastLook ? quietLooks + 1 : 0
            countsAtTheLastLook = counts
            return quietLooks == 20
        }
    }

    private static func hasReadItsText(in root: NSView) -> Bool {
        let models = selectionModels(in: root)
        return models.contains { model in model.hasText } && models.allSatisfy { model in !model.readsLayouts }
    }

    private static func selectionViews(in root: NSView) -> [NSTextInteractionView] {
        views(in: root) { view in view is NSTextInteractionView }.compactMap { view in view as? NSTextInteractionView }
    }

    private static func selectionModels(in root: NSView) -> [TextSelectionModel] { selectionViews(in: root).map(\.model) }

    private static func selectableText(in root: NSView) -> String {
        selectionModels(in: root).map { model in model.text(in: TextRange(start: model.startPosition, end: model.endPosition)) }.joined(separator: "\n")
    }

    /// The lowest edge of what the selection of the whole text covers.
    private static func selectedHeight(in root: NSView) -> CGFloat? {
        selectionModels(in: root).flatMap { model in
            model.selectionRects(for: TextRange(start: model.startPosition, end: model.endPosition)).map(\.rect.maxY)
        }.max()
    }

    private static func views(in root: NSView, where matches: (NSView) -> Bool) -> [NSView] {
        (matches(root) ? [root] : []) + root.subviews.flatMap { view in views(in: view, where: matches) }
    }
}

@MainActor @Observable
private final class ShownText {
    var markdown = "The first words of the paragraph, as many as after."
    var width: CGFloat = 340
}

private struct ShownTextView: View {
    let shown: ShownText
    let root: URL

    var body: some View {
        ObsidianMarkdownText(markdown: shown.markdown, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in })
            .frame(width: shown.width, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
#endif
