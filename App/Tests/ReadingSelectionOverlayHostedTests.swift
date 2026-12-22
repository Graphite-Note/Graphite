/**
 * File: ReadingSelectionOverlayHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A selectable text of the reading view makes one UIKit view for its selection, and that view leaves a wide
 *              code block's scroll view to the code block (Textual patch 42); a text that only moves is not laid out again
 *              for its selection (Textual patch 45).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI
@testable import Textual

/// The iPad's selection overlay of a reading view text (Docs/Reading-view-speed-todo.md, section 2): Textual made two UIKit
/// views for every text, the overlay and a hidden view that handed the text's layouts to the selection model; the overlay
/// now does both, and learns the frames of the text's scrollable regions from a preference instead of being made inside a
/// reader of it.
@MainActor
final class ReadingSelectionOverlayHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    private static let wideCode = "let " + (1...30).map { number in "value\(number)" }.joined(separator: " + ") + " // one line wider than the column"

    func testATextMakesOneSelectionViewAndLeavesAWideCodeBlockToItsScrollView() async throws {
        let root = try TemporaryVault.make(prefix: "SelectionOverlay", for: self).root
        let markdown = "A paragraph of the note, which a finger selects.\n\n```swift\n\(Self.wideCode)\n```\n\nA paragraph after the code."
        let hosted = try show(ObsidianMarkdownText(markdown: markdown, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in })
            .frame(width: 420, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        try await waitUntil("the code block is in a horizontal scroll view") { Self.codeScrollView(in: hosted) != nil }
        let codeScrollView = try XCTUnwrap(Self.codeScrollView(in: hosted))
        let selectionViews = Self.views(in: hosted, where: Self.isSelectionView)
        // The text's own, and the code block's inside its scroll view.
        XCTAssertEqual(selectionViews.count, 2, "One selection view for the text and one for the code: \(selectionViews.map(\.frame)).")
        XCTAssertTrue(Self.views(in: hosted, where: { view in view.isHidden && type(of: view) == UIView.self && view.bounds.width > 0 }).isEmpty,
                      "No hidden view stands beside the overlays to hand them the text's layouts.")
        let textSelectionView = try XCTUnwrap(selectionViews.first { view in !view.isDescendant(of: codeScrollView) })
        let codeCenter = codeScrollView.convert(CGPoint(x: codeScrollView.bounds.midX, y: codeScrollView.bounds.midY), to: textSelectionView)
        try await waitUntil("the text's overlay leaves the code block out") { !textSelectionView.point(inside: codeCenter, with: nil) }
        XCTAssertTrue(textSelectionView.point(inside: CGPoint(x: 20, y: 8), with: nil), "The paragraph's text stays the overlay's.")
        XCTAssertIdentical(hosted.hitTest(hosted.convert(codeCenter, from: textSelectionView), with: nil).map { view in
            Self.enclosingScrollView(of: view) ?? view
        }, codeScrollView, "A touch on the code reaches its scroll view.")
    }

    /// SwiftUI gives whoever reads a text's layouts new ones in every frame the text moves in, a table's once per cell, so a
    /// scroll with every text's layouts read cost three times the main thread's work.
    func testATextThatIsScrolledIsNotLaidOutAgainForItsSelection() async throws {
        let root = try TemporaryVault.make(prefix: "SelectionOverlay", for: self).root
        let paragraphs = (1...60).map { number in "Paragraph \(number) of the note, which a finger selects." }.joined(separator: "\n\n")
        let hosted = try show(ScrollView {
            ObsidianMarkdownText(markdown: paragraphs, root: root, textSize: 17, navigate: { _, _ in }, scrollToHeading: { _ in }).frame(width: 340)
        })
        try await waitUntil("the text is laid out and its layouts are no longer read") {
            Self.selectionModels(in: hosted).contains { model in model.hasText } && Self.selectionModels(in: hosted).allSatisfy { model in !model.readsLayouts }
        }
        let scrollView = try XCTUnwrap(Self.views(in: hosted, where: { view in view is UIScrollView }).first as? UIScrollView)
        let models = Self.selectionModels(in: hosted)
        let takenBefore = models.map(\.takenLayoutsCount)
        _ = await SteadyFrameWork.run(frames: 30) { frameNumber in scrollView.contentOffset.y = CGFloat(frameNumber + 1) * 12 }
        XCTAssertGreaterThan(scrollView.contentOffset.y, 300, "The text was scrolled.")
        XCTAssertEqual(models.map(\.takenLayoutsCount), takenBefore, "No layouts were read while the text only moved.")
    }

    /// The selection and the links of a text follow what it shows: its layouts are read again when its text or its width changes.
    func testTheSelectionFollowsATextWhoseContentOrWidthChanges() async throws {
        let root = try TemporaryVault.make(prefix: "SelectionOverlay", for: self).root
        let shown = ShownText()
        let hosted = try show(ShownTextView(shown: shown, root: root))
        try await waitUntil("the first text can be selected") { Self.selectableText(in: hosted).contains("The first words") }
        shown.markdown = "The other words of the paragraph, as many as before."
        try await waitUntil("the changed text can be selected") { Self.selectableText(in: hosted).contains("The other words") }
        try await waitUntil("the reading ends") { Self.selectionModels(in: hosted).allSatisfy { model in !model.readsLayouts } }
        let wideHeight = try XCTUnwrap(Self.textHeight(in: hosted))
        shown.width = 110
        try await waitUntil("the selection reaches the narrow text's last line") {
            guard let selectionHeight = Self.textHeight(in: hosted), let shownHeight = Self.shownTextHeight(in: hosted) else { return false }
            return selectionHeight > wideHeight * 1.8 && abs(selectionHeight - shownHeight) < 4
        }
    }

    // MARK: Helpers

    private func show(_ view: some View) throws -> UIView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        let controller = UIHostingController(rootView: view)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return controller.view
    }

    private static func selectionModels(in root: UIView) -> [TextSelectionModel] {
        views(in: root) { view in view is UITextInteractionView }.compactMap { view in (view as? UITextInteractionView)?.model }
    }

    private static func selectableText(in root: UIView) -> String {
        selectionModels(in: root).map { model in model.text(in: TextRange(start: model.startPosition, end: model.endPosition)) }.joined(separator: "\n")
    }

    /// The lowest edge of what the selection of the whole text covers.
    private static func textHeight(in root: UIView) -> CGFloat? {
        selectionModels(in: root).flatMap { model in
            model.selectionRects(for: TextRange(start: model.startPosition, end: model.endPosition)).map(\.rect.maxY)
        }.max()
    }

    /// How tall the text is on screen, as its selection's view is.
    private static func shownTextHeight(in root: UIView) -> CGFloat? {
        views(in: root, where: isSelectionView).map(\.bounds.height).max()
    }

    private static func isSelectionView(_ view: UIView) -> Bool {
        String(describing: type(of: view)) == "UITextInteractionView"
    }

    private static func codeScrollView(in root: UIView) -> UIScrollView? {
        views(in: root) { view in
            guard let scrollView = view as? UIScrollView else { return false }
            return scrollView.contentSize.width > scrollView.bounds.width + 1 && scrollView.bounds.width > 0
        }.first as? UIScrollView
    }

    private static func enclosingScrollView(of view: UIView) -> UIScrollView? {
        var current: UIView? = view
        while let candidate = current {
            if let scrollView = candidate as? UIScrollView { return scrollView }
            current = candidate.superview
        }
        return nil
    }

    private static func views(in root: UIView, where matches: (UIView) -> Bool) -> [UIView] {
        var found: [UIView] = []
        var pending = [root]
        while let view = pending.popLast() {
            if matches(view) { found.append(view) }
            pending.append(contentsOf: view.subviews)
        }
        return found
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
        ObsidianMarkdownText(markdown: shown.markdown, root: root, textSize: 17, navigate: { _, _ in },
                             scrollToHeading: { _ in })
            .frame(width: shown.width)
    }
}
#endif
