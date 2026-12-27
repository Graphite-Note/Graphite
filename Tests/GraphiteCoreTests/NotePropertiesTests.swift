/**
 * File: NotePropertiesTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Reading and rewriting frontmatter properties as Obsidian does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NotePropertiesTests: XCTestCase {
    func testTypesAreInferredLikeObsidian() throws {
        let yaml = """
        title: Logic Design
        tags:
          - VLSI
          - logic-design
        pages: 54
        rating: 4.5
        done: false
        due: 2026-09-23
        lecture: 2026-09-23T14:30
        empty:
        quoted: "42"
        related:
          - "[[9_Static logic]]"
        nested:
          a: 1
        """
        let properties = try XCTUnwrap(NoteProperties.parse(yaml))
        let values = Dictionary(uniqueKeysWithValues: properties.map { property in (property.key, property.value) })
        XCTAssertEqual(properties.map(\.key), ["title", "tags", "pages", "rating", "done", "due", "lecture", "empty", "quoted", "related", "nested"], "Written order is kept.")
        XCTAssertEqual(values["title"], .text("Logic Design"))
        XCTAssertEqual(values["tags"], .list(["VLSI", "logic-design"]))
        XCTAssertEqual(values["pages"], .number(54))
        XCTAssertEqual(values["rating"], .number(4.5))
        XCTAssertEqual(values["done"], .checkbox(false))
        XCTAssertEqual(values["due"], .date("2026-09-23"))
        XCTAssertEqual(values["lecture"], .dateTime("2026-09-23T14:30"))
        XCTAssertEqual(values["empty"], .empty)
        XCTAssertEqual(values["quoted"], .text("42"))
        XCTAssertEqual(values["related"], .list(["[[9_Static logic]]"]))
        guard case .unsupported = values["nested"] else { return XCTFail("Nested objects stay verbatim.") }
    }

    func testDeclaredTypesWin() throws {
        let properties = try XCTUnwrap(NoteProperties.parse("code: 007\ntopic: one", declaredTypes: ["code": .text, "topic": .multitext]))
        guard properties.count == 2 else { return XCTFail("Expected 2 properties, found \(properties)") }
        XCTAssertEqual(properties[0].value, .text("007"))
        XCTAssertEqual(properties[1].value, .list(["one"]))
    }

    /// `types.json` names `rating`, the note writes `Rating`: one property to Obsidian.
    func testDeclaredTypesAndTypesByNameDoNotMindCapitals() throws {
        let properties = try XCTUnwrap(NoteProperties.parse("Rating: 007\nTopics: one\nTags: a, b\nALIASES: Book", declaredTypes: ["rating": .text, "topics": .multitext]))
        XCTAssertEqual(properties.map(\.value), [.text("007"), .list(["one"]), .list(["a", "b"]), .list(["Book"])])
    }

    /// Changing the type of `0791234567` to Text wrote "791234567".
    func testANumberTurnedIntoTextKeepsItsDigits() {
        let note = "---\nphone: 0791234567 # home\nversion: 1.10\nid: 9783161484100123456\ncount: 7\n---\nBody\n"
        func changed(_ key: String, to value: PropertyValue) -> String {
            let properties = (NoteProperties.parse(BasePropertyEditing.frontmatterYAML(in: note) ?? "") ?? []).map { property in
                property.key == key ? NoteProperty(key: key, value: value) : property
            }
            return NoteProperties.replacingFrontmatter(in: note, with: NoteProperties.keepingNumberSpellings(of: note, in: properties))
        }
        XCTAssertEqual(changed("phone", to: .text("791234567")), note.replacingOccurrences(of: "0791234567", with: "\"0791234567\""))
        XCTAssertEqual(changed("version", to: .list(["1.1"])), note.replacingOccurrences(of: " 1.10", with: "\n  - \"1.10\""))
        XCTAssertEqual(changed("phone", to: .list(["791234567", "0227654321"])),
                       note.replacingOccurrences(of: "0791234567 # home", with: "# home\n  - \"0791234567\"\n  - \"0227654321\""),
                       "A second number beside the first leaves the first its zero.")
        // The digits a Double holds, as the panel shows them.
        XCTAssertEqual(changed("id", to: .text("9783161484100122624")),
                       note.replacingOccurrences(of: "9783161484100123456", with: "\"9783161484100123456\""))
        XCTAssertEqual(changed("count", to: .text("8")), note.replacingOccurrences(of: "count: 7", with: "count: \"8\""), "Another number is the person's.")
    }

    /// From Text back to Number wrote 791234567.
    func testATextTurnedBackIntoANumberKeepsItsDigits() {
        let note = "---\nphone: \"0791234567\" # home\nversion:\n  - \"1.10\"\nplain: 007\n---\nBody\n"
        for declaredTypes: [String: PropertyType] in [[:], ["phone": .text, "version": .multitext, "plain": .text]] {
            func changed(_ key: String, to number: Double) -> String {
                let yaml = BasePropertyEditing.frontmatterYAML(in: note) ?? ""
                let properties = (NoteProperties.parse(yaml, declaredTypes: declaredTypes) ?? []).map { property in
                    property.key == key ? NoteProperty(key: key, value: .number(number)) : property
                }
                return NoteProperties.replacingFrontmatter(in: note, with: properties, declaredTypes: declaredTypes)
            }
            XCTAssertEqual(changed("phone", to: 791_234_567), note.replacingOccurrences(of: "\"0791234567\"", with: "0791234567"))
            XCTAssertEqual(changed("version", to: 1.1), note.replacingOccurrences(of: "\n  - \"1.10\"", with: " 1.10"))
            XCTAssertEqual(changed("plain", to: 7), note)
            XCTAssertEqual(changed("phone", to: 5), note.replacingOccurrences(of: "\"0791234567\"", with: "5"), "Another number is the person's.")
        }
    }

    func testInvalidYAMLIsReportedNotGuessed() {
        XCTAssertNil(NoteProperties.parse("- just\n- a list"))
        XCTAssertNil(NoteProperties.parse("key: [unclosed"))
        XCTAssertEqual(NoteProperties.parse("  \n"), [])
    }

    func testSerializationRoundTripsAndQuotesOnlyWhenNeeded() throws {
        let properties = [
            NoteProperty(key: "title", value: .text("Logic Design")),
            NoteProperty(key: "note", value: .text("a: b")),
            NoteProperty(key: "count", value: .text("12")),
            NoteProperty(key: "tags", value: .list(["VLSI", "#hash"])),
            NoteProperty(key: "none", value: .list([])),
            NoteProperty(key: "pages", value: .number(54)),
            NoteProperty(key: "done", value: .checkbox(true)),
            NoteProperty(key: "due", value: .date("2026-09-23")),
            NoteProperty(key: "blank", value: .empty),
        ]
        let yaml = NoteProperties.serialize(properties)
        XCTAssertEqual(yaml, """
        title: Logic Design
        note: "a: b"
        count: "12"
        tags:
          - VLSI
          - "#hash"
        none: []
        pages: 54
        done: true
        due: 2026-09-23
        blank:

        """)
        XCTAssertEqual(NoteProperties.parse(yaml)?.map(\.value), properties.map(\.value), "Every value, the empty list included, reads back unchanged.")
    }

    func testReplacingFrontmatterKeepsTheBodyExactly() {
        let body = "# Title\r\n\r\nText with  two spaces\r\n"
        let source = "---\r\nold: 1\r\n---\r\n" + body
        let updated = NoteProperties.replacingFrontmatter(in: source, with: [NoteProperty(key: "new", value: .text("value"))])
        XCTAssertEqual(updated, "---\r\nnew: value\r\n---\r\n" + body)
        XCTAssertEqual(NoteProperties.replacingFrontmatter(in: source, with: []), body)
        XCTAssertEqual(NoteProperties.replacingFrontmatter(in: "Plain\n", with: [NoteProperty(key: "a", value: .checkbox(false))]), "---\na: false\n---\nPlain\n")
    }

    /// Add Property in a note with a divider makes an empty frontmatter, which ran on to that divider: the text between
    /// was read as properties, and went when the new property was left without a name.
    func testAnEmptyFrontmatterEndsAtItsSecondLineAboveADivider() throws {
        let body = "# Lecture 3\n\n---\n\nText [[Link]]\n"
        let note = "---\n---\n" + body
        XCTAssertEqual(FrontmatterLocator.length(in: note as NSString), 8)
        XCTAssertEqual(try MarkdownSemantics.parse(note).body, body)
        XCTAssertEqual(try MarkdownSemantics.parse(note).frontmatter, "")
        XCTAssertEqual(BasePropertyEditing.frontmatterYAML(in: note), "")
        XCTAssertEqual(NoteProperties.replacingFrontmatter(in: note, with: []), body)
        XCTAssertEqual(NoteProperties.replacingFrontmatter(in: note, with: [NoteProperty(key: "a", value: .number(1))]), "---\na: 1\n---\n" + body)
        XCTAssertEqual(FrontmatterLocator.length(in: "---\r\n---\r\nText\r\n---\r\n" as NSString), 10)
    }

    func testRemovingTheLastPropertyAboveADividerDoesNotMakeTheTextProperties() {
        let body = "---\nStatus: draft\n\n---\nText\n"
        let updated = NoteProperties.replacingFrontmatter(in: "---\nold: 1\n---\n" + body, with: [])
        XCTAssertEqual(updated, "---\n---\n" + body)
        XCTAssertEqual(FrontmatterLocator.length(in: updated as NSString), 8)
    }

    /// A tag, a year or a link added to a list wrote every other item of it anew: numbers and dates became text in
    /// quotes, and the comments beside the items went.
    func testAChangedListKeepsItsOtherItemsAsWritten() {
        XCTAssertEqual(changed("list:\n  - 2024\n  - 007\n", to: ["2024", "007", "2026"]), "list:\n  - 2024\n  - 007\n  - 2026\n")
        XCTAssertEqual(changed("list:\n- 2024-01-05\n- 'a: b'\n", to: ["2024-01-05", "a: b", "3"]), "list:\n- 2024-01-05\n- 'a: b'\n- \"3\"\n")
        XCTAssertEqual(changed("list: [a, 3, true] # mine\n", to: ["3", "true"]), "list: # mine\n  - 3\n  - true\n")
        let commented = "list: # all\n  - a # first\n  # the second group\n  - \"[[b]]\"\n  - c\n"
        XCTAssertEqual(changed(commented, to: ["a", "[[b]]", "c", "d"]), commented + "  - d\n")
        XCTAssertEqual(changed(commented, to: ["a", "c"]), "list: # all\n  - a # first\n  # the second group\n  - c\n")
        XCTAssertEqual(changed(commented, to: ["c", "a", "[[b]]"]), "list: # all\n  - c\n  - a # first\n  # the second group\n  - \"[[b]]\"\n")
        XCTAssertEqual(changed("list:\n  - |\n    x\n    # y\n  - b\n", to: ["b"]), "list:\n  - b\n")
        // Quotes that end on a later line, where a `#` is text.
        XCTAssertEqual(changed("list:\n  - \"a\n    # x\"\n  # y\n  - b\n", to: ["b"]), "list:\n  # y\n  - b\n")
        XCTAssertEqual(changed("list:\r\n  - 1 # x\r\n  - b\r\n", to: ["1", "b", "c"], lineEnding: "\r\n"), "list:\r\n  - 1 # x\r\n  - b\r\n  - c\r\n")
        XCTAssertEqual(changed("list:\n  - 2024-01-05 10:00\n", to: ["2024-01-05 10:00", "2024-02-01 11:00"]), "list:\n  - 2024-01-05 10:00\n  - 2024-02-01 11:00\n")
        // Digits that are no number: a telephone number, and more of them than a number holds.
        XCTAssertEqual(changed("list:\n  - 0791\n", to: ["0791", "0792"]), "list:\n  - 0791\n  - \"0792\"\n")
        XCTAssertEqual(changed("list: [1, 2]\n", to: ["1", "2", "12345678901234567"]), "list:\n  - 1\n  - 2\n  - \"12345678901234567\"\n")
    }

    /// A list whose lines cannot be edited in place is written anew by itself: the note's other properties stay as written
    /// (`changed` looks at the one after the list).
    func testACommentUnderATextThatKeepsItsBlankLinesStays() {
        let note = "---\nverse: |+\n  one line\n\n# rated by Ann\nrating: 4\n---\n"
        XCTAssertEqual(NoteProperties.replacingFrontmatter(in: note, with: [NoteProperty(key: "rating", value: .number(4))]),
                       "---\n# rated by Ann\nrating: 4\n---\n")
    }

    func testAListThatCannotBeEditedInPlaceLeavesTheOtherPropertiesAsWritten() {
        XCTAssertEqual(changed("list:\n  -\n    -5\n", to: ["-5", "-6"]), "list:\n  - -5\n  - -6\n")
        XCTAssertEqual(changed("list: [a\n\n  b, c]\n", to: ["a\nb", "c", "d"]), "list:\n  - \"a\\nb\"\n  - c\n  - d\n")
        XCTAssertEqual(changed("list:\n  - [a, b]\n  - c\n", to: ["d"]), "list:\n  - d\n")
    }

    /// `yaml`, one list, after its items changed, in a note with a property and a text after it that must stay as written.
    private func changed(_ yaml: String, to items: [String], lineEnding: String = "\n") -> String {
        let opening = "---" + lineEnding, rest = "after: 1.10" + lineEnding + "---" + lineEnding + "Text\n"
        let updated = NoteProperties.replacingFrontmatter(in: opening + yaml + rest, with: [NoteProperty(key: "list", value: .list(items)),
                                                                                             NoteProperty(key: "after", value: .number(1.1))])
        XCTAssertTrue(updated.hasPrefix(opening) && updated.hasSuffix(rest), updated)
        return String(updated.dropFirst(opening.count).dropLast(rest.count))
    }
}
