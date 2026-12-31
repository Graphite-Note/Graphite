/**
 * File: SettingsChangedElsewhereTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The vault's settings as another device, Obsidian or another window changes them while Graphite is in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A window read the vault's settings as it came to the front, and only then: a setting changed on another device, or in
/// another window, was not used while it stayed there, and the next change in Settings wrote the older ones back.
@MainActor
final class SettingsChangedElsewhereTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
        try await super.tearDown()
    }

    /// Writes the vault's file as another device's sync does, and returns where.
    private func write(_ text: String, at path: String, in vault: URL) throws -> URL {
        let location = vault.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: location)
        return location
    }

    /// Two windows of one running app, which share its services and so its list of open windows.
    private func twoWindows() throws -> (WorkspaceModel, WorkspaceModel) {
        let services = try testBed.isolatedDevice().makeServices()
        return (WorkspaceModel(processServices: services, clock: LiveApplicationClock()), WorkspaceModel(processServices: services, clock: LiveApplicationClock()))
    }

    func testSettingsChangedOnAnotherDeviceArriveWhileTheWindowStaysInFront() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": "text"])
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.reloadVaultSettings()

        workspace.externalChanges.report([
            try write(#"{"strictLineBreaks": true, "attachmentFolderPath": "Media"}"#, at: ".obsidian/app.json", in: vault),
            try write(#"{"folder": "Models"}"#, at: ".obsidian/templates.json", in: vault),
            try write(#"{"folder": "Journal"}"#, at: ".obsidian/daily-notes.json", in: vault),
            try write(#"{"items": [{"type": "file", "ctime": 1, "path": "Note.md"}]}"#, at: ".obsidian/bookmarks.json", in: vault),
        ])

        try await waitUntil("the settings are read again") {
            workspace.vaultSettings.usesStrictLineBreaks && workspace.templateSettings.folder == "Models"
                && workspace.dailyNoteSettings.folder == "Journal" && workspace.bookmarks.items.count == 1
        }
        XCTAssertEqual(workspace.vaultSettings.attachmentLocation, .specifiedFolder("Media"))
    }

    /// The changed notes were read only once the settings were: with `app.json` still in iCloud, a note another device had
    /// changed kept its old text.
    func testASettingsFileStillInICloudDoesNotHoldBackTheNotesChangedWithIt() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Note.md": "text"])
        await workspace.reloadVaultSettings()
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        try await testBed.open("Note.md", in: workspace)
        let settingsFile = vault.appendingPathComponent(".obsidian/app.json")
        let waitingFile = try FileThatWaitsToBeRead(at: settingsFile)
        defer { waitingFile.stopWaiting() }

        workspace.externalChanges.report([settingsFile, try write("changed text", at: "Note.md", in: vault)])

        try await waitUntil("the note shows its new text") { workspace.markdownSession?.text == "changed text" }
    }

    func testASettingChangedInOneWindowReachesAnotherOnTheSameVault() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": "text"])
        let (firstWindow, secondWindow) = try twoWindows()
        try await firstWindow.openFolderAsVault(vault)
        try await secondWindow.openFolderAsVault(vault)
        await secondWindow.reloadVaultSettings()

        var settings = firstWindow.vaultSettings
        settings.usesStrictLineBreaks = true
        await firstWindow.updateVaultSettings(settings)

        try await waitUntil("the other window follows") { secondWindow.vaultSettings.usesStrictLineBreaks }
    }

    /// HUNT-1970: macOS leaves out the report of a file now and then (6 of 48 times, measured on a busy Mac on 2026-12-25), and
    /// nothing else told the other window. Its monitor is stopped here, so no report comes.
    func testAChangeOfSettingsReachesAnotherWindowWithoutAReportOfTheSystem() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": "text"])
        let (firstWindow, secondWindow) = try twoWindows()
        try await firstWindow.openFolderAsVault(vault)
        try await secondWindow.openFolderAsVault(vault)
        await secondWindow.reloadVaultSettings()
        secondWindow.monitor?.stop()

        var settings = firstWindow.vaultSettings
        settings.usesStrictLineBreaks = true
        await firstWindow.updateVaultSettings(settings)
        let note = try VaultPath("Note.md")
        await firstWindow.updateBookmarks { bookmarks in bookmarks.add(.file(note)) }

        try await waitUntil("the other window follows") {
            secondWindow.vaultSettings.usesStrictLineBreaks && secondWindow.bookmarks.items.count == 1
        }
    }

    /// An open note went on with the old types and choices until its tab was opened again, and a property made a Status from
    /// them wrote the old choices over the other device's.
    func testPropertyTypesChoicesAndSetsChangedOnAnotherDeviceArriveWhileTheNoteIsOpen() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Task.md": "---\ncode: 007\nstage: Idea\n---\n"])
        await workspace.reloadVaultSettings()
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        try await testBed.open("Task.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        await note.loadDeclaredPropertyTypes()
        let choices = try XCTUnwrap(workspace.propertyChoiceAccess)
        await choices.reload()
        await workspace.propertySetAccess.reload()
        let typesVersion = workspace.propertyTypesVersion

        var otherChoices = PropertyChoiceList(), otherSets = PropertySetList()
        otherChoices.setChoices(PropertyChoiceSet(style: .select, choices: [PropertyChoice(value: "Idea", color: .pink)]), forKey: "stage")
        try otherSets.save(PropertySet(name: "Project", properties: [PropertySetProperty(name: "due", type: .date)]), replacing: nil)
        workspace.externalChanges.report([
            try write(#"{"types": {"code": "text"}}"#, at: VaultStore.propertyTypesPath, in: vault),
            try write(String(decoding: otherChoices.configurationData(), as: UTF8.self), at: PropertyChoiceList.configurationPath, in: vault),
            try write(String(decoding: otherSets.configurationData(), as: UTF8.self), at: PropertySetList.configurationPath, in: vault),
        ])

        try await waitUntil("the types, choices and sets are read again") {
            note.declaredPropertyTypes["code"] == .text && choices.choices("stage")?.choices.first?.color == .pink
                && workspace.propertySetAccess.sets().map(\.name) == ["Project"]
        }
        XCTAssertGreaterThan(workspace.propertyTypesVersion, typesVersion, "The Properties list reads the types again.")
        let suggested = await workspace.propertySuggestions.vaultNames()
        XCTAssertEqual(suggested.first { property in property.key == "code" }?.type, .text, "Add Property gives the new type.")
    }

    /// The panels showing them read them themselves: another setting's change draws none of them again.
    func testAnotherSettingsChangeLeavesThePropertiesAsTheyAre() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": "text", VaultStore.propertyTypesPath: #"{"types": {"code": "text"}}"#])
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.reloadVaultSettings()
        XCTAssertEqual(workspace.propertyTypesVersion, 0)

        _ = try write(#"{"strictLineBreaks": true}"#, at: ".obsidian/app.json", in: vault)
        await workspace.refreshAfterComingToFront()
        XCTAssertTrue(workspace.vaultSettings.usesStrictLineBreaks)
        XCTAssertEqual(workspace.propertyTypesVersion, 0)

        _ = try write(#"{"types": {"code": "number", "due": "date"}}"#, at: VaultStore.propertyTypesPath, in: vault)
        await workspace.refreshAfterComingToFront()
        XCTAssertEqual(workspace.propertyTypesVersion, 1, "Changed while another app was in front.")
    }

    func testAPluginSettingChangedHereKeepsWhatAnotherDeviceWroteMeanwhile() async throws {
        let vault = try testBed.makeVault(files: [".obsidian/daily-notes.json": #"{"folder": "Old"}"#, ".obsidian/templates.json": #"{"folder": "Old"}"#])
        let workspace = try testBed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.reloadVaultSettings()
        let store = try XCTUnwrap(workspace.store)

        let dailyNotesFile = try write(#"{"folder": "Journal", "template": "Models/Day"}"#, at: ".obsidian/daily-notes.json", in: vault)
        let templatesFile = try write(#"{"folder": "Models"}"#, at: ".obsidian/templates.json", in: vault)
        let shownDailyNotes = workspace.dailyNoteSettings, shownTemplates = workspace.templateSettings
        var dailyNotes = shownDailyNotes, templates = shownTemplates
        dailyNotes.opensOnStartup = true
        templates.timeFormat = "HH.mm"
        await workspace.updateDailyNoteSettings(dailyNotes, in: store, changedFrom: shownDailyNotes)
        await workspace.updateTemplateSettings(templates, in: store, changedFrom: shownTemplates)

        let writtenDailyNotes = DailyNoteSettings(configurationData: try Data(contentsOf: dailyNotesFile))
        XCTAssertEqual(writtenDailyNotes, DailyNoteSettings(folder: "Journal", template: "Models/Day", opensOnStartup: true))
        XCTAssertEqual(workspace.dailyNoteSettings, writtenDailyNotes, "The window shows what the file holds.")
        XCTAssertEqual(TemplateSettings(configurationData: try Data(contentsOf: templatesFile)), TemplateSettings(folder: "Models", timeFormat: "HH.mm"))
        XCTAssertEqual(workspace.templateSettings.folder, "Models")
    }

    func testWhatIsTypedStaysAndTheOtherFieldsFollowTheFile() throws {
        var source = SettingsDraftSource<DailyNoteSettings>()
        var draft = DailyNoteSettings()
        source.refresh(&draft, from: DailyNoteSettings(folder: "Old", template: "Day"), of: nil)
        draft.folder = "Being typ"
        source.refresh(&draft, from: DailyNoteSettings(folder: "Old", template: "Models/Day"), of: nil)
        XCTAssertEqual(draft, DailyNoteSettings(folder: "Being typ", template: "Models/Day"))
    }

    /// The next daily note went into a new folder under the old name.
    func testARenamedDailyNotesFolderAndTemplateFolderStayTheOnesUsed() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            ".obsidian/daily-notes.json": #"{"folder": "Journal", "template": "Models/Day"}"#, ".obsidian/templates.json": #"{"folder": "Models"}"#,
            "Journal/2026-01-01.md": "text", "Models/Day.md": "from the template",
        ])
        await workspace.reloadVaultSettings()
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.move(try VaultPath("Journal"), to: try VaultPath("Diary"))
        await workspace.move(try VaultPath("Models"), to: try VaultPath("Patterns"))
        try await waitUntil("the settings follow") { workspace.dailyNoteSettings.folder == "Diary" && workspace.templateSettings.folder == "Patterns" }

        await workspace.openDailyNote()

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.parent, try VaultPath("Diary"))
        XCTAssertEqual(workspace.markdownSession?.text, "from the template")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Journal").path))
        XCTAssertEqual(workspace.templateFiles(), [try VaultPath("Patterns/Day.md")])
        XCTAssertTrue(workspace.hasTemplateFile)
    }

    /// The index knows a file by the spelling the disk has, so a note made at `inbox/New.md` was in no search, switcher or list.
    func testAFolderASettingOrALinkSpellsInOtherCapitalsGetsItsFilesIndexed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            ".obsidian/app.json": #"{"attachmentFolderPath": "media", "newFileLocation": "folder", "newFileFolderPath": "inbox"}"#,
            "Inbox/Here.md": "text", "Media/Old.txt": "text",
        ])
        await workspace.reloadVaultSettings()
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let index = try XCTUnwrap(workspace.index)

        let made = await workspace.createNote(named: "New")
        let session = try XCTUnwrap(workspace.markdownSession)
        await workspace.saveAttachment(Data("text".utf8), stem: "Added", fileExtension: "txt", into: session)
        await workspace.follow("inbox/Linked", from: try VaultPath("Inbox/Here.md"), isWiki: true)

        XCTAssertEqual(made, try VaultPath("Inbox/New.md"))
        XCTAssertNil(workspace.errorMessage)
        try await waitUntil("the new files are in the index") {
            try await Set(index.paths(inside: .root).map(\.rawValue)) == ["Inbox/Here.md", "Inbox/Linked.md", "Inbox/New.md", "Media/Added.txt", "Media/Old.txt"]
        }
    }

    /// The same for a folder that is still to be made inside one written in other capitals, for a daily note and for the
    /// note of an event.
    func testAFolderStillToBeMadeInsideOneInOtherCapitalsGetsItsFilesIndexed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            ".obsidian/app.json": #"{"attachmentFolderPath": "media/2026"}"#, ".obsidian/daily-notes.json": #"{"folder": "journal/2026"}"#,
            ".obsidian/graphite-calendar.json": #"{"defaultEventNoteFolder": "journal/Events"}"#,
            "Journal/Here.md": "text", "Media/Old.txt": "text",
        ])
        await workspace.reloadVaultSettings()
        try await waitUntil("the vault is read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let index = try XCTUnwrap(workspace.index), store = try XCTUnwrap(workspace.store)

        await workspace.openDailyNote()
        let session = try XCTUnwrap(workspace.markdownSession)
        await workspace.saveAttachment(Data("text".utf8), stem: "Added", fileExtension: "txt", into: session)
        let event = CalendarEvent(id: "lecture", calendarTitle: "Courses", title: "Lecture", startDate: Date(timeIntervalSinceReferenceDate: 0),
                                  endDate: Date(timeIntervalSinceReferenceDate: 3_600))
        let eventNotePath = try await workspace.eventNotePath(for: event, store: store)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(session.path.parent, try VaultPath("Journal/2026"))
        XCTAssertEqual(eventNotePath.parent, try VaultPath("Journal/Events"))
        try await waitUntil("the new files are in the index") {
            try await Set(index.paths(inside: .root).map(\.rawValue)) == ["Journal/Here.md", session.path.rawValue, "Media/2026/Added.txt", "Media/Old.txt"]
        }
    }

    /// The accent of the vault read last was drawn in every window.
    func testEachWindowHasTheAccentOfItsOwnVault() async throws {
        let services = try testBed.isolatedDevice().makeServices()
        let firstWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        let secondWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        try await firstWindow.openFolderAsVault(try testBed.makeVault(files: [".obsidian/appearance.json": ##"{"accentColor": "#445566"}"##]))
        try await secondWindow.openFolderAsVault(try testBed.makeVault(files: [".obsidian/appearance.json": ##"{"accentColor": "#998877"}"##]))
        await firstWindow.appearance.reload()
        await secondWindow.appearance.reload()
        XCTAssertEqual([firstWindow.accentHex, secondWindow.accentHex], ["#445566", "#998877"])

        firstWindow.preferences.chosenAccentHex = "#112233"
        XCTAssertEqual([firstWindow.accentHex, secondWindow.accentHex], ["#112233", "#112233"], "The device's choice is for every window.")
        XCTAssertEqual(firstWindow.appearance.vaultAccentHex, "#445566", "The vault's own stays as it was.")

        firstWindow.preferences.chosenAccentHex = nil
        XCTAssertEqual([firstWindow.accentHex, secondWindow.accentHex], ["#445566", "#998877"])
        firstWindow.appearance.show(ObsidianAppearance())
        XCTAssertEqual(firstWindow.accentHex, GraphiteTheme.defaultAccentHex)
    }
}
