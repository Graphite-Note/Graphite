/**
 * File: BaseSheetTypingMacTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What is typed in a base's sheets on the Mac is kept: a filter's value when the popover closes around it,
 *              straight quotes and hyphens in a text editor, and Return between the values of a list. The pages fit
 *              the popover.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseSheetTypingMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    @Observable
    final class Shown {
        var isShown = true
        @ObservationIgnored var filterChangeCount = 0
    }

    /// Counts the changes of the shown view's filters, read as it draws, as the sheet beside it reads them.
    private struct FilterChangeCounter: View {
        let model: BaseDocumentModel
        let shown: Shown

        var body: some View {
            Color.clear.onChange(of: model.selectedView?.filters) { shown.filterChangeCount += 1 }
        }
    }

    private struct Removable<Content: View>: View {
        let shown: Shown
        let content: Content

        var body: some View {
            ZStack {
                Color.clear
                if shown.isShown { content }
            }
        }
    }

    private func showInWindow(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        windows.append(window)
        return window
    }

    private func views<Wanted: NSView>(_ type: Wanted.Type, in view: NSView?) -> [Wanted] {
        guard let view else { return [] }
        return ((view as? Wanted).map { found in [found] } ?? []) + view.subviews.flatMap { subview in views(type, in: subview) }
    }

    /// The Filter and Group popovers cut their text off at both sides, and filters below the popover's edge could not be
    /// reached: the form was wider than the popover and did not scroll.
    func testTheFilterAndGroupPagesFitThePopoverAndScroll() async throws {
        let (model, _) = try await loadedModel()
        let choices = model.vaultChoices(services: nil)
        for sheet in [AnyView(BaseFilterSheet(model: model, controls: BaseControls(), vaultChoices: choices)),
                      AnyView(BaseGroupSheet(model: model, controls: BaseControls(), vaultChoices: choices))] {
            let window = showInWindow(sheet.frame(width: 380, height: 480))
            try await waitUntil("the form fills the popover and scrolls") {
                window.layoutIfNeeded()
                return self.views(NSScrollView.self, in: window.contentView).contains { scrollView in
                    scrollView.frame.width <= 380 && (scrollView.documentView?.frame.width ?? .infinity) <= 380
                }
            }
        }
    }

    /// The value typed on a filter's page was lost when a click outside closed the popover: the sheet goes before its
    /// open page, which writes the value as it goes, and nothing saved it any more (HUNT-805).
    func testAFilterValueIsSavedWhenTheSheetClosesWithItsPageOpen() async throws {
        let (model, baseLocation) = try await loadedModel()
        let controls = BaseControls(), shown = Shown()
        let sheet = BaseFilterSheet(model: model, controls: controls, vaultChoices: model.vaultChoices(services: nil),
                                    openedPages: [.condition(item: [0])])
        let window = showInWindow(Removable(shown: shown, content: sheet))
        func valueField() -> NSTextField? {
            views(NSTextField.self, in: window.contentView).first { field in field.isEditable && field.stringValue == "reading" }
        }
        try await waitUntil("the filter's page shows its value") { valueField() != nil }
        XCTAssertTrue(window.makeFirstResponder(try XCTUnwrap(valueField())))
        let fieldEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
        fieldEditor.insertText("finished", replacementRange: NSRange(location: 0, length: fieldEditor.string.utf16.count))
        XCTAssertTrue(try String(contentsOf: baseLocation, encoding: .utf8).contains("\"reading\""), "Nothing is saved while the value is typed.")

        shown.isShown = false
        try await waitUntil("the sheet is gone") { valueField() == nil && window.firstResponder !== fieldEditor }
        try await waitUntil("the typed value is saved") { model.selectedView?.filters == .and([.expression("status == \"finished\"")]) }
        await controls.finishPendingEdits()
        XCTAssertTrue(try String(contentsOf: baseLocation, encoding: .utf8).contains("\"finished\""))
    }

    /// The value typed went into the view shown by the click that closed the popover, and a filter another device had added
    /// meanwhile was dropped, as the sheet saves every filter at once.
    func testAFilterValueIsSavedInItsOwnViewBesideAFilterAddedElsewhere() async throws {
        let (model, baseLocation) = try await loadedModel()
        let controls = BaseControls(), shown = Shown()
        let sheet = BaseFilterSheet(model: model, controls: controls, vaultChoices: model.vaultChoices(services: nil),
                                    openedPages: [.condition(item: [0])])
        // The sheet's own update runs with this one.
        let window = showInWindow(Removable(shown: shown, content: sheet.background(FilterChangeCounter(model: model, shown: shown))))
        func valueField() -> NSTextField? {
            views(NSTextField.self, in: window.contentView).first { field in field.isEditable && field.stringValue == "reading" }
        }
        try await waitUntil("the filter's page shows its value") { valueField() != nil }
        XCTAssertTrue(window.makeFirstResponder(try XCTUnwrap(valueField())))
        let fieldEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
        fieldEditor.insertText("finished", replacementRange: NSRange(location: 0, length: fieldEditor.string.utf16.count))

        try Data(Self.baseText(filters: ["status == \"reading\"", "rating > 3"]).utf8).write(to: baseLocation)
        await model.reload()
        try await waitUntil("the sheet has the added filter") { shown.filterChangeCount == 1 }
        shown.isShown = false
        await model.selectView(1)

        let expected = BaseFilter.and([.expression("status == \"finished\""), .expression("rating > 3")])
        try await waitUntil("the typed value is saved") { model.views.first?.filters == expected }
        await controls.finishPendingEdits()
        XCTAssertEqual(model.selectedView?.name, "Cards")
        XCTAssertNil(model.selectedView?.filters)
    }

    private static func baseText(filters: [String]) -> String {
        "views:\n  - type: table\n    name: Table\n    filters:\n      and:\n"
            + filters.map { filter in "        - " + filter + "\n" }.joined() + "  - type: cards\n    name: Cards\n"
    }

    private func loadedModel() async throws -> (BaseDocumentModel, URL) {
        let vault = try TemporaryVault.make(prefix: "BaseSheetTyping", for: self).root
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        try Data("---\nstatus: reading\n---\n".utf8).write(to: vault.appendingPathComponent("Dune.md"))
        let baseLocation = vault.appendingPathComponent("Library.base")
        try Data(Self.baseText(filters: ["status == \"reading\""]).utf8).write(to: baseLocation)
        _ = try await index.reconcile(root: vault)
        let path = try VaultPath("Library.base")
        let model = BaseDocumentModel(source: .file(path), contextPath: path, store: VaultStore(root: vault), index: index)
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        return (model, baseLocation)
    }

    /// `"done"` became `“done”`, which no filter or formula reads, and `---` a dash (HUNT-808).
    func testATextEditorOfALiteralTextKeepsQuotesAndHyphensAsTyped() async throws {
        let window = showInWindow(TextEditor(text: .constant("")).literalTextEditorEntry().padding())
        try await waitUntil("the editor has its text view, which replaces nothing") {
            guard let textView = views(NSTextView.self, in: window.contentView).first else { return false }
            return !textView.isAutomaticQuoteSubstitutionEnabled && !textView.isAutomaticDashSubstitutionEnabled
                && !textView.isAutomaticTextReplacementEnabled
        }
    }

    /// Return did nothing in the list of a base's cell, whose footer asks for one value on each line (HUNT-810).
    func testReturnStartsTheNextValueOfAList() {
        let fieldEditor = NSTextView(frame: CGRect(x: 0, y: 0, width: 200, height: 80))
        fieldEditor.isFieldEditor = true
        fieldEditor.string = "one"
        fieldEditor.setSelectedRange(NSRange(location: 3, length: 0))
        XCTAssertTrue(BasePropertyEditorSheet.startNextValue(in: fieldEditor, lastLine: "one"))
        XCTAssertEqual(fieldEditor.string, "one\n")
        XCTAssertFalse(BasePropertyEditorSheet.startNextValue(in: fieldEditor, lastLine: ""), "On an empty line Return is the sheet's.")
        XCTAssertFalse(BasePropertyEditorSheet.startNextValue(in: nil, lastLine: "one"))
        XCTAssertEqual(fieldEditor.string, "one\n")
    }
}
#endif
