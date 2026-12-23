/**
 * File: ExactTextTests.swift
 * --------------------------
 * Layer: Tests
 * Description: A note's text compared by its characters: spellings that differ, texts of a text view, and the time it takes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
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
