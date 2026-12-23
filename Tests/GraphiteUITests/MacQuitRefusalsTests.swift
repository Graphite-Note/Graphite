/**
 * File: MacQuitRefusalsTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Quitting saves again what came up while it waited, tells a refusal in a window that can be seen, and offers
 *              quitting all the same from the second refusal in a row. No alert is shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
@testable import GraphiteUI

@MainActor
final class MacQuitRefusalsTests: XCTestCase {
    @MainActor
    private final class WindowState {
        var problems: [String] = []
        var saves = 0
        /// What is typed or moved while other windows are saved, one after another.
        var laterWork = 0
    }

    private func window(_ state: WindowState) -> OpenWindow {
        OpenWindow(name: { "Window" }, isRecording: { false }, isReadingAloud: { false }, stopReadingAloud: {},
                   saveOpenDocuments: { state.saves += 1; if state.saves > 1 { state.laterWork -= 1 } },
                   hasMoreToSave: { state.laterWork > 0 }, keepUnsavedDocuments: { _ in true },
                   presentProblem: { problem in state.problems.append(problem) }, hasVaultOpen: { _ in false }, openVaultIdentifier: { nil },
                   hasFileInTab: { _ in false }, follow: { _ in }, corePluginDidSwitch: { _, _ in })
    }

    func testWhatIsTypedInAWindowAlreadySavedIsSavedToo() async {
        let state = WindowState()
        state.laterWork = 2

        let failure = await GraphiteApplicationDelegate.saveUntilNothingIsLeft([window(state)], isAnswered: { false })

        XCTAssertNil(failure)
        XCTAssertEqual(state.saves, 3)
        XCTAssertEqual(state.laterWork, 0)
    }

    func testSavingAgainEndsOnceQuittingIsDecided() async {
        let state = WindowState()
        state.laterWork = 100
        _ = await GraphiteApplicationDelegate.saveUntilNothingIsLeft([window(state)], isAnswered: { state.saves == 2 })
        XCTAssertEqual(state.saves, 2)
    }

    func testTheFirstRefusalIsToldInAWindowTheOtherWindowsCloseLeaves() {
        let closed = WindowState(), open = WindowState()
        let closedWindow = window(closed), openWindow = window(open)
        closedWindow.isClosed = true
        let refusals = MacQuitRefusals()

        refusals.quittingWasRefused(for: .saveTooSlow, by: closedWindow, among: [closedWindow, openWindow])

        XCTAssertEqual(open.problems, [QuitBlockingReason.saveTooSlow.presentedMessage])
        XCTAssertEqual(closed.problems, [])
        XCTAssertFalse(refusals.isAsking)
        XCTAssertNil(MacQuitRefusals.windowToTell(of: closedWindow, among: [closedWindow]), "With no window, an alert says it.")
        refusals.quittingWentAhead()
        XCTAssertEqual(refusals.refusalsInARow, 0)
    }

    func testReturnDoesNotQuitAndEscapeCancels() {
        let question = QuitAnywayQuestion(reason: .saveTooSlow, losses: ["A file you pasted or dropped, which is not in the vault yet."])
        let alert = question.alert()
        XCTAssertEqual(alert.buttons.map(\.title), ["Cancel", "Quit Anyway"])
        XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["\u{1b}", ""])
        XCTAssertTrue(alert.buttons[1].hasDestructiveAction)
        XCTAssertTrue(alert.informativeText.contains("A file you pasted"))
    }
}
#endif
