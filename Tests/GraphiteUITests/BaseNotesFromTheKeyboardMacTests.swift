/**
 * File: BaseNotesFromTheKeyboardMacTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Tab reaches each note of a base's table, list, cards, board and calendar, and Space or Return opens the
 *              note it stopped at.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// The stops are a button's, which the Mac offers only while keyboard navigation is on in System Settings. The tests ask for
/// them whatever the setting (`rowOpeningFocusInteractions`), and go from stop to stop as Tab does.
@MainActor
final class BaseNotesFromTheKeyboardMacTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var openedPaths: [VaultPath] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
    }

    // MARK: The views

    private var actions: BaseViewActions {
        BaseViewActions(openPath: { [weak self] path in self?.openedPaths.append(path) }, openLink: { _ in }, editRequest: { _, _, _ in nil },
                        beginEditing: { _ in }, toggleCheckbox: { _, _ in }, requestedCheckboxValue: { _ in nil }, thumbnails: BaseThumbnailStore(),
                        vaultRoot: URL(filePath: "/Keyboard test vault"), contentVersion: 0) // No picture is read.
    }

    /// Two notes of one status, due today, whose properties are listed in `order`.
    private func result(viewType: String, order: String) throws -> BaseQueryResult {
        let definition = try BaseDefinition.parse("views:\n  - type: \(viewType)\n    name: Notes\n    groupBy:\n      property: status\n"
            + "      direction: ASC\n    order: [\(order)]\n    startDate: due\n")
        let today = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let records = try [("Lab report.md", "09:00"), ("Signals exam.md", "11:00")].map { name, time in
            BaseFileRecord(path: try VaultPath(name), size: 1, createdDate: .now, modifiedDate: .now,
                           properties: try XCTUnwrap(BaseFrontmatter.entries(fromYAML: "status: Open\ncourse: Signals\ndue: \(today)T\(time)")))
        }
        return BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(), thisRecord: nil).run(viewIndex: 0, records: records)
    }

    private func view(ofType viewType: String, order: String) throws -> AnyView {
        let result = try result(viewType: viewType, order: order)
        return switch viewType {
        case "table": AnyView(BaseTableView(result: result, sortKeys: [], actions: actions, sort: { _, _ in }))
        case "list": AnyView(BaseListView(result: result, actions: actions))
        case "cards": AnyView(BaseCardsView(result: result, actions: actions))
        case "calendar": AnyView(BaseCalendarView(result: result, actions: actions, layoutMemoryKey: "Keyboard.base",
                                                  moves: BaseCalendarMoves(canMove: { _ in false }, move: { _, _, _ in }), editView: nil, defaultScope: .month))
        default: AnyView(BaseKanbanView(result: result, actions: actions, moves: BaseKanbanMoves(canMove: { _ in false }, move: { _, _ in })))
        }
    }

    // MARK: Going from stop to stop

    private func show(_ content: some View) -> SilentKeyWindow {
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content.environment(\.rowOpeningFocusInteractions, .automatic).frame(width: 900, height: 700))
        window.showInvisibly()
        window.claimsKeyboard = true
        window.becomeKey()
        windows.append(window)
        return window
    }

    private func press(_ character: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                                            windowNumber: window.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                                                            isARepeat: false, keyCode: keyCode)))
        }
    }

    /// The notes opened by a press of Space or Return at each of the first `count` stops, in the order the stops come.
    private func notesOpened(atStops count: Int, of content: some View, file: StaticString = #filePath, line: UInt = #line) async throws -> [String] {
        openedPaths = []
        let window = show(content)
        for stop in 1...count {
            let stopBefore = window.firstResponder
            try await waitUntil("stop \(stop) takes the keyboard", timeoutSeconds: 10, file: file, line: line) {
                window.contentView?.layoutSubtreeIfNeeded()
                window.selectNextKeyView(nil)
                return window.firstResponder !== stopBefore && window.firstResponder !== window
            }
            guard window.firstResponder !== stopBefore else { break }
            try press(stop.isMultiple(of: 2) ? "\r" : " ", keyCode: stop.isMultiple(of: 2) ? 36 : 49, in: window)
            try await waitUntil("stop \(stop) opens its note", timeoutSeconds: 10, file: file, line: line) { openedPaths.count >= stop }
        }
        return openedPaths.map(\.rawValue)
    }

    // MARK: Tests

    func testTabReachesTheNameOfEachNoteAndSpaceOrReturnOpensIt() async throws {
        for viewType in ["table", "list", "cards", "kanban", "calendar"] {
            let opened = try await notesOpened(atStops: 2, of: try view(ofType: viewType, order: "file.name, note.course"))
            XCTAssertEqual(opened, ["Lab report.md", "Signals exam.md"], "In the \(viewType)")
        }
    }

    /// A view whose first property is another one than the name still has a stop for each note, behind that property's value.
    func testANoteOpensFromTheKeyboardInAViewThatDoesNotShowItsName() async throws {
        for viewType in ["table", "list", "kanban"] {
            let opened = try await notesOpened(atStops: 2, of: try view(ofType: viewType, order: "note.course"))
            XCTAssertEqual(opened, ["Lab report.md", "Signals exam.md"], "In the \(viewType)")
        }
    }

    /// Return and Space with Command, Control or Option stay the menus' and the system's.
    func testAKeyWithControlAtANotesStopOpensNothing() async throws {
        let window = show(try view(ofType: "list", order: "file.name"))
        try await waitUntil("the first stop takes the keyboard", timeoutSeconds: 10) {
            window.contentView?.layoutSubtreeIfNeeded()
            window.selectNextKeyView(nil)
            return window.firstResponder !== window
        }
        try press("\r", keyCode: 36, modifiers: .control, in: window)
        try press(" ", keyCode: 49, in: window)
        try await waitUntil("Space alone opens the note", timeoutSeconds: 10) { openedPaths.count > 0 }
        XCTAssertEqual(openedPaths.map(\.rawValue), ["Lab report.md"])
    }
}
#endif
