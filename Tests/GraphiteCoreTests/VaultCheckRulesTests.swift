/**
 * File: VaultCheckRulesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The pure rules a vault is checked by: places in a text, what a link names after its #, the sections of a
 *              note, and the values a property's type accepts.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class VaultCheckRulesTests: XCTestCase {
    func testPlacesCountLinesHoweverTheyEnd() {
        let lines = TextLines("a\nb\r\nc\rd\n")
        for (location, line, column) in [(0, 1, 1), (1, 1, 2), (2, 2, 1), (5, 3, 1), (7, 4, 1), (9, 5, 1)] {
            let place = lines.place(of: NSRange(location: location, length: 0))
            XCTAssertEqual(place, TextPlace(range: NSRange(location: location, length: 0), line: line, column: column), "At \(location)")
        }
        XCTAssertEqual(lines.place(line: 3, column: 1).range.location, 5)
        XCTAssertEqual(lines.place(line: 99, column: 1).line, 5)
    }

    func testWhatALinkNamesAfterItsNumberSign() {
        XCTAssertNil(NoteSubpath(ofTarget: "Note"))
        XCTAssertNil(NoteSubpath(ofTarget: "Note#"))
        XCTAssertEqual(NoteSubpath(ofTarget: "Note#A"), .heading("A"))
        XCTAssertEqual(NoteSubpath(ofTarget: "Note#A##B"), .heading("A#B"))
        XCTAssertEqual(NoteSubpath(ofTarget: "#^id"), .block("id"))
        XCTAssertEqual(NoteSubpath(ofTarget: "Note#[^3]"), .footnote("3"))
        XCTAssertEqual(NoteSubpath.block("id").text, "^id")
    }

    func testSectionsAreFoundAsObsidianFindsThem() {
        let sections = NoteSections(noteText: """
            ---
            title: x
            ---
            # Results: 5% (new)

            ## Part

            # Other

            ## Later

            A block ^Block-1

            ```
            # Not a heading
            ```

            [^n]: Text
            """)
        for heading in ["Results: 5% (new)", "results 5 new", "Part", "Results 5 new#Part", "Other#Later"] {
            XCTAssertTrue(sections.holds(.heading(heading)), heading)
        }
        for heading in ["Results", "results-5-new", "Part#Results 5 new", "Part#Later", "Not a heading", "title"] {
            XCTAssertFalse(sections.holds(.heading(heading)), heading)
        }
        XCTAssertTrue(sections.holds(.block("block-1")))
        XCTAssertFalse(sections.holds(.block("block-2")))
        XCTAssertTrue(sections.holds(.footnote("n")))
        XCTAssertFalse(sections.holds(.footnote("m")))
    }

    func testValuesATypeAccepts() {
        func accepts(_ written: String, _ type: PropertyType) -> Bool {
            let text = "---\nkey: \(written)\n---\n"
            return FrontmatterCheck.typeMismatches(inNoteText: text, declaredTypes: ["KEY": type], lines: TextLines(text)).isEmpty
        }
        let accepted: [(String, PropertyType)] = [
            ("text", .text), ("\"5\"", .text), ("2026-01-01", .text), ("5", .number), ("-1.5", .number), ("true", .checkbox),
            ("2026-02-28", .date), ("2024-02-29", .date), ("2026-01-01T10:30", .date), ("2026-01-01T10:30:00", .datetime), ("2026-01-01", .datetime),
            ("one", .multitext), ("[one, two]", .tags), ("[]", .aliases), ("null", .number), ("~", .date), ("", .checkbox)
        ]
        for (written, type) in accepted { XCTAssertTrue(accepts(written, type), "\(written) as \(type)") }
        let refused: [(String, PropertyType)] = [
            ("5", .text), ("true", .text), ("[a]", .text), ("\"5\"", .number), ("many", .number), ("\"true\"", .checkbox), ("1", .checkbox),
            ("soon", .date), ("2026-13-01", .date), ("2026-02-30", .date), ("2026-01-01T25:00", .datetime), ("[2026-01-01]", .date),
            ("5", .multitext), ("[1, 2]", .tags), ("{a: 1}", .text)
        ]
        for (written, type) in refused { XCTAssertFalse(accepts(written, type), "\(written) as \(type)") }
    }

    func testAnInvalidFrontmatterNamesItsLine() throws {
        let text = "---\ntitle: a\nbad: \"open\nmore: b\n---\nText\n"
        let found = try XCTUnwrap(FrontmatterCheck.problem(inNoteText: text, lines: TextLines(text)))
        guard case .invalidYAML = found.problem else { return XCTFail("\(found.problem)") }
        XCTAssertGreaterThan(found.place.line, 1)
        XCTAssertNil(FrontmatterCheck.problem(inNoteText: "---\n# only a comment\n---\n", lines: TextLines("")))
        XCTAssertNil(FrontmatterCheck.problem(inNoteText: "No properties", lines: TextLines("")))
    }

    func testEveryRuleKeepsItsCode() {
        XCTAssertEqual(VaultDiagnosticRule.allCases.map(\.rawValue), [
            "unresolved-link", "unresolved-embed", "missing-heading", "missing-block", "missing-footnote", "invalid-frontmatter", "invalid-base",
            "invalid-canvas", "unreadable-file", "property-type-mismatch", "incomplete-base", "unreadable-target",
            "drawing-without-editing-data", "unverified-file", "unverified-target"
        ])
    }
}
