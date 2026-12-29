/**
 * File: SettingsPagesTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: What Settings opens on, what its wording says on each device, and what changing an option does to the
 *              vault and the device.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 29/12/2026
 */

import XCTest
#if os(macOS)
import AppKit
import SwiftUI
#endif
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// What Settings opens on, what its wording says, and what changing an option does to the
/// vault and the device (the Settings section of the bug hunt, HUNT-237 to HUNT-259).
@MainActor
final class SettingsPagesTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    private func makeVault(files: [String: String] = [:]) throws -> URL {
        try TemporaryVault.make(prefix: "SettingsPagesVault", files: files, for: self).root
    }

    // MARK: HUNT-237: what Settings opens on

    func testAPhoneOpensOnTheListWhateverWasUsedBefore() {
        for remembered in [nil, SettingsPage.general, .appearance, .plugin(.colors)] {
            XCTAssertNil(SettingsOpening.openingPage(remembered: remembered, isNarrowScreen: true, isAvailable: { _ in true }))
        }
    }

    func testBesideTheListTheFirstOpeningIsGeneralAndLaterOnesAreTheLastPageUsed() {
        XCTAssertEqual(SettingsOpening.openingPage(remembered: nil, isNarrowScreen: false, isAvailable: { _ in true }), .general)
        XCTAssertEqual(SettingsOpening.openingPage(remembered: .appearance, isNarrowScreen: false, isAvailable: { _ in true }), .appearance)
        XCTAssertEqual(SettingsOpening.openingPage(remembered: .plugin(.templates), isNarrowScreen: false, isAvailable: { _ in true }), .plugin(.templates))
    }

    func testAPageThatIsGoneIsNotOpenedAgain() {
        // A core plugin turned off, or a community plugin removed, since the page was used.
        XCTAssertEqual(SettingsOpening.openingPage(remembered: .plugin(.dailyNotes), isNarrowScreen: false, isAvailable: { page in page != .plugin(.dailyNotes) }), .general)
        XCTAssertEqual(SettingsOpening.openingPage(remembered: .communityPlugin("gone"), isNarrowScreen: false, isAvailable: { _ in false }), .general)
    }

    func testTheLastPageIsKeptForTheWholeRunAndOpeningTheListChangesNothing() {
        let services = device.makeServices()
        let memory = services.settingsPageMemory
        XCTAssertNil(memory.lastPage)
        memory.remember(.editor)
        memory.remember(nil)
        XCTAssertEqual(memory.lastPage, .editor, "Backing out to the list on a phone does not forget the page.")
        memory.remember(.filesAndLinks)
        XCTAssertEqual(WorkspaceModel(processServices: services, clock: LiveApplicationClock()).processServices.settingsPageMemory.lastPage, .filesAndLinks,
                       "Every window and every opening of Settings shares one memory.")
    }

    // MARK: Settings › General › Add-ons

    func testTheGuideVaultOnceDownloadedOffersOpenAndDeleteAndOtherPacksOnlyDelete() {
        XCTAssertEqual(AddOnPackAction.actions(for: .downloaded, canOpen: true), [.open, .delete])
        XCTAssertEqual(AddOnPackAction.actions(for: .downloaded, canOpen: false), [.delete])
        for canOpen in [true, false] {
            XCTAssertEqual(AddOnPackAction.actions(for: .notDownloaded, canOpen: canOpen), [.download], "Nothing to open before the download.")
            XCTAssertEqual(AddOnPackAction.actions(for: .failed(.noConnection), canOpen: canOpen), [.download])
            XCTAssertEqual(AddOnPackAction.actions(for: .downloading, canOpen: canOpen), [.waitForDownload])
            XCTAssertEqual(AddOnPackAction.actions(for: .checking, canOpen: canOpen), [.waitForDownload])
        }
    }

    func testAnotherDevicesGuideIsListedOnlyOnceItWasAskedFor() throws {
        for ownDevice in GuideDevice.allCases {
            for device in GuideDevice.allCases {
                let pack = try XCTUnwrap(GuideVaultPack.pack(for: device, on: ownDevice))
                XCTAssertEqual(AddOnsSettingsSection.lists(pack.id, in: .notDownloaded, on: ownDevice), device == ownDevice, "\(device) on \(ownDevice)")
                XCTAssertTrue(AddOnsSettingsSection.lists(pack.id, in: .downloaded, on: ownDevice))
            }
        }
        XCTAssertTrue(AddOnsSettingsSection.lists("welcome-tour", in: .notDownloaded, on: .mac), "Another kind of pack.")
    }

    // MARK: HUNT-240, HUNT-248: wording that fits the screen

    /// Settings is the one place to choose List or Library, so its footer points at no switch (2026-12-04).
    func testTheAppearanceSectionPointsAtNoSwitch() {
        XCTAssertFalse(LibrarySettingsSection.explanation.contains("switch"))
        XCTAssertTrue(LibrarySettingsSection.explanation.contains("Library shows folders"))
    }

    // MARK: HUNT-248, HUNT-255: what each device is told and offered

    func testAPhoneIsNotToldAboutKeyboardShortcutsForTheFontSize() {
        XCTAssertEqual(SettingsDevice.phone.quickFontSizeAdjustmentSummary, "Pinch a note with two fingers.")
        XCTAssertTrue(SettingsDevice.pad.quickFontSizeAdjustmentSummary.contains("⌘+"), "An iPad has a keyboard.")
        XCTAssertTrue(SettingsDevice.mac.quickFontSizeAdjustmentSummary.contains("⌘0"))
        XCTAssertFalse(SettingsDevice.phone.quickFontSizeAdjustmentSummary.contains("⌘"))
    }

    func testThePackageTestsRunOnTheMac() {
        XCTAssertEqual(SettingsDevice.current, .mac)
    }

    func testCorePluginSummariesNameTheLinksSheetWhereThereIsNoRightSidebar() {
        for plugin in [CorePlugin.footnotes, .graph, .map] {
            XCTAssertTrue(plugin.summary(hasRightSidebar: true).contains("right sidebar"), plugin.title)
            XCTAssertFalse(plugin.summary(hasRightSidebar: false).contains("right sidebar"), plugin.title)
            XCTAssertTrue(plugin.summary(hasRightSidebar: false).contains("Links and Outline"), plugin.title)
        }
        XCTAssertEqual(CorePlugin.backlinks.summary(hasRightSidebar: false), CorePlugin.backlinks.summary)
    }

    // MARK: HUNT-245: History length

    func testShorteningTheHistoryLengthRemovesOlderCopiesAtOnce() async throws {
        let workspace = device.makeWorkspace()
        let copies = FileRecoveryStore(directory: try makeVault().appendingPathComponent("Copies"))
        workspace.fileRecovery = copies
        let path = try VaultPath("Note.md")
        try copies.takeSnapshot(of: "ten days old", for: path, at: Date.now.addingTimeInterval(-10 * 86_400), minimumInterval: 0)
        try copies.takeSnapshot(of: "an hour old", for: path, at: Date.now.addingTimeInterval(-3_600), minimumInterval: 0)
        workspace.preferences.snapshotHistoryDays = 30

        await workspace.changeSnapshotHistoryDays(20)?.value
        XCTAssertEqual(try copies.snapshots(for: path).count, 2, "Nothing is older than 20 days.")

        await workspace.changeSnapshotHistoryDays(5)?.value
        XCTAssertEqual(workspace.preferences.snapshotHistoryDays, 5)
        XCTAssertEqual(try copies.snapshots(for: path).map { snapshot in try copies.text(of: snapshot) }, ["an hour old"])
    }

    func testChangingTheHistoryLengthWithNoVaultOpenOnlyKeepsIt() {
        let workspace = device.makeWorkspace()
        XCTAssertNil(workspace.changeSnapshotHistoryDays(12))
        XCTAssertEqual(workspace.preferences.snapshotHistoryDays, 12)
    }

    // MARK: HUNT-253: options Obsidian keeps in app.json

    func testAVaultThatSetsEditorOptionsIsHonouredAndOthersFollowTheDevice() async throws {
        let workspace = device.makeWorkspace()
        workspace.preferences.usesReadableLineLength = true
        workspace.preferences.showsInlineTitle = true
        workspace.preferences.usesSpellChecking = true
        workspace.preferences.defaultNoteView = .editing
        workspace.preferences.defaultEditingMode = .livePreview

        try await workspace.openFolderAsVault(try makeVault(files: [".obsidian/app.json": "{\"readableLineLength\": false, \"showInlineTitle\": false, \"spellcheck\": false, \"defaultViewMode\": \"preview\", \"livePreview\": false}", "Note.md": "x"]))
        XCTAssertFalse(workspace.usesReadableLineLength)
        XCTAssertFalse(workspace.showsInlineTitle)
        XCTAssertFalse(workspace.usesSpellChecking)
        XCTAssertEqual(workspace.defaultNoteView, .reading)
        XCTAssertEqual(workspace.defaultEditingMode, .source)
        XCTAssertEqual(workspace.initialNoteViewMode, .reading)

        let otherWorkspace = device.makeWorkspace()
        try await otherWorkspace.openFolderAsVault(try makeVault(files: [".obsidian/app.json": "{\"vimMode\": true}", "Note.md": "x"]))
        XCTAssertTrue(otherWorkspace.usesReadableLineLength, "The vault does not say, so this device's choice applies.")
        XCTAssertTrue(otherWorkspace.showsInlineTitle)
        XCTAssertTrue(otherWorkspace.usesSpellChecking)
        XCTAssertEqual(otherWorkspace.defaultNoteView, .editing)
        XCTAssertEqual(otherWorkspace.initialNoteViewMode, .livePreview)
    }

    func testChoosingAnEditorOptionWritesOnlyThatKeyIntoAppJSON() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [".obsidian/app.json": "{\n  \"vimMode\": true,\n  \"newLinkFormat\": \"relative\"\n}", "Note.md": "x"])
        try await workspace.openFolderAsVault(vault)

        var settings = workspace.vaultSettings
        settings.usesReadableLineLength = false
        settings.defaultViewMode = .preview
        await workspace.updateVaultSettings(settings)

        let written = try String(contentsOf: vault.appendingPathComponent(".obsidian/app.json"), encoding: .utf8)
        XCTAssertEqual(written, "{\n  \"vimMode\": true,\n  \"newLinkFormat\": \"relative\",\n  \"readableLineLength\": false,\n  \"defaultViewMode\": \"preview\"\n}")
        XCTAssertFalse(workspace.usesReadableLineLength)
        XCTAssertEqual(workspace.defaultNoteView, .reading)
        XCTAssertTrue(workspace.preferences.usesReadableLineLength, "The device's own choice is not touched by the vault's.")
    }
}

