/**
 * File: CalendarCopyChoiceTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The base and view chosen in Settings › Calendar Copy when choices follow each other faster than the
 *              bases are read or the choice is saved. No calendar is asked: the page's actions are the test's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class CalendarCopyChoiceTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// A vault of three bases whose answers wait until the test lets them through.
    @MainActor
    private final class Vault {
        /// Nil while the file cannot be read.
        var saved: CalendarCopySettings? = CalendarCopySettings()
        var saves: [CalendarCopySettings] = []
        var copyCount = 0
        var saveFailure: String?
        /// What is held back: a base's path while it is read, "save" while a choice is saved.
        var held: Set<String> = []
        private(set) var waiting: Set<String> = []
        let viewNames = ["Courses.base": ["Lectures", "Exams"], "Trips.base": ["Travel"], "Birthdays.base": ["Year"]]

        func pass(_ name: String) async {
            waiting.insert(name)
            try? await waitUntil("“\(name)” is let through") { !self.held.contains(name) } // Still held at the end: the test fails there.
            waiting.remove(name)
        }

        func choice() throws -> CalendarCopyChoice {
            let baseFiles = try viewNames.keys.sorted().map { name in try VaultPath(name) }
            return CalendarCopyChoice(actions: CalendarCopySettingsActions(
                hasVault: true,
                settings: { self.saved },
                saveSettings: { settings in
                    await self.pass("save")
                    if let saveFailure = self.saveFailure { return saveFailure }
                    self.saved = settings
                    self.saves.append(settings)
                    return nil
                },
                baseFiles: { baseFiles },
                calendarViewNames: { path in
                    await self.pass(path.rawValue)
                    return self.viewNames[path.rawValue] ?? []
                },
                copyNow: { self.copyCount += 1 },
                removeCopiedEvents: {}))
        }
    }

    private func settings(_ base: String, _ view: String) throws -> CalendarCopySettings {
        CalendarCopySettings(basePath: try VaultPath(base), viewName: view)
    }

    /// A settings file half written by a sync emptied the page, and the next choice was saved without the rest.
    func testAFileThatCannotBeReadLeavesThePageAsItIs() async throws {
        let vault = Vault()
        vault.saved = try settings("Trips.base", "Travel")
        let choice = try vault.choice()
        await choice.load()
        vault.saved = nil
        await choice.load()
        XCTAssertEqual(choice.settings, try settings("Trips.base", "Travel"))
    }

    /// The base chosen first was read last: it was saved over the one chosen after it.
    func testOfTwoQuickChoicesTheLastStaysWhicheverBaseIsReadFirst() async throws {
        let vault = Vault()
        let choice = try vault.choice()
        await choice.load()
        vault.held = ["Courses.base"]
        let first = Task { await choice.chooseBase(try? VaultPath("Courses.base")) }
        try await waitUntil("the first base is being read") { vault.waiting.contains("Courses.base") }
        await choice.chooseBase(try VaultPath("Trips.base"))
        vault.held = []
        await first.value
        XCTAssertEqual(vault.saves, [try settings("Trips.base", "Travel")])
        XCTAssertEqual(choice.settings, try settings("Trips.base", "Travel"))
        XCTAssertEqual(choice.viewNames, ["Travel"])
        XCTAssertEqual(vault.copyCount, 1)
    }

    func testChoosingNoneStaysWhileABaseIsStillBeingRead() async throws {
        let vault = Vault()
        let choice = try vault.choice()
        await choice.load()
        vault.held = ["Courses.base"]
        let first = Task { await choice.chooseBase(try? VaultPath("Courses.base")) }
        try await waitUntil("the base is being read") { vault.waiting.contains("Courses.base") }
        await choice.chooseBase(nil)
        vault.held = []
        await first.value
        XCTAssertEqual(vault.saves, [])
        XCTAssertEqual(choice.settings, CalendarCopySettings())
        XCTAssertEqual(choice.viewNames, [])
    }

    /// While a base is being saved the page still shows the base before with its own views: a view chosen then goes with that base.
    func testAViewIsSavedOnlyWithTheBaseItBelongsTo() async throws {
        let vault = Vault()
        vault.saved = try settings("Courses.base", "Lectures")
        let choice = try vault.choice()
        await choice.load()
        XCTAssertEqual(choice.viewNames, ["Lectures", "Exams"])
        vault.held = ["save"]
        let base = Task { await choice.chooseBase(try? VaultPath("Trips.base")) }
        try await waitUntil("the base is being saved") { vault.waiting.contains("save") }
        XCTAssertEqual(choice.viewNames, ["Lectures", "Exams"], "The views change together with the base.")
        let view = choice.chooseView("Exams")
        vault.held = []
        await base.value
        await view.value
        XCTAssertEqual(vault.saves.last, try settings("Courses.base", "Exams"))
        XCTAssertEqual(choice.settings, vault.saved)
        XCTAssertEqual(choice.viewNames, ["Lectures", "Exams"])
    }

    /// The views of the base the page opened with came after a choice was made, and were offered for the new base.
    func testTheViewsOfTheBaseBeforeDoNotReplaceThoseOfAChoice() async throws {
        let vault = Vault()
        vault.saved = try settings("Courses.base", "Lectures")
        vault.held = ["Courses.base"]
        let choice = try vault.choice()
        let load = Task { await choice.load() }
        try await waitUntil("the page reads its base") { vault.waiting.contains("Courses.base") }
        await choice.chooseBase(try VaultPath("Birthdays.base"))
        vault.held = []
        await load.value
        XCTAssertEqual(choice.settings, try settings("Birthdays.base", "Year"))
        XCTAssertEqual(choice.viewNames, ["Year"])
    }

    /// The page closed while a base was read, opened again, and another base was chosen: the first answer came last and won.
    func testAnAnswerThatComesAfterThePageOpenedAgainDoesNotReplaceTheNewChoice() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [:])
        XCTAssertIdentical(workspace.calendarCopyChoice(), workspace.calendarCopyChoice(), "The page has the same choice when it opens again.")

        let vault = Vault()
        vault.saved = try settings("Birthdays.base", "Year")
        let choice = try vault.choice()
        await choice.load()
        vault.held = ["Courses.base"]
        let first = Task { await choice.chooseBase(try? VaultPath("Courses.base")) }
        try await waitUntil("the first base is being read") { vault.waiting.contains("Courses.base") }
        await choice.load() // The page opens again.
        XCTAssertEqual(choice.settings, try settings("Birthdays.base", "Year"))
        await choice.chooseBase(try VaultPath("Trips.base"))
        vault.held = []
        await first.value
        XCTAssertEqual(vault.saved, try settings("Trips.base", "Travel"))
        XCTAssertEqual(choice.settings, vault.saved)
        XCTAssertEqual(choice.viewNames, ["Travel"])
    }

    /// The page read the base before while a choice, begun before it opened again, was saved: the new base got the old views.
    func testTheViewsReadAsThePageOpensAgainDoNotReplaceThoseOfAChoiceThatEndsMeanwhile() async throws {
        let vault = Vault()
        vault.saved = try settings("Courses.base", "Exams")
        let choice = try vault.choice()
        await choice.load()
        vault.held = ["Trips.base", "Courses.base"]
        let base = Task { await choice.chooseBase(try? VaultPath("Trips.base")) }
        try await waitUntil("the base is being read") { vault.waiting.contains("Trips.base") }
        let load = Task { await choice.load() }
        try await waitUntil("the page reads the base before") { vault.waiting.contains("Courses.base") }
        vault.held = ["Courses.base"]
        await base.value
        vault.held = []
        await load.value
        XCTAssertEqual(choice.settings, try settings("Trips.base", "Travel"))
        XCTAssertEqual(choice.viewNames, ["Travel"])
    }

    /// The choice failed while the page still read the views of the base it opened with: none were offered for that base.
    func testTheViewsOfTheBaseBeforeComeWhenAChoiceMadeMeanwhileFails() async throws {
        let vault = Vault()
        vault.saved = try settings("Courses.base", "Exams")
        vault.saveFailure = "The choice could not be saved."
        vault.held = ["Courses.base"]
        let choice = try vault.choice()
        let load = Task { await choice.load() }
        try await waitUntil("the page reads its base") { vault.waiting.contains("Courses.base") }
        await choice.chooseBase(try VaultPath("Trips.base"))
        vault.held = []
        await load.value
        XCTAssertEqual(choice.settings, try settings("Courses.base", "Exams"))
        XCTAssertEqual(choice.viewNames, ["Lectures", "Exams"])
    }

    /// Another vault opened while a base was being read: the choice was saved in the new vault, for a base it does not have.
    func testAChoiceIsSavedInTheVaultItWasMadeIn() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Trips.base": "views:\n  - type: calendar\n    name: Travel\n"])
        let actions = workspace.calendarCopySettingsActions()
        let otherVault = try TemporaryVault.make(prefix: "OtherVault", for: self).root
        try await workspace.openFolderAsVault(otherVault)
        let saveProblem = await actions.saveSettings(try settings("Trips.base", "Travel"))
        XCTAssertNil(saveProblem)
        let settingsFile = ".obsidian/graphite-calendar.json"
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(settingsFile).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent(settingsFile).path))
    }

    func testAChoiceThatCannotBeSavedLeavesTheOneBefore() async throws {
        let vault = Vault()
        vault.saved = try settings("Courses.base", "Exams")
        let choice = try vault.choice()
        await choice.load()
        vault.saveFailure = "The choice could not be saved."
        await choice.chooseBase(try VaultPath("Trips.base"))
        XCTAssertEqual(choice.saveError, "The choice could not be saved.")
        XCTAssertEqual(choice.settings, try settings("Courses.base", "Exams"))
        XCTAssertEqual(choice.viewNames, ["Lectures", "Exams"])
        XCTAssertEqual(vault.copyCount, 0)
        vault.saveFailure = nil
        await choice.chooseView("Lectures").value
        XCTAssertNil(choice.saveError)
        XCTAssertEqual(vault.copyCount, 1)
    }
}
