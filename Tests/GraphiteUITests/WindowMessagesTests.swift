/**
 * File: WindowMessagesTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The messages of a window's alert wait for one another (HUNT-1789): none is replaced before it was read, the
 *              same one is shown once, and those of a vault that was closed go with it, unless they tell of written work.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WindowMessagesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    func testAMessageWaitsUntilTheOneShownIsDismissed() throws {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        workspace.errorMessage = "First"
        workspace.errorMessage = "Second"
        workspace.errorMessage.report(GraphiteError.unavailable("Third"))
        workspace.errorMessage.report(CancellationError())
        workspace.errorMessage = "Second"
        workspace.errorMessage = "First"

        XCTAssertEqual(workspace.errorMessage, "First")
        workspace.errorMessage = nil
        XCTAssertEqual(workspace.errorMessage, "Second\n\nThird", "What waited is one message.")
        workspace.errorMessage = nil
        XCTAssertNil(workspace.errorMessage)
        workspace.errorMessage = "First"
        XCTAssertEqual(workspace.errorMessage, "First", "A message read before is news when it comes again.")
    }

    /// A disk pulled out fails for every open folder and file: not one alert for each.
    func testManyMessagesWaitingAreShownAsOne() {
        var messages = WindowMessages()
        for number in 1...15 { messages.tell("Message \(number)") }
        XCTAssertEqual(messages.shown, "Message 1")
        messages.dismissShown()
        XCTAssertEqual(messages.shown, (2...11).map { number in "Message \(number)" }.joined(separator: "\n\n") + "\n\nAnd 4 more.")
        messages.dismissShown()
        XCTAssertNil(messages.shown)
    }

    /// Where each of many texts went is told, and only other messages are left out.
    func testEveryMessageThatTellsOfWrittenWorkIsNamed() {
        var messages = WindowMessages()
        for number in 1...15 { messages.tell("Failure \(number)") }
        for number in 1...12 { messages.tell("Copy \(number)", ofWrittenWork: true) }
        messages.dismissShown()
        XCTAssertEqual(messages.shown, (1...12).map { number in "Copy \(number)" }.joined(separator: "\n\n") + "\n\nAnd 14 more.")
        messages.leaveVault()
        messages.tell("Copy 3", ofWrittenWork: true)
        messages.dismissShown()
        XCTAssertNil(messages.shown, "What was told among others is not told again.")
    }

    /// The copies a move of the app's own made, and what another window could not save as it closed.
    func testWhereWrittenWorkIsWaitsIntoTheNextVaultWhoeverTellsIt() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "", "Other.md": ""])
        let nextVault = try testBed.makeVault(files: ["Next.md": ""])
        try await testBed.open("Note.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try await testBed.open("Other.md", in: workspace)
        workspace.errorMessage = "Shown"
        workspace.openWindow.presentProblem("Another window's text is in a copy")
        await workspace.insertEmbed("![[Photo.png]]", of: try VaultPath("Photo.png"), into: note, at: nil, chosenIn: note.text)

        try await workspace.openFolderAsVault(nextVault)

        workspace.errorMessage = nil
        let message = workspace.errorMessage ?? ""
        XCTAssertTrue(message.contains("Another window's text is in a copy"), message)
        XCTAssertTrue(message.contains("“Photo.png” was saved, but its note is no longer open"), message)
    }

    func testMessagesOfTheVaultThatWasClosedDoNotWaitIntoTheNextUnlessTheyTellOfWrittenWork() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": ""])
        let nextVault = try testBed.makeVault(files: ["Other.md": ""])
        workspace.errorMessage = "Shown"
        workspace.errorMessage = "About a file of the first vault"
        workspace.messages.tell("Your text is in a copy", ofWrittenWork: true)

        try await workspace.openFolderAsVault(nextVault)

        XCTAssertEqual(workspace.errorMessage, "Shown", "The alert that is up is not taken away unread.")
        workspace.errorMessage = nil
        XCTAssertEqual(workspace.errorMessage, "Your text is in a copy")
        workspace.errorMessage = nil
        XCTAssertNil(workspace.errorMessage)
    }

    func testThePictureThatWasNotEmbeddedIsStillToldOfAfterAnotherMessage() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Text\n", "Other.md": ""])
        try await testBed.open("Note.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try await testBed.open("Other.md", in: workspace)
        let isSaved = await workspace.saveAttachment(Data("picture".utf8), stem: "Photo", fileExtension: "png", into: note)
        XCTAssertTrue(isSaved)
        await workspace.rename(try VaultPath("Other.md"), to: "Note")

        XCTAssertTrue(workspace.errorMessage?.contains("Photo.png") == true, workspace.errorMessage ?? "")
        workspace.errorMessage = nil
        XCTAssertEqual(workspace.errorMessage, "“Note.md” already exists.")
    }

    /// One alert names the items a batch could not move, after the message that was up.
    func testABatchTellsOfItsProblemsInOneMessageAfterTheOneShown() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["A.md": "", "B.md": "", "Archive/A.md": "", "Archive/B.md": ""])
        workspace.errorMessage = "Shown"
        await workspace.move([try VaultPath("A.md"), try VaultPath("B.md")], into: try VaultPath("Archive"))
        XCTAssertEqual(workspace.errorMessage, "Shown")
        workspace.errorMessage = nil
        XCTAssertEqual(workspace.errorMessage, "“Archive/A.md” already exists.\n\n“Archive/B.md” already exists.")
    }
}