// MARK: HUNT-614: another vault under the open Settings window

extension SettingsPagesTests {
    func testADraftOfOneVaultsSettingsIsNeverSavedIntoAnother() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault(files: [".obsidian/templates.json": "{\"folder\": \"First\"}"]))
        let firstVault = try XCTUnwrap(workspace.store)
        var source = SettingsDraftSource<TemplateSettings>()
        var draft = TemplateSettings()
        source.refresh(&draft, from: workspace.templateSettings, of: firstVault)
        XCTAssertEqual(draft.folder, "First")
        XCTAssertNil(source.vaultStore(ofChangeIn: draft), "Nothing was typed, so nothing is written.")

        draft.folder = "Typed"
        source.refresh(&draft, from: TemplateSettings(folder: "Obsidian's"), of: firstVault)
        XCTAssertEqual(draft.folder, "Typed", "What is being typed stays when the file changes.")

        try await workspace.openFolderAsVault(try makeVault(files: [".obsidian/templates.json": "{\"folder\": \"Second\"}"]))
        let vaultOfTheChange = try XCTUnwrap(source.vaultStore(ofChangeIn: draft))
        await workspace.updateTemplateSettings(draft, in: vaultOfTheChange, changedFrom: try XCTUnwrap(source.stored))
        let firstVaultsSettings = try await firstVault.templateSettings()
        XCTAssertEqual(firstVaultsSettings.folder, "Typed", "What was typed is saved in the vault it was typed for.")
        let secondVault = try XCTUnwrap(workspace.store)
        let secondVaultsSettings = try await secondVault.templateSettings()
        XCTAssertEqual(secondVaultsSettings.folder, "Second")
        XCTAssertEqual(workspace.templateSettings.folder, "Second", "The window goes on with its own vault's settings.")

        source.refresh(&draft, from: workspace.templateSettings, of: secondVault)
        XCTAssertEqual(draft.folder, "Second")
        source.refresh(&draft, from: TemplateSettings(folder: "Obsidian's"), of: secondVault)
        XCTAssertEqual(draft.folder, "Obsidian's", "A change made in Obsidian shows, and is not written over.")
    }

    /// `daily/` typed for the folder `Daily` is saved and read back as `Daily`. The draft stayed a change to save, and was
    /// written over what Obsidian changed later.
    func testAFolderTypedInOtherCapitalsIsNoChangeLeftToSave() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault(files: ["Daily/2026-11-01.md": "x"]))
        let vaultStore = try XCTUnwrap(workspace.store)
        var source = SettingsDraftSource<DailyNoteSettings>()
        var draft = DailyNoteSettings()
        func refresh(from settings: DailyNoteSettings) {
            source.refresh(&draft, from: settings, of: vaultStore) { draft, vaultsSettings in draft.isSameChoice(as: vaultsSettings) }
        }
        refresh(from: workspace.dailyNoteSettings)
        draft.folder = "daily/"
        XCTAssertNotNil(source.vaultStore(ofChangeIn: draft))
        await workspace.updateDailyNoteSettings(DailyNoteSettings(folder: "daily"), in: vaultStore, changedFrom: DailyNoteSettings())

        refresh(from: workspace.dailyNoteSettings)
        XCTAssertEqual(draft.folder, "Daily")
        XCTAssertNil(source.vaultStore(ofChangeIn: draft))
        refresh(from: DailyNoteSettings(folder: "Obsidian's"))
        XCTAssertEqual(draft.folder, "Obsidian's", "A change made in Obsidian shows, and is not written over.")
    }

    #if os(macOS)
    /// The Settings window shows the vault of the window in front: the Templates page kept the first vault's folder and
    /// wrote it into the second vault as the page closed.
    func testTheTemplatesPageFollowsTheWindowInFrontAndLeavesItsVaultAlone() async throws {
        let firstWindow = device.makeWorkspace(), secondWindow = device.makeWorkspace()
        try await firstWindow.openFolderAsVault(try makeVault(files: [".obsidian/templates.json": "{\"folder\": \"First templates\"}"]))
        try await secondWindow.openFolderAsVault(try makeVault(files: [".obsidian/templates.json": "{\"folder\": \"Second templates\"}"]))
        let hostingView = NSHostingView(rootView: AnyView(TemplatesSettingsPage(workspace: firstWindow)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { window.orderOut(nil) }
        func shownTexts(in view: NSView) -> [String] {
            ((view as? NSTextField).map { field in [field.stringValue] } ?? []) + view.subviews.flatMap(shownTexts)
        }
        try await waitUntil("the page shows the first vault's folder") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).contains("First templates")
        }

        hostingView.rootView = AnyView(TemplatesSettingsPage(workspace: secondWindow))
        try await waitUntil("the page shows the second vault's folder") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).contains("Second templates")
        }
        hostingView.rootView = AnyView(EmptyView())
        try await waitUntil("the page is gone") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).isEmpty
        }

        XCTAssertEqual(secondWindow.templateSettings.folder, "Second templates")
        let settingsOnDisk = try await secondWindow.store?.templateSettings()
        XCTAssertEqual(settingsOnDisk?.folder, "Second templates")
    }

    /// Settings as it is open on Files and Links: another vault in the window behind it starts the page afresh.
    private struct OpenFilesAndLinksPage: View {
        let workspace: WorkspaceModel
        @State private var vaultSettingsChanges = VaultSettingsChanges()

        var body: some View {
            FilesAndLinksSettingsPage(workspace: workspace, vaultSettingsChanges: vaultSettingsChanges).id(workspace.currentVaultIdentifier)
        }
    }

    /// The page wrote the first vault's attachment folder into the vault opened next as it closed.
    func testTheFilesAndLinksPageLeavesTheVaultOpenedNextAlone() async throws {
        let workspace = device.makeWorkspace()
        let firstVault = try makeVault(files: [".obsidian/app.json": "{\"attachmentFolderPath\": \"Papers\"}"])
        let secondVault = try makeVault(files: [".obsidian/app.json": "{\"attachmentFolderPath\": \"Pictures\"}"])
        try await workspace.openFolderAsVault(firstVault)
        let hostingView = NSHostingView(rootView: AnyView(OpenFilesAndLinksPage(workspace: workspace)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { window.orderOut(nil) }
        func shownTexts(in view: NSView) -> [String] {
            ((view as? NSTextField).map { field in [field.stringValue] } ?? []) + view.subviews.flatMap(shownTexts)
        }
        try await waitUntil("the page shows the first vault's folder") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).contains("Papers")
        }

        try await workspace.openFolderAsVault(secondVault)
        try await waitUntil("the page shows the second vault's folder") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).contains("Pictures")
        }
        hostingView.rootView = AnyView(EmptyView())
        try await waitUntil("the page is gone") {
            hostingView.layoutSubtreeIfNeeded()
            return shownTexts(in: hostingView).isEmpty
        }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.vaultSettings.attachmentLocation, .specifiedFolder("Pictures"))
        let secondVaultsSettings = try await workspace.store?.settings()
        XCTAssertEqual(secondVaultsSettings?.attachmentLocation, .specifiedFolder("Pictures"))
    }

    /// A page saves its fields on Return and as it closes, which at quitting is too late: Graphite asks the page before.
    func testWhatIsTypedInAnOpenSettingsPageIsSavedByQuitting() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [".obsidian/templates.json": "{\"folder\": \"Old templates\"}",
                                          ".obsidian/app.json": "{\"attachmentFolderPath\": \"Old papers\"}"])
        try await workspace.openFolderAsVault(vault)

        try await typeText("Letters", over: "Old templates", in: TemplatesSettingsPage(workspace: workspace))
        try await workspace.openWindow.saveOpenDocuments()
        let templateSettings = try await workspace.store?.templateSettings()
        XCTAssertEqual(templateSettings?.folder, "Letters")

        try await typeText("Pictures", over: "Old papers", in: OpenFilesAndLinksPage(workspace: workspace))
        try await workspace.openWindow.saveOpenDocuments()
        let vaultSettings = try await workspace.store?.settings()
        XCTAssertEqual(vaultSettings?.attachmentLocation, .specifiedFolder("Pictures"))
        XCTAssertNil(workspace.errorMessage)
    }

    /// Settings as it is open on Calendar, with no question about the person's calendars.
    private struct OpenCalendarPage: View {
        let workspace: WorkspaceModel

        var body: some View {
            let actions = workspace.calendarSettingsActions()
            CalendarSettingsPage(actions: CalendarSettingsActions(hasVault: actions.hasVault, settings: actions.settings, settingsReadingCount: actions.settingsReadingCount,
                                                                  saveSettings: actions.saveSettings, access: { _, _ in .refused }, lists: { _ in [] },
                                                                  typedSettings: actions.typedSettings))
        }
    }

    /// The page read its file as it opened and never again, so it went on showing a folder another window or device had changed.
    func testAnOpenCalendarPageTakesInAChangeMadeElsewhere() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [CalendarSettings.configurationPath: "{\"defaultEventNoteFolder\": \"Old events\"}"])
        try await workspace.openFolderAsVault(vault)
        let settingsFile = vault.appendingPathComponent(CalendarSettings.configurationPath)
        let page = try await typeText("Lect", over: "Old events", in: OpenCalendarPage(workspace: workspace))
        try Data("{\"defaultEventNoteFolder\": \"Events\", \"taskList\": \"Work\"}".utf8).write(to: settingsFile)
        await workspace.refreshAfterComingToFront()
        try await workspace.openWindow.saveOpenDocuments()
        let settingsOnDisk = try await workspace.store?.calendarSettings()
        XCTAssertEqual(settingsOnDisk, CalendarSettings(defaultEventNoteFolder: "Lect", taskListTitle: "Work"), "What is being typed stays.")

        page.window?.makeFirstResponder(nil)
        try Data("{\"defaultEventNoteFolder\": \"Meetings and lectures\"}".utf8).write(to: settingsFile)
        await workspace.refreshAfterComingToFront()
        try await waitUntil("the page follows") {
            page.layoutSubtreeIfNeeded()
            return self.textFields(in: page).contains { field in field.stringValue == "Meetings and lectures" }
        }
        XCTAssertNil(workspace.errorMessage)
    }

    /// "Events/" is saved as "Events". The slash left in the field counted as typed, and the folder of the page went over one
    /// chosen elsewhere as the page closed.
    func testAFolderSavedWithoutItsSlashGivesWayToOneChosenElsewhere() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [CalendarSettings.configurationPath: "{\"defaultEventNoteFolder\": \"Old events\"}"])
        try await workspace.openFolderAsVault(vault)
        let settingsFile = vault.appendingPathComponent(CalendarSettings.configurationPath)
        let page = try await typeText("Events/", over: "Old events", in: OpenCalendarPage(workspace: workspace))
        try await workspace.openWindow.saveOpenDocuments()
        let savedSettings = try await workspace.store?.calendarSettings()
        XCTAssertEqual(savedSettings?.defaultEventNoteFolder, "Events")
        page.window?.makeFirstResponder(nil)

        try Data("{\"defaultEventNoteFolder\": \"Exams\"}".utf8).write(to: settingsFile)
        await workspace.refreshAfterComingToFront()
        try await waitUntil("the page follows") {
            page.layoutSubtreeIfNeeded()
            return self.textFields(in: page).contains { field in field.stringValue == "Exams" }
        }
        try await workspace.openWindow.saveOpenDocuments()
        let settingsLeft = try await workspace.store?.calendarSettings()
        XCTAssertEqual(settingsLeft?.defaultEventNoteFolder, "Exams")
    }

    /// A Reminders list chosen elsewhere came into the page as if chosen there, and saved the folder's name typed so far.
    func testAListChosenElsewhereSavesNoFolderHalfTyped() async throws {
        var settingsInFile = CalendarSettings(defaultEventNoteFolder: "Old events")
        var savedFolders: [String] = []
        let typedSettings = TypedSettings()
        func page(settingsReadingCount: Int) -> CalendarSettingsPage {
            CalendarSettingsPage(actions: CalendarSettingsActions(
                hasVault: true, settings: { settingsInFile }, settingsReadingCount: settingsReadingCount,
                saveSettings: { settings, _ in
                    savedFolders.append(settings.defaultEventNoteFolder)
                    return true
                }, access: { _, _ in .granted }, lists: { _ in [CalendarList(id: "exams", title: "Exams")] }, typedSettings: typedSettings))
        }
        let shownPage = try await typeText("Lect", over: "Old events", in: page(settingsReadingCount: 0))
        settingsInFile.taskListTitle = "Work"
        settingsInFile.eventNoteFolders["Exams"] = "Exam notes"
        try XCTUnwrap(shownPage as? NSHostingView<CalendarSettingsPage>).rootView = page(settingsReadingCount: 1)
        try await waitUntil("the page took in the file, the list with it") {
            shownPage.layoutSubtreeIfNeeded()
            return self.textFields(in: shownPage).contains { field in field.stringValue == "Exam notes" }
        }
        let editor = try XCTUnwrap(textFields(in: shownPage).compactMap { field in field.currentEditor() as? NSTextView }.first, "The folder is still being typed")
        editor.insertText("ures", replacementRange: editor.selectedRange())
        await typedSettings.save()
        XCTAssertEqual(savedFolders, ["Lectures"])
    }

    /// The folder saved elsewhere took the place of the name being typed over the one before.
    func testAFolderBeingTypedStaysWhenAnotherDeviceChangesTheSameSetting() async throws {
        let workspace = device.makeWorkspace()
        func settingsFile(attachmentFolder: String, newNoteFolder: String) -> String {
            "{\"attachmentFolderPath\": \"\(attachmentFolder)\", \"newFileLocation\": \"folder\", \"newFileFolderPath\": \"\(newNoteFolder)\"}"
        }
        let vault = try makeVault(files: [".obsidian/app.json": settingsFile(attachmentFolder: "Old papers", newNoteFolder: "Inbox")])
        try await workspace.openFolderAsVault(vault)
        let page = try await typeText("Pict", over: "Old papers", in: OpenFilesAndLinksPage(workspace: workspace))

        try Data(settingsFile(attachmentFolder: "Media", newNoteFolder: "Ideas").utf8).write(to: vault.appendingPathComponent(".obsidian/app.json"))
        await workspace.reloadVaultSettings()
        XCTAssertEqual(workspace.vaultSettings.attachmentLocation, .specifiedFolder("Media"))
        try await waitUntil("the field nobody types in follows") {
            page.layoutSubtreeIfNeeded()
            return self.textFields(in: page).contains { field in field.stringValue == "Ideas" }
        }
        try await workspace.openWindow.saveOpenDocuments()

        let vaultSettings = try await workspace.store?.settings()
        XCTAssertEqual(vaultSettings?.attachmentLocation, .specifiedFolder("Pict"))
    }

    func testAFoldersFieldFollowsTheVaultUnlessSomethingElseIsTypedInIt() {
        XCTAssertEqual(SettingsFolderPath.fieldText("Papers", whenSavedFolder: "Papers", changesTo: "Media"), "Media")
        XCTAssertEqual(SettingsFolderPath.fieldText("Pict", whenSavedFolder: "Papers", changesTo: "Media"), "Pict")
        XCTAssertEqual(SettingsFolderPath.fieldText("/Media/", whenSavedFolder: "Papers", changesTo: "Media"), "Media", "What was typed is what is saved now.")
        XCTAssertEqual(SettingsFolderPath.fieldText("Pict", whenSavedFolder: nil, changesTo: "Media"), "Media", "The field was for another kind of place.")
    }

    /// Types into the page's field that shows `oldText`, without Return.
    @discardableResult
    private func typeText(_ typedText: String, over oldText: String, in page: some View) async throws -> NSView {
        let hostingView = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.showInvisibly()
        addTeardownBlock { window.orderOut(nil) }
        var shownField: NSTextField?
        try await waitUntil("the page shows “\(oldText)”") {
            hostingView.layoutSubtreeIfNeeded()
            shownField = textFields(in: hostingView).first { field in field.isEditable && field.stringValue == oldText }
            return shownField != nil
        }
        let field = try XCTUnwrap(shownField)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText(typedText, replacementRange: editor.selectedRange())
        return hostingView
    }

    private func textFields(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { field in [field] } ?? []) + view.subviews.flatMap(textFields)
    }
    #endif
}

