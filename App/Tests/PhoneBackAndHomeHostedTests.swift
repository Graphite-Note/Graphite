/**
 * File: PhoneBackAndHomeHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPhone's Back and Home in the window: Back is shown only with a previous note and goes to it, Home
 *              and the swipe from the left edge bring the file list at the vault's root, and the next note opened there
 *              goes back to the note left.
 *
 * Authors: Bahey Shalash
 * Version: 1.1
 * Date: 31/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Run on the iPhone simulator: an iPad has the window's Back and Forward instead, and each test returns there. The
/// window is the root view of a small vault of made-up notes; nothing here plays sound.
@MainActor
final class PhoneBackAndHomeHostedTests: SettingsHostedTestCase {
    private let first = "First.md"
    private let second = "Second.md"
    private let third = "Third.md"

    private func openVault() async throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "PhoneBackAndHome", files: [
            first: "# First\n\nGoes on to [[Second]].\n",
            second: "# Second\n\nReached by a link.\n",
            third: "# Third\n\nOpened from the file list.\n",
        ], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    private func identifier(of object: NSObject) -> String? { (object as? UIAccessibilityIdentification)?.accessibilityIdentifier }

    private func homeButton(in controller: UIViewController) async throws -> NSObject {
        try await element(in: controller, "Home in the note's bar") { object in
            self.identifier(of: object) == "phoneHomeButton" || object.accessibilityLabel == "Home"
        }
    }

    private func backButton(in controller: UIViewController) -> NSObject? {
        find(in: controller) { object in self.identifier(of: object) == "phoneBackButton" || object.accessibilityLabel?.hasPrefix("Back to ") == true }
    }

    /// Presses a button of the bar. In iPhone Duo's side column Back is a bar button of UIKit's own, which answers a finger
    /// but neither `accessibilityActivate` nor a synthesized touch: its control is told that it was pressed.
    private func press(_ button: NSObject) async {
        func control(in view: UIView) -> UIControl? { (view as? UIControl) ?? view.subviews.lazy.compactMap(control(in:)).first }
        if button.accessibilityActivate() { return }
        if let control = (button as? UIView).flatMap(control(in:)) { control.performPrimaryAction() } else { await tap(button) }
    }

    private func swipeAnchors(in view: UIView) -> [PhoneBackSwipeAnchorView] {
        ((view as? PhoneBackSwipeAnchorView).map { anchor in [anchor] } ?? []) + view.subviews.flatMap(swipeAnchors)
    }

    func testBackIsShownOnlyWithAPreviousNoteAndHomeLeadsToANoteThatGoesBackToTheNoteLeft() async throws {
        guard isPhone else { return }
        let workspace = try await openVault()
        await workspace.open(try VaultPath(first))
        let controller = try host(GraphiteRootView(workspace: workspace))

        _ = try await homeButton(in: controller)
        XCTAssertNil(backButton(in: controller), "The tab's first note has no Back.")

        // A link followed: Back names the note it goes to.
        await workspace.open(try VaultPath(second))
        try await waitUntil("Back to First", timeoutSeconds: 10) { self.backButton(in: controller)?.accessibilityLabel == "Back to First" }

        // Home: the list at the vault's root, the note closed once the list is in front.
        workspace.sidePanels.sidebarPanel = .tags
        await follow(try await homeButton(in: controller))
        try await waitUntil("the note left closes behind the list", timeoutSeconds: 10) { workspace.selection == nil }
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .files)
        XCTAssertEqual(workspace.history.current?.name, second, "The empty tab goes on with the closed tab's history.")

        // A note opened from the list goes back to the note left, then Back goes there.
        await workspace.open(try VaultPath(third))
        try await waitUntil("Back to Second", timeoutSeconds: 10) { self.backButton(in: controller)?.accessibilityLabel == "Back to Second" }
        await press(try XCTUnwrap(backButton(in: controller)))
        try await waitUntil("Second in front", timeoutSeconds: 10) { workspace.selection?.name == second }
        XCTAssertEqual(workspace.history.entries.map(\.name), [first, second, third])
    }

    /// Asked 2026-12-07: Home showed the note left inside its folders. Opening a note opens none of them; Show in File
    /// List, in Home's long press, shows the note in its folders with the note kept open. Asked 2026-12-09 (#220): Home
    /// leaves the folders as they were, so the folder a note was opened from is still open.
    func testHomeLeavesTheFoldersAsTheyWereAndShowInFileListOpensTheNotes() async throws {
        guard isPhone else { return }
        let lecture = "Course/Week 1/Lecture.md"
        let vault = try TemporaryVault.make(prefix: "PhoneHomeFolders", files: [first: "# First\n", lecture: "# Lecture\n\nInside two folders.\n"],
                                            for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let wayDown: Set<VaultPath> = [try VaultPath("Course"), try VaultPath("Course/Week 1")]
        await workspace.open(try VaultPath(lecture))
        let controller = try host(GraphiteRootView(workspace: workspace))
        let home = try await homeButton(in: controller)
        XCTAssertTrue(workspace.expandedFolders.isDisjoint(with: wayDown), "Opening the note does not open its folders in the list.")

        workspace.expandedFolders.formUnion(wayDown)
        await follow(home)
        try await waitUntil("the note left closes behind the list", timeoutSeconds: 10) { workspace.selection == nil }
        XCTAssertTrue(workspace.expandedFolders.isSuperset(of: wayDown), "Home leaves open the folders the note was opened from.")

        workspace.expandedFolders.subtract(wayDown)

        await workspace.open(try VaultPath(lecture))
        XCTAssertTrue(workspace.expandedFolders.isDisjoint(with: wayDown), "Opening the note again opens none of its folders.")
        // What Show in File List does (`PhoneBackActions.showInFileList`): a menu's items are out of a hosted test's reach.
        workspace.revealCurrentFile()
        try await waitUntil("the note's folders open in the list", timeoutSeconds: 10) { workspace.expandedFolders.isSuperset(of: wayDown) }
        XCTAssertEqual(workspace.selection?.rawValue, lecture, "The note stays open behind the list.")
    }

    func testTheSwipeFromTheLeftEdgeGoesHomeNotToThePreviousNote() async throws {
        guard isPhone else { return }
        let workspace = try await openVault()
        await workspace.open(try VaultPath(first))
        await workspace.open(try VaultPath(second))
        let controller = try host(GraphiteRootView(workspace: workspace))
        _ = try await homeButton(in: controller)
        try await waitUntil("Back to First", timeoutSeconds: 10) { self.backButton(in: controller)?.accessibilityLabel == "Back to First" }
        // A screen-edge pan takes no synthesized touch: the swipe's anchor is told the finger's travel instead.
        let anchor = try XCTUnwrap(swipeAnchors(in: try XCTUnwrap(window)).first, "The note's column has the swipe.")
        let width = try XCTUnwrap(window).bounds.width
        workspace.sidebarSearch.query = "Second"
        anchor.follow(state: .began, translation: 0, velocity: 0)
        anchor.follow(state: .changed, translation: width * 0.4, velocity: 0)
        anchor.follow(state: .changed, translation: width * 0.7, velocity: 0)
        anchor.follow(state: .ended, translation: width * 0.7, velocity: 0)

        try await waitUntil("the file list in front and the note left closed", timeoutSeconds: 10) { workspace.selection == nil }
        XCTAssertEqual(workspace.history.current?.name, second, "The swipe went Home, not back to First.")
        XCTAssertEqual(workspace.layout.closedPaths.map(\.name), [second])
        XCTAssertEqual(workspace.sidebarSearch.query, "", "The list shows the vault's root, not a search.")
    }

    /// How long after the finger lifts the file list takes touches again: until then the slide's pictures cover it.
    func testTheListAnswersSoonAfterTheSwipeIsLetGo() async throws {
        guard isPhone else { return }
        let workspace = try await openVault()
        await workspace.open(try VaultPath(first))
        let controller = try host(GraphiteRootView(workspace: workspace))
        _ = try await homeButton(in: controller)
        let window = try XCTUnwrap(window)
        let anchor = try XCTUnwrap(swipeAnchors(in: window).first)
        let width = window.bounds.width
        anchor.follow(state: .began, translation: 0, velocity: 0)
        let slide = try XCTUnwrap(anchor.slideView)
        anchor.follow(state: .changed, translation: width * 0.6, velocity: 600)
        let letGo = ContinuousClock.now
        anchor.follow(state: .ended, translation: width * 0.6, velocity: 600)
        var tappableAfter: Duration?, closedAfter: Duration?, shownAfter: Duration?
        try await waitUntil("the slide gone and the note closed", timeoutSeconds: 10) {
            if tappableAfter == nil, slide.superview == nil || !slide.isUserInteractionEnabled { tappableAfter = ContinuousClock.now - letGo }
            if closedAfter == nil, workspace.selection == nil { closedAfter = ContinuousClock.now - letGo }
            if shownAfter == nil, slide.superview == nil { shownAfter = ContinuousClock.now - letGo }
            return shownAfter != nil && closedAfter != nil
        }
        // Measured on 2026-12-30: 1.53 s to both before the slide, the stack's way back and the fade were shortened. On a
        // busy Mac iOS 26.5 takes up to 1.2 s to the first and 2.1 s to the second, as its fade reports its end late, unseen.
        XCTAssertLessThan(try XCTUnwrap(tappableAfter), .milliseconds(1400), "The list takes touches.")
        XCTAssertLessThan(try XCTUnwrap(shownAfter), .seconds(3), "The slide's pictures are gone.")
        print("SWIPETIMING tappable=\(String(describing: tappableAfter)) closed=\(String(describing: closedAfter)) uncovered=\(String(describing: shownAfter))")
    }

    /// The slide covers the column only, below the bar: the list's bar is pictured over the stack's, or the top is empty
    /// from the note's bar fading out until the list itself comes.
    func testTheListsBarIsThereAsTheNoteSlidesAway() async throws {
        guard isPhone else { return }
        let workspace = try await openVault()
        let controller = try host(GraphiteRootView(workspace: workspace))
        // Opened from the list on screen, as by a tap: that is when its pictures are taken.
        _ = try await element(in: controller, "Third in the file list") { object in object.accessibilityLabel?.contains("Third") == true }
        await workspace.open(try VaultPath(first))
        _ = try await homeButton(in: controller)
        // Home is found before the note is in front, and before the list is told of it and pictured: a finger swipes once
        // the list's page has left the screen.
        try await waitUntil("the list's page gone behind the note", timeoutSeconds: 10) {
            self.find(in: controller) { object in object.accessibilityLabel?.contains("Third") == true } == nil
        }
        let window = try XCTUnwrap(window)
        let anchor = try XCTUnwrap(swipeAnchors(in: window).first)
        let width = window.bounds.width
        anchor.follow(state: .began, translation: 0, velocity: 0)
        let bar = try XCTUnwrap(anchor.barPictureView, "The list's bar is pictured.")
        XCTAssertNotNil(bar.window)
        XCTAssertEqual(bar.alpha, 0, accuracy: 0.01)
        anchor.follow(state: .changed, translation: width * 0.6, velocity: 600)
        XCTAssertEqual(bar.alpha, 1, accuracy: 0.01)
        anchor.follow(state: .ended, translation: width * 0.6, velocity: 600)
        try await waitUntil("the list's bar picture gone", timeoutSeconds: 10) { bar.superview == nil }
        XCTAssertNil(workspace.selection)
    }

    /// The note let go past the middle runs home by itself; a finger that catches it on the way decides again.
    func testAFingerCatchesTheNoteOnItsWayHomeAndTakesItBack() async throws {
        let list = UIViewController(), note = UIViewController()
        let navigation = UINavigationController(rootViewController: list)
        navigation.pushViewController(note, animated: false)
        _ = try host(AnyView(ShownController(controller: navigation)))
        var timesGoneHome = 0
        let anchor = PhoneBackSwipeAnchorView(fileListSnapshot: PhoneFileListSnapshot())
        note.view.addSubview(anchor)
        anchor.update { timesGoneHome += 1 }
        let width = note.view.bounds.width
        XCTAssertGreaterThan(width, 0)
        // The swipe is put on the note's page once that page is in the window.
        try await waitUntil("the page has its swipe", timeoutSeconds: 10) {
            note.view.gestureRecognizers?.contains { recognizer in recognizer is UIScreenEdgePanGestureRecognizer } ?? false
        }

        anchor.follow(state: .began, translation: 0, velocity: 0)
        anchor.follow(state: .changed, translation: width * 0.6, velocity: 0)
        anchor.follow(state: .ended, translation: width * 0.6, velocity: 0)
        XCTAssertTrue(anchor.isSliding, "The note is on its way home.")
        // Caught at once, dragged back to the edge and let go there.
        anchor.followCaught(state: .began, translation: 0, velocity: 0)
        anchor.followCaught(state: .changed, translation: -width * 0.5, velocity: 0)
        anchor.followCaught(state: .ended, translation: -width * 0.5, velocity: 0)
        try await waitUntil("the note is back in its place", timeoutSeconds: 10) { !anchor.isSliding }
        XCTAssertEqual(timesGoneHome, 0, "The note was taken back: Home was not gone to.")

        // The next swipe goes home as before, and then there is nothing left to catch.
        anchor.follow(state: .began, translation: 0, velocity: 0)
        anchor.follow(state: .changed, translation: width * 0.8, velocity: 0)
        anchor.follow(state: .ended, translation: width * 0.8, velocity: 0)
        try await waitUntil("Home", timeoutSeconds: 10) { timesGoneHome == 1 }
        anchor.followCaught(state: .began, translation: 0, velocity: 0)
        anchor.followCaught(state: .ended, translation: -width, velocity: 0)
        XCTAssertFalse(anchor.isSliding)
        XCTAssertEqual(timesGoneHome, 1)
    }

    private struct ShownController: UIViewControllerRepresentable {
        let controller: UIViewController
        func makeUIViewController(context: Context) -> UIViewController { controller }
        func updateUIViewController(_ controller: UIViewController, context: Context) {}
    }

    func testTheListsPictureIsLeftOutOnceTheListLooksAnotherWay() {
        let snapshot = PhoneFileListSnapshot()
        let size = CGSize(width: 400, height: 800)
        let light = UITraitCollection { traits in traits.userInterfaceStyle = .light; traits.preferredContentSizeCategory = .large }
        let picture = UIView(frame: CGRect(origin: .zero, size: size))
        snapshot.keep(picture, takenIn: light)
        XCTAssertIdentical(snapshot.picture(forPageOf: size, in: light), picture)
        XCTAssertNil(snapshot.picture(forPageOf: CGSize(width: 800, height: 400), in: light), "The phone was turned.")
        XCTAssertNil(snapshot.picture(forPageOf: size, in: light.modifyingTraits { traits in traits.userInterfaceStyle = .dark }), "It is dark now.")
        XCTAssertNil(snapshot.picture(forPageOf: size, in: light.modifyingTraits { traits in traits.preferredContentSizeCategory = .extraLarge }))
        snapshot.drop()
        XCTAssertNil(snapshot.picture(forPageOf: size, in: light))
    }
}
#endif
