/**
 * File: SettingsOpeningHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Hosted tests of what Settings opens on, the sheets that fit a phone and a page that keeps what was typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

/// Settings opens on its list on an iPhone, with a Done button on it, and beside the list on
/// an iPad with the page used last (HUNT-237, HUNT-241). Run it on the iPad and on the iPhone
/// simulator: each checks what its own screen shows.
@MainActor
final class SettingsOpeningHostedTests: SettingsHostedTestCase {
    func testSettingsOpensOnItsListOnAPhoneAndBesideThePageUsedLastOnAnIPad() async throws {
        let workspace = device.makeWorkspace()
        var controller = try host(SettingsView(workspace: workspace) {})

        // The list is on screen in both; so is the way out of it on a phone.
        // The Appearance page is named Theme and Fonts on a phone, which has no Appearance of its own.
        let appearanceTitle = SettingsPage.appearancePageTitle(on: .current)
        // A phone's page follows the system's light and dark: it has no Base Color Scheme, and starts with the accents.
        let appearancePageMarker = isPhone ? GraphiteTheme.accentPresets[0].name : "Base Color Scheme"
        _ = try await element(in: controller, "Appearance") { $0.accessibilityLabel == appearanceTitle }
        if isPhone {
            _ = try await element(in: controller, "Done on the list") { $0.accessibilityLabel == "Done" && $0.accessibilityTraits.contains(.button) }
            XCTAssertNil(find(in: controller) { $0.accessibilityLabel == "Manage Vaults…" }, "The General page is not open under the list on a phone.")
        } else {
            _ = try await element(in: controller, "General page beside the list") { $0.accessibilityLabel == "Manage Vaults…" }
        }

        // Picking a page shows it; on a phone it replaces the list, and Back returns to it.
        await tap(try await element(in: controller, "Appearance row") { $0.accessibilityLabel == appearanceTitle })
        _ = try await element(in: controller, "Appearance page") { ($0.accessibilityLabel ?? "").hasPrefix(appearancePageMarker) }
        if isPhone {
            await tap(try await element(in: controller, "Back to the list") { $0.accessibilityTraits.contains(.button) && $0.accessibilityLabel == "Settings" })
            _ = try await element(in: controller, "the list again") { $0.accessibilityLabel == "Editor" }
        }

        // Settings opened again goes to the same place: the list on a phone, the page used on an iPad.
        window?.rootViewController = nil
        controller = try host(SettingsView(workspace: workspace) {})
        if isPhone {
            _ = try await element(in: controller, "the list on the second opening") { $0.accessibilityLabel == "Editor" }
            XCTAssertNil(find(in: controller) { ($0.accessibilityLabel ?? "").hasPrefix(appearancePageMarker) })
        } else {
            _ = try await element(in: controller, "Appearance page remembered") { ($0.accessibilityLabel ?? "").hasPrefix("Base Color Scheme") }
            XCTAssertNil(find(in: controller) { $0.accessibilityLabel == "Manage Vaults…" }, "General is only the first opening.")
        }
    }

    // MARK: HUNT-243: sheets that fit a phone

    func testTheCommunityPluginBrowserFitsTheWidthOfAPhone() {
        let controller = UIHostingController(rootView: CommunityPluginBrowser(workspace: device.makeWorkspace()))
        let size = controller.sizeThatFits(in: CGSize(width: 390, height: 800))
        XCTAssertLessThanOrEqual(size.width, 390, "A minimum width of 480 points would be laid out wider than the screen and cut off.")
    }

    // MARK: HUNT-906: a link to another vault

    func testAnotherVaultIsNotOpenedWhileASheetIsOpenOverSettings() async throws {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "SettingsFirstVault", for: self).root)
        let firstVault = workspace.currentVaultIdentifier
        let secondVault = try TemporaryVault.make(prefix: "SettingsSecondVault", for: self).root
        workspace.processServices.settingsPageMemory.remember(.editor)
        let controller = try host(SettingsView(workspace: workspace) {})
        try await waitUntil("Settings on screen", timeoutSeconds: 10) { workspace.settingsSheetWatch?.window != nil }
        XCTAssertFalse(workspace.hasSettingsSheet, "Settings itself does not keep the vault open.")

        let sheet = UIViewController()
        controller.present(sheet, animated: false)
        do {
            try await workspace.openFolderAsVault(secondVault)
            XCTFail("The sheet would close with what is typed in it.")
        } catch { XCTAssertEqual(error as? VaultSwitchRefusal, .settingsSheetIsOpen) }
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVault)

        // HUNT-920: the reason waited behind the sheet until it closed.
        try await waitUntil("the sheet is open") { sheet.viewIfLoaded?.window != nil && !sheet.isBeingPresented }
        workspace.showVaultSwitchProblem("Graphite couldn't open “Second”. Not now.", after: VaultSwitchRefusal.settingsSheetIsOpen)
        XCTAssertTrue(sheet.presentedViewController is UIAlertController)
        XCTAssertNil(workspace.errorMessage, "It is said once.")
        workspace.showVaultSwitchProblem("Graphite couldn't open “Second”. Not now.", after: VaultSwitchRefusal.settingsSheetIsOpen)
        XCTAssertNil(sheet.presentedViewController?.presentedViewController, "The same link followed again adds no second alert.")

        try await waitUntil("the reason is on screen") { sheet.presentedViewController?.isBeingPresented == false }
        controller.dismiss(animated: false)
        try await waitUntil("the sheet is gone", timeoutSeconds: 10) { !workspace.hasSettingsSheet && controller.presentedViewController == nil }

        // The welcome tour and the Guide, over General, open vaults themselves.
        let watch = try XCTUnwrap(workspace.settingsSheetWatch)
        controller.present(UIViewController(), animated: false)
        XCTAssertTrue(watch.hasSheet)
        // A sheet still opening takes no alert: the reason is then said once it is gone, where it was lost.
        XCTAssertFalse(watch.show("Not now."))
        watch.sheetsOnlyShow = SettingsPage.general.sheetsOnlyShow
        XCTAssertFalse(watch.hasSheet)
        controller.dismiss(animated: false)
        try await workspace.openFolderAsVault(secondVault)
        XCTAssertNotEqual(workspace.currentVaultIdentifier, firstVault)
    }

    // MARK: HUNT-254: what is typed is kept

    func testPostgreSQLMirrorSettingsTypedAreKeptWhenThePageIsLeftWithoutSaving() async throws {
        guard !isPhone else { return }
        let workspace = device.makeWorkspace()
        workspace.setCorePluginEnabled(.postgreSQLMirror, true)
        let controller = try host(SettingsView(workspace: workspace) {})
        await tap(try await element(in: controller, "PostgreSQL Mirror row") { $0.accessibilityLabel == "PostgreSQL Mirror" })
        var addressField: UITextField?
        try await waitUntil("the Address field", timeoutSeconds: 10) {
            addressField = self.textFields(in: controller.view).first { field in field.placeholder == "localhost or db.example.org" }
            return addressField != nil
        }
        let field = try XCTUnwrap(addressField)
        field.text = "db.example.org"
        field.sendActions(for: .editingChanged)

        await tap(try await element(in: controller, "Editor row") { $0.accessibilityLabel == "Editor" })

        try await waitUntil("the address is kept", timeoutSeconds: 10) { workspace.preferences.postgreSQLMirrorConfiguration.host == "db.example.org" }
    }
}

#endif