// MARK: HUNT-616: another vault opened in the window under the open Settings window

extension SettingsPagesTests {
    func testCalendarSettingsOfOneVaultAreNeverSavedIntoAnother() async throws {
        let workspace = device.makeWorkspace()
        let firstVault = try makeVault(files: ["Note.md": "x"]), secondVault = try makeVault(files: ["Note.md": "x"])
        try await workspace.openFolderAsVault(firstVault)
        func shownSettings() -> SettingsView.ShownSettings {
            SettingsView.ShownSettings(page: .plugin(.calendar), workspace: ObjectIdentifier(workspace), vaultIdentifier: workspace.currentVaultIdentifier)
        }
        let settingsOfFirstVault = shownSettings()
        let actionsOfFirstVault = workspace.calendarSettingsActions()

        try await workspace.openFolderAsVault(secondVault)
        let isSaved = await actionsOfFirstVault.saveSettings(CalendarSettings(defaultEventNoteFolder: "Lectures"), CalendarSettings())

        XCTAssertTrue(isSaved)
        XCTAssertNotEqual(shownSettings(), settingsOfFirstVault, "The page starts afresh for the second vault.")
        let writtenPath = CalendarSettings.configurationPath
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondVault.appendingPathComponent(writtenPath).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstVault.appendingPathComponent(writtenPath).path))
    }
}

