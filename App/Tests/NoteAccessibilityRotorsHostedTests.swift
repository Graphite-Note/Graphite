/**
 * File: NoteAccessibilityRotorsHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: VoiceOver's Headings and Links rotors in the note's text view move to each heading and link in turn.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 04/12/2026
 */
#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/iPad-interaction-todo.md, section 10: a person using VoiceOver jumps between a note's headings or links.
@MainActor
final class NoteAccessibilityRotorsHostedTests: XCTestCase {
    private static let note = "# One\n\nSee [[Target|the target]] and https://example.com/page.\n\n## Two\n\n```\n# not a heading\n```\n\nEnd.\n"

    private func rotor(_ type: UIAccessibilityCustomRotor.SystemRotorType, of editor: UITextView) throws -> UIAccessibilityCustomRotor {
        try XCTUnwrap(editor.accessibilityCustomRotors?.first { rotor in rotor.systemRotorType == type })
    }

    /// The text the rotor moves to from `current` (nil from nowhere), in `direction`.
    private func step(_ rotor: UIAccessibilityCustomRotor, from current: UITextRange?, direction: UIAccessibilityCustomRotor.Direction, in editor: UITextView)
        -> UITextRange? {
        let predicate = UIAccessibilityCustomRotorSearchPredicate()
        predicate.searchDirection = direction
        predicate.currentItem = UIAccessibilityCustomRotorItemResult(targetElement: editor, targetRange: current)
        return rotor.itemSearchBlock(predicate)?.targetRange
    }

    private func text(of range: UITextRange?, in editor: UITextView) -> String? {
        range.flatMap { range in editor.text(in: range) }
    }

    func testTheNotesTextViewOffersTheSystemsHeadingsAndLinksRotors() async throws {
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        // With the accessibility runtime on, UIKit adds its own text rotors (characters, words, lines) after the note's two.
        let types = (note.editor.accessibilityCustomRotors ?? []).map(\.systemRotorType)
        XCTAssertEqual(types.filter { type in type == .heading }.count, 1)
        XCTAssertEqual(types.filter { type in type == .link }.count, 1)
    }

    func testTheHeadingsRotorMovesThroughTheHeadingsAndPastNoneInCode() async throws {
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let headings = try rotor(.heading, of: note.editor)
        let first = step(headings, from: nil, direction: .next, in: note.editor)
        XCTAssertEqual(text(of: first, in: note.editor), "# One")
        let second = step(headings, from: first, direction: .next, in: note.editor)
        XCTAssertEqual(text(of: second, in: note.editor), "## Two")
        XCTAssertNil(step(headings, from: second, direction: .next, in: note.editor), "The line in the code block is no heading.")
        XCTAssertEqual(text(of: step(headings, from: second, direction: .previous, in: note.editor), in: note.editor), "# One")
    }

    func testTheLinksRotorMovesThroughWikilinksAndWebAddresses() async throws {
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let links = try rotor(.link, of: note.editor)
        let first = step(links, from: nil, direction: .next, in: note.editor)
        XCTAssertEqual(text(of: first, in: note.editor), "[[Target|the target]]")
        let second = step(links, from: first, direction: .next, in: note.editor)
        XCTAssertEqual(text(of: second, in: note.editor), "https://example.com/page")
        XCTAssertNil(step(links, from: second, direction: .next, in: note.editor))
    }
}
#endif
