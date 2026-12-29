/**
 * File: PropertyCompletionTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Suggestions while a note's frontmatter is typed: the vault's property names with their types, a
 *              property's values, the vault's tags under `tags`, the note's own left out, and the text a choice writes.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

/// `Docs/Property-and-tag-completion-todo.md`, section 2, through the editor's own suggestion provider.
@MainActor
final class PropertyCompletionTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private static let vault = [
        "Lectures/VLSI 1.md": "---\ncourse: VLSI 3\ndue: 2026-10-01\ntags: [eth/vlsi, exam]\n---\nText.",
        "Lectures/VLSI 2.md": "---\ncourse: VLSI 3\ntags:\n  - eth/vlsi\n---\nText.",
        "Lectures/Arch 1.md": "---\ncourse: Computer Architecture\ntags: [eth/comparch, exam]\n---\nText.",
    ]

    /// The suggestions and, for the first, the note's text after choosing it, with the cursor where `|` is in `marked`.
    private func suggestions(typing marked: String, besides otherNotes: [String: String] = [:]) async throws -> (titles: [String], subtitles: [String?], symbols: [String], textAfterFirst: String?) {
        let cursor = (marked as NSString).range(of: "|").location
        let text = (marked as NSString).replacingCharacters(in: NSRange(location: cursor, length: 1), with: "")
        var files = Self.vault.merging(otherNotes) { _, otherNote in otherNote }
        files["Editing.md"] = text
        let (workspace, _) = try await testBed.openedWorkspace(files: files)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        try await testBed.open("Editing.md", in: workspace)
        let session = try XCTUnwrap(workspace.markdownSession)
        let context = try XCTUnwrap(LinkCompletion.context(in: text as NSString, cursor: cursor))
        let items = await CompletionProvider(workspace: workspace, session: session).items(for: context)
        var textAfterFirst: String?
        if let first = items.first {
            let edits = try await first.makeEdits(context)
            textAfterFirst = edits.reduce(text) { written, edit in (written as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
        }
        return (items.map(\.title), items.map(\.subtitle), items.map(\.systemImage), textAfterFirst)
    }

    func testAValueThatPlainYAMLWouldChangeIsWrittenInQuotes() async throws {
        let title = try await suggestions(typing: "---\nbook: Dune|\n---\n", besides: ["Books.md": "---\nbook: \"Dune: Part Two\"\n---\n"])
        XCTAssertEqual(title.textAfterFirst, "---\nbook: \"Dune: Part Two\"\n---\n")
        let quoted = try await suggestions(typing: "---\nbook: \"Dune|\"\n---\n", besides: ["Books.md": "---\nbook: \"Dune: Part Two\"\n---\n"])
        XCTAssertEqual(quoted.textAfterFirst, "---\nbook: \"Dune: Part Two\"\n---\n", "Inside quotes already typed, no second pair.")
        let list = try await suggestions(typing: "---\nbook: [a, Dune|]\n---\n", besides: ["Books.md": "---\nbook: \"Dune, Part Two\"\n---\n"])
        XCTAssertEqual(list.textAfterFirst, "---\nbook: [a, \"Dune, Part Two\"]\n---\n")
        let date = try await suggestions(typing: "---\nread: 2026|\n---\n", besides: ["Books.md": "---\nread: 2026-10-01\n---\n"])
        XCTAssertEqual(date.textAfterFirst, "---\nread: 2026-10-01\n---\n", "A date stays a date.")
    }

    /// Without its quotes the number `0791234567` lost its first zero, and `"1.10"` became 1.1.
    func testATextTheVaultWritesInQuotesKeepsThemThoughItReadsAsANumberOrACheckbox() async throws {
        for text in ["0791234567", "1.10", "true", "2026"] {
            let quoted = try await suggestions(typing: "---\nentry: |\n---\n", besides: ["Other.md": "---\nentry: \"\(text)\"\n---\n"])
            XCTAssertEqual(quoted.textAfterFirst, "---\nentry: \"\(text)\"\n---\n")
            let plain = try await suggestions(typing: "---\nentry: |\n---\n", besides: ["Other.md": "---\nentry: \(text)\n---\n"])
            XCTAssertEqual(plain.textAfterFirst, "---\nentry: \(text)\n---\n", "A number and a checkbox keep their type.")
        }
    }

    /// Such a name written without quotes made every property of the note unreadable.
    func testANameThatPlainYAMLWouldNotReadIsWrittenInQuotes() async throws {
        for name in ["@who", "*star", "&and", "!bang", "%rate", "`code`", "|pipe", ">more", "Temp: \\d \"C\""] {
            let written = NoteProperties.serialize([NoteProperty(key: name, value: .text("x"))])
            // `|` marks the cursor in the text typed, so the name that begins with one is found by its letters.
            let typed = name.hasPrefix("|") ? "pi" : name.prefix(2)
            let found = try await suggestions(typing: "---\ntags: [x]\n\(typed)|\n---\n", besides: ["Other.md": "---\n\(written)---\n"])
            XCTAssertEqual(found.titles, [name])
            let text = try XCTUnwrap(found.textAfterFirst)
            let properties = try XCTUnwrap(NoteProperties.parse(text.replacingOccurrences(of: "---\n", with: "")), "\(name) is written so that it can be read.")
            XCTAssertEqual(properties.map(\.key), ["tags", name])
        }
    }

    func testANewNameSuggestsTheVaultsNamesWithTheirTypesAndWritesTheKey() async throws {
        let found = try await suggestions(typing: "---\ntags: [x]\ncou|\n---\nBody")
        XCTAssertEqual(found.titles, ["course"], "`tags` is the note's own; `due` does not contain the letters typed.")
        XCTAssertEqual(found.subtitles, ["3 notes"])
        XCTAssertEqual(found.textAfterFirst, "---\ntags: [x]\ncourse: \n---\nBody")
        let dates = try await suggestions(typing: "---\ndu|\n---\n")
        XCTAssertEqual(dates.symbols, ["calendar"], "A date property shows the date type's icon.")
    }

    func testAValueSuggestsWhatThatPropertyTakesMostUsedFirst() async throws {
        let found = try await suggestions(typing: "---\ncourse: |\n---\n")
        XCTAssertEqual(found.titles, ["VLSI 3", "Computer Architecture"])
        XCTAssertEqual(found.textAfterFirst, "---\ncourse: VLSI 3\n---\n")
    }

    func testATagsItemSuggestsTheVaultsTagsAndSkipsOnesTheNoteHas() async throws {
        let found = try await suggestions(typing: "---\ntags:\n  - exam\n  - eth|\n---\n")
        XCTAssertEqual(found.titles, ["eth/vlsi", "eth/comparch"], "Without `#`, most used first, and not `exam`, which the note lists.")
        XCTAssertEqual(found.textAfterFirst, "---\ntags:\n  - exam\n  - eth/vlsi\n---\n")
        let inline = try await suggestions(typing: "---\ntags: [eth/vlsi, e|]\n---\n")
        XCTAssertEqual(inline.titles, ["exam", "eth/comparch"])
        XCTAssertEqual(inline.textAfterFirst, "---\ntags: [eth/vlsi, exam]\n---\n")
    }

    // MARK: Section 1: `[[` in the Properties panel's fields

    func testALinkTypedInAValueIsFoundAndClosedWhenANoteIsChosen() {
        XCTAssertNil(PropertyLinkTyping.openLink(in: "VLSI 3"))
        XCTAssertNil(PropertyLinkTyping.openLink(in: "[[Done]]"))
        let link = PropertyLinkTyping.openLink(in: "see [[Lec")
        XCTAssertEqual(link?.prefix, "see ")
        XCTAssertEqual(link?.query, "Lec")
        let suggestion = PropertySuggestions.Suggestion(text: "Lectures/VLSI 1", fileCount: 0, systemImage: "doc.text")
        XCTAssertEqual(PropertyLinkTyping.completed(prefix: "", with: suggestion), "[[Lectures/VLSI 1]]")
    }

    func testTheNotesALinkCanNameAreFoundWithTheirTargets() async throws {
        var files = Self.vault
        files["Editing.md"] = "---\nrelated:\n---\n"
        let (workspace, _) = try await testBed.openedWorkspace(files: files)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        let notes = await workspace.propertySuggestions(linkingFrom: try VaultPath("Editing.md")).notes(matching: "Arch")
        XCTAssertEqual(notes.map(\.text), ["Arch 1"], "The vault's shortest link format names the note alone.")
        XCTAssertEqual(notes.map(\.shownTitle), ["Arch 1"])
    }

    /// A link's field starts as `[[`: nothing was listed under it until a letter was typed.
    func testBeforeAnythingIsTypedAfterTheBracketsTheVaultsNotesAreListed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Trip.md": "", "Geneva.md": "", "Paris.md": "", "Map.png": ""])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        await workspace.open(try VaultPath("Paris.md"))
        let notes = await workspace.propertySuggestions(linkingFrom: try VaultPath("Trip.md")).notes(matching: "")
        XCTAssertEqual(notes.map(\.text).first, "Paris", "The note opened last comes first.")
        XCTAssertTrue(notes.map(\.text).contains("Geneva"))
        XCTAssertFalse(notes.map(\.text).contains("Map.png"), "Notes only, before a name is typed.")
        XCTAssertFalse(notes.map(\.text).contains("Trip"), "A note is not offered to itself.")
    }

    /// Asked for 2026-12-28: "when it's empty, you need to show everything, starting with the things already in" the note.
    func testTheNotesThisNoteLinksToComeBeforeTheRecentOnes() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            "Trip.md": "---\nplace: \"[[Vevey]]\"\n---\nSee [[Zermatt]] and [Bern](Bern.md), %% [[Hidden]] %% again [[Zermatt|there]].",
            "Zermatt.md": "", "Bern.md": "", "Vevey.md": "", "Hidden.md": "", "Aarau.md": "", "Lugano.md": "",
        ])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        await workspace.open(try VaultPath("Lugano.md"))
        await workspace.open(try VaultPath("Trip.md"))
        let notes = await workspace.propertySuggestions(linkingFrom: try VaultPath("Trip.md")).notes(matching: "")
        XCTAssertEqual(notes.prefix(4).map(\.shownTitle), ["Vevey", "Zermatt", "Bern", "Lugano"], "Linked here, in reading order, then the one opened lately.")
        XCTAssertEqual(Set(notes.dropFirst(4).map(\.shownTitle)), ["Aarau", "Hidden"], "Then the rest, each once.")
    }

    /// HUNT-877: `[[C#/Topic]]` means a heading of a note `C`, and reached nothing.
    func testANoteInAFolderNoWikilinkCanNameIsLinkedSoThatTheLinkReachesIt() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            "C#/Topic.md": "Text.", "C#/Lab.md": "Text.", "Math/Topic.md": "Text.", "Math/Lab.md": "Text.",
        ])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        let topic = try VaultPath("C#/Topic.md"), besideIt = try VaultPath("C#/Lab.md"), elsewhere = try VaultPath("Math/Lab.md")
        for (note, link) in [(besideIt, "[[Topic]]"), (elsewhere, "[Topic](C%23/Topic.md)")] {
            let suggestions = workspace.propertySuggestions(linkingFrom: note)
            var chosen: [String] = []
            for suggestion in await suggestions.notes(matching: "Topic") {
                chosen.append(PropertyLinkTyping.completed(prefix: "", with: await suggestions.linked(suggestion)))
            }
            XCTAssertTrue(chosen.contains(link), "\(chosen)")
            let relationTarget = await workspace.baseNoteServices?.linkTarget(topic, note)
            XCTAssertEqual(relationTarget.map { target in BaseRelation.writtenItem(target: target, of: topic) }, link)
            let dropped = await workspace.linkText(for: topic, in: note)
            XCTAssertEqual(dropped, link)
        }
        let copied = await workspace.linkToCopy(for: topic)
        XCTAssertEqual(copied, "[Topic](C%23/Topic.md)", "Pasted anywhere, `[[Topic]]` could reach the other note.")
        let reached = await workspace.resolveLink("C%23/Topic.md", from: elsewhere, isWiki: false)
        XCTAssertEqual(reached, topic)
    }

    /// HUNT-572: whether a name is enough is asked of the vault, not of the notes the typed text finds.
    func testANoteFoundByAnAliasIsNamedByItsPathOnlyWhenAnotherNoteSharesItsName() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            "Editing.md": "---\nrelated:\n---\n",
            "Clients/Ann.md": "---\naliases: [Annette Jones]\n---\n",
            "Family/Ann.md": "Text.",
            "Clients/Rob.md": "---\naliases: [Robert Miller]\n---\n",
        ])
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.indexScan.hasFinished }
        let suggestions = workspace.propertySuggestions(linkingFrom: try VaultPath("Editing.md"))
        let sharedName = await suggestions.notes(matching: "Annette")
        let annette = try XCTUnwrap(sharedName.first)
        XCTAssertEqual(sharedName.count, 1)
        XCTAssertEqual([annette.shownTitle, annette.folderText], ["Annette Jones", "Clients"])
        let linkToAnn = await suggestions.linked(annette).link
        XCTAssertEqual(linkToAnn, "[[Clients/Ann]]", "The name alone would reach the other note.")
        let foundTwice = await suggestions.notes(matching: "Rob")
        XCTAssertEqual(Set(foundTwice.map(\.path)), [try VaultPath("Clients/Rob.md")], "A note found by its name and its alias is still one note.")
        XCTAssertEqual(Set(foundTwice.map(\.id)).count, foundTwice.count, "Each is a row of its own.")
        for found in foundTwice {
            let link = await suggestions.linked(found).link
            XCTAssertEqual(link, "[[Rob]]")
        }
    }
}
