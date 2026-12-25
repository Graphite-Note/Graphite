/**
 * File: PropertySetTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Property sets: kept in the vault with what other builds wrote, found by name in Add Property, and added to a
 *              note without touching the properties it has.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PropertySetTests: XCTestCase {
    private let project = PropertySet(name: "Project", properties: [
        PropertySetProperty(name: "icon", startingValue: "🚀"), PropertySetProperty(name: "status", startingValue: "todo"),
        PropertySetProperty(name: "due", type: .date), PropertySetProperty(name: "people", type: .multitext, startingValue: "Ada, Grace"),
        PropertySetProperty(name: "priority", type: .number, startingValue: "2")
    ])

    // MARK: The file

    func testSetsAreKeptInTheVaultInTheirOrderAndAReplacedOneKeepsItsPlace() async throws {
        let vault = try TemporaryVault.make(prefix: "PropertySets", for: self)
        let store = VaultStore(root: vault.root), book = PropertySetBook()
        XCTAssertFalse(vault.fileExists(at: PropertySetList.configurationPath))
        try await book.save(project, replacing: nil, in: store)
        try await book.save(PropertySet(name: "Book", properties: [PropertySetProperty(name: "author")]), replacing: nil, in: store)
        var renamed = project
        renamed.name = "Work"
        try await book.save(renamed, replacing: "Project", in: store)

        let read = PropertySetBook()
        await read.reload(from: store)
        XCTAssertEqual(read.sets(in: store).map(\.name), ["Work", "Book"])
        XCTAssertEqual(read.sets(in: store).first?.properties, project.properties)
        try await read.remove(named: "Work", in: store)
        XCTAssertEqual(read.sets(in: store).map(\.name), ["Book"])
    }

    func testWhatAnotherBuildWroteIsKeptAndAnotherFormatIsNeverOverwritten() async throws {
        let written = #"{"later":1,"sets":[{"name":"New kind","properties":[{"name":"a","type":"colour"}]},{"name":"Book","note":"mine","properties":[{"hint":"who","name":"author"}]}]}"#
        let vault = try TemporaryVault.make(prefix: "PropertySets", files: [PropertySetList.configurationPath: written], for: self)
        let store = VaultStore(root: vault.root)
        let trip = PropertySet(name: "Trip", properties: [PropertySetProperty(name: "place")])
        let sets = try await store.updatePropertySets { list in try list.save(trip, replacing: nil) }.sets
        XCTAssertEqual(sets.map(\.name), ["Book", "Trip"])
        let text = try vault.readText(at: PropertySetList.configurationPath)
        for kept in ["\"colour\"", "\"later\"", "\"mine\"", "\"who\""] { XCTAssertTrue(text.contains(kept), "\(kept) is kept") }

        try vault.writeFile(PropertySetList.configurationPath, text: "[1]")
        do {
            _ = try await store.updatePropertySets { list in list.remove(named: "Trip") }
            XCTFail("A file of another format is refused.")
        } catch { XCTAssertEqual(error as? PropertySetListError, .notAJSONObject) }
        XCTAssertEqual(try vault.readText(at: PropertySetList.configurationPath), "[1]")
    }

    // MARK: Editing

    /// Save wrote the whole set as the editor had it over what came from another device while it was open (HUNT-1958).
    func testSavingASetKeepsWhatAnotherDeviceChangedInItMeanwhile() async throws {
        let vault = try TemporaryVault.make(prefix: "PropertySets", for: self)
        let store = VaultStore(root: vault.root), book = PropertySetBook()
        try await book.save(project, replacing: nil, in: store)
        await book.reload(from: store)
        let opened = try XCTUnwrap(book.sets(in: store).first)

        // Elsewhere: `status` starts at another value, `due` is taken out, `area` is added and `priority` gets another value.
        var changedElsewhere = project
        changedElsewhere.properties[1].startingValue = "waiting"
        changedElsewhere.properties[4].startingValue = "5"
        changedElsewhere.properties.remove(at: 2)
        changedElsewhere.properties.append(PropertySetProperty(name: "area"))
        try await PropertySetBook().save(changedElsewhere, replacing: "Project", in: store)

        // Here: `icon` is renamed, `people` taken out, `priority` changed as well and `owner` added.
        var edited = opened
        edited.name = "Work"
        edited.properties[0].name = "symbol"
        edited.properties[4].startingValue = "1"
        edited.properties.remove(at: 3)
        edited.properties.append(PropertySetProperty(name: "owner"))
        try await book.save(edited.tidied, replacing: "Project", openedAs: opened, in: store)

        await book.reload(from: store)
        let saved = try XCTUnwrap(book.sets(in: store).first)
        XCTAssertEqual(book.sets(in: store).map(\.name), ["Work"])
        XCTAssertEqual(saved.properties.map { property in "\(property.name)=\(property.startingValue)" },
                       ["symbol=🚀", "status=waiting", "priority=1", "owner=", "area="])
    }

    /// The editor closes only on a nil answer, so a set that cannot be saved stays on screen as it was typed (HUNT-871).
    func testASetThatCannotBeSavedIsToldToItsEditor() async throws {
        let vault = try TemporaryVault.make(prefix: "PropertySets", files: [PropertySetList.configurationPath: "[1]"], for: self)
        let store = VaultStore(root: vault.root), book = PropertySetBook(), project = project
        let unreadable = await PropertySetBook.problem(changing: store) { store in try await book.save(project, replacing: nil, in: store) }
        XCTAssertEqual(unreadable?.contains(PropertySetList.configurationPath), true)
        XCTAssertEqual(try vault.readText(at: PropertySetList.configurationPath), "[1]")
        let withoutVault = await PropertySetBook.problem(changing: nil) { store in try await book.save(project, replacing: nil, in: store) }
        XCTAssertNotNil(withoutVault)

        try vault.writeFile(PropertySetList.configurationPath, text: "{}")
        let saved = await PropertySetBook.problem(changing: store) { store in try await book.save(project, replacing: nil, in: store) }
        XCTAssertNil(saved)
        XCTAssertEqual(book.sets(in: store).map(\.name), ["Project"])
    }

    /// The other window, or the other device, made its set while the editor was open, so the editor did not know the name.
    func testASecondSetOfANameIsRefusedAndTheFirstKept() async throws {
        let vault = try TemporaryVault.make(prefix: "PropertySets", for: self)
        let store = VaultStore(root: vault.root), book = PropertySetBook(), otherBook = PropertySetBook(), project = project
        try await otherBook.save(project, replacing: nil, in: store)
        let newSet = PropertySet(name: "project", properties: [PropertySetProperty(name: "author")])
        let refusal = await PropertySetBook.problem(changing: store) { store in try await book.save(newSet, replacing: nil, in: store) }
        XCTAssertEqual(refusal, "Another set in this vault has this name. Choose another one.")
        await book.reload(from: store)
        XCTAssertEqual(book.sets(in: store), [project])

        // Renaming a set to the name of another is refused too; new capitals of its own name are not.
        try await book.save(PropertySet(name: "Book", properties: newSet.properties), replacing: nil, in: store)
        let refusedRename = await PropertySetBook.problem(changing: store) { store in try await book.save(newSet, replacing: "Book", in: store) }
        XCTAssertNotNil(refusedRename)
        try await book.save(newSet, replacing: "Project", in: store)
        XCTAssertEqual(book.sets(in: store).map(\.name), ["project", "Book"])
    }

    func testUnnamedAndRepeatedRowsAreNotKept() {
        let set = PropertySet(name: " Project ", properties: [PropertySetProperty(name: " status "), PropertySetProperty(name: ""), PropertySetProperty(name: "Status")])
        XCTAssertEqual(set.tidied, PropertySet(name: "Project", properties: [PropertySetProperty(name: "status")]))
    }

    // MARK: Adding

    func testASetIsFoundByTheStartOfAnyWordOfItsName() {
        let set = PropertySet(name: "Lecture notes", properties: [])
        XCTAssertTrue(set.isFound(by: ""))
        XCTAssertTrue(set.isFound(by: "lec"))
        XCTAssertTrue(set.isFound(by: "Not"))
        XCTAssertFalse(set.isFound(by: "status"))
    }

    func testASetAddsOnlyWhatTheNoteDoesNotHaveInTheTypeTheVaultGivesEachName() async throws {
        var typedNames: [String: PropertyType] = [:]
        var suggestions = PropertySuggestionLookup(names: { _, _ in [] }, values: { _, _, _ in [] }, type: { name in name == "priority" ? .text : nil })
        suggestions.setVaultType = { name, type in typedNames[name] = type }
        let added = await project.addedProperties(writtenNames: ["Status"], suggestions: suggestions)
        XCTAssertEqual(added, [NoteProperty(key: "icon", value: .text("🚀")), NoteProperty(key: "due", value: .empty),
                               NoteProperty(key: "people", value: .list(["Ada", "Grace"])), NoteProperty(key: "priority", value: .text("2"))])
        XCTAssertEqual(typedNames, ["due": .date, "people": .multitext], "a name the vault has a type for keeps it")

        var editing = PropertyListEditing()
        let written = [NoteProperty(key: "Status", value: .text("done"))]
        let all = try XCTUnwrap(editing.adding(added, parsedProperties: written))
        let note = NoteProperties.replacingFrontmatter(in: "---\nStatus: done\n---\nText", with: all)
        XCTAssertEqual(note, "---\nStatus: done\nicon: 🚀\ndue:\npeople:\n  - Ada\n  - Grace\npriority: \"2\"\n---\nText")
        XCTAssertNil(editing.adding(added, parsedProperties: all), "nothing is left to add")
    }

    func testAStartingValueItsTypeCannotHoldIsWrittenAsText() {
        XCTAssertEqual(PropertySet.value(ofStartingValue: "soon", type: .date), .text("soon"))
        XCTAssertEqual(PropertySet.value(ofStartingValue: "2", type: .number), .number(2))
        XCTAssertEqual(PropertySet.value(ofStartingValue: "", type: .checkbox), .checkbox(false))
        XCTAssertEqual(PropertySet.value(ofStartingValue: "", type: .multitext), .list([]))
    }
}
