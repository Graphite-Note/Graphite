/**
 * File: RepeatedClickTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A double click on a button of a list whose rows move presses it once: its second click removed the next
 *              item of a property too, and in a base's property sheet it chose the note that took the clicked one's place.
 *              Clicks that are meant, slower ones or a third, each press it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class RepeatedClickTests: XCTestCase {
    /// A click in the key window reaches its views at once, without bringing the test process in front.
    private final class AlwaysKeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    private var pressNumber = 0

    private func show(_ view: some View) -> NSWindow {
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = AlwaysKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: 400, height: 500, alignment: .topLeading))
        window.showInvisibly()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.close()
            NSApp.discardEvents(matching: .any, before: nil)
        }
        return window
    }

    /// Clicks as the system tells them, the second of a double click with a count of two.
    private func click(at point: CGPoint, count: Int, in window: NSWindow) throws {
        try click(at: point, clickCounts: Array(1...count), in: window)
    }

    private func click(at point: CGPoint, clickCounts: [Int], in window: NSWindow) throws {
        // A tenth of a second apart, however long the views take between them.
        let firstClickTime = ProcessInfo.processInfo.systemUptime
        for (clickIndex, clickCount) in clickCounts.enumerated() {
            pressNumber += 1
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                             timestamp: firstClickTime + 0.1 * Double(clickIndex), windowNumber: window.windowNumber,
                                                             context: nil, eventNumber: pressNumber, clickCount: clickCount, pressure: 1))
                NSApp.postEvent(event, atStart: false)
            }
            while let next = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
        }
    }

    /// Whether each click is taken as the second of a double click, clicked at these times with these click counts.
    private func isRepeated(clicks: [(time: TimeInterval, clickCount: Int)]) throws -> [Bool] {
        let repeatedClick = RepeatedClick()
        return try clicks.map { click in
            repeatedClick.isRepeated(try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: click.time,
                                                                      windowNumber: 0, context: nil, eventNumber: 0, clickCount: click.clickCount,
                                                                      pressure: 1)))
        }
    }

    func testOnlyTheSecondClickOfADoubleClickIsRepeated() throws {
        XCTAssertFalse(RepeatedClick().isRepeated(nil))
        XCTAssertEqual(try isRepeated(clicks: [(100, 1), (100.15, 2)]), [false, true])
        XCTAssertEqual(try isRepeated(clicks: [(200, 1), (200.2, 2), (200.4, 3), (200.6, 4)]), [false, true, false, false],
                       "Someone clearing one value after another goes on clicking.")
        // With a long double-click time in System Settings the system counts clicks far apart as one double click.
        XCTAssertEqual(try isRepeated(clicks: [(300, 1), (300.5, 2), (302, 3)]), [false, false, false])
        XCTAssertEqual(try isRepeated(clicks: [(400, 2)]), [false], "The first click pressed no button here.")
    }

    func testAKeyAndVoiceOverAlwaysPressAButton() throws {
        // VoiceOver presses without an event, and the last click is still the application's current one.
        XCTAssertEqual(try isRepeated(clicks: [(500, 1), (500.1, 2), (500.1, 2)]), [false, true, false])
        // A key has no click count, and asking for it raises an exception.
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 500.15, windowNumber: 0, context: nil,
                                                 characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        let repeatedClick = RepeatedClick()
        XCTAssertFalse(repeatedClick.isRepeated(key))
    }

    func testADoubleClickOnAnItemsRemoveButtonRemovesThatItemOnly() async throws {
        let property = ListProperty(items: ["one", "two", "six"])
        let window = show(ListPropertyItems(property: property))
        // The first item's button is found by clicking along the row, which is about 24 points high, from its end leftwards.
        var buttonPoint: CGPoint?
        for horizontal in stride(from: CGFloat(4), to: 100, by: 4) where buttonPoint == nil {
            let point = CGPoint(x: horizontal, y: 500 - 12)
            try click(at: point, count: 1, in: window)
            if property.items.count == 2 { buttonPoint = point }
        }
        let point = try XCTUnwrap(buttonPoint, "The remove button is clicked.")
        property.items = ["one", "two", "six"]
        window.layoutIfNeeded()
        try await waitUntil("the items are shown again") { property.shownItems == ["one", "two", "six"] }
        try click(at: point, count: 2, in: window)
        XCTAssertEqual(property.items, ["two", "six"])
        // A click of its own removes the next one.
        try await waitUntil("the item is gone") { property.shownItems == ["two", "six"] }
        try click(at: point, count: 1, in: window)
        XCTAssertEqual(property.items, ["six"])

        // A third quick click is meant, and removes the next one.
        property.items = ["one", "two", "six"]
        try await waitUntil("the items are shown again") { property.shownItems == ["one", "two", "six"] }
        window.layoutIfNeeded()
        try click(at: point, count: 2, in: window)
        try await waitUntil("the item is gone") { property.shownItems == ["two", "six"] }
        try click(at: point, clickCounts: [3], in: window)
        XCTAssertEqual(property.items, ["six"])
    }

    func testADoubleClickOnANoteOfTheRelationPickerChoosesItAndNoOther() async throws {
        let notes = try ["Notes/One.md", "Notes/Two.md", "Notes/Six.md"].map { path in try VaultPath(path) }
        let editing = BaseRelationEditing(isRelation: { true }, currentChoices: { [] },
                                          candidates: { _ in notes.map { path in BaseRelationCandidate(path: path, source: .sameFolder) } },
                                          linkTarget: { path in path.stem }, shape: .list)
        let state = BaseRelationPickerState()
        let shownChoices = ShownChoices()
        let window = show(Form { BaseRelationPicker(editing: editing, state: state) }.formStyle(.grouped)
            .modifier(ShownChoicesReader(state: state, shown: shownChoices)))
        try await waitUntil("the notes are offered") { state.candidates.count == 3 && state.hasLoadedChoices }
        window.layoutIfNeeded()
        // The second note's row is found by clicking down the sheet until a note is chosen.
        var chosenPoint: CGPoint?
        for vertical in stride(from: CGFloat(60), to: 400, by: 6) where chosenPoint == nil {
            let point = CGPoint(x: 60, y: 500 - vertical)
            try click(at: point, count: 1, in: window)
            await ManualClock.letResumedTasksRun()
            if !state.choices.isEmpty { chosenPoint = point }
        }
        let point = try XCTUnwrap(chosenPoint, "A note's row is clicked.")
        let firstChoice = try XCTUnwrap(state.choices.first)
        try await waitUntil("the choice is shown") { window.layoutIfNeeded(); return shownChoices.choices == [firstChoice] }
        state.remove(firstChoice)
        try await waitUntil("the choice is gone") { window.layoutIfNeeded(); return shownChoices.choices.isEmpty }
        try click(at: point, count: 2, in: window)
        try await waitUntil("the note is chosen") { !state.choices.isEmpty }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(state.choices, [firstChoice], "The second click neither removes the note nor chooses another.")
    }

    @MainActor private final class ShownChoices {
        var choices: [BaseRelationChoice] = []
    }

    /// Tells which choices the picker was last drawn with.
    private struct ShownChoicesReader: ViewModifier {
        let state: BaseRelationPickerState
        let shown: ShownChoices

        func body(content: Content) -> some View {
            content.onChange(of: state.choices, initial: true) { _, choices in shown.choices = choices }
        }
    }

    @MainActor @Observable fileprivate final class ListProperty {
        var items: [String]
        @ObservationIgnored var shownItems: [String] = []

        init(items: [String]) { self.items = items }
    }

    private struct ListPropertyItems: View {
        let property: ListProperty

        var body: some View {
            let items = property.items
            HStack(spacing: 6) {
                PropertyItems(items: items, style: .plain, isEditable: true, follow: nil) { remainingItems in property.items = remainingItems }
            }
            .onChange(of: items, initial: true) { _, shownItems in property.shownItems = shownItems }
        }
    }
}
#endif
