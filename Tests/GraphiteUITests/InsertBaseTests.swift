/**
 * File: InsertBaseTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: Inserting a base into the current note: the command, the Insert menu's entries (Base… picks a base's view,
 *              New Inline Base writes a block), the block it writes, and turning a base block into a base file's embed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class InsertBaseTests: XCTestCase {
    private func actions(offersBase: Bool, inserted: @escaping (String) -> Void = { _ in },
                         chooseBaseEmbed: (() -> Void)? = nil) -> EditorContextMenuActions {
        EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange()) }, apply: { _ in }, insertBlock: inserted, colors: nil,
                                 insertColor: { _, _ in }, linkToNote: {}, template: nil, offersBase: offersBase, chooseBaseEmbed: chooseBaseEmbed)
    }

    private func entry(titled title: String, in entries: [EditorContextMenuEntry]) throws -> EditorContextMenuEntry {
        try XCTUnwrap(entries.flatMap { entry -> [EditorContextMenuEntry] in
            if case .group(let inner) = entry.content { return inner }
            return [entry]
        }.first { entry in entry.title == title }, title)
    }

    private func titles(of entries: [EditorContextMenuEntry]) -> [String] {
        entries.flatMap { entry -> [String] in
            switch entry.content {
            case .group(let inner), .submenu(let inner): return titles(of: inner)
            case .action: return [entry.title]
            }
        }
    }

    func testInsertBaseOpensThePickerOfTheVaultsBasesAndWritesNothingItself() throws {
        var inserted: [String] = []
        var pickerOpened = 0
        let entries = EditorContextMenuContent.insertMenuEntries(actions: actions(offersBase: true, inserted: { inserted.append($0) },
                                                                                   chooseBaseEmbed: { pickerOpened += 1 }), editorActions: EditorActions())
        XCTAssertTrue(titles(of: entries).contains("Base…"))
        XCTAssertFalse(titles(of: entries).contains("Base"), "The inline base has its own item.")
        guard case .action(_, let perform) = try entry(titled: "Base…", in: entries).content else { return XCTFail("Base… is an action") }
        perform()
        XCTAssertEqual(pickerOpened, 1)
        XCTAssertEqual(inserted, [])
    }

    func testNewInlineBaseWritesTheBlockThatBaseUsedToWrite() throws {
        var inserted: [String] = []
        let entries = EditorContextMenuContent.insertMenuEntries(actions: actions(offersBase: true) { inserted.append($0) }, editorActions: EditorActions())
        guard case .action(_, let perform) = try entry(titled: "New Inline Base", in: entries).content else { return XCTFail("New Inline Base is an action") }
        perform()
        XCTAssertEqual(inserted, [EditorContextMenuContent.baseBlock])
    }

    func testThePhonesSlashListStillLeavesOutTheBaseItsAddMenuHas() {
        XCTAssertTrue(NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone.contains("Base…"))
        XCTAssertTrue(NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone.contains("Base"))
        XCTAssertFalse(NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone.contains("New Inline Base"))
    }

    func testWithoutTheBasesFeatureInsertDoesNotListIt() {
        let entries = EditorContextMenuContent.insertMenuEntries(actions: actions(offersBase: false), editorActions: EditorActions())
        XCTAssertFalse(titles(of: entries).contains("Base…"))
        XCTAssertFalse(titles(of: entries).contains("New Inline Base"))
    }

    func testTheBlockIsABaseObsidianReadsAndALoneTableOfEveryNote() throws {
        let block = EditorContextMenuContent.baseBlock
        XCTAssertTrue(block.hasPrefix("```base\n") && block.hasSuffix("\n```"))
        let yaml = block.replacingOccurrences(of: "```base\n", with: "").replacingOccurrences(of: "\n```", with: "")
        let definition = try BaseDefinition.parse(yaml)
        XCTAssertEqual(definition.views.map(\.type), [.table])
        XCTAssertEqual(definition.views.first?.name, "Table")
    }

    func testTheCommandIsInTheEditorGroupAndFollowsTheBasesFeature() {
        XCTAssertEqual(GraphiteCommand.insertBase.identifier, "bases:insert")
        XCTAssertEqual(GraphiteCommand.insertBase.title, "Bases: Insert new base")
        XCTAssertEqual(GraphiteCommand.insertBase.group, .editor)
        XCTAssertEqual(GraphiteCommand.insertBase.corePlugin, .bases)
    }

    func testTheAddMenusCommandPutsTheBlockBelowTheSelectionOnLinesOfItsOwn() throws {
        let text = "First line\nSecond line" as NSString
        let edit = try XCTUnwrap(MarkdownEditing.edit(for: .insertBase, in: text, selection: NSRange(location: 10, length: 0), indentUnit: "    "))
        let after = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertTrue(after.contains("\n```base\nviews:\n  - type: table\n    name: Table\n```"), after)
        XCTAssertTrue(after.hasPrefix("First line\n"))
    }

    func testABlockBecomesTheEmbedOfItsFileKeepingTheLineEnding() throws {
        let yaml = "views:\n  - type: table\n    name: Table"
        let text = "Before\n\n```base\n\(yaml)\n```\nAfter\n"
        let edit = try XCTUnwrap(WorkspaceModel.replacingBaseBlock(yaml: yaml, inNoteText: text, withEmbedOf: "Plan Base.base", usesWikilinks: true))
        let after = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(after, "Before\n\n![[Plan Base.base]]\nAfter\n")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 8 + "![[Plan Base.base]]".utf16.count, length: 0))
        // HUNT-877: a note `C# notes` gave its base an embed of a note `C`.
        let named = WorkspaceModel.replacingBaseBlock(yaml: yaml, inNoteText: text, withEmbedOf: "C# notes Base.base", usesWikilinks: true)
        XCTAssertEqual(named?.replacement, "![C# notes Base](C%23%20notes%20Base.base)\n")
    }

    func testNothingChangesWhenTheNoteNoLongerHoldsTheBlock() {
        XCTAssertNil(WorkspaceModel.replacingBaseBlock(yaml: "views: []", inNoteText: "Just text\n", withEmbedOf: "X.base", usesWikilinks: true))
    }
}
