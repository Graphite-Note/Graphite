/**
 * File: TypedPropertyHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A property's value being typed in a note's Properties when another note opens in the tab, or another tab.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class TypedPropertyHostedTests: SettingsHostedTestCase {
    /// The value was written once its field lost the keyboard, which a field that goes away with its note never says (HUNT-522).
    func testAPropertyValueBeingTypedIsKeptWhenAnotherNoteOpens() async throws {
        try await checkTypedValueIsKept(openingTheSecondNoteIn: .currentTab)
    }

    func testAPropertyValueBeingTypedIsKeptWhenAnotherTabOpens() async throws {
        try await checkTypedValueIsKept(openingTheSecondNoteIn: .newTab)
    }

    private func checkTypedValueIsKept(openingTheSecondNoteIn placement: GraphiteUI.TabPlacement) async throws {
        let vault = try TemporaryVault.make(prefix: "TypedProperty", files: ["A.md": "---\nsubtitle: draft\n---\nThe first note.\n",
                                                                               "B.md": "The second note.\n"], for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        await workspace.open(try VaultPath("A.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), horizontalSizeClass: isPhone ? .compact : nil)
        let isValueShown = { self.textFields(in: controller.view).contains { field in field.text == "draft" } }
        let heading = try await element(in: controller, "the properties' heading") { object in object.accessibilityLabel?.hasPrefix("Properties") == true }
        if !isValueShown() { XCTAssertTrue(heading.accessibilityActivate()) }
        var valueField: UITextField?
        try await waitUntil("the value's field", timeoutSeconds: 20) {
            valueField = self.textFields(in: controller.view).first { field in field.text == "draft" }
            return valueField != nil
        }
        let field = try XCTUnwrap(valueField)
        XCTAssertTrue(field.becomeFirstResponder())
        try await expectThroughout(seconds: 0.5, "the field keeps the keyboard") { field.isFirstResponder }
        field.insertText(" two")
        // The next tap comes after the views took in what was typed.
        try await expectThroughout(seconds: 0.5, "the typed value is shown") { field.isFirstResponder && field.text == "draft two" }
        attachWhatIsOnScreen(in: controller, named: "The first note")
        await workspace.open(try VaultPath("B.md"), placement: placement)
        try await waitUntil("the first note's field is gone", timeoutSeconds: 10) { field.window == nil || field.isHidden || !field.isFirstResponder }
        attachWhatIsOnScreen(in: controller, named: "The second note")
        let firstNote = vault.root.appendingPathComponent("A.md")
        try await waitUntil("the value is in the first note", timeoutSeconds: 10) {
            guard let written = try? String(contentsOf: firstNote, encoding: .utf8) else { return false } // Being written: not there yet.
            return written.contains("subtitle: draft two")
        }
        XCTAssertEqual(try String(contentsOf: vault.root.appendingPathComponent("B.md"), encoding: .utf8), "The second note.\n")
    }
}
#endif
