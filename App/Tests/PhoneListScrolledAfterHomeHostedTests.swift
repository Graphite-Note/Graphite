/**
 * File: PhoneListScrolledAfterHomeHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: The iPhone's file list just after Home: it slides in at its top, a finger that scrolls it at once keeps it,
 *              and the note left closes only when the list lies still.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Run on the iPhone simulator: each test returns on an iPad, whose files stand beside the note. The window is the root view
/// of a vault of made-up notes, more than the screen shows; nothing here plays sound.
@MainActor
final class PhoneListScrolledAfterHomeHostedTests: SettingsHostedTestCase {
    /// Each frame's place of the list, and whether the note left was still open.
    @MainActor
    private final class ListWatch: NSObject {
        struct Frame {
            let offset: CGFloat, top: CGFloat
            let isNoteOpen: Bool, isFingerDown: Bool
        }
        private(set) var frames: [Frame] = []
        private let list: () -> UICollectionView?
        private let isNoteOpen: () -> Bool
        private var link: CADisplayLink?

        init(list: @escaping () -> UICollectionView?, isNoteOpen: @escaping () -> Bool) {
            self.list = list
            self.isNoteOpen = isNoteOpen
            super.init()
            let link = CADisplayLink(target: self, selector: #selector(frameShown))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() { link?.invalidate() }

        @objc private func frameShown() {
            guard let list = list(), list.window != nil, list.bounds.height > 0 else { return }
            frames.append(Frame(offset: list.contentOffset.y, top: -list.adjustedContentInset.top, isNoteOpen: isNoteOpen(),
                                isFingerDown: list.isTracking))
        }
    }

    private func lists(in view: UIView) -> [UICollectionView] {
        ((view as? UICollectionView).map { list in [list] } ?? []) + view.subviews.flatMap(lists)
    }

    private func fileList(in window: UIWindow) -> UICollectionView? {
        lists(in: window).max { left, right in left.bounds.height < right.bounds.height }
    }

    /// A note opened from a list of 80, which a finger had scrolled down first when `isScrolledDown`; the note in front.
    private func openNoteFromALongList(isScrolledDown: Bool = false) async throws -> (workspace: WorkspaceModel, window: UIWindow) {
        var files: [String: String] = [:]
        for number in 100..<180 { files["Note \(number).md"] = "# Note \(number)\n\nA made-up note.\n" }
        let vault = try TemporaryVault.make(prefix: "PhoneListAfterHome", files: files, for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note 105.md"))
        _ = try host(GraphiteRootView(workspace: workspace))
        let window = try XCTUnwrap(window)
        // The first Home makes the list, which a launch on a note has not shown yet.
        try await goHome(in: window)
        try await waitUntil("the first note closes behind the list", timeoutSeconds: 10) { workspace.selection == nil }
        if isScrolledDown {
            let start = CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.7)
            let touches = try await putFingerOnTheList(at: start, in: window)
            await touches.slide(to: [CGPoint(x: start.x, y: start.y - 350)], steps: 20)
            await touches.hold(seconds: 0.1)
            touches.end()
            let list = try XCTUnwrap(fileList(in: window))
            try await waitUntil("the list lies still", timeoutSeconds: 10) { !list.isTracking && !list.isDecelerating }
            XCTAssertGreaterThan(list.contentOffset.y + list.adjustedContentInset.top, 250, "The list is scrolled down.")
        }
        await workspace.open(try VaultPath("Note 110.md"))
        try await waitUntil("the note in front", timeoutSeconds: 10) { self.isNoteInFront(in: window) }
        return (workspace, window)
    }

    private func swipeAnchor(in view: UIView) -> PhoneBackSwipeAnchorView? {
        (view as? PhoneBackSwipeAnchorView) ?? view.subviews.lazy.map(swipeAnchor).first { found in found != nil } ?? nil
    }

    private func isNoteInFront(in window: UIWindow) -> Bool {
        guard let anchor = swipeAnchor(in: window), anchor.window != nil else { return false }
        let stack = sequence(first: anchor as UIResponder, next: \.next).lazy.compactMap { responder in responder as? UINavigationController }.first
        return stack?.transitionCoordinator == nil
    }

    /// What the note bar's Home does, from the column's edge swipe, which has the same action.
    private func goHome(in window: UIWindow) async throws {
        try await waitUntil("the note's way Home", timeoutSeconds: 10) { self.isNoteInFront(in: window) }
        let anchor = try XCTUnwrap(swipeAnchor(in: window))
        let action = Mirror(reflecting: anchor).children.first { child in child.label == "goHome" }?.value as? () -> Void
        try XCTUnwrap(action, "The swipe has Home's action.")()
    }

    /// A finger on the list as soon as it takes one: until then the slide from the note has the touches.
    private func putFingerOnTheList(at point: CGPoint, in window: UIWindow) async throws -> SynthesizedTouches {
        try await waitUntil("the list takes touches", timeoutSeconds: 10) {
            guard let list = self.fileList(in: window), let touched = window.hitTest(point, with: nil) else { return false }
            return touched.isDescendant(of: list)
        }
        let touches = SynthesizedTouches(window: window)
        touches.askViews(at: point)
        touches.begin(at: [point])
        return touches
    }

    private func tenMoreFrames(of watch: ListWatch) async throws {
        let enough = watch.frames.count + 10
        try await waitUntil("ten more frames", timeoutSeconds: 10) { watch.frames.count >= enough }
    }

    /// HUNT-2162: 0.7 s after Home the list was taken back to its top from under the finger that scrolled it.
    func testAFingerThatScrollsTheListAtOnceKeepsIt() async throws {
        guard isPhone else { return }
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (workspace, window) = try await openNoteFromALongList()
        let watch = ListWatch(list: { self.fileList(in: window) }, isNoteOpen: { workspace.selection != nil })
        defer { watch.stop() }
        try await goHome(in: window)
        let start = CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.7)
        let touches = try await putFingerOnTheList(at: start, in: window)
        // Longer than the slide and the closing took together.
        await touches.slide(to: [CGPoint(x: start.x, y: start.y - 350)], steps: 75)
        XCTAssertNotNil(workspace.selection, "The note left waits while the finger has the list.")
        await touches.hold(seconds: 0.1)
        touches.end()
        try await waitUntil("the note left closes once the list lies still", timeoutSeconds: 10) { workspace.selection == nil }
        try await tenMoreFrames(of: watch)

        let whileDown = watch.frames.filter(\.isFingerDown).map(\.offset)
        XCTAssertGreaterThan(whileDown.count, 20)
        for (earlier, later) in zip(whileDown, whileDown.dropFirst()) {
            XCTAssertGreaterThanOrEqual(later, earlier - 1, "The list goes only where the finger takes it.")
        }
        let end = try XCTUnwrap(watch.frames.last)
        XCTAssertGreaterThan(end.offset, end.top + 250, "It stays where the finger left it.")
    }

    /// HUNT-2163: a list scrolled down slid in at its old place and went to its top once the slide was over.
    func testAListScrolledDownSlidesInAtItsTop() async throws {
        guard isPhone else { return }
        let (workspace, window) = try await openNoteFromALongList(isScrolledDown: true)
        let watch = ListWatch(list: { self.fileList(in: window) }, isNoteOpen: { workspace.selection != nil })
        defer { watch.stop() }
        try await goHome(in: window)
        try await waitUntil("the note left closes behind the list", timeoutSeconds: 10) { workspace.selection == nil }
        try await tenMoreFrames(of: watch)

        let whileSliding = watch.frames.filter(\.isNoteOpen)
        XCTAssertGreaterThan(whileSliding.count, 5)
        // The first frames still show the note: the list goes to its top as the slide begins.
        for frame in whileSliding.suffix(whileSliding.count * 2 / 3) {
            XCTAssertEqual(frame.offset, frame.top, accuracy: 1, "At its top while it slides in.")
        }
        let end = try XCTUnwrap(watch.frames.last)
        XCTAssertEqual(end.offset, end.top, accuracy: 1)
    }

    /// The list's throw never ends when another list takes its place: the note left closes all the same.
    func testTheNoteLeftClosesWhenAnotherListTakesTheThrownListsPlace() async throws {
        guard isPhone else { return }
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (workspace, window) = try await openNoteFromALongList()
        try await goHome(in: window)
        let start = CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.7)
        let touches = try await putFingerOnTheList(at: start, in: window)
        await touches.slide(to: [CGPoint(x: start.x, y: start.y - 300)], steps: 6)
        touches.end()
        try await waitUntil("the list is thrown", timeoutSeconds: 5) { self.fileList(in: window)?.isDecelerating == true }
        workspace.sidePanels.sidebarPanel = .tags
        try await waitUntil("the note left closes", timeoutSeconds: 10) { workspace.selection == nil }
        XCTAssertFalse(workspace.fileTreeContents.isListScrolledByFinger)
    }
}
#endif
