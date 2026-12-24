/**
 * File: ValueFieldKeyboardHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The keyboards of the fields that take a file's name or a property's value on the iPhone and the iPad: no
 *              autocorrection of what is typed (HUNT-517), and a minus key for numbers (HUNT-519), in a hosted window.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class ValueFieldKeyboardHostedTests: SettingsHostedTestCase {
    func testANameTypedInALibraryTileIsNotCorrected() async throws {
        let draft = FileTreeNameDraft(subject: .existingItem(try VaultPath("Lectures/VLSI.md"), isFolder: false), namesInFolder: [])
        let renaming = LibraryTileRenaming(draft: draft, typedNameDidChange: { _ in }, finish: { _ in })
        let field = try await shownField(of: LibraryTileNameField(renaming: renaming))
        XCTAssertEqual(field.autocorrectionType, .no)
        XCTAssertEqual(field.autocapitalizationType, UITextAutocapitalizationType.none)
    }

    func testAValueTypedInABasesCellIsNotCorrected() async throws {
        for kind in [BasePropertyEditorKind.text, .list, .number] {
            let editing = BaseInPlaceEditing(save: { _, _ in true }, writtenNode: { _ in nil }, valueChoices: { _ in [] })
            let field = try await shownField(of: BaseCellInPlaceEditor(request: try request(kind), editing: editing))
            XCTAssertEqual(field.autocorrectionType, .no, "\(kind)")
        }
    }

    /// The iPhone's decimal pad has no minus key.
    func testANegativeNumberCanBeTypedInTheSheetOfAnEmbeddedBase() async throws {
        let field = try await shownField(of: BasePropertyEditorSheet(request: try request(.number)) { _ in nil })
        XCTAssertEqual(field.keyboardType, .numbersAndPunctuation)
    }

    private func request(_ kind: BasePropertyEditorKind) throws -> BaseEditRequest {
        BaseEditRequest(path: try VaultPath("Lectures/VLSI.md"), property: .note("value"), displayName: "value", kind: kind, currentValue: nil)
    }

    /// The first field `view` shows, a text view where the value may take several lines.
    private func shownField(of view: some View) async throws -> any UITextInputTraits {
        let controller = try host(view)
        var field: (any UITextInputTraits)?
        try await waitUntil("the field", timeoutSeconds: 10) {
            field = self.textFields(in: controller.view).first
                ?? self.scrollViews(in: controller.view).lazy.compactMap { scrollView in scrollView as? UITextView }.first
            return field != nil
        }
        return try XCTUnwrap(field)
    }
}
#endif
