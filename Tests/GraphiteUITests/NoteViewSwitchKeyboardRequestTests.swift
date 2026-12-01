/**
 * File: NoteViewSwitchKeyboardRequestTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A note's request to start editing when its editor shows (a note just created) does not outlive a switch
 *              of the note's view: switching to Live Preview or Source never raises the keyboard by itself.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class NoteViewSwitchKeyboardRequestTests: XCTestCase {
    private var vault: URL!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "ViewSwitchKeyboardVault", for: self).root
    }

    private func makeSession() async throws -> MarkdownSession {
        let path = try VaultPath("Fresh.md")
        try Data().write(to: vault.appendingPathComponent("Fresh.md"))
        let store = VaultStore(root: vault)
        return try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
    }

    func testSwitchingFromReadingToLivePreviewEndsTheRequestToStartEditing() async throws {
        let session = try await makeSession()
        session.viewMode = .reading
        session.startsEditingWhenShown = true
        session.viewMode = .livePreview
        XCTAssertFalse(session.startsEditingWhenShown)
    }

    func testSwitchingFromReadingToSourceEndsTheRequestToStartEditing() async throws {
        let session = try await makeSession()
        session.viewMode = .reading
        session.startsEditingWhenShown = true
        session.viewMode = .source
        XCTAssertFalse(session.startsEditingWhenShown)
    }

    func testSwitchingBetweenLivePreviewAndSourceEndsTheRequestToo() async throws {
        let session = try await makeSession()
        session.viewMode = .livePreview
        session.startsEditingWhenShown = true
        session.viewMode = .source
        XCTAssertFalse(session.startsEditingWhenShown)
    }

    func testANoteJustCreatedInAnEditingViewKeepsItsRequestUntilItsEditorShows() async throws {
        let session = try await makeSession()
        session.viewMode = .livePreview
        session.startsEditingWhenShown = true
        session.viewMode = .livePreview
        XCTAssertTrue(session.startsEditingWhenShown, "choosing the view already shown changes nothing")
    }
}
