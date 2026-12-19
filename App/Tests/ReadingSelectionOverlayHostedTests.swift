/**
 * File: ReadingSelectionOverlayHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A selectable text of the reading view makes one UIKit view for its selection, and that view leaves a wide
 *              code block's scroll view to the code block (Textual patch 42).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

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
#endif
