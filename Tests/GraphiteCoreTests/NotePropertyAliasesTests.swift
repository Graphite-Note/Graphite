/**
 * File: NotePropertyAliasesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Changing a property that holds a YAML anchor (`&a`) or an alias (`*a`) leaves every other line of the
 *              properties as it is written, comments included, and every other property its value.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NotePropertyAliasesTests: XCTestCase {
    private let yaml = """
    # What the note is
    status: &state todo # now
    also: *state # follows it
    # Kept by hand
    pages: 007
    other: &topic physics
    tags: # all
      - *topic
      - "lab" # mine
      - *state
    note: "a *state of mind" # not *state itself

    """

    /// The properties of `yaml` after `key` was given `value`, or taken out when it is nil.
    private func changed(_ yaml: String, _ key: String, to value: PropertyValue?) throws -> String {
        let properties = try XCTUnwrap(NoteProperties.parse(yaml)).compactMap { property in
            property.key == key ? value.map { value in NoteProperty(key: key, value: value) } : property
        }
        let note = NoteProperties.replacingFrontmatter(in: "---\n" + yaml + "---\nBody\n", with: properties)
        XCTAssertTrue(note.hasPrefix("---\n") && note.hasSuffix("---\nBody\n"), note)
        return String(note.dropFirst(4).dropLast(9))
    }

    /// Every property was written anew: the comments went, and `007` was the only spelling kept.
    func testChangingAnAnchoredPropertyWritesItsAliasesOutAndKeepsEveryOtherLine() throws {
        XCTAssertEqual(try changed(yaml, "status", to: .text("done")), """
        # What the note is
        status: done # now
        also: todo # follows it
        # Kept by hand
        pages: 007
        other: &topic physics
        tags: # all
          - *topic
          - "lab" # mine
          - todo
        note: "a *state of mind" # not *state itself

        """)
    }

    func testTakingAnAnchoredPropertyOutKeepsTheValuesOfItsAliases() throws {
        let expected = yaml.replacingOccurrences(of: "other: &topic physics\n", with: "").replacingOccurrences(of: "*topic", with: "physics")
        XCTAssertEqual(try changed(yaml, "other", to: nil), expected)
    }

    /// An alias given a value of its own lost the comment beside it and the one below.
    func testChangingAnAliasKeepsItsCommentAndTheAnchor() throws {
        XCTAssertEqual(try changed(yaml, "also", to: .text("done")), yaml.replacingOccurrences(of: "also: *state", with: "also: done"))
        XCTAssertEqual(try changed(yaml, "tags", to: .list(["physics", "lab", "todo", "new"])),
                       yaml.replacingOccurrences(of: "- *topic", with: "- physics").replacingOccurrences(of: "- *state\n", with: "- todo\n  - new\n"))
    }

    func testAnAnchoredListAndValuesThatNeedQuotesAreWrittenInPlace() throws {
        let lists = "all: &all [a, 'b, c'] # list\nmore: *all # the same\ncode: &code \"007\"\nagain: *code # text\n"
        XCTAssertEqual(try changed(lists, "all", to: .list(["z"])),
                       "all: # list\n  - z\nmore: [a, \"b, c\"] # the same\ncode: &code \"007\"\nagain: *code # text\n")
        XCTAssertEqual(try changed(lists, "code", to: .text("x")),
                       "all: &all [a, 'b, c'] # list\nmore: *all # the same\ncode: x\nagain: \"007\" # text\n")
    }

    /// The anchor and its alias in one list: the items kept keep their lines.
    func testAListWithAnAnchorOfItsOwnKeepsTheLinesOfItsItems() throws {
        XCTAssertEqual(try changed("list:\n  - &first one # a\n  - *first # b\npages: 007\n", "list", to: .list(["one", "one", "two"])),
                       "list:\n  - &first one # a\n  - one # b\n  - two\npages: 007\n")
    }

    /// An anchor named twice: each alias stands for the one above it.
    func testAnAliasOfAnAnchorWrittenTwiceKeepsTheValueAboveIt() throws {
        XCTAssertEqual(try changed("a: &x one\nb: *x\nc: &x two\nd: *x # d\n", "c", to: .text("three")), "a: &x one\nb: one\nc: three\nd: two # d\n")
    }

    /// A text that only its tag keeps from being a number lost its zeros in a list: `- *code` became the number 7.
    func testAValueWithATagOrNoneAtAllKeepsWhatItIs() throws {
        XCTAssertEqual(try changed("code: &code !!str 007\nlist: # all\n  - *code\n", "code", to: nil), "list: # all\n  - \"007\"\n")
        XCTAssertEqual(try changed("none: &none # yet\nalso: *none # c\npages: 007\n", "none", to: .text("x")), "none: x # yet\nalso: null # c\npages: 007\n")
    }

    /// An anchor on a property with properties of its own had every property written anew.
    func testTakingOutAnAnchorOnPropertiesOfItsOwnKeepsEveryOtherLine() throws {
        let nested = """
        base: &base # shared
          size: 12 # cm
          name: "a, b"
          code: !!str 007
          list: [1, x]
        copy: *base # the same
        other: # mine
          <<: *base
          size: 13 # larger
        pages: 007

        """
        let value = "{size: 12, name: \"a, b\", code: \"007\", list: [1, x]}"
        XCTAssertEqual(try changed(nested, "base", to: nil), """
        copy: \(value) # the same
        other: # mine
          <<: \(value)
          size: 13 # larger
        pages: 007

        """)
    }

    /// With more than 40 aliases every property was written anew.
    func testManyAliasesAreWrittenInPlace() throws {
        func note(_ value: String, anchor: String) -> String {
            anchor + (0..<200).map { number in "p\(number): \(value) # note \(number)\n" }.joined() + "text: \"*state is no alias\" # *state\npages: 007\n"
        }
        XCTAssertEqual(try changed(note("*state", anchor: "status: &state todo # now\n"), "status", to: .text("done")),
                       note("todo", anchor: "status: done # now\n"))
    }

    /// The properties of `{a: 1}` cannot be changed in place; the text `007` in the ones below became the number 7.
    func testATextThatOnlyItsTagMakesOneStaysOneWhereEveryPropertyIsWrittenAnew() throws {
        XCTAssertEqual(try changed("{status: todo, more: {code: !!str 007, size: 12}}\n", "status", to: .text("done")),
                       "status: done\nmore:\n  code: \"007\"\n  size: 12\n")
    }

    /// Text over several lines (`|`) under an alias in nested properties read as changed, for its last line break, and every
    /// property was written anew.
    func testAnAnchorOnTextOverLinesIsWrittenOutInNestedProperties() throws {
        XCTAssertEqual(try changed("status: &s |\n  one\n  two\nmore: # mine\n  code: *s # its text\npages: 007\n", "status", to: nil),
                       "more: # mine\n  code: \"one\\ntwo\\n\" # its text\npages: 007\n")
    }

    /// Taking the property out would make its comment a line of the text above, so every property is written anew: the blank
    /// lines at the text's end were followed by `...` then, which ends YAML.
    func testTextThatEndsInBlankLinesStaysAsItIsWhereEveryPropertyIsWrittenAnew() throws {
        XCTAssertEqual(try changed("pages: 3\nmore:\n  code: |+\n    keep\n\nstatus: todo\n    # why\n", "status", to: nil),
                       "pages: 3\nmore:\n  code: \"keep\\n\\n\"\n")
    }

    /// A quote on a line has the `&` of its comment counted as an anchor, and YAML with more than nine is not read: the
    /// comment goes then, not every property's line.
    func testAnAliasBesideNineAnchorsIsStillWrittenInPlace() throws {
        let anchors = (1...8).map { number in "p\(number): &a\(number) 00\(number)\n" }.joined()
        XCTAssertEqual(try changed(anchors + "also: *a1 # &b &c\npages: 007\n", "also", to: .text("")), anchors + "also: \"\"\npages: 007\n")
    }
}
