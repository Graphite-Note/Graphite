/**
 * File: MacSettingsTextFieldTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: On the Mac, a text field of Settings has its name before it once.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

/// A Mac form writes a text field's own label before it, so in Templates and Daily Notes each name stood twice:
/// "Date Format   Date Format   YYYY-MM-DD".
@MainActor
final class MacSettingsTextFieldTests: XCTestCase {
    func testASettingsFieldHasTheWholeRowAfterItsNameWithoutASecondLabel() throws {
        let field = try shownField(in: SettingsTextField(title: "Template Folder Location", prompt: "Templates", text: .constant("Notes"), submit: {}))
        let expected = try shownField(in: LabeledContent("Template Folder Location") {
            TextField("Template Folder Location", text: .constant("Notes")).labelsHidden()
        })
        XCTAssertEqual(field.minX, expected.minX, accuracy: 1, "The field begins right after the row's name.")
        XCTAssertEqual(field.width, expected.width, accuracy: 1)
    }

    private func shownField(in row: some View) throws -> CGRect {
        let hosting = NSHostingView(rootView: Form { row }.formStyle(.grouped))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        defer { window.close() }
        hosting.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(Self.textFields(in: hosting).first, "The row has a text field.")
        return field.convert(field.bounds, to: hosting)
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { field in field.isEditable ? [field] : [] } ?? []) + view.subviews.flatMap(textFields(in:))
    }
}
#endif
