/**
 * File: PhoneMenusAndSettingsTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The phone's note menu (one screen, one level of submenus, Delete alone at its end), a checkbox's touch area, and
 *              its Settings: the one view setting, the folder picker's choices, the grouped core plugins and plain words.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 05/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PhoneMenusAndSettingsTests: XCTestCase {
    private static let everything = PhoneNoteMenuOffer(offersReadAloud: true, offersNoteAdditions: true, offersSettings: true)

    // MARK: The note's menu

    func testTheNoteMenuFitsOneScreenWithEveryPluginOnAndRoomForAddProperty() {
        let sections = PhoneNoteMenuLayout.sections(for: Self.everything)
        // Add Property, which the note's additions gain, is one row more.
        XCTAssertLessThanOrEqual(PhoneNoteMenuLayout.heightInRows(of: sections) + 1, PhoneNoteMenuLayout.rowsShownWithoutScrolling)
    }

    func testFrequentActionsAreOneTapAwayAndDeleteStandsAloneAfterSettings() {
        let sections = PhoneNoteMenuLayout.sections(for: Self.everything)
        let entries = sections.flatMap { section in section }
        for frequent: PhoneNoteMenuEntry in [.sharing, .writing, .fileActions, .settings, .delete] {
            XCTAssertTrue(entries.contains(frequent), "\(frequent) is in the menu itself")
        }
        XCTAssertEqual(entries.first, .sharing)
        XCTAssertEqual(sections.dropLast().last?.last, .settings, "Settings ends the file's section")
        // A tile beside Move at Move's weight, Delete was one slip of the finger from it (persona review, 2026-12-04).
        XCTAssertEqual(sections.last, [.delete], "Delete is alone at the end")
        XCTAssertEqual(Set(entries).count, entries.count, "no entry is listed twice")
    }

    func testTheMenuLeavesOutWhatIsTurnedOff() {
        let offer = PhoneNoteMenuOffer(offersReadAloud: false, offersNoteAdditions: false, offersSettings: false)
        let entries = PhoneNoteMenuLayout.sections(for: offer).flatMap { section in section }
        XCTAssertFalse(entries.contains(.readAloud))
        XCTAssertFalse(entries.contains(.settings))
        XCTAssertTrue(entries.contains(.view))
        XCTAssertEqual(entries.last, .delete, "Delete stays, alone at the end")
    }

    // MARK: Touch targets

    func testAReadingCheckboxTakesAFingerIn44PointsOnAPhoneAtEveryTextSize() {
        for pointSize in [12.0, 17.0, 28.0, 53.0] {
            let width = pointSize * 0.95, height = pointSize * 1.05
            let outset = ReadingTaskCheckbox.touchTargetOutset(checkboxWidth: width, checkboxHeight: height, usesFingertipArea: true)
            XCTAssertGreaterThanOrEqual(outset.leading + width + outset.trailing, 44)
            XCTAssertGreaterThanOrEqual(outset.top + height + outset.bottom, 44)
            XCTAssertEqual(outset.trailing, 6, "the task's text after the checkbox stays text")
        }
        let elsewhere = ReadingTaskCheckbox.touchTargetOutset(checkboxWidth: 16, checkboxHeight: 18, usesFingertipArea: false)
        XCTAssertEqual(elsewhere.top, 7)
        XCTAssertEqual(elsewhere.leading, 20)
    }

    // MARK: Settings

    func testOneViewSettingWritesTheDefaultViewAndTheEditingModeTogether() throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: LiveApplicationClock())
        let binding = workspace.initialNoteViewBinding(changes: VaultSettingsChanges())
        binding.wrappedValue = .source
        XCTAssertEqual(workspace.initialNoteViewMode, .source)
        XCTAssertEqual(binding.wrappedValue, .source)
        binding.wrappedValue = .reading
        XCTAssertEqual(workspace.initialNoteViewMode, .reading)
        binding.wrappedValue = .livePreview
        XCTAssertEqual(workspace.preferences.defaultNoteView, .editing)
        XCTAssertEqual(workspace.preferences.defaultEditingMode, .livePreview)
        XCTAssertEqual(workspace.initialNoteViewMode, .livePreview)
    }

    func testTheViewSettingGoesToTheVaultForObsidianToRead() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "PhoneViewSetting", for: self).root.resolvingSymlinksInPath()
        try Data("Text".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        let changes = VaultSettingsChanges()
        workspace.initialNoteViewBinding(changes: changes).wrappedValue = .source
        try await waitUntil("the vault's settings say Source") {
            workspace.vaultSettings.defaultViewMode == .source && workspace.vaultSettings.usesLivePreview == false
        }
        workspace.initialNoteViewBinding(changes: changes).wrappedValue = .reading
        try await waitUntil("the vault's settings say Reading") { workspace.vaultSettings.defaultViewMode == .preview }
        XCTAssertEqual(workspace.initialNoteViewMode, .reading)
    }

    func testTheFolderPickerListsTheVaultFolderFirstAndFindsFoldersByPath() throws {
        let folders = try ["Daily", "Projects", "Projects/Garden", "Templates"].map { rawPath in try VaultPath(rawPath) }
        XCTAssertEqual(SettingsFolderChoices.matching(folders, query: "").map(\.rawValue), ["", "Daily", "Projects", "Projects/Garden", "Templates"])
        XCTAssertEqual(SettingsFolderChoices.matching(folders, query: " garden ").map(\.rawValue), ["Projects/Garden"])
        XCTAssertEqual(SettingsFolderChoices.matching(folders, query: "nothing like it"), [])
        XCTAssertEqual(SettingsFolderChoices.shownName(of: "/Daily/", emptyFolderName: "Vault Folder"), "Daily")
        XCTAssertEqual(SettingsFolderChoices.shownName(of: "", emptyFolderName: "Vault Folder"), "Vault Folder")
        XCTAssertEqual(SettingsFolderChoices.shownName(of: "", emptyFolderName: "Not Chosen"), "Not Chosen")
    }

    /// Picking the vault folder for attachments stores Obsidian's "/" (the Vault Folder choice), not an empty folder
    /// that was never saved; "./" would be the note's own folder.
    func testPickingTheVaultFolderForAttachmentsStoresObsidiansSlash() throws {
        let vaultFolder = try XCTUnwrap(SettingsFolderPath.attachmentLocation(choosingFolder: ""))
        XCTAssertEqual(vaultFolder, .vaultFolder)
        XCTAssertEqual(vaultFolder.obsidianValue, "/")
        XCTAssertEqual(AttachmentLocation(obsidianValue: vaultFolder.obsidianValue), .vaultFolder)
        XCTAssertEqual(SettingsFolderPath.attachmentLocation(choosingFolder: "/"), .vaultFolder)
        XCTAssertEqual(SettingsFolderPath.attachmentLocation(choosingFolder: "Recipes/Pictures"), .specifiedFolder("Recipes/Pictures"))
        XCTAssertNotEqual(SettingsFolderPath.attachmentLocation(choosingFolder: ""), .sameFolderAsNote)
        XCTAssertNil(SettingsFolderPath.attachmentLocation(choosingFolder: "../Outside"))
    }

    func testAPhoneFollowsTheSystemsLightAndDarkWhateverWasStored() {
        for mode in AppearanceMode.allCases {
            XCTAssertNil(mode.windowColorScheme(isPhone: true), "A phone stored as \(mode) still follows the system.")
        }
        XCTAssertEqual(AppearanceMode.dark.windowColorScheme(isPhone: false), .dark, "The iPad and the Mac keep their choice.")
        XCTAssertNil(AppearanceMode.system.windowColorScheme(isPhone: false))
    }

    func testThePhonesTextSizeIsAStepFromTheSystemsAndAStoredSizeShowsAsTheNearestStep() {
        XCTAssertEqual(NoteTextSizeStep.allCases.map(\.title), ["Smaller", "Default", "Larger"])
        XCTAssertEqual(NoteTextSizeStep.standard.fontSize, NoteFontSize.defaultSize, "Default is Obsidian's 16, the size at the system's default.")
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 16), .standard)
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 11), .smaller)
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 14), .smaller)
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 15), .standard, "Halfway, the step nearer the default.")
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 17), .standard)
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 18), .larger)
        XCTAssertEqual(NoteTextSizeStep(nearestTo: 30), .larger)
        for step in NoteTextSizeStep.allCases { XCTAssertEqual(NoteTextSizeStep(nearestTo: step.fontSize), step) }
    }

    func testEveryCorePluginIsInExactlyOneGroup() {
        let grouped = CorePluginGroup.allCases.flatMap(\.plugins)
        XCTAssertEqual(grouped.count, Set(grouped).count)
        XCTAssertEqual(Set(grouped), Set(CorePlugin.allCases))
    }

    func testAPhoneSaysNothingOfPencilsPointersSidebarsOrTheSettingsFiles() {
        let forbidden = ["Pencil", "pointer", "external display", "sidebar", ".obsidian", ".json", ".trash", "~={", "Moment"]
        var phoneTexts = CorePlugin.allCases.flatMap { plugin in [plugin.phoneTitle, plugin.phoneSummary] }
        phoneTexts += DeletionMethod.allCases.map { method in method.title(on: .phone) }
        phoneTexts += [DateFormatExplanation.phoneLine, SettingsDevice.sharedWithObsidian]
        phoneTexts += NoteTextSizeStep.allCases.map(\.title)
        for text in phoneTexts {
            for word in forbidden {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "“\(text)” says “\(word)”")
            }
        }
        XCTAssertEqual(SettingsDevice.phone.text(onPhone: "phone", elsewhere: "other"), "phone")
        XCTAssertEqual(SettingsDevice.pad.text(onPhone: "phone", elsewhere: "other"), "other")
    }

    /// At the accessibility text sizes a phone's Settings pages open a picker's choices as a list of their own, so a value
    /// is never cut short beside its name ("Mov…Trash"); the iPad, the Mac and the standard sizes keep the menus.
    func testSettingsPickersListTheirChoicesOnlyOnAPhoneAtTheAccessibilitySizes() {
        XCTAssertTrue(PhoneSettingsPagesPickerStyle.listsChoices(isPhone: true, dynamicTypeSize: .accessibility5))
        XCTAssertTrue(PhoneSettingsPagesPickerStyle.listsChoices(isPhone: true, dynamicTypeSize: .accessibility1))
        XCTAssertFalse(PhoneSettingsPagesPickerStyle.listsChoices(isPhone: true, dynamicTypeSize: .xxxLarge))
        XCTAssertFalse(PhoneSettingsPagesPickerStyle.listsChoices(isPhone: false, dynamicTypeSize: .accessibility5))
    }
}
