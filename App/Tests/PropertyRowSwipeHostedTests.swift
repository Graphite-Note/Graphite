/**
 * File: PropertyRowSwipeHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A property's row swiped by a finger in a real note on the iPhone and the iPad: a short swipe shows Remove, a
 *              long one removes the property, one Undo brings it back, and scrolling over the rows removes nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyRowSwipeHostedTests: SettingsHostedTestCase {
    private var controller: UIViewController!
    private static let text = "---\nstatus: Draft # kept as written\nsource: Notebook\ncount: 3\n---\n# Trip\n\nText.\n"

    override func tearDown() async throws {
        controller = nil
        try await super.tearDown()
    }

    func testAShortSwipeShowsRemoveWhichTakesThePropertyOutAndUndoBringsItBack() async throws {
        let (editor, session) = try await openNote()
        try await swipeAside("source", byShareOfWidth: -0.35)
        let button = try await element(in: controller, "Remove beside the row", matching: Self.isRemoveButton)
        attachWhatIsOnScreen(in: controller, named: "A row swiped open")
        XCTAssertEqual(session.text, Self.text, "Nothing is removed by showing the button.")
        XCTAssertTrue(button.accessibilityActivate())
        try await waitUntil("the property is gone", timeoutSeconds: 5) {
            session.text == Self.text.replacingOccurrences(of: "source: Notebook\n", with: "") && editor.text == session.text
        }
        editor.undoManager?.undo()
        try await waitUntil("one Undo brings it back", timeoutSeconds: 5) { session.text == Self.text }
        try await expectRowInItsPlace("source")
    }

    func testALongSwipeRemovesThePropertyAtOnce() async throws {
        let (editor, session) = try await openNote()
        try await swipeAside("count", byShareOfWidth: -0.8)
        try await waitUntil("the property is gone", timeoutSeconds: 5) {
            session.text == Self.text.replacingOccurrences(of: "count: 3\n", with: "") && editor.text == session.text
        }
        XCTAssertNil(find(in: controller, matching: Self.isRemoveButton))
        editor.undoManager?.undo()
        try await waitUntil("one Undo brings it back", timeoutSeconds: 5) { session.text == Self.text }
        try await expectRowInItsPlace("count")
    }

    func testOneRowIsOpenAtATimeAndATapClosesIt() async throws {
        let (editor, session) = try await openNote()
        try await swipeAside("source", byShareOfWidth: -0.35)
        _ = try await element(in: controller, "Remove beside source", matching: Self.isRemoveButton)
        try await swipeAside("count", byShareOfWidth: -0.35)
        try await waitUntil("only count is open", timeoutSeconds: 5) {
            // The tree lists a block's elements twice, once under the note's text.
            let rows = Set(self.accessibilityElements(in: self.controller.view).filter(Self.isRemoveButton).map(\.accessibilityFrame.midY))
            guard rows.count == 1, let row = rows.first, let count = self.name("count") else { return false }
            return abs(row - count.accessibilityFrame.midY) < 12
        }
        XCTAssertEqual(session.propertyEntry.rowsMode.swipedOpenKey, "count")
        // UIKit asks the editor where a finger lands before it sends the touch; synthesized touches skip that question.
        _ = editor.hitTest(CGPoint(x: editor.bounds.midX, y: editor.bounds.minY + editor.bounds.height * 0.7), with: FingerEvent())
        try await waitUntil("closed", timeoutSeconds: 5) { self.find(in: self.controller, matching: Self.isRemoveButton) == nil }
        XCTAssertEqual(session.text, Self.text)
    }

    func testATapInThePanelAndLeavingTheEditorCloseTheOpenRow() async throws {
        let (_, session) = try await openNote()
        try await swipeAside("source", byShareOfWidth: -0.35)
        XCTAssertEqual(session.propertyEntry.rowsMode.swipedOpenKey, "source")
        // The room between a row's name and its value's end, where nothing else takes the tap.
        let window = try XCTUnwrap(window), row = try XCTUnwrap(name("count")).accessibilityFrame
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [CGPoint(x: try rowExtent(of: "count", in: window).upperBound - 8, y: row.midY)])
        await touches.hold(seconds: 0.05)
        touches.end()
        try await waitUntil("closed by a tap on another row", timeoutSeconds: 5) { session.propertyEntry.rowsMode.swipedOpenKey == nil }

        try await swipeAside("source", byShareOfWidth: -0.35)
        XCTAssertEqual(session.propertyEntry.rowsMode.swipedOpenKey, "source")
        session.viewMode = .reading
        try await waitUntil("closed with the editor gone", timeoutSeconds: 10) { session.propertyEntry.rowsMode.swipedOpenKey == nil }
        XCTAssertEqual(session.text, Self.text)
    }

    /// The iPad's reading view edits properties too; the iPhone's only shows them.
    func testInTheReadingViewARowIsSwipedOnTheIPadAndATapOnThePageClosesIt() async throws {
        let (_, session) = try await openNote()
        session.viewMode = .reading
        try await waitUntil("the reading view", timeoutSeconds: 10) { self.editor(in: self.controller.view) == nil && self.name("source") != nil }
        if UIDevice.current.userInterfaceIdiom == .pad {
            try await swipeAside("source", byShareOfWidth: -0.35)
            _ = try await element(in: controller, "Remove beside source", matching: Self.isRemoveButton)
            try await tapThePageUnderTheRows()
            try await waitUntil("closed", timeoutSeconds: 5) { self.find(in: self.controller, matching: Self.isRemoveButton) == nil }
        } else {
            try await swipe("source", byShareOfWidth: -0.35)
            XCTAssertNil(find(in: controller, matching: Self.isRemoveButton))
        }
        XCTAssertEqual(session.text, Self.text)
    }

    func testAFingerMovingDownOrToTheRightRemovesNothing() async throws {
        let (_, session) = try await openNote()
        try await swipe("source", byShareOfWidth: 0.4)
        XCTAssertNil(find(in: controller, matching: Self.isRemoveButton))
        let window = try XCTUnwrap(window), row = try XCTUnwrap(name("source")).accessibilityFrame
        let start = CGPoint(x: window.bounds.midX, y: row.midY)
        await SynthesizedTouches(window: window).drag(from: start, to: CGPoint(x: start.x - 60, y: start.y + 200))
        XCTAssertNil(find(in: controller, matching: Self.isRemoveButton))
        XCTAssertNil(session.propertyEntry.rowsMode.swipedOpenKey)
        XCTAssertEqual(session.text, Self.text)
    }

    /// Read while folded and then unfolded, the panel once had its heading last and as large as all its rows.
    func testVoiceOverFindsTheHeadingBeforeTheRowsAndInItsOwnSize() async throws {
        let (_, session) = try await openNote()
        for isUnfolded in [false, true] {
            let heading = try XCTUnwrap(find(in: controller, matching: Self.isHeading))
            XCTAssertTrue(heading.accessibilityActivate())
            try await waitUntil(isUnfolded ? "unfolded" : "folded", timeoutSeconds: 5) { (self.name("status") != nil) == isUnfolded }
        }
        try await expectHeadingBeforeTheRows("in the editor")
        session.viewMode = .reading
        try await waitUntil("the reading view", timeoutSeconds: 10) { self.editor(in: self.controller.view) == nil && self.name("source") != nil }
        try await expectHeadingBeforeTheRows("in the reading view")
    }

    // MARK: Helpers

    private static func isHeading(_ object: NSObject) -> Bool { object.accessibilityLabel?.hasPrefix("Properties") == true }

    private func expectHeadingBeforeTheRows(_ place: String) async throws {
        attachWhatIsOnScreen(in: controller, named: "The heading and the rows \(place)")
        try await waitUntil("the heading above the first row \(place)", timeoutSeconds: 5) {
            let elements = self.accessibilityElements(in: self.controller.view)
            guard let heading = elements.firstIndex(where: Self.isHeading),
                  let row = elements.firstIndex(where: { element in element.accessibilityLabel == "status" }) else { return false }
            return heading < row && elements[heading].accessibilityFrame.maxY <= elements[row].accessibilityFrame.midY
        }
    }

    private static func isRemoveButton(_ object: NSObject) -> Bool { object.accessibilityLabel == "Remove" }

    /// An Undo quicker than the removed row's fade once brought the row back pushed aside, with Remove still showing.
    private func expectRowInItsPlace(_ key: String) async throws {
        try await waitUntil("the row of \(key) in its place and closed", timeoutSeconds: 5) {
            guard let row = self.name(key), let first = self.name("status") else { return false }
            return abs(row.accessibilityFrame.minX - first.accessibilityFrame.minX) < 0.5
                && self.find(in: self.controller, matching: Self.isRemoveButton) == nil
        }
    }

    private func name(_ key: String) -> NSObject? { find(in: controller) { object in object.accessibilityLabel == key } }

    /// A swipe the row must answer, by showing Remove or by leaving. Synthesized touches sometimes reach no gesture of the
    /// panel at first (now and then in the iPad's reading view; on iOS 26 every time until `askViews` came before them); a
    /// finger's first swipe after a launch does, as was checked by hand on both. So a swipe that reached nothing is made once more, and the report says so.
    private func swipeAside(_ key: String, byShareOfWidth share: CGFloat) async throws {
        try await swipe(key, byShareOfWidth: share)
        var looks = 0
        try await waitUntil("the row of \(key) to answer, or a second without an answer", timeoutSeconds: 10, pollingIntervalSeconds: 0.1) {
            looks += 1
            return looks > 10 || self.answersSwipe(key)
        }
        guard !answersSwipe(key) else { return }
        XCTContext.runActivity(named: "The first swipe of \(key) reached nothing and is made again") { _ in }
        try await swipe(key, byShareOfWidth: share)
    }

    private func answersSwipe(_ key: String) -> Bool {
        guard let row = name(key)?.accessibilityFrame else { return true }
        return accessibilityElements(in: controller.view).filter(Self.isRemoveButton).contains { button in
            abs(button.accessibilityFrame.midY - row.midY) < 12
        }
    }

    /// A finger set down on the row's value and moved sideways by a share of the panel's width, held still before it lifts.
    private func swipe(_ key: String, byShareOfWidth share: CGFloat) async throws {
        let window = try XCTUnwrap(window)
        var frame = CGRect.null
        // The rows move while the panel unfolds.
        try await waitUntil("the row of \(key) at rest", timeoutSeconds: 10, pollingIntervalSeconds: 0.1) {
            defer { frame = self.name(key)?.accessibilityFrame ?? .null }
            return !frame.isNull && self.name(key)?.accessibilityFrame == frame
        }
        let row = try rowExtent(of: key, in: window), rowWidth = row.upperBound - row.lowerBound
        let start = CGPoint(x: row.lowerBound + rowWidth * (share < 0 ? 0.9 : 0.4), y: frame.midY)
        let touches = SynthesizedTouches(window: window)
        touches.askViews(at: start)
        await touches.drag(from: start, to: CGPoint(x: start.x + rowWidth * share, y: start.y + 3))
    }

    /// From where to where a closed row goes: from its symbol, which stands before the name (the iPhone's reading view has
    /// only the name), to the same margin at the page's other side. The page ends at the window's safe area: on the closed
    /// iPhone Duo the bar's buttons stand in a column beside it.
    private func rowExtent(of key: String, in window: UIWindow) throws -> ClosedRange<CGFloat> {
        let symbol = find(in: controller) { object in object.accessibilityLabel == "\(key) menu" }
        let start = try XCTUnwrap(symbol ?? name(key)).accessibilityFrame.minX
        let page = window.bounds.inset(by: window.safeAreaInsets)
        return start...(page.maxX - (start - page.minX))
    }

    private func tapThePageUnderTheRows() async throws {
        let window = try XCTUnwrap(window)
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.7)])
        await touches.hold(seconds: 0.05)
        touches.end()
    }

    private final class FingerEvent: UIEvent {
        override var type: UIEvent.EventType { .touches }
    }

    private func openNote() async throws -> (MarkdownTextView, MarkdownSession) {
        let vault = try TemporaryVault.make(prefix: "PropertyRowSwipe", files: ["Trip.md": Self.text], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 30) { workspace.indexScan.hasFinished }
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        controller = try host(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        var found: MarkdownTextView?
        try await waitUntil("the note's editor", timeoutSeconds: 20) {
            found = self.editor(in: self.controller.view)
            return found?.text == Self.text
        }
        try await openPropertiesPanel(in: controller, showing: "status")
        return (try XCTUnwrap(found), session)
    }

    private func editor(in view: UIView) -> MarkdownTextView? {
        if let editor = view as? MarkdownTextView, editor.window != nil { return editor }
        return view.subviews.lazy.compactMap { subview in self.editor(in: subview) }.first
    }
}
#endif
