/**
 * File: ReadingSelectionFormattingTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The entries the menu of selected text gets in the reading view, and what each writes into the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class ReadingSelectionFormattingTests: XCTestCase {
    /// A note whose blocks start at `offsets`, changed by the entries as a session's text is.
    private final class Note {
        var text: String
        var chosenColor: HighlightColor?
        init(_ text: String) { self.text = text }

        @MainActor func formatting(blocksAt offsets: [String: Int]) -> ReadingSelectionFormatting {
            let formatting = ReadingSelectionFormatting()
            formatting.update(editing: ReadingSelectionEditing(noteText: { self.text }, chosenHighlightColor: { self.chosenColor }, format: { command, range in
                if case .highlightColor(let color) = command { self.chosenColor = color }
                guard let edit = MarkdownEditing.edit(for: command, in: self.text as NSString, selection: range, indentUnit: "\t") else { return }
                self.text = (self.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            }), blockOffsets: offsets, shownNoteText: text)
            return formatting
        }
    }

    /// Runs the entry with this title, looked for in the submenus too, as the menu does.
    private func choose(_ title: String, in entries: [EditorContextMenuEntry], file: StaticString = #filePath, line: UInt = #line) {
        func action(in entries: [EditorContextMenuEntry]) -> (@MainActor () -> Void)? {
            for entry in entries {
                switch entry.content {
                case .action(let isEnabled, let perform): if entry.title == title, isEnabled { return perform }
                case .submenu(let children), .group(let children): if let found = action(in: children) { return found }
                }
            }
            return nil
        }
        guard let perform = action(in: entries) else { return XCTFail("No \(title)", file: file, line: line) }
        perform()
    }

    func testTheSelectionIsHighlightedInTheColourChosenLast() {
        let note = Note("# Title\n\nA lazy dog sleeps.\n\nA lazy dog wakes.\n")
        let formatting = note.formatting(blocksAt: ["title": 0, "first": 9, "second": 29])
        let shown = ReadingSelectionSource.ShownText(before: "A ", selected: "lazy dog", after: " wakes.")
        XCTAssertEqual(formatting.entries(for: shown, inBlock: "second").map(\.title), ["Highlight", "Highlight Color", "Format"])
        choose(HighlightColor.green.title, in: formatting.entries(for: shown, inBlock: "second"))
        XCTAssertEqual(note.text, "# Title\n\nA lazy dog sleeps.\n\nA ==🟢lazy dog== wakes.\n", "The second paragraph's words, not the first's")
        choose("Highlight", in: formatting.entries(for: .init(before: "A lazy dog ", selected: "sleeps", after: "."), inBlock: "first"))
        XCTAssertEqual(note.text, "# Title\n\nA lazy dog ==🟢sleeps==.\n\nA ==🟢lazy dog== wakes.\n")
    }

    func testAHighlightIsRecolouredAndTakenAway() {
        let note = Note("A ==🟢lazy dog== sleeps.")
        let formatting = note.formatting(blocksAt: ["only": 0])
        let shown = ReadingSelectionSource.ShownText(before: "A ", selected: "lazy dog", after: " sleeps.")
        XCTAssertEqual(formatting.entries(for: shown, inBlock: "only").first?.title, "Remove Highlight")
        choose(HighlightColor.red.title, in: formatting.entries(for: shown, inBlock: "only"))
        XCTAssertEqual(note.text, "A ==🔴lazy dog== sleeps.")
        choose("Remove Highlight", in: formatting.entries(for: shown, inBlock: "only"))
        XCTAssertEqual(note.text, "A lazy dog sleeps.")
    }

    func testFormatWritesTheMarkupAndTakesItAway() {
        let note = Note("- A lazy dog\n- A cat")
        let formatting = note.formatting(blocksAt: ["list": 0])
        let shown = ReadingSelectionSource.ShownText(before: "A ", selected: "lazy", after: " dog\nA cat")
        for (title, written) in [("Bold", "- A **lazy** dog\n- A cat"), ("Italic", "- A *lazy* dog\n- A cat"), ("Strikethrough", "- A ~~lazy~~ dog\n- A cat"),
                                 ("Code", "- A `lazy` dog\n- A cat")] {
            choose(title, in: formatting.entries(for: shown, inBlock: "list"))
            XCTAssertEqual(note.text, written)
            choose(title, in: formatting.entries(for: shown, inBlock: "list"))
            XCTAssertEqual(note.text, "- A lazy dog\n- A cat", "\(title) again takes it away")
        }
    }

    func testTextWithoutAPlaceInTheNoteHasNoEntries() {
        let note = Note("![[Other]]\n\nWords")
        let formatting = note.formatting(blocksAt: ["embed": 0, "words": 12])
        XCTAssertTrue(formatting.entries(for: .init(before: "", selected: "Other", after: ""), inBlock: "embed").isEmpty)
        XCTAssertTrue(formatting.entries(for: .init(before: "", selected: "Words", after: ""), inBlock: "of an embedded note").isEmpty)
        formatting.update(editing: nil, blockOffsets: ["words": 12], shownNoteText: note.text)
        XCTAssertTrue(formatting.entries(for: .init(before: "", selected: "Words", after: ""), inBlock: "words").isEmpty, "A note that is only shown")
    }

    func testAMenuLeftOpenWhileTheNoteChangedFormatsTheSameWords() {
        let note = Note("A lazy dog")
        let formatting = note.formatting(blocksAt: ["only": 0])
        let entries = formatting.entries(for: .init(before: "A ", selected: "lazy", after: " dog"), inBlock: "only")
        note.text = "A very lazy dog"
        choose("Bold", in: entries)
        XCTAssertEqual(note.text, "A very **lazy** dog")
        note.text = "Something else"
        choose("Bold", in: entries)
        XCTAssertEqual(note.text, "Something else", "Words that are gone are left alone")
    }

    /// Before the note is drawn again, its blocks are where they were in the older text.
    func testWordsAreFoundWhereAnotherWindowMovedThem() {
        let foxes = "A lazy fox runs.\n", shown = ReadingSelectionSource.ShownText(before: "A ", selected: "lazy", after: " fox runs.")
        for (above, changed) in [("A dog.\n\n", "A lazy, very lazy dog that sleeps.\n\n"), ("A lazy dog that sleeps.\n\n", ""), ("A dog.\n\n", "A dog.\n\nA lazy cat.\n\n")] {
            let note = Note(above + foxes)
            let formatting = note.formatting(blocksAt: ["above": 0, "foxes": (above as NSString).length])
            note.text = changed + foxes
            choose("Bold", in: formatting.entries(for: shown, inBlock: "foxes"))
            XCTAssertEqual(note.text, changed + "A **lazy** fox runs.\n")
        }
    }

    /// Through the note's session, as the reading view does: saved with the note, and the cursor stays on its text.
    func testTheSessionWritesTheHighlightAndKeepsItsCursor() async throws {
        let folder = try TemporaryVault.make(prefix: "ReadingSelection", for: self).root
        let path = try VaultPath("Note.md"), location = folder.appendingPathComponent("Note.md")
        try Data("A lazy dog sleeps".utf8).write(to: location)
        let store = VaultStore(root: folder)
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        session.selection = NSRange(location: 17, length: 0)
        session.format(.highlightColor(.blue), at: NSRange(location: 2, length: 8))
        try await session.save()
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "A ==🔵lazy dog== sleeps")
        XCTAssertEqual(session.readingHighlightColor, .blue)
        XCTAssertEqual(session.selection, NSRange(location: 23, length: 0), "The cursor stays at the end")
    }
}
