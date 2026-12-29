/**
 * File: CanvasCardEnvironmentTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What a canvas shows its cards with is the same after an update that changed nothing they show, so the cards
 *              are left alone, and another one after every change they do show.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class CanvasCardEnvironmentTests: XCTestCase {
    private let bed = WorkspaceModelTestBed()
    /// The pane keeps its own while it is shown; one that is not shown would give another each time.
    private let renderCache = CanvasCardRenderCache()

    override func tearDown() async throws { bed.tearDown() }

    func testAnUpdateThatChangesNothingTheCardsShowGivesThemTheSame() async throws {
        let (workspace, pane) = try await openedCanvas()
        let environment = try XCTUnwrap(pane.cardEnvironment(keepingBuildsIn: renderCache))
        XCTAssertNotNil(environment.baseContext, "The cards can show bases, whose context is made again each time too.")

        XCTAssertEqual(pane.cardEnvironment(keepingBuildsIn: renderCache), environment)
        workspace.sidePanels.show(.tags)
        workspace.sidebarSearch.query = "words"
        XCTAssertEqual(pane.cardEnvironment(keepingBuildsIn: renderCache), environment)
    }

    func testEveryChangeTheCardsShowGivesThemAnother() async throws {
        let (workspace, pane) = try await openedCanvas()
        var environment = try XCTUnwrap(pane.cardEnvironment(keepingBuildsIn: renderCache))
        func assertChanged(_ change: String, line: UInt = #line) throws {
            let changedEnvironment = try XCTUnwrap(pane.cardEnvironment(keepingBuildsIn: renderCache), line: line)
            XCTAssertNotEqual(changedEnvironment, environment, change, line: line)
            environment = changedEnvironment
        }

        var largerText = workspace.appearance.settings
        largerText.baseFontSize = workspace.appearance.baseFontSize + 2
        workspace.appearance.show(largerText)
        try assertChanged("The text size.")
        workspace.drawingVersion += 1
        try assertChanged("A drawing was saved.")
        workspace.embeddedFileChanges.recordChanges(of: [try VaultPath("Note.md")])
        try assertChanged("A file a card may show changed.")
        workspace.vaultSettings.usesStrictLineBreaks.toggle()
        try assertChanged("Strict line breaks.")
        workspace.vaultSettings.newNoteLocation = .specifiedFolder("Elsewhere")
        try assertChanged("Where a base on a card makes a new note.")
        workspace.propertyTypesVersion += 1
        try assertChanged("A property was given another type.")
        workspace.preferences.setEnabled(.bases, false)
        try assertChanged("Bases were turned off.")
        var environmentWithTheOtherOffer = environment
        environmentWithTheOtherOffer.pluginsTurnOnOffer = environment.pluginsTurnOnOffer == nil ? CommunityPluginsTurnOnOffer {} : nil
        XCTAssertNotEqual(environmentWithTheOtherOffer, environment, "The offer to turn plugins on came or went, with no plugins running either way.")
        let session = pane.session
        XCTAssertNotEqual(CanvasPane(session: session, workspace: workspace, tabID: UUID(), isFocused: true).cardEnvironment(keepingBuildsIn: renderCache), environment,
                          "Another tab, whose side of the split the files open on.")
    }

    #if os(macOS)
    /// The way the board's views hold it: SwiftUI evaluates them again for another one, and not for the same made again.
    func testAViewShownWithTheSameEnvironmentIsNotEvaluatedAgain() async throws {
        let (workspace, pane) = try await openedCanvas()
        let evaluations = Evaluations()
        func readers() throws -> some View {
            ReaderOfTheCards(environment: try XCTUnwrap(pane.cardEnvironment(keepingBuildsIn: renderCache)), evaluations: evaluations).frame(width: 40, height: 40)
        }
        let hostingView = NSHostingView(rootView: try readers())
        hostingView.frame = NSRect(x: 0, y: 0, width: 40, height: 40)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { @MainActor in window.contentView = nil; window.orderOut(nil) }
        try await waitUntil("the reader is shown") { hostingView.layoutSubtreeIfNeeded(); return evaluations.count > 0 }

        // SwiftUI learns how to compare a view's values in the background, so its first updates still reach every view.
        try await waitUntil("the same environment made again reaches no view") {
            let countBefore = evaluations.count
            guard let sameReaders = try? readers() else { return false }
            hostingView.rootView = sameReaders
            hostingView.layoutSubtreeIfNeeded()
            return evaluations.count == countBefore
        }

        let countBefore = evaluations.count
        workspace.drawingVersion += 1
        hostingView.rootView = try readers()
        try await waitUntil("a drawing saved reaches the view") { hostingView.layoutSubtreeIfNeeded(); return evaluations.count > countBefore }
    }
    #endif

    private func openedCanvas() async throws -> (workspace: WorkspaceModel, pane: CanvasPane) {
        let board = #"{"nodes":[{"id":"t","type":"text","text":"Words","x":0,"y":0,"width":200,"height":100}],"edges":[]}"#
        let (workspace, _) = try await bed.openedWorkspace(files: ["Board.canvas": board, "Note.md": "Words"])
        let tabID = try await bed.open("Board.canvas", in: workspace)
        let session = try XCTUnwrap(workspace.document(for: tabID).canvasSession)
        return (workspace, CanvasPane(session: session, workspace: workspace, tabID: tabID, isFocused: true))
    }
}

#if os(macOS)
import AppKit

@MainActor
private final class Evaluations {
    var count = 0
}

private struct ReaderOfTheCards: View {
    let environment: CanvasCardEnvironment
    let evaluations: Evaluations

    var body: some View {
        evaluations.count += 1
        return Text(verbatim: environment.canvasPath.name)
    }
}
#endif
