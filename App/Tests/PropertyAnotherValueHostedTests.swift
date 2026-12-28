/**
 * File: PropertyAnotherValueHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The + of the phone's open property row, which adds a value beside a property's only one, and the places of
 *              a property as chips.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PropertyAnotherValueHostedTests: SettingsHostedTestCase {
    private var committed: [[NoteProperty]] = []
    private var vaultTypes: [String: PropertyType] = [:]
    private var textTypedBeforeLeaving = ""

    private func panel(_ property: NoteProperty, declaredTypes: [String: PropertyType] = [:]) throws -> UIHostingController<AnyView> {
        let entry = PropertyEntryRequest()
        entry.activateRow(property.key)
        var lookup = PropertySuggestionLookup(names: { _, _ in [] }, values: { _, _, _ in [] }, type: { _ in nil }, notes: { query in
            [PropertySuggestions.Suggestion(text: "Geneva", fileCount: 0, systemImage: "doc.text")]
                .filter { note in query.isEmpty || note.text.localizedCaseInsensitiveContains(query) }
        })
        lookup.setVaultType = { name, type in self.vaultTypes[name] = type }
        return try host(ScrollView {
            PropertiesPanel(properties: [property], update: { updated in self.committed.append(updated) }, declaredTypes: declaredTypes,
                            suggestions: lookup, entry: entry).padding()
        }, size: isPhone ? nil : CGSize(width: 600, height: 700))
    }

    private func focusedField(in controller: UIViewController) async throws -> UITextField {
        var focused: UITextField?
        try await waitUntil("a field with the keyboard", timeoutSeconds: 10) {
            focused = self.textFields(in: controller.view).first { field in field.isFirstResponder }
            return focused != nil
        }
        return try XCTUnwrap(focused)
    }

    private func type(_ text: String, in field: UITextField) {
        for character in text { field.insertText(String(character)) }
    }

    func testAnotherValueMakesATextPropertyAListAndTheFieldStaysForTheNext() async throws {
        guard isPhone else { return } // The iPad adds one from the property's menu, which a hosted test cannot open.
        let controller = try panel(NoteProperty(key: "city", value: .text("Lyon")), declaredTypes: ["city": .text])
        let add = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Value" }
        XCTAssertTrue(add.accessibilityActivate())
        let field = try await focusedField(in: controller)
        XCTAssertTrue(committed.isEmpty, "Nothing is written until a value is typed.")
        type("Geneva", in: field)
        // What UIKit asks as Return is pressed: with false it leaves the keyboard where it is.
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
        type("Rome", in: field)
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
        type("Cairo", in: field)
        XCTAssertEqual(committed.last?.first?.value, .list(["Lyon", "Geneva", "Rome"]), "Both are kept, though the row was not drawn between them.")
        XCTAssertEqual(vaultTypes["city"], .multitext, "A name the vault types as text holds a list from now on.")
        attachWhatIsOnScreen(in: controller, named: "Two values")

        try await expectThroughout(seconds: 0.5, "the field keeps the keyboard") { field.isFirstResponder }
        XCTAssertEqual(field.text, "Cairo", "What is typed right after Return is the next value.")
        field.resignFirstResponder()
        try await waitUntil("the value in the field is written", timeoutSeconds: 10) {
            self.committed.last?.first?.value == .list(["Lyon", "Geneva", "Rome", "Cairo"])
        }
    }

    func testLeavingTheFieldEmptyChangesNothing() async throws {
        guard isPhone else { return }
        let controller = try panel(NoteProperty(key: "city", value: .text("Lyon")))
        let add = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Value" }
        XCTAssertTrue(add.accessibilityActivate())
        let field = try await focusedField(in: controller)
        field.resignFirstResponder()
        try await waitUntil("the value is one text again", timeoutSeconds: 10) {
            self.textFields(in: controller.view).contains { field in field.text == "Lyon" }
        }
        XCTAssertTrue(committed.isEmpty)
        XCTAssertTrue(vaultTypes.isEmpty)
    }

    /// Leaves the next field that takes the keyboard within the same turn, before SwiftUI draws the row with it.
    private func leaveTheNextFieldAtOnce(typing text: String) {
        textTypedBeforeLeaving = text
        NotificationCenter.default.addObserver(self, selector: #selector(leaveField), name: UITextField.textDidBeginEditingNotification, object: nil)
        addTeardownBlock { @MainActor in NotificationCenter.default.removeObserver(self) }
    }

    @objc private func leaveField(_ notification: Notification) {
        guard let field = notification.object as? PropertyListItemTextField else { return }
        if !textTypedBeforeLeaving.isEmpty { field.insertText(textTypedBeforeLeaving) }
        field.resignFirstResponder()
    }

    func testAFieldLeftBeforeTheRowIsDrawnWithItGoesAway() async throws {
        guard isPhone else { return }
        let controller = try panel(NoteProperty(key: "city", value: .text("Lyon")))
        let add = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Value" }
        leaveTheNextFieldAtOnce(typing: "")
        XCTAssertTrue(add.accessibilityActivate())
        try await waitUntil("the field for another value shows", timeoutSeconds: 10) {
            self.textFields(in: controller.view).contains { field in field is PropertyListItemTextField }
        }
        try await waitUntil("the value is one text again", timeoutSeconds: 10) {
            self.textFields(in: controller.view).contains { field in field.text == "Lyon" }
        }
        XCTAssertTrue(committed.isEmpty)
    }

    func testAValueTypedAndLeftBeforeTheRowIsDrawnIsKept() async throws {
        guard isPhone else { return }
        let controller = try panel(NoteProperty(key: "city", value: .text("Lyon")))
        let add = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Value" }
        leaveTheNextFieldAtOnce(typing: "Geneva")
        XCTAssertTrue(add.accessibilityActivate())
        try await waitUntil("both values are written", timeoutSeconds: 10) { self.committed.last?.first?.value == .list(["Lyon", "Geneva"]) }
    }

    func testBesideALinkTheNotesToLinkToAreListedAtOnce() async throws {
        guard isPhone else { return }
        let controller = try panel(NoteProperty(key: "place", value: .text("[[Paris]]")))
        let add = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Link" }
        XCTAssertTrue(add.accessibilityActivate())
        let note = try await element(in: controller, "the note offered") { object in object.accessibilityLabel == "Geneva" }
        attachWhatIsOnScreen(in: controller, named: "The notes to link to")
        XCTAssertTrue(note.accessibilityActivate())
        try await waitUntil("the second link is written", timeoutSeconds: 10) { self.committed.last?.first?.value == .list(["[[Paris]]", "[[Geneva]]"]) }
    }

    func testEachPlaceIsOneChipWhoseRemoveButtonTakesItAwayWhole() async throws {
        let controller = try panel(NoteProperty(key: "coordinates", value: .list(["48.8584", "2.2945", "46.2044", "6.1432"])))
        _ = try await element(in: controller, "the first place") { object in object.accessibilityLabel == "48.8584, 2.2945" }
        _ = try await element(in: controller, "the +") { object in object.accessibilityLabel == "Add Another Place" }
        attachWhatIsOnScreen(in: controller, named: "Two places")
        let remove = try await element(in: controller, "the first place's ×") { object in object.accessibilityLabel == "Remove 48.8584, 2.2945" }
        XCTAssertTrue(remove.accessibilityActivate())
        try await waitUntil("the other place is left", timeoutSeconds: 10) { self.committed.last?.first?.value == .list(["46.2044", "6.1432"]) }
    }
}
#endif
