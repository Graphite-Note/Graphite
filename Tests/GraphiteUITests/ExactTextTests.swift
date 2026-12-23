/**
 * File: ExactTextTests.swift
 * --------------------------
 * Layer: Tests
 * Description: A note's text compared by its characters: spellings that differ, texts of a text view, and the time it takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ExactTextTests: XCTestCase {
    /// The text as a text view hands it over: a string of UTF-16 units, not Swift's own.
    private func textOfTextView(_ text: String) -> String { NSString(string: NSMutableString(string: text)) as String }

    func testTheSameCharactersAreEqualWhereverTheTextCameFrom() {
        for text in ["", "Plain", "Élan naïf — ü", "👩‍👩‍👧 family", "漢字\r\nnext"] {
            XCTAssertEqual(ExactText(text), ExactText(textOfTextView(text)))
            XCTAssertEqual(ExactText(textOfTextView(text)), ExactText(text))
            XCTAssertEqual(ExactText(textOfTextView(text)), ExactText(textOfTextView(text)))
            XCTAssertNotEqual(ExactText(text), ExactText(textOfTextView(text + "a")))
        }
        XCTAssertNotEqual(ExactText("Élan"), ExactText(textOfTextView("Élam")))
    }

    func testTheOtherSpellingOfAnAccentIsAnotherText() {
        let composed = "caf\u{E9}", decomposed = "cafe\u{301}"
        XCTAssertEqual(composed, decomposed, "Swift takes both spellings as one text.")
        XCTAssertNotEqual(ExactText(composed), ExactText(decomposed))
        XCTAssertNotEqual(ExactText(textOfTextView(composed)), ExactText(textOfTextView(decomposed)))
    }

    /// A note rewritten in the other spelling has changed: it was neither shown nor saved.
    func testANoteTakingTheOtherSpellingIsSaved() async throws {
        let vault = try TemporaryVault.make(prefix: "ExactTextVault", for: self).root
        let path = try VaultPath("Café.md"), file = vault.appendingPathComponent("Café.md")
        try Data("caf\u{E9}\n".utf8).write(to: file)
        let store = VaultStore(root: vault)
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        XCTAssertFalse(session.hasUnsavedChanges)
        let editVersion = session.editVersion

        session.text = "cafe\u{301}\n"
        XCTAssertEqual(session.editVersion, editVersion + 1)
        XCTAssertTrue(session.hasUnsavedChanges)
        try await session.save()

        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(try Data(contentsOf: file), Data("cafe\u{301}\n".utf8))
    }

    /// Retyping a pasted accent moves everything after it by one place: with the reading view's former build kept for the
    /// text, a click on a task's checkbox below it did nothing.
    func testTheReadingViewIsBuiltAgainForTheOtherSpellingOfAnAccent() throws {
        let root = URL(fileURLWithPath: "/Vault"), path = try VaultPath("Café.md"), configuration = ReadingConfiguration()
        let pasted = "Cafe\u{301}\n\n- [ ] Buy beans\n", retyped = "Caf\u{E9}\n\n- [ ] Buy beans\n"
        let key = ReadingBuildKey(source: pasted, path: path, root: root, configuration: configuration, dependsOnIndex: false)
        XCTAssertTrue(key.describesBuild(of: pasted, path: path, root: root, configuration: configuration))
        XCTAssertFalse(key.describesBuild(of: retyped, path: path, root: root, configuration: configuration))

        let snapshots = NoteReadingSnapshots()
        let footnote = "[^1] and a word\n\n[^1]: Note\n"
        XCTAssertEqual(snapshots.snapshot(for: pasted + footnote).footnoteReferences.first?.range.location, (pasted as NSString).length)
        XCTAssertEqual(snapshots.snapshot(for: retyped + footnote).footnoteReferences.first?.range.location, (retyped as NSString).length)
    }

    /// A drag that names a block writes its identifier only into the text it was made for: its place is one off in the other
    /// spelling, and the identifier went into the middle of a line.
    func testAnEditMadeForTheOtherSpellingIsNotApplied() async throws {
        let vault = try TemporaryVault.make(prefix: "ExactTextEditVault", for: self).root
        let path = try VaultPath("Note.md")
        try Data("cafe\u{301} one\nnext\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let store = VaultStore(root: vault)
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        let textAtStart = session.text
        let end = (textAtStart as NSString).range(of: "\nnext").location
        let edit = MarkdownTextEdit(range: NSRange(location: end, length: 0), replacement: " ^a1b2c3", selectionAfter: NSRange(location: 0, length: 0))
        session.text = "caf\u{E9} one\nnext\n"

        MarkdownEditorSectionDrag.addIdentifier(edit, to: session, expectingText: textAtStart)
        XCTAssertFalse(session.text.contains("a1b2c3"), session.text)
        session.text = textAtStart
        MarkdownEditorSectionDrag.addIdentifier(edit, to: session, expectingText: textAtStart)
        XCTAssertTrue(session.text.isExactly("cafe\u{301} one ^a1b2c3\nnext\n"), session.text)
    }

    /// The quickest of several tries of each, so a busy Mac slows both alike.
    func testComparingALongFrenchNoteIsMuchQuickerThanSwiftsComparison() {
        let note = String(repeating: "## Élan naïf — une ligne avec des **mots** accentués et un [[Lien]].\n", count: 1_500)
        let text = textOfTextView(note), typedText = textOfTextView(note + "a"), sameText = textOfTextView(note)
        func shortestTime(_ compare: () -> Bool) -> Duration {
            (0..<8).map { _ in ContinuousClock().measure { _ = compare() } }.min() ?? .zero
        }
        XCTAssertLessThan(shortestTime { ExactText(text) == ExactText(typedText) } * 10, shortestTime { text == typedText })
        XCTAssertLessThan(shortestTime { ExactText(text) == ExactText(sameText) } * 10, shortestTime { text == sameText })
    }
}
