/**
 * File: PropertyArrangementAndChoicesTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Properties moved into another order with their YAML and comments kept, the cover's position written in
 *              the plugins' own keys, and the Select and Status choices file read, written and kept for other builds.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 25/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class PropertyArrangementAndChoicesTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testAMovedPropertyTakesItsLinesAndCommentsAlongAndTheBodyStays() throws {
        let tagLines = "tags:\n  - travel\n  - city\n"
        let note = "---\n# about the trip\ntitle: Lisbon # the city\n" + tagLines + "rating: 007\n---\nBody stays.\n"
        let edit = try XCTUnwrap(NoteFrontmatterArrangement.movingProperty("rating", toPosition: 0, in: note, selection: NSRange(location: 60, length: 0)))
        XCTAssertEqual(applying(edit, to: note), "---\n# about the trip\nrating: 007\ntitle: Lisbon # the city\n" + tagLines + "---\nBody stays.\n")
        let movedDown = NoteFrontmatterArrangement.movingProperty("title", toPosition: 5, in: note, selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(applying(movedDown, to: note), "---\n# about the trip\n" + tagLines + "rating: 007\ntitle: Lisbon # the city\n---\nBody stays.\n")
    }

    func testAMoveThatCannotBeCheckedWritesNothing() {
        XCTAssertNil(NoteFrontmatterArrangement.movingProperty("a", toPosition: 1, in: "---\n{a: 1, b: 2}\n---\n", selection: NSRange()),
                     "A flow mapping has no lines per property.")
        XCTAssertNil(NoteFrontmatterArrangement.movingProperty("a", toPosition: 0, in: "---\na: 1\nb: 2\n---\n", selection: NSRange()), "Already first.")
        XCTAssertNil(NoteFrontmatterArrangement.movingProperty("missing", toPosition: 0, in: "---\na: 1\n---\n", selection: NSRange()))
        XCTAssertNil(NoteFrontmatterArrangement.movingProperty("a", toPosition: 1, in: "No frontmatter.", selection: NSRange()))
    }

    func testMovingKeepsWindowsLineEndings() throws {
        let note = "---\r\na: 1\r\nb: two\r\n---\r\nText\r\n"
        let edit = try XCTUnwrap(NoteFrontmatterArrangement.movingProperty("b", toPosition: 0, in: note, selection: NSRange()))
        XCTAssertEqual(applying(edit, to: note), "---\r\nb: two\r\na: 1\r\n---\r\nText\r\n")
    }

    /// The last property's text block was read without its last line break, so nothing with one there could be moved whole:
    /// every property was written anew, without its comments.
    func testATextBlockMovedFromOrToTheEndKeepsEveryLine() throws {
        for (block, ending) in [("|", "\n"), (">", "\n"), ("|+", "\n"), (">", "\r\n")] {
            let summary = "summary: \(block)\n  Two days\n  by train\n"
            let last = ("---\n# the trip\ntitle: Lisbon # the city\nrating: 007\n" + summary + "---\nBody.\n").replacingOccurrences(of: "\n", with: ending)
            let first = ("---\n# the trip\n" + summary + "title: Lisbon # the city\nrating: 007\n---\nBody.\n").replacingOccurrences(of: "\n", with: ending)
            let movedUp = NoteFrontmatterArrangement.movingProperty("summary", toPosition: 0, in: last, selection: NSRange())
            XCTAssertEqual(applying(movedUp, to: last), first, block)
            let movedDown = NoteFrontmatterArrangement.movingProperty("summary", toPosition: 2, in: first, selection: NSRange())
            XCTAssertEqual(applying(movedDown, to: first), last, block)
        }
    }

    /// `.nan` is no number equal to itself: moving any property of such a note wrote all of them anew, without their comments.
    func testAPropertyThatIsNotANumberLetsTheOthersMoveAsWritten() {
        let moved = NoteFrontmatterArrangement.movingProperty("rating", toPosition: 0, in: "---\nmean: .nan # none yet\nrating: 007 # stars\n---\n", selection: NSRange())
        XCTAssertEqual(applying(moved, to: "---\nmean: .nan # none yet\nrating: 007 # stars\n---\n"), "---\nrating: 007 # stars\nmean: .nan # none yet\n---\n")
    }

    func testTheCoversPositionIsWrittenInTheKeyTheNoteAlreadyUses() {
        XCTAssertEqual(NoteFrontmatterArrangement.coverPosition(0.304, in: [NoteProperty(key: "banner", value: .text("[[a.png]]"))]),
                       NoteProperty(key: "banner-y", value: .number(30)), "Pixel Banner's percentage by default.")
        XCTAssertEqual(NoteFrontmatterArrangement.coverPosition(0.304, in: [NoteProperty(key: "banner_y", value: .number(0.5))]),
                       NoteProperty(key: "banner_y", value: .number(0.3)), "Banners' fraction when the note writes it.")
        XCTAssertEqual(NoteFrontmatterArrangement.coverPosition(1.7, in: []).value, .number(100))
        let note = "---\nbanner: \"[[a.png]]\"\n---\n"
        let position = NoteFrontmatterArrangement.coverPosition(0.25, in: [])
        let written = try? BasePropertyEditing.settingProperty(position.key, to: position.value, in: note)
        XCTAssertEqual(written, "---\nbanner: \"[[a.png]]\"\nbanner-y: 25\n---\n")
        XCTAssertEqual(NoteBanner(properties: NoteProperties.parse("banner: \"[[a.png]]\"\nbanner-y: 25") ?? [])?.verticalFocus, 0.25)
    }

    /// A choice's colour can be any colour (asked 2026-12-11): written `#rrggbb`, read back as that colour, and a written
    /// hex in another case is the same colour.
    func testAChoiceTakesAnyColourWrittenAsItsHex() throws {
        var list = PropertyChoiceList()
        var set = PropertyChoiceSet.starting(style: .select, withValues: ["urgent"])
        set.choices[0].color = PropertyChoiceColor(name: "#1A7F6B")
        list.setChoices(set, forKey: "priority")
        let reread = try PropertyChoiceList(configurationData: list.configurationData())
        XCTAssertEqual(reread.choices(forKey: "priority")?.choice(for: "urgent")?.color, .custom(hex: "#1a7f6b"))
        XCTAssertEqual(PropertyChoiceColor(name: "#1a7f6b").name, "#1a7f6b")
        XCTAssertEqual(PropertyChoiceColor(name: "blue"), .blue, "Notion's names stay names.")
        XCTAssertEqual(PropertyChoiceColor(name: "#12"), .unknown("#12"), "Not a colour: kept as written.")
    }

    func testChoicesAreReadWrittenAndKeepWhatThisBuildDoesNotKnow() throws {
        let written = """
        {"later": 1, "properties": {"Status": {"style": "status", "icon": "dot", "choices": [{"value": "to read", "color": "blue"}, \
        {"value": "done", "color": "teal"}]}, "odd": 4}}
        """
        var list = try PropertyChoiceList(configurationData: Data(written.utf8))
        let status = try XCTUnwrap(list.choices(forKey: "status"), "Names match without regard to case.")
        XCTAssertEqual(status.style, .status)
        XCTAssertEqual(status.choice(for: "To Read")?.color, .blue)
        XCTAssertEqual(status.choice(for: "done")?.color, .unknown("teal"))
        list.setChoices(status.adding("reading"), forKey: "status")
        list.renameKey(from: "Status", to: "state")
        let reread = try PropertyChoiceList(configurationData: list.configurationData())
        XCTAssertEqual(reread.choices(forKey: "state")?.choices.map(\.value), ["to read", "done", "reading"])
        XCTAssertEqual(reread.choices(forKey: "state")?.choice(for: "done")?.color, .unknown("teal"), "An unknown colour is kept as written.")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: reread.configurationData()) as? [String: Any])
        XCTAssertEqual(object["later"] as? Int, 1)
        let properties = try XCTUnwrap(object["properties"] as? [String: Any])
        XCTAssertEqual(properties["odd"] as? Int, 4, "An entry this build cannot read is kept.")
        XCTAssertEqual((properties["state"] as? [String: Any])?["icon"] as? String, "dot")
        XCTAssertThrowsError(try PropertyChoiceList(configurationData: Data("[1]".utf8)))
        XCTAssertThrowsError(try PropertyChoiceList(configurationData: Data("{\"properties\": 3}".utf8)))
    }

    /// Choosing a colour for one choice dropped what another build had written beside every choice's value and colour.
    func testAChoiceKeepsTheFieldsThisBuildDoesNotKnow() throws {
        let written = """
        {"properties": {"status": {"style": "status", "choices": [{"value": "done", "color": "red", "group": "complete"}, \
        {"value": "new", "color": "blue"}]}}}
        """
        var list = try PropertyChoiceList(configurationData: Data(written.utf8))
        var status = try XCTUnwrap(list.choices(forKey: "status"))
        status.choices[0].color = .green
        list.setChoices(status, forKey: "status")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: list.configurationData()) as? [String: [String: [String: Any]]])
        let choices = try XCTUnwrap(object["properties"]?["status"]?["choices"] as? [[String: String]])
        XCTAssertEqual(choices, [["value": "done", "color": "green", "group": "complete"], ["value": "new", "color": "blue"]])
    }

    func testANewSelectTakesTheValuesInUseAndANewStatusStartsWithThreeSteps() {
        let select = PropertyChoiceSet.starting(style: .select, withValues: ["fiction", "Fiction", " ", "poetry"])
        XCTAssertEqual(select.choices.map(\.value), ["fiction", "poetry"])
        XCTAssertNotEqual(select.choices[0].color, select.choices[1].color, "Neighbours differ in colour.")
        XCTAssertEqual(PropertyChoiceSet.starting(style: .status, withValues: []).choices.map(\.value), ["Not started", "In progress", "Done"])
    }

    func testARenameInOneNoteCopiesTheChoicesAndKeepsTheOldNames() {
        var list = PropertyChoiceList()
        list.setChoices(.starting(style: .status, withValues: ["to read", "done"]), forKey: "status")
        XCTAssertTrue(list.copyChoices(from: "status", to: "state"))
        XCTAssertEqual(list.choices(forKey: "state")?.choices.map(\.value), ["to read", "done"])
        XCTAssertEqual(list.choices(forKey: "status")?.choices.map(\.value), ["to read", "done"], "The vault's other notes still say status.")
        XCTAssertFalse(list.copyChoices(from: "status", to: "Status"), "A rename in case only is one property: nothing changes.")
        XCTAssertEqual(list.choices(forKey: "status")?.style, .status)
        XCTAssertFalse(list.copyChoices(from: "missing", to: "other"))
        list.setChoices(.starting(style: .select, withValues: ["x"]), forKey: "kind")
        XCTAssertFalse(list.copyChoices(from: "status", to: "kind"), "A name with its own choices keeps them.")
        XCTAssertEqual(list.choices(forKey: "kind")?.choices.map(\.value), ["x"])
    }

    func testBecomingASelectOrStatusKeepsTheChoicesTheVaultHas() {
        var existing = PropertyChoiceSet.starting(style: .select, withValues: ["fiction"])
        existing.choices[0].color = .red
        XCTAssertNil(PropertyChoiceSet.becoming(.select, existing: existing, withValues: ["poetry"]), "Already a Select: nothing is written.")
        let status = PropertyChoiceSet.becoming(.status, existing: existing, withValues: ["fiction", "poetry"])
        XCTAssertEqual(status?.style, .status)
        XCTAssertEqual(status?.choices.map(\.value), ["fiction", "poetry"], "The values it lacked are added after its own.")
        XCTAssertEqual(status?.choices.first?.color, .red, "Its colours are kept.")
        XCTAssertEqual(PropertyChoiceSet.becoming(.select, existing: nil, withValues: ["a"])?.choices.map(\.value), ["a"])
    }

    func testKeysThatReadAsOneNameAreNotMoved() {
        let note = "---\n1: a\n\"1\": b\ntrue: c\n---\n"
        XCTAssertNil(NoteFrontmatterArrangement.movingProperty("1", toPosition: 2, in: note, selection: NSRange()), "No trap, nothing moved.")
        let properties = NoteProperties.parse("1: a\n\"1\": b\ntrue: c") ?? []
        XCTAssertNil(NoteFrontmatterArrangement.rearranged(note, toOrderOf: properties.reversed()))
    }

    func testTheChoicesFileIsMadeOnlyOnceThereAreChoices() async throws {
        let root = try TemporaryVault.make(prefix: "PropertyChoicesVault", for: self).root
        let store = VaultStore(root: root)
        _ = try await store.updatePropertyChoices { _ in }
        let location = root.appendingPathComponent(PropertyChoiceList.configurationPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.path), "Nothing to keep, no file.")
        _ = try await store.updatePropertyChoices { list in list.setChoices(.starting(style: .select, withValues: ["a"]), forKey: "kind") }
        let written = try await store.propertyChoices()
        XCTAssertEqual(written.choices(forKey: "kind")?.choices.map(\.value), ["a"])
    }

    /// A sync's half of the file, as a property is renamed: it stays, and the message names it.
    func testAHalfWrittenChoicesFileIsLeftAsItIsAndNamed() async throws {
        let root = try TemporaryVault.make(prefix: "PropertyChoicesVault", for: self).root
        let location = root.appendingPathComponent(PropertyChoiceList.configurationPath)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        let half = Data("{\"properties\":{\"kin".utf8)
        try half.write(to: location)

        do {
            _ = try await VaultStore(root: root).updatePropertyChoices { list in list.copyChoices(from: "kind", to: "sort") }
            XCTFail("A file that cannot be read is not written.")
        } catch {
            XCTAssertEqual(error as? PropertyChoiceListError, .notAJSONObject)
            XCTAssertTrue((error as? PropertyChoiceListError)?.errorDescription?.contains(PropertyChoiceList.configurationPath) == true)
        }
        XCTAssertEqual(try Data(contentsOf: location), half)
    }
}
