/**
 * File: FoldButtonOverlayHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The chevrons beside a note's headings and list items stay with their lines while the lines are typed in, and
 *              fold the section of the line they are beside. An unfold's slide keeps the old page over the note until its
 *              pictures are taken.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if os(iOS)
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class FoldButtonOverlayHostedTests: XCTestCase {
    private var window: UIWindow?
    private let overlay = FoldButtonOverlay()

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    private func showTextView(_ text: String) throws -> UITextView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        self.window = window
        let textView = UITextView(usingTextLayoutManager: true)
        textView.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        textView.font = .systemFont(ofSize: 17)
        textView.text = text
        window.addSubview(textView)
        return textView
    }

    /// Places the buttons as the editor does after a layout, and returns the sections by their key.
    @discardableResult
    private func place(foldedKeys: Set<String> = [], in textView: UITextView) -> [String: FoldableRegion] {
        textView.layoutIfNeeded()
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        let tracking = EditorFoldTracking()
        let source = textView.text as NSString
        tracking.update(source: source, editSinceLastUpdate: nil)
        let regionsByStart = tracking.regionsByStart(foldedKeys: foldedKeys)
        overlay.place(regionsByStart: regionsByStart, foldedKeys: foldedKeys, source: source, in: textView)
        return Dictionary(regionsByStart.values.map { region in (region.key, region) }) { first, _ in first }
    }

    private func chevron(labelled label: String) -> UIButton? {
        overlay.chevronsByKey.values.first { chevron in chevron.accessibilityLabel == label }
    }

    /// The slide's pictures are taken by screen updates, and each shows the window as it is at that moment. The page as it
    /// was must still cover the note at every one, or an empty page is on screen for a frame.
    func testTheOldPageCoversTheNoteAtEveryScreenUpdateOfAnUnfold() throws {
        let shown = try showTextView("")
        let window = try XCTUnwrap(shown.window)
        shown.removeFromSuperview()
        let textView = ScreenUpdateTextView(frame: shown.frame, textContainer: nil)
        textView.font = .systemFont(ofSize: 17)
        textView.text = "# One\n# Two\nmore\n"
        window.addSubview(textView)
        textView.layoutIfNeeded()
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        var coveredAtUpdates: [Bool] = []
        textView.willUpdateScreen = { [weak textView] in
            guard let textView else { return }
            let cover = window.subviews.drop { view in view !== textView }.dropFirst().first
            coveredAtUpdates.append(cover.map { cover in
                cover.frame == textView.frame && cover.backgroundColor != nil
                    && cover.subviews.contains { picture in picture.frame.size == textView.bounds.size }
            } ?? false)
        }
        let following = (textView.text as NSString).range(of: "# Two").location
        let slide = FoldSlide()
        slide.run(headerLocation: 0, followingLocation: following, isFolding: false, in: textView, pageColor: .systemBackground) {
            // Room between the two headings, as a section that is shown again takes.
            let room = NSMutableParagraphStyle()
            room.paragraphSpacingBefore = 150
            textView.textStorage.addAttribute(.paragraphStyle, value: room, range: NSRange(location: following, length: 5))
        }
        if UIAccessibility.isReduceMotionEnabled {
            XCTAssertEqual(coveredAtUpdates, [], "Under Reduce Motion the page changes at once, with no pictures.")
            XCTAssertTrue(window.subviews.last === textView, "Nothing is laid over the note.")
        } else {
            XCTAssertFalse(coveredAtUpdates.isEmpty, "The page after the unfold is pictured.")
            XCTAssertEqual(coveredAtUpdates, coveredAtUpdates.map { _ in true }, "The old page covers the note at every screen update.")
        }
        slide.end()
    }

    /// Where the page has to scroll, as at the end of a note, it changes at once, with nothing laid over it.
    func testAFoldThatScrollsThePageLaysNothingOverIt() throws {
        let textView = try showTextView("# One\n# Two\nmore\n")
        let window = try XCTUnwrap(textView.window)
        textView.layoutIfNeeded()
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        var changes = 0
        FoldSlide().run(headerLocation: 0, followingLocation: 6, isFolding: false, in: textView, pageColor: .systemBackground) {
            textView.textContainerInset.top += 100
            changes += 1
        }
        XCTAssertEqual(changes, 1)
        XCTAssertTrue(window.subviews.last === textView, "Nothing is laid over the note.")
    }

    func testAHeadingKeepsItsChevronWhileItIsTyped() throws {
        let textView = try showTextView("# One\ntext\n# Two\nmore\n")
        var toggledKeys: [String] = []
        overlay.toggle = { key in toggledKeys.append(key) }
        place(in: textView)
        let one = try XCTUnwrap(chevron(labelled: "Fold One")), two = try XCTUnwrap(chevron(labelled: "Fold Two"))
        textView.textStorage.replaceCharacters(in: NSRange(location: 5, length: 0), with: "ly")
        let sections = place(in: textView)
        XCTAssertIdentical(chevron(labelled: "Fold Onely"), one, "The heading typed in.")
        XCTAssertIdentical(chevron(labelled: "Fold Two"), two, "The heading that moved.")
        XCTAssertEqual(overlay.chevronsByKey.count, 2)
        one.sendActions(for: .primaryActionTriggered)
        let key = try XCTUnwrap(toggledKeys.first)
        XCTAssertEqual(sections[key]?.headerRange, NSRange(location: 0, length: 7), "The chevron folds the section as it is called now.")
    }

    func testEachLineOnScreenHasItsChevronAfterAScroll() throws {
        let note = (0..<60).map { number in "# Heading \(number)\ntext\n" }.joined()
        let textView = try showTextView(note)
        place(in: textView)
        XCTAssertNotNil(chevron(labelled: "Fold Heading 0"))
        textView.contentOffset.y = 900
        let sections = place(in: textView)
        let shown = overlay.chevronsByKey
        XCTAssertNil(chevron(labelled: "Fold Heading 0"), "No chevron is left for a line that is gone.")
        XCTAssertGreaterThan(shown.count, 2)
        XCTAssertEqual(textView.subviews.filter { view in view is OutsetHitButton }.count, shown.count, "None is left over in the note.")
        for (key, chevron) in shown {
            let header = try XCTUnwrap(sections[key]).headerRange
            let start = try XCTUnwrap(textView.position(from: textView.beginningOfDocument, offset: header.location))
            XCTAssertEqual(chevron.frame.midY, textView.caretRect(for: start).midY, accuracy: 4, "Beside its own line.")
            XCTAssertEqual(chevron.accessibilityLabel, "Fold " + (textView.text as NSString).substring(with: header).dropFirst(2))
        }
    }

    func testTheEllipsisShowsOnlyAfterAFoldedLine() throws {
        let textView = try showTextView("# One\ntext\n# Two\nmore\n")
        func ellipses() -> [UIButton] {
            textView.subviews.compactMap { view in view as? UIButton }.filter { button in button.title(for: .normal) == "…" && !button.isHidden }
        }
        let sections = place(in: textView)
        XCTAssertTrue(ellipses().isEmpty)
        let two = try XCTUnwrap(sections.values.first { region in region.headerRange.location > 0 }?.key)
        var toggledKeys: [String] = []
        overlay.toggle = { key in toggledKeys.append(key) }
        place(foldedKeys: [two], in: textView)
        XCTAssertNotNil(chevron(labelled: "Unfold Two"))
        XCTAssertNotNil(chevron(labelled: "Fold One"))
        XCTAssertEqual(ellipses().count, 1)
        ellipses().first?.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(toggledKeys, [two])
        place(in: textView)
        XCTAssertTrue(ellipses().isEmpty)
        XCTAssertNotNil(chevron(labelled: "Fold Two"))
    }
}
/// A text view that says when a picture of it is about to update the screen.
private final class ScreenUpdateTextView: UITextView {
    var willUpdateScreen: (() -> Void)?

    override func snapshotView(afterScreenUpdates afterUpdates: Bool) -> UIView? {
        if afterUpdates { willUpdateScreen?() }
        return super.snapshotView(afterScreenUpdates: afterUpdates)
    }
}
#endif
