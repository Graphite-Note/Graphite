/**
 * File: PropertyPhoneEditingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The phone's property editing decided outside its views: what the Add Property sheet adds for what was
 *              typed, suggestions that wait for a tap, the kinds a property is given, a reorder that keeps the YAML,
 *              the cover's position, Add Property from the reading view, the cover and icon drawn above the title, and
 *              the reading view's line for properties that are not valid YAML.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PropertyPhoneEditingTests: XCTestCase {
    func testWhatWasTypedWinsInTheAddSheet() {
        XCTAssertEqual(PropertyAddRows.newName(typed: " due ", vaultNames: ["due_date"], writtenNames: []), "due",
                       "A name inside a longer one of the vault is still a new name.")
        XCTAssertNil(PropertyAddRows.newName(typed: "Due", vaultNames: ["due"], writtenNames: []), "The vault's own name is listed as itself.")
        XCTAssertNil(PropertyAddRows.newName(typed: "  ", vaultNames: [], writtenNames: []))
        XCTAssertEqual(PropertyAddRows.submitted(typed: "due", writtenNames: ["title"]), PropertyAddition(name: "due", kind: nil),
                       "Return adds exactly the name typed, with the vault's type.")
        XCTAssertNil(PropertyAddRows.submitted(typed: "Title", writtenNames: ["title"]), "A name the note has is no addition.")
    }

    func testOnThePhoneASuggestionIsTakenOnlyOnceTheArrowsMoveToIt() async {
        let phone = PropertySuggestionState(highlightsFirstSuggestion: false)
        let found = [PropertySuggestions.Suggestion(text: "html", fileCount: 3, systemImage: "number")]
        await phone.update(query: "ml", isFocused: true) { found }
        XCTAssertTrue(phone.isShowing)
        XCTAssertNil(phone.highlighted, "Return writes \"ml\", not \"html\".")
        phone.moveHighlight(by: 1)
        XCTAssertEqual(phone.highlighted?.text, "html")
        let keyboard = PropertySuggestionState(highlightsFirstSuggestion: true)
        await keyboard.update(query: "ml", isFocused: true) { found }
        XCTAssertEqual(keyboard.highlighted?.text, "html", "The iPad and the Mac keep their first row highlighted.")
    }

    func testAPropertysKindFollowsItsValueTheVaultsTypeAndItsChoices() {
        XCTAssertEqual(PropertyKind(value: .text("to read"), declaredType: nil, choiceStyle: .status), .status)
        XCTAssertEqual(PropertyKind(value: .empty, declaredType: .text, choiceStyle: .select), .select)
        XCTAssertEqual(PropertyKind(value: .text("[[Trip]]"), declaredType: nil, choiceStyle: nil), .link)
        XCTAssertEqual(PropertyKind(value: .list(["a"]), declaredType: .tags, choiceStyle: nil), .tags)
        XCTAssertEqual(PropertyKind(value: .empty, declaredType: .date, choiceStyle: nil), .date)
        XCTAssertNil(PropertyKind(value: .unsupported("a: 1"), declaredType: nil, choiceStyle: nil))
        XCTAssertEqual(PropertyKind.select.vaultType, .text, "Obsidian has no Select: types.json says text.")
        XCTAssertEqual(PropertyKind.tags.vaultType, .tags)
        XCTAssertFalse(PropertyKind.changeable.contains(.link))
        XCTAssertTrue(PropertyKind.hasBuiltInType("Tags"))
        XCTAssertFalse(PropertyKind.hasBuiltInType("status"))
    }

    func testMovingInThePanelsListBuildsOnTheLastEdit() {
        var editing = PropertyListEditing()
        let parsed = [NoteProperty(key: "a", value: .text("1")), NoteProperty(key: "b", value: .text("2")), NoteProperty(key: "c", value: .empty)]
        XCTAssertEqual(editing.moving("c", toPosition: 0, parsedProperties: parsed)?.map(\.key), ["c", "a", "b"])
        XCTAssertEqual(editing.moving("a", toPosition: 9, parsedProperties: parsed)?.map(\.key), ["c", "b", "a"])
        XCTAssertNil(editing.moving("missing", toPosition: 0, parsedProperties: parsed))
    }

    func testAReorderFromThePanelMovesLinesWithTheirCommentsAndTheCoverPositionIsWritten() async throws {
        let session = try await makeSession(text: "---\n# trip\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\ndue: 2027-03-14 # soon\n---\nBody\n")
        let parsed = try XCTUnwrap(NoteProperties.parse("icon: 🌍\nbanner: \"[[beach.jpg]]\"\ndue: 2027-03-14"))
        session.replaceProperties([parsed[2], parsed[0], parsed[1]])
        XCTAssertEqual(session.text, "---\n# trip\ndue: 2027-03-14 # soon\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\n---\nBody\n")
        try session.setCoverPosition(0.2)
        XCTAssertEqual(session.text, "---\n# trip\ndue: 2027-03-14 # soon\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\nbanner-y: 20\n---\nBody\n")
        try session.setCoverPosition(0.65)
        XCTAssertTrue(session.text.contains("banner-y: 65\n"), "Moved again, the same key changes.")
    }

    /// A field left open in one window wrote its older list over the YAML being typed in another, at the first letter of a new
    /// name, which is no YAML yet.
    func testAPanelsOlderListIsNotWrittenOverYAMLBeingTyped() async throws {
        let session = try await makeSession(text: "---\nstatus: open\n---\nBody\n")
        let olderList = [NoteProperty(key: "status", value: .text("typed in the panel"))]
        for text in ["---\nstatus: open # why\nd\n---\nBody\n", "---\nstatus: open\nstatus: shut\n---\nBody\n", "---\nstatus: open\nBody\n", "Body\n"] {
            session.text = text
            session.replaceProperties(olderList)
            XCTAssertEqual(session.text, text)
        }
        session.text = "---\nstatus: open # why\ndue: soon\n---\nBody\n"
        session.replaceProperties(olderList + [NoteProperty(key: "due", value: .text("soon"))])
        XCTAssertTrue(session.text.contains("typed in the panel"), session.text)
    }

    func testAddPropertyFromTheReadingViewOpensLivePreviewsNameField() async throws {
        let session = try await makeSession(text: "---\ntitle: Trip\n---\nLong text.\n")
        session.viewMode = .reading
        session.requestSelection(NSRange(location: 25, length: 0))
        session.beginAddingProperty(editingMode: .livePreview)
        XCTAssertEqual(session.viewMode, .livePreview)
        XCTAssertEqual(session.selection.location, ("---\ntitle: Trip\n---\n" as NSString).length, "The editor goes to the panel.")
        XCTAssertEqual(session.propertyEntry.takeNameRequest(), PropertyEntryRequest.NameRequest(madeFrontmatter: false))
        session.viewMode = .source
        session.beginAddingProperty(editingMode: .source)
        XCTAssertTrue(session.text.hasPrefix("---\ntitle: Trip\n\n---\n"), "Source mode opens a YAML line instead.")
    }

    func testANewPropertyLeftEmptyIsMarkedOnceForRemoval() {
        let entry = PropertyEntryRequest()
        entry.requestValue(of: "link", startingWith: "[[")
        XCTAssertEqual(entry.valueStartingText, "[[")
        XCTAssertTrue(entry.takeValueRequest(for: "link"))
        XCTAssertFalse(entry.takeNewlyAdded("other"))
        XCTAssertTrue(entry.takeNewlyAdded("link"))
        XCTAssertFalse(entry.takeNewlyAdded("link"), "Once: a value written later and cleared stays.")
    }

    func testALinkStartedAndLeftWritesNothing() {
        XCTAssertEqual(PropertyLinkTyping.writtenText(ofDraft: "[["), "")
        XCTAssertEqual(PropertyLinkTyping.writtenText(ofDraft: " [[ "), "")
        XCTAssertEqual(PropertyLinkTyping.writtenText(ofDraft: "[[Trip"), "[[Trip")
        XCTAssertEqual(PropertyLinkTyping.writtenText(ofDraft: "plain"), "plain")
    }

    /// HUNT-593: `[[` typed in a list's field and left there became an item of the list.
    func testALinkStartedInAListAndLeftAddsNoItem() {
        XCTAssertEqual(PropertyLinkTyping.writtenListItem(ofDraft: "[["), "")
        XCTAssertEqual(PropertyLinkTyping.writtenListItem(ofDraft: " [[ \n"), "")
        XCTAssertEqual(PropertyLinkTyping.writtenListItem(ofDraft: " [[Trip]] "), "[[Trip]]")
        XCTAssertEqual(PropertyLinkTyping.writtenListItem(ofDraft: "plain "), "plain")
    }

    func testMoveUpAndDownGoToTheShownNeighbours() {
        let shown = ["due", "status", "tags"] // `icon` and `banner`, written between them, are drawn above the title.
        XCTAssertEqual(PropertyListEditing.shownNeighbours(of: "status", in: shown).above, "due")
        XCTAssertEqual(PropertyListEditing.shownNeighbours(of: "status", in: shown).below, "tags")
        XCTAssertNil(PropertyListEditing.shownNeighbours(of: "due", in: shown).above)
        XCTAssertNil(PropertyListEditing.shownNeighbours(of: "tags", in: shown).below)
        XCTAssertNil(PropertyListEditing.shownNeighbours(of: "icon", in: shown).above, "A property not shown has no place to move to.")
        var editing = PropertyListEditing()
        let written = ["icon", "due", "banner", "status", "tags"].map { key in NoteProperty(key: key, value: .text(key)) }
        // Move Up of `status` takes `due`'s place, past the hidden `banner`.
        XCTAssertEqual(editing.moving("status", toPosition: 1, parsedProperties: written)?.map(\.key), ["icon", "status", "due", "banner", "tags"])
    }

    func testTheHeaderDrawsTheCoverAndTheIconAndThePanelLeavesThemOut() {
        let cache = NotePageLookCache()
        let look = cache.look(inNoteText: "---\nicon: 🌍\nbanner: \"[[beach.jpg]]\"\nbanner-y: 30\ndue: 2027-03-14\n---\nText")
        XCTAssertEqual(look.icon, .emoji("🌍"))
        XCTAssertEqual(look.banner?.source, .vaultFile(linkTarget: "beach.jpg"))
        XCTAssertEqual(look.banner?.verticalFocus, 0.3)
        XCTAssertEqual(look.drawnKeys, ["icon", "banner", "banner_y", "banner-y"])
        XCTAssertEqual(NotePageLookCache.look(inFrontmatter: "---\n: : [\n---\n"), NotePageLookCache.Look(), "Unreadable YAML draws nothing.")
        XCTAssertTrue(NotePageLookCache.Look(properties: [NoteProperty(key: "due", value: .date("2027-03-14"))]).drawnKeys.isEmpty)
    }

    func testTheReadingViewSaysWhenPropertiesAreNotValidYAML() async throws {
        XCTAssertTrue(ReadingUnreadableProperties.isUnreadable(frontmatter: "---\n: : [\n---\n"))
        XCTAssertFalse(ReadingUnreadableProperties.isUnreadable(frontmatter: "---\ntitle: Trip\n---\n"))
        XCTAssertFalse(ReadingUnreadableProperties.isUnreadable(frontmatter: "---\n---\n"))
        XCTAssertFalse(ReadingUnreadableProperties.isUnreadable(frontmatter: ""))
        let root = try makeVaultFolder()
        let index = try VaultIndex(databaseURL: root.appendingPathComponent(".graphite-test-index.sqlite"))
        var configuration = ReadingConfiguration()
        configuration.showsProperties = true
        let build = try await ReadingViewBuilder().build(source: "---\n: : [\n---\nBody\n", note: try VaultPath("Note.md"), root: root, index: index,
                                                         configuration: configuration)
        guard case .markdown(let identifier, let text)? = build.blocks.first else { return XCTFail("No line for the properties") }
        XCTAssertEqual(identifier, ReadingUnreadableProperties.blockIdentifier)
        XCTAssertTrue(text.contains("not valid YAML"))
    }

    private func makeVaultFolder() throws -> URL {
        try TemporaryVault.make(prefix: "PropertyPhoneEditingVault", for: self).root
    }

    private func makeSession(text: String) async throws -> MarkdownSession {
        let root = try makeVaultFolder()
        let store = VaultStore(root: root)
        let path = try VaultPath("Note.md")
        try Data(text.utf8).write(to: root.appendingPathComponent(path.rawValue))
        return try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
    }
}
