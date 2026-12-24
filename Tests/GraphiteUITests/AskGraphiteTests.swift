/**
 * File: AskGraphiteTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Asking a window's vault a question, the answer the shortcut gives without a window, and the words around both.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteUI
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport

/// The model of the test's device answers as each test sets it up; the notes are found in a real index.
@MainActor
final class AskGraphiteTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let heatingNote = ["House/Heating.md": "# Heating\n\n## Who to call\n\n**Dana Lind** repairs the heating.", "Garden.md": "Roses."]

    override func tearDown() async throws { testBed.tearDown() }

    private func openedWorkspace(files: [String: String]) async throws -> WorkspaceModel {
        let workspace = try await testBed.openedWorkspace(files: files).workspace
        try await waitUntil("the vault is read") { try await workspace.index?.hasFinishedAScan() == true && workspace.isIndexUsable }
        return workspace
    }

    private func answerWithDana() throws {
        try testBed.isolatedDevice().answerModel.setReplies { request in request.isCheck ? "Yes" : "[1] Dana Lind repairs it." }
    }

    private func shortcutFailure(_ question: String, in processServices: ProcessServices) async -> AskGraphiteShortcut.Failure? {
        do {
            _ = try await AskGraphiteShortcut.answer(question, in: processServices)
            return nil
        } catch {
            return error as? AskGraphiteShortcut.Failure
        }
    }

    // MARK: In the window

    func testAQuestionIsAnsweredWithTheNoteItIsFrom() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        try answerWithDana()
        workspace.askGraphite.show(asking: "Who repairs the heating?")
        XCTAssertTrue(workspace.askGraphite.isPresented)
        XCTAssertEqual(workspace.askGraphite.stage, .answering(question: "Who repairs the heating?"))
        await workspace.askGraphite.answeringTask?.value
        guard case .answered(_, .answered(let text, let sources)) = workspace.askGraphite.stage else { return XCTFail("\(workspace.askGraphite.stage)") }
        XCTAssertEqual(text, "Dana Lind repairs it.")
        XCTAssertEqual(sources.map(\.path.rawValue), ["House/Heating.md"])
        XCTAssertEqual(sources.first?.headings, ["Heating", "Who to call"])
    }

    func testTheNoteOfAnAnswerOpens() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        workspace.openPassage(NotePassage(path: try VaultPath("House/Heating.md"), headings: ["Heating", "Who to call"], text: "Dana"))
        try await waitUntil("the note is open") { workspace.selection?.rawValue == "House/Heating.md" }
    }

    func testClosingForgetsTheQuestionAndItsAnswerDoesNotComeBack() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        try answerWithDana()
        workspace.askGraphite.show(asking: "Who repairs the heating?")
        let answering = workspace.askGraphite.answeringTask
        workspace.askGraphite.close()
        await answering?.value
        XCTAssertEqual(workspace.askGraphite.stage, .asking)
        XCTAssertEqual(workspace.askGraphite.typedQuestion, "")
        XCTAssertFalse(workspace.askGraphite.isPresented)
    }

    func testTurningThePluginOffClosesTheQuestionAndItsCommands() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        workspace.askGraphite.show()
        workspace.setCorePluginEnabled(.askGraphite, false)
        XCTAssertFalse(workspace.askGraphite.isPresented)
        XCTAssertEqual(GraphiteCommand.askGraphite.descriptor.corePlugin, .askGraphite)
    }

    func testAnEmptyQuestionAsksNothing() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        workspace.askGraphite.show(asking: "  \n")
        XCTAssertEqual(workspace.askGraphite.stage, .asking)
        XCTAssertEqual(try testBed.isolatedDevice().answerModel.requests, [])
    }

    func testWithoutAVaultTheWindowSaysItIsNotReady() throws {
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        workspace.askGraphite.show(asking: "Who repairs the heating?")
        XCTAssertEqual(workspace.askGraphite.stage, .failed(question: "Who repairs the heating?", .vaultNotReady))
    }

    // MARK: Without a window

    func testTheShortcutAnswersFromTheVaultLastOpenedAndLinksItsNotes() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        try answerWithDana()
        let outcome = try await AskGraphiteShortcut.answer("Who repairs the heating?", in: workspace.processServices)
        XCTAssertEqual(outcome.spokenAnswer, "Dana Lind repairs it.")
        XCTAssertEqual(outcome.sources.map(\.noteName), ["Heating"])
        XCTAssertEqual(outcome.sources.map(\.excerpt), ["Dana Lind repairs the heating."])
        XCTAssertEqual(outcome.sources.first?.link?.scheme, "graphite")
    }

    func testTheShortcutQuotesTheNoteWhereItIsNotSure() async throws {
        let workspace = try await openedWorkspace(files: heatingNote)
        try testBed.isolatedDevice().answerModel.setReplies { request in request.isCheck ? "No" : "[1] Dana Lind repairs it." }
        let outcome = try await AskGraphiteShortcut.answer("Who repairs the heating?", in: workspace.processServices)
        XCTAssertEqual(outcome.spokenAnswer, "I’m not sure, but your note Heating says: “Dana Lind repairs the heating.”")
    }

    func testTheShortcutSaysWhatIsMissing() async throws {
        let device = try testBed.isolatedDevice()
        let withoutVault = await shortcutFailure("Who?", in: device.makeServices())
        XCTAssertEqual(withoutVault, .noVault)
        let workspace = try await openedWorkspace(files: heatingNote)
        workspace.setCorePluginEnabled(.askGraphite, false)
        let turnedOff = await shortcutFailure("Who?", in: workspace.processServices)
        XCTAssertEqual(turnedOff, .turnedOff)
    }

    func testAVaultThatWasNeverReadIsNotSaidToHoldNothing() async throws {
        let vault = try testBed.makeVault(files: heatingNote)
        let services = try testBed.isolatedDevice().makeServices()
        var list = VaultList()
        list.recordOpening(name: "Unread", location: try VaultLocator.location(forPickedFolder: vault), path: vault.path, at: .now)
        services.defaults.set(try JSONEncoder().encode(list), forKey: "GraphiteKnownVaults")
        let failure = await shortcutFailure("Who repairs the heating?", in: services)
        XCTAssertEqual(failure, .notIndexed(vaultName: "Unread"))
    }

    // MARK: Words

    func testEveryOutcomeWithoutAnAnswerIsExplained() throws {
        let passage = NotePassage(path: try VaultPath("House/Heating.md"), headings: ["Who to call"], text: "Dana Lind")
        XCTAssertNil(AskGraphiteWording.explanation(of: .answered("Dana", sources: [passage])))
        for answer in [VaultAnswer.unsure([passage]), .notInNotes(closest: []), .notInNotes(closest: [passage]), .passagesOnly([passage], .turnedOff)] {
            XCTAssertNotNil(AskGraphiteWording.explanation(of: answer))
            XCTAssertFalse(AskGraphiteWording.spoken(answer, to: "Who?").isEmpty)
        }
        XCTAssertEqual(AskGraphiteWording.spoken(.notInNotes(closest: [passage]), to: "Who?"), "Your notes don’t seem to say.")
        XCTAssertEqual(AskGraphiteWording.place(of: passage), "House › Who to call")
    }

    func testTheSearchOffersToAskWhatReadsAsAQuestion() {
        for question in ["heating repairs?", "who repairs the heating", "京都の宿はどこ？", "Wann war der letzte Termin"] {
            XCTAssertTrue(AskSearchedQuestionRow.readsAsQuestion(question), question)
        }
        for search in ["", "?", "heating", "heating repairs", "tag:#house who repairs the heating", "\"who repairs the heating\"", "-who repairs the heating"] {
            XCTAssertFalse(AskSearchedQuestionRow.readsAsQuestion(search), search)
        }
    }
}
