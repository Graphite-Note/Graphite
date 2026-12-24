/**
 * File: NoteFoldingTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: What folds in a note and how its regions follow typing.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteFoldingTests: XCTestCase {
    private func hidden(_ region: FoldableRegion, in text: String) -> String {
        (text as NSString).substring(with: region.hiddenRange)
    }

    func testHeadingsFoldToTheNextHeadingOfTheSameOrHigherLevel() {
        let text = "# One\nIntro\n## Two\nBody two\n\n## Three\nBody three\n# Four\nEnd\n"
        let regions = NoteFolding.regions(in: text)
        XCTAssertEqual(regions.map(\.kind), [.heading(level: 1), .heading(level: 2), .heading(level: 2), .heading(level: 1)])
        XCTAssertEqual(hidden(regions[0], in: text), "\nIntro\n## Two\nBody two\n\n## Three\nBody three")
        XCTAssertEqual(hidden(regions[1], in: text), "\nBody two", "Blank lines before the next heading stay visible.")
        XCTAssertEqual((text as NSString).substring(from: regions[1].endLocation), "\n## Three\nBody three\n# Four\nEnd\n")
        XCTAssertEqual(hidden(regions[3], in: text), "\nEnd")
        XCTAssertEqual((text as NSString).substring(with: regions[0].headerRange), "# One")
    }

    func testHeadingsWithNothingUnderThemDoNotFold() {
        XCTAssertTrue(NoteFolding.regions(in: "# Alone\n# Also alone").isEmpty)
        XCTAssertTrue(NoteFolding.regions(in: "# Alone\n\n\n## Sub").filter { region in region.kind == .heading(level: 1) }.count == 1,
                      "A heading with only a subheading still folds it.")
    }

    func testCodeAndFrontmatterAreNotHeadings() {
        let text = "---\ntitle: x\n---\n# Real\n```\n# Not a heading\n```\n"
        let regions = NoteFolding.regions(in: text)
        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(hidden(regions[0], in: text), "\n```\n# Not a heading\n```", "The code block is part of the section.")
    }

    func testListItemsFoldTheirIndentedLines() {
        let text = "- Parent\n  - Child\n    - Grandchild\n\n  More of parent\n- Sibling\n  - Its child\n- Leaf\n"
        let regions = NoteFolding.regions(in: text)
        XCTAssertEqual(regions.map(\.kind), [.listItem, .listItem, .listItem])
        XCTAssertEqual(hidden(regions[0], in: text), "\n  - Child\n    - Grandchild\n\n  More of parent")
        XCTAssertEqual(hidden(regions[1], in: text), "\n    - Grandchild")
        XCTAssertEqual(hidden(regions[2], in: text), "\n  - Its child")
    }

    func testKeysSurviveEditsElsewhereAndCountRepeats() {
        let text = "## Notes\na\n## Notes\nb\n"
        let keys = NoteFolding.regions(in: text).map(\.key)
        XCTAssertEqual(keys, ["h2|## Notes|0", "h2|## Notes|1"])
        let edited = "Preface\n\n" + text
        XCTAssertEqual(NoteFolding.regions(in: edited).map(\.key), keys)
    }

    func testFoldedRegionsInsideFoldedRegionsAreLeftOut() {
        let text = "# One\n## Two\nx\n# Three\ny\n"
        let regions = NoteFolding.regions(in: text)
        let folded = NoteFolding.foldedRegions(in: regions, foldedKeys: Set(regions.map(\.key)))
        XCTAssertEqual(folded.map(\.key), ["h1|# One|0", "h1|# Three|0"])
        let source = text as NSString
        XCTAssertEqual(NoteFolding.region(atLine: source.range(of: "## Two").location + 2, in: regions, text: source)?.key, "h2|## Two|0")
        let hiddenLocation = source.range(of: "x").location
        XCTAssertEqual(NoteFolding.regions(hiding: hiddenLocation, in: folded).map(\.key), ["h1|# One|0"])
        XCTAssertTrue(NoteFolding.regions(hiding: regions[0].hiddenRange.location, in: folded).isEmpty, "The end of the header line is visible.")
    }

    func testReturnAtAFoldedLineStartsALineAfterTheSection() {
        let text = "- [ ] Parent\n  - Child\n- Next\n1. One\n   more\n## Heading\nBody\n"
        let regions = NoteFolding.regions(in: text)
        func applying(_ region: FoldableRegion) -> String {
            let edit = NoteFolding.newLineAfterFoldedSection(region, in: text)
            return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        }
        XCTAssertEqual(applying(regions[0]), "- [ ] Parent\n  - Child\n- [ ] \n- Next\n1. One\n   more\n## Heading\nBody\n", "A task gets a sibling task.")
        XCTAssertEqual(applying(regions[1]), "- [ ] Parent\n  - Child\n- Next\n1. One\n   more\n2. \n## Heading\nBody\n", "Numbers continue.")
        XCTAssertEqual(applying(regions[2]), "- [ ] Parent\n  - Child\n- Next\n1. One\n   more\n## Heading\nBody\n\n")
        let windowsNote = "- Parent\r\n  - Child\r\n- Next\r\n"
        XCTAssertEqual(NoteFolding.regions(in: windowsNote).first.map { region in NoteFolding.newLineAfterFoldedSection(region, in: windowsNote).replacement },
                       "\r\n- ", "The note keeps its Windows line endings.")
    }
    /// Folding reads list items character by character; it must agree with the list pattern
    /// the editor uses everywhere else.
    func testListItemScanAgreesWithTheListPattern() {
        let lines = ["- item", "-item", "-", "- ", "* star", "+ plus", "1. one", "1) one", "1234567890. too long", "12.no space", "a. letter",
                     "  - indented", "\t- tabbed", "> - quoted", ">- quoted", "> > 2. nested", "> quote only", ">", "- - -", "***", "* * *", "-- dash",
                     "- [ ] task", "- [x] done", "plain", "", "   ", "#- heading?", "-\tTabbed", "1.", "+", "*emphasis*", "- **bold** item", "---"]
        for line in lines {
            XCTAssertEqual(NoteFolding.isListItem(line), MarkdownListSyntax.listLine(line)?.isListItem == true, "\(line.debugDescription)")
        }
    }
    /// A list item whose own line starts or stops opening a code fence, and one whose text moves so that a fence below counts or
    /// not, changes which lines are code: the headings and items after it kept their folding of before (HUNT-912).
    func testAListLineThatOpensAFenceOrMovesItsTextIsFoundAgain() {
        func moved(_ text: String, inserting inserted: String, before place: String) -> [FoldableRegion]? {
            let source = text as NSString
            let location = source.range(of: place).location
            let edited = source.replacingCharacters(in: NSRange(location: location, length: 0), with: inserted) as NSString
            return NoteFolding.regions(NoteFolding.regions(in: text), across: NSRange(location: location, length: 0),
                                       replacementLength: (inserted as NSString).length, before: source, after: edited)
        }
        XCTAssertNil(moved("- ``\n  code\n\n# Heading\nText\n", inserting: "`", before: "``\n  code"))
        XCTAssertNil(moved("- ```\n  code\n  ```\n# Heading\nText\n", inserting: "x", before: "```\n  code"))
        XCTAssertNil(moved("- item\n      ```\n# Heading\nText\n", inserting: "  ", before: "item"))
        XCTAssertNotNil(moved("- item\n  more\n# Heading\nText\n", inserting: "x", before: "item"), "Typing in an item is still moved.")
    }

    /// Text typed at the end of a note without a last line break belongs to the section it ends. The section ended before it, and
    /// moving the folded section left the typed text behind (HUNT-912).
    func testTextTypedAtTheEndOfTheNoteBelongsToItsSection() {
        for text in ["# Heading\nText", "- item\n  more"] {
            let edited = text + "s"
            let moved = NoteFolding.regions(NoteFolding.regions(in: text), across: NSRange(location: (text as NSString).length, length: 0),
                                            replacementLength: 1, before: text as NSString, after: edited as NSString)
            XCTAssertEqual(moved, NoteFolding.regions(in: edited))
        }
    }

    /// The section ended at the formula's `=`, and folded, it left the rest of the formula on screen.
    func testALineOfAFormulaIsNoHeadingAndNoListItem() {
        let text = "# One\n$$\na\n=\nb\n- c\n  d\n$$\nend\n\n# Two\nlast\n"
        let regions = NoteFolding.regions(in: text)
        XCTAssertEqual(regions.map(\.key), ["h1|# One|0", "h1|# Two|0"])
        XCTAssertEqual(regions.first.map { region in hidden(region, in: text) }, "\n$$\na\n=\nb\n- c\n  d\n$$\nend")
        // Not closed yet, or closed far below, a formula takes no section away.
        XCTAssertEqual(NoteFolding.regions(in: "$$\na\n\n# One\ntext\n").map(\.key), ["h1|# One|0"])
        XCTAssertEqual(NoteFolding.regions(in: "$$\na\n\n# One\ntext\n\n$$\nx\n$$\n").map(\.key), ["h1|# One|0"])
        XCTAssertEqual(NoteFolding.regions(in: "```\n$$\n```\none\n=\n$$\nx\n$$\n").map(\.key), ["h1|one|0"], "Code opens no formula.")
    }

    func testRegionsMovedAcrossEditsBesideFormulasMatchRegionsFoundAgain() {
        let text = "# One\nab\n- c\n  d\n$$\nx\n=\n- y\n  z\n$$\nu\n=\nw\n" as NSString
        let regions = NoteFolding.regions(in: text as String)
        for location in 0...text.length {
            for replacedLength in 0...2 where location + replacedLength <= text.length {
                for replacement in ["", "x", "$", "$$", "`"] {
                    let replacedRange = NSRange(location: location, length: replacedLength)
                    let edited = text.replacingCharacters(in: replacedRange, with: replacement) as NSString
                    guard let moved = NoteFolding.regions(regions, across: replacedRange, replacementLength: (replacement as NSString).length,
                                                          before: text, after: edited) else { continue }
                    XCTAssertEqual(moved, NoteFolding.regions(in: edited as String), "Replacing \(replacedRange) with \(replacement.debugDescription)")
                }
            }
        }
    }

    /// Regions moved across an edit are the regions found again in the edited text, for every
    /// edit the move accepts; edits that could change a region are refused.
    func testRegionsMovedAcrossPlainTextEditsMatchRegionsFoundAgain() {
        let text = "---\ntags: a\n---\n# One\nIntro text\n\n## Two\nBody two\n- item\n  more under item\n  - nested\n\n```\n# not a heading\n```\n## Three\nEnd text\n" as NSString
        let regions = NoteFolding.regions(in: text as String)
        var acceptedEdits = 0
        let replacements = ["", "x", "abc", "# ", "- ", "\n", " ", "`"]
        for location in 0...text.length {
            for replacedLength in 0...3 where location + replacedLength <= text.length {
                for replacement in replacements {
                    let replacedRange = NSRange(location: location, length: replacedLength)
                    let edited = text.replacingCharacters(in: replacedRange, with: replacement) as NSString
                    guard let moved = NoteFolding.regions(regions, across: replacedRange, replacementLength: (replacement as NSString).length,
                                                          before: text, after: edited) else { continue }
                    acceptedEdits += 1
                    XCTAssertEqual(moved, NoteFolding.regions(in: edited as String), "Replacing \(replacedRange) with \(replacement.debugDescription)")
                }
            }
        }
        XCTAssertGreaterThan(acceptedEdits, 100, "Typing in plain lines is moved, not found again.")
        let headingLine = text.range(of: "# One")
        let headingEdited = text.replacingCharacters(in: NSRange(location: headingLine.location + 2, length: 0), with: "x") as NSString
        XCTAssertEqual(NoteFolding.regions(regions, across: NSRange(location: headingLine.location + 2, length: 0), replacementLength: 1, before: text, after: headingEdited),
                       NoteFolding.regions(in: headingEdited as String), "An edit in a heading gives its region a new key, without reading every line.")
        // The text storage may report the whole line, line break included, as edited.
        let line = text.range(of: "Body two\n")
        let typed = text.replacingCharacters(in: line, with: "Body twox\n") as NSString
        XCTAssertEqual(NoteFolding.regions(regions, across: line, replacementLength: line.length + 1, before: text, after: typed),
                       NoteFolding.regions(in: typed as String))
    }
}