// MARK: HUNT-257: removing an installed theme

extension SettingsPagesTests {
    func testDeletingTheThemeInUseRemovesItsFolderAndSwitchesItOff() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [".obsidian/appearance.json": "{\"cssTheme\": \"Minimal\"}", ".obsidian/themes/Minimal/theme.css": "body {}",
                                          ".obsidian/themes/Other/theme.css": "body {}", "Note.md": "x"])
        try await workspace.openFolderAsVault(vault)
        // Permanently, so the test does not put files in the Trash of the machine that runs it.
        var settings = workspace.vaultSettings
        settings.deletionMethod = .permanent
        await workspace.updateVaultSettings(settings)
        XCTAssertEqual(workspace.appearance.settings.cssTheme, "Minimal")

        try await workspace.deleteInstalledTheme(named: "Minimal")

        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".obsidian/themes/Minimal").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(".obsidian/themes/Other/theme.css").path), "Other themes stay.")
        XCTAssertEqual(workspace.appearance.settings.cssTheme, "", "The vault no longer names a theme it lacks.")
        let appearanceFile = try String(contentsOf: vault.appendingPathComponent(".obsidian/appearance.json"), encoding: .utf8)
        XCTAssertFalse(appearanceFile.contains("Minimal"))
    }

    /// A vault that names a theme whose files did not come with it: installing the theme left notes as they were
    /// until Graphite was opened again (HUNT-604).
    func testInstallingTheThemeTheVaultAlreadyNamesShowsItInNotes() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [".obsidian/appearance.json": "{\"cssTheme\": \"Minimal\"}", "Note.md": "x"])
        workspace.preferences.usesVaultTheme = true
        try await workspace.openFolderAsVault(vault)
        await workspace.appearance.theme.refreshTask?.value
        XCTAssertNil(workspace.appearance.theme.lastInputs)
        let store = try XCTUnwrap(workspace.store)
        let folder = try VaultPath(".obsidian/themes/Minimal")
        try await store.createDirectory(folder)
        _ = try await store.save(Data("body { --h1-color: red; }".utf8), at: folder.appending("theme.css"), expecting: .absent)

        workspace.useInstalledTheme(named: "Minimal")

        try await waitUntil("notes take the theme's styles") { workspace.appearance.theme.lastInputs?.themeName == "Minimal" }
    }

    func testDeletingAnotherThemeLeavesTheChosenOneAlone() async throws {
        let workspace = device.makeWorkspace()
        let vault = try makeVault(files: [".obsidian/appearance.json": "{\"cssTheme\": \"Minimal\"}", ".obsidian/themes/Minimal/theme.css": "body {}",
                                          ".obsidian/themes/Other/theme.css": "body {}", "Note.md": "x"])
        try await workspace.openFolderAsVault(vault)
        var settings = workspace.vaultSettings
        settings.deletionMethod = .permanent
        await workspace.updateVaultSettings(settings)

        try await workspace.deleteInstalledTheme(named: "Other")

        XCTAssertEqual(workspace.appearance.settings.cssTheme, "Minimal")
        let installedThemes = await workspace.store?.installedThemeNames()
        XCTAssertEqual(installedThemes, ["Minimal"])
    }
}

// MARK: HUNT-1081: the example of a template's date and time

#if os(macOS)
extension SettingsPagesTests {
    /// Arabic writes `{{time}}` in digits of its own, so the example under Time Format does too.
    func testTheExampleOfTemplateDatesAndTimesIsInTheLanguageOfDateNames() async throws {
        HostedAccessibility.turnOn(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try makeVault(files: ["Note.md": "x"]))
        workspace.preferences.dateNames.language = .named("ar")
        let hostingView = NSHostingView(rootView: TemplatesSettingsPage(workspace: workspace).formStyle(.grouped).frame(width: 700, height: 700))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = hostingView
        window.showInvisibly()

        var example = ""
        try await waitUntil("the example shows", timeoutSeconds: 10) {
            example = HostedAccessibility.elements(in: hostingView).map(\.value).first { text in text.contains("{{time}} as") } ?? ""
            return !example.isEmpty
        }
        let written = example.components(separatedBy: "Formats use").first ?? "" // What follows names Moment.js, not a date.
        let digits = written.filter(\.isNumber)
        XCTAssertGreaterThan(digits.count, 8, "A date and a time: \(example)")
        XCTAssertTrue(digits.allSatisfy { digit in !digit.isASCII }, example)
    }
}
#endif
