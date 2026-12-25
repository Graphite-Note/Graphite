/**
 * File: BaseLiveEditingTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The phone's base edits that save at once: what a new base shows and its first table, filters from
 *              pickers, columns, sorts and summaries, and Undo of a base edit and of a note edit.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport
#if os(macOS)
import SwiftUI
#endif

@MainActor
final class BaseLiveEditingTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "BaseLiveEditing", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        try write("---\nauthor: Ann\nrating: 4\nstatus: reading\n---\nText", to: "Books/Dune.md")
        try write("---\nauthor: Bob\nrating: 5\n---\nText", to: "Books/Emma.md")
        try write("---\nauthor: Cy\ntags: [book]\n---\nText", to: "Books/Older/Ivanhoe.md")
        try write("---\ntopic: cooking\n---\nText", to: "Recipes/Soup.md")
        try write(Data([0x89, 0x50, 0x4E, 0x47]), to: "Books/cover.png")
        try write("views:\n  - type: table\n    name: Table\n", to: "Library.base")
    }

    private func write(_ text: String, to relativePath: String) throws {
        try write(Data(text.utf8), to: relativePath)
    }

    private func write(_ data: Data, to relativePath: String) throws {
        let location = vault.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: location)
    }

    private func text(at relativePath: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func loadedModel() async throws -> BaseDocumentModel {
        _ = try await index.reconcile(root: vault)
        let path = try VaultPath("Library.base")
        let model = BaseDocumentModel(source: .file(path), contextPath: path, store: store, index: index)
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        return model
    }

    private func rowNames(_ model: BaseDocumentModel) -> [String] {
        (model.result?.rows.map(\.path.name) ?? []).sorted()
    }

    // MARK: A new base

    func testANewBaseShowsTheNotesOfTheChosenFolderWithTheDetailsTheyShare() async throws {
        let model = try await loadedModel()
        XCTAssertTrue(model.isUnconfiguredNewBase)
        XCTAssertEqual(rowNames(model).count, 5, "A new base shows every file, the picture included, but not itself.")
        XCTAssertFalse(rowNames(model).contains("Library.base"))

        let outcome1 = await model.applyStarterChoice(.folder("Books"))
        XCTAssertTrue(outcome1)
        XCTAssertFalse(model.isUnconfiguredNewBase)
        XCTAssertEqual(rowNames(model), ["Dune.md", "Emma.md", "Ivanhoe.md"])
        XCTAssertEqual(model.selectedView?.order, [.file("name"), .note("author"), .note("rating")])
        let written = try text(at: "Library.base")
        XCTAssertTrue(written.hasPrefix("views:\n  - type: table\n    name: Table\n"), written)
        XCTAssertEqual(try BaseDefinition.parse(written).filters, .and([.expression(#"file.inFolder("Books")"#), .expression(#"file.ext == "md""#)]))
    }

    func testEveryNoteLeavesOutPicturesAndUndoGivesBackTheNewBase() async throws {
        let model = try await loadedModel()
        let outcome2 = await model.applyStarterChoice(.everyNote)
        XCTAssertTrue(outcome2)
        XCTAssertEqual(rowNames(model), ["Dune.md", "Emma.md", "Ivanhoe.md", "Soup.md"])
        XCTAssertTrue(model.editHistory.canUndo)

        let outcome3 = await model.undoNewestEdit()
        XCTAssertTrue(outcome3)
        XCTAssertEqual(try text(at: "Library.base"), "views:\n  - type: table\n    name: Table\n")
        XCTAssertTrue(model.isUnconfiguredNewBase)
        XCTAssertFalse(model.editHistory.canUndo)
    }

    // MARK: Filters, columns, sorts

    func testFiltersFromPickersSaveAtOnceAndAnyGroupsWiden() async throws {
        let model = try await loadedModel()
        let reading = BaseFilterCondition(property: .note("status"), filterOperator: .isEqual, value: .text("reading"))
        let topRated = BaseFilterCondition(property: .note("rating"), filterOperator: .isGreaterOrEqual, value: .number(5))
        let unfinished = BaseFilterCondition(property: .note("author"), filterOperator: .isEqual)
        let group = BaseFilterGroup(mode: .any, items: [.condition(reading), .condition(topRated), .condition(unfinished)])

        let outcome4 = await model.setFilters(group, scope: .thisView)
        XCTAssertTrue(outcome4)
        XCTAssertEqual(rowNames(model), ["Dune.md", "Emma.md"])
        XCTAssertEqual(model.filterGroup(scope: .thisView)?.items.count, 2, "A condition without its value is not written.")
        let reread = try BaseDefinition.parse(text(at: "Library.base"))
        XCTAssertEqual(reread.views.first?.filters, .or([.expression(#"status == "reading""#), .expression("rating >= 5")]))

        let outcome5 = await model.setFilters(BaseFilterGroup(mode: .none, items: [.condition(reading)]), scope: .everyView)
        XCTAssertTrue(outcome5)
        XCTAssertEqual(rowNames(model), ["Emma.md"])
    }

    func testOpeningTheFiltersOfAFileWithEmptyValuesChangesNothing() async throws {
        let written = "views:\n  - type: table\n    name: Table\n    filters:\n      and:\n        - status == \"\"\n        - x.contains(\"\")\n"
            + "        - file.inFolder(\"\")\n"
        try write(written, to: "Library.base")
        let model = try await loadedModel()
        let group = try XCTUnwrap(model.filterGroup(scope: .thisView))
        XCTAssertEqual(group.conditionCount, 3)
        XCTAssertFalse(model.filtersDiffer(group, scope: .thisView), "The Filter sheet saves nothing when it opens.")
        var withNewLine = group
        _ = withNewLine.append(.condition(.starting(on: .note("author"), kind: .text)), toGroupAt: [])
        XCTAssertFalse(model.filtersDiffer(withNewLine, scope: .thisView), "A condition still without a value is not saved.")
        XCTAssertEqual(try text(at: "Library.base"), written)
        XCTAssertFalse(model.editHistory.canUndo)
    }

    func testColumnsSortsNamesAndSummariesAreWrittenAsObsidianReadsThem() async throws {
        let model = try await loadedModel()
        let outcome6 = await model.changeColumns { columns in columns + [.note("rating")] }
        XCTAssertTrue(outcome6)
        let outcome7 = await model.changeSort { _ in [BaseSortKey(property: .note("rating"), direction: .descending)] }
        XCTAssertTrue(outcome7)
        let outcome8 = await model.setColumnName("Stars", of: .note("rating"))
        XCTAssertTrue(outcome8)
        let outcome9 = await model.setSummary("Average", of: .note("rating"))
        XCTAssertTrue(outcome9)
        let outcome10 = await model.setLimit(2)
        XCTAssertTrue(outcome10)
        let outcome11 = await model.changeSort { sort in sort }
        XCTAssertFalse(outcome11, "An unchanged sort saves nothing.")

        let definition = try BaseDefinition.parse(text(at: "Library.base"))
        let view = try XCTUnwrap(definition.views.first)
        XCTAssertEqual(view.order, [.file("name"), .note("rating")])
        XCTAssertEqual(view.sort, [BaseSortKey(property: .note("rating"), direction: .descending)])
        XCTAssertEqual(view.summaries[.note("rating")], "Average")
        XCTAssertEqual(view.limit, 2)
        XCTAssertEqual(definition.displayNames[.note("rating")], "Stars")
        XCTAssertEqual(model.result?.rows.first?.path.name, "Emma.md")
        XCTAssertEqual(model.editHistory.steps.count, 5)
    }

    // MARK: Undo

    /// Edit › Undo and ⌘Z were off after a change in a base, or took back the last file renamed, however long before.
    func testTheWindowsUndoTakesBackTheEditsOfTheBaseItShowsInTheirOrder() async throws {
        let model = try await loadedModel(), controls = BaseControls(), windowHistory = UndoManager()
        let renamedBefore = NSObject()
        windowHistory.beginUndoGrouping()
        windowHistory.registerUndo(withTarget: renamedBefore) { _ in XCTFail("Not the file renamed before.") }
        windowHistory.endUndoGrouping()
        let firstEdit = await model.setLimit(1)
        XCTAssertTrue(firstEdit)
        func undoInTheWindow() async throws {
            let editsBefore = model.editHistory.steps.count
            windowHistory.undo()
            for _ in 0..<1_000 where model.editHistory.steps.count == editsBefore { await Task.yield() }
            await controls.finishPendingEdits()
        }

        model.editHistory.takeBackNewest = { controls.perform { await model.undoNewestEdit() } }
        let pane = NSObject()
        model.editHistory.windowSteps.show(in: windowHistory, by: pane)
        XCTAssertEqual(windowHistory.undoActionName, "Change Base", "An edit made before the base was shown again counts too.")
        let emma = try VaultPath("Books/Emma.md")
        let secondEdit = await model.setProperty(.note("rating"), of: emma, to: .number(1))
        XCTAssertTrue(secondEdit)
        XCTAssertEqual(windowHistory.undoActionName, "Change “Emma”")

        try await undoInTheWindow()
        XCTAssertEqual(try text(at: "Books/Emma.md"), "---\nauthor: Bob\nrating: 5\n---\nText")
        XCTAssertEqual(windowHistory.undoActionName, "Change Base")
        try await undoInTheWindow()
        XCTAssertEqual(try text(at: "Library.base"), "views:\n  - type: table\n    name: Table\n")
        XCTAssertFalse(model.editHistory.canUndo)
        XCTAssertEqual(windowHistory.undoActionName, "")
        XCTAssertTrue(windowHistory.canUndo, "The file renamed before is the next one.")
    }

    func testTheWindowsUndoLeavesABaseItNoLongerShowsAndAnEditTakenBackWithTheBasesOwnButton() async throws {
        let model = try await loadedModel(), windowHistory = UndoManager(), pane = NSObject()
        let windowSteps = model.editHistory.windowSteps
        windowSteps.show(in: windowHistory, by: pane)
        for limit in [1, 2] {
            let isSaved = await model.setLimit(limit)
            XCTAssertTrue(isSaved)
        }
        let isUndone = await model.undoNewestEdit()
        XCTAssertTrue(isUndone)
        XCTAssertTrue(windowHistory.canUndo)
        windowHistory.undo()
        XCTAssertFalse(windowHistory.canUndo, "One step was left.")

        let isSavedAgain = await model.setLimit(3)
        XCTAssertTrue(isSavedAgain)
        XCTAssertTrue(windowHistory.canUndo)
        windowSteps.isNoLongerShown(by: pane)
        XCTAssertFalse(windowHistory.canUndo)
        XCTAssertTrue(model.editHistory.canUndo, "The base's own Undo keeps its steps.")
    }

    /// The edits of a base shown again were one step of the window: one ⌘Z took all of them back.
    func testABaseShownAgainGivesTheWindowOneStepForEachEdit() async throws {
        let model = try await loadedModel(), controls = BaseControls(), windowHistory = UndoManager(), pane = NSObject()
        model.editHistory.takeBackNewest = { controls.perform { await model.undoNewestEdit() } }
        for limit in [1, 2, 3] {
            let isSaved = await model.setLimit(limit)
            XCTAssertTrue(isSaved)
        }
        model.editHistory.windowSteps.show(in: windowHistory, by: pane)

        for editsLeft in [2, 1, 0] {
            XCTAssertTrue(windowHistory.canUndo)
            windowHistory.undo()
            for _ in 0..<1_000 where model.editHistory.steps.count == editsLeft + 1 { await Task.yield() }
            await controls.finishPendingEdits()
            XCTAssertEqual(model.editHistory.steps.count, editsLeft)
            XCTAssertEqual(model.selectedView?.limit, editsLeft == 0 ? nil : editsLeft)
        }
        XCTAssertFalse(windowHistory.canUndo)
    }

    /// The same base on both sides of a split is one model: with one side closed, Edit › Undo no longer had its edits.
    func testTheWindowKeepsTheStepsWhileOneSideStillShowsTheBase() async throws {
        let model = try await loadedModel(), windowHistory = UndoManager(), left = NSObject(), right = NSObject()
        let windowSteps = model.editHistory.windowSteps
        windowSteps.show(in: windowHistory, by: left)
        windowSteps.show(in: windowHistory, by: right)
        let isSaved = await model.setLimit(1)
        XCTAssertTrue(isSaved)
        windowSteps.isNoLongerShown(by: left)
        XCTAssertTrue(windowHistory.canUndo)
        windowSteps.isNoLongerShown(by: right)
        XCTAssertFalse(windowHistory.canUndo)
    }

    #if os(macOS)
    /// The base in a window: its pane finds the window's own history, and leaves it as it goes.
    func testABaseInAWindowGivesItsEditsToEditUndo() async throws {
        _ = try await index.reconcile(root: vault)
        let path = try VaultPath("Library.base"), modelCache = EmbeddedBaseModelCache()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AnyView(BaseDocumentView(path: path, store: store, index: index, open: { _ in }, modelCache: modelCache)))
        window.showInvisibly()
        defer { window.close() }
        let model = modelCache.model(for: EmbeddedBaseView.EmbedIdentity(source: .file(path), embeddingNote: path, viewName: nil)) {
            XCTFail("The pane has made the model.")
            return BaseDocumentModel(source: .file(path), contextPath: path, store: store, index: index)
        }
        let windowHistory = try XCTUnwrap(window.undoManager)
        try await waitUntil("the base is read") { model.definition != nil }
        let isSaved = await model.setLimit(1)
        XCTAssertTrue(isSaved)
        XCTAssertEqual(windowHistory.undoActionName, "Change Base")

        windowHistory.undo()
        try await waitUntil("the edit is taken back") { !model.editHistory.canUndo && model.selectedView?.limit == nil }
        XCTAssertEqual(try text(at: "Library.base"), "views:\n  - type: table\n    name: Table\n")
        XCTAssertFalse(windowHistory.canUndo)

        let isSavedAgain = await model.setLimit(1)
        XCTAssertTrue(isSavedAgain)
        window.contentView = NSHostingView(rootView: AnyView(Text("Another tab")))
        try await waitUntil("the base has gone") { !windowHistory.canUndo }
        XCTAssertTrue(model.editHistory.canUndo)
    }
    #endif

    func testUndoOfACellEditPutsTheNoteBackAsItWasWritten() async throws {
        let model = try await loadedModel()
        let notePath = try VaultPath("Books/Dune.md")
        let before = try text(at: "Books/Dune.md")
        let outcome12 = await model.setProperty(.note("status"), of: notePath, to: .text("done"))
        XCTAssertTrue(outcome12)
        XCTAssertTrue(try text(at: "Books/Dune.md").contains("status: done"))

        let outcome13 = await model.undoNewestEdit()
        XCTAssertTrue(outcome13)
        XCTAssertEqual(try text(at: "Books/Dune.md"), before)
    }

    func testUndoLeavesAFileChangedInAnotherAppAsItIs() async throws {
        let model = try await loadedModel()
        let outcome14 = await model.changeColumns { columns in columns + [.note("author")] }
        XCTAssertTrue(outcome14)
        try write("views:\n  - type: cards\n    name: Changed elsewhere\n", to: "Library.base")

        let outcome15 = await model.undoNewestEdit()
        XCTAssertFalse(outcome15)
        XCTAssertEqual(try text(at: "Library.base"), "views:\n  - type: cards\n    name: Changed elsewhere\n")
        XCTAssertNotNil(model.actionErrorMessage)
    }

    func testTextTypedAsTheWholeBaseIsSavedOnlyWhenItReadsAsABase() async throws {
        let model = try await loadedModel()
        let outcome16 = await model.replaceSourceText("views: [unclosed")
        XCTAssertNotNil(outcome16)
        XCTAssertEqual(try text(at: "Library.base"), "views:\n  - type: table\n    name: Table\n")
        let outcome17 = await model.replaceSourceText("views:\n  - type: list\n    name: Shelf\n")
        XCTAssertNil(outcome17)
        XCTAssertEqual(model.selectedView?.name, "Shelf")
    }

    /// Closing the Columns popover after Undo saved the undone limit again, as the field still held it (HUNT-806).
    func testAnUndoneLimitIsNotSavedAgainWhenItsFieldIsLeft() async throws {
        let model = try await loadedModel()
        var entry = BaseLimitEntry(model.selectedView?.limit)
        XCTAssertEqual(entry.finish(), .nothingToSave)
        entry.text = " 50 "
        XCTAssertEqual(entry.finish(), .save(50))
        XCTAssertEqual(entry.finish(), .nothingToSave, "Leaving the field and closing the sheet save one limit once.")
        let isSaved = await model.setLimit(50)
        XCTAssertTrue(isSaved)
        let isUndone = await model.undoNewestEdit()
        XCTAssertTrue(isUndone)
        entry = BaseLimitEntry(model.selectedView?.limit)
        XCTAssertEqual(entry.text, "")
        XCTAssertEqual(entry.finish(), .nothingToSave)

        entry.text = "0"
        XCTAssertEqual(entry.finish(), .save(1))
        XCTAssertEqual(entry.text, "1", "The field shows the limit that was saved.")
        entry.text = "\u{0662}\u{0665}"
        XCTAssertEqual(entry.finish(), .save(25), "The digits of an Arabic keyboard.")
        entry.text = "1"
        XCTAssertEqual(entry.finish(), .save(1))
        entry.text = "many"
        XCTAssertEqual(entry.finish(), .nothingToSave)
        XCTAssertEqual(entry.text, "1")
        entry.text = ""
        XCTAssertEqual(entry.finish(), .save(nil))

        entry = BaseLimitEntry()
        entry.text = "5"
        XCTAssertEqual(entry.finish(), .save(5))
        entry.text = "50"
        entry.follow(5)
        XCTAssertEqual(entry.text, "50", "What is typed while the earlier limit is saved stays.")
        entry.follow(nil)
        XCTAssertEqual(entry.text, "", "Undo shows in the field.")
    }

    /// A filter and a limit typed in a popover were saved into the view shown by the click that closed it.
    func testFiltersAndLimitsAreSavedIntoTheViewTheyWereTypedFor() async throws {
        try write("views:\n  - type: table\n    name: Table\n  - type: cards\n    name: Cards\n", to: "Library.base")
        let model = try await loadedModel()
        let table = BaseViewTarget(try XCTUnwrap(model.selectedView))
        await model.selectView(1)
        XCTAssertEqual(model.selectedView?.name, "Cards")

        let reading = BaseFilterCondition(property: .note("status"), filterOperator: .isEqual, value: .text("reading"))
        let group = BaseFilterGroup(mode: .all, items: [.condition(reading)])
        XCTAssertTrue(model.filtersDiffer(group, scope: .thisView, of: table))
        let isFilterSaved = await model.setFilters(group, scope: .thisView, of: table)
        XCTAssertTrue(isFilterSaved)
        XCTAssertFalse(model.filtersDiffer(group, scope: .thisView, of: table))
        let isLimitSaved = await model.setLimit(3, of: table)
        XCTAssertTrue(isLimitSaved)

        XCTAssertEqual(model.selectedView?.name, "Cards", "The view shown stays.")
        XCTAssertNil(model.selectedView?.filters)
        XCTAssertNil(model.selectedView?.limit)
        XCTAssertEqual(model.views.first?.filters, .and([.expression(#"status == "reading""#)]))
        XCTAssertEqual(model.views.first?.limit, 3)
        let isSavedIntoAGoneView = await model.setLimit(4, of: BaseViewTarget(position: 0, name: "Renamed"))
        XCTAssertFalse(isSavedIntoAGoneView)
    }

    /// Done replaced a base that had changed on another device meanwhile, without a word (HUNT-807).
    func testTheWholeTextReplacesABaseThatChangedMeanwhileOnlyAfterAsking() async throws {
        let model = try await loadedModel()
        var untouched = BaseSourceTextEditing(openedText: model.parsedSourceText)
        var editing = untouched
        editing.text += "    limit: 5\n"
        try write("views:\n  - type: table\n    name: Changed\n", to: "Library.base")
        await model.reload()
        let changedText = try XCTUnwrap(model.parsedSourceText)
        XCTAssertTrue(changedText.contains("Changed"))

        XCTAssertEqual(untouched.finish(currentText: changedText), .nothingToSave, "Nothing was typed, so the change stays.")
        untouched.follow(changedText)
        XCTAssertEqual(untouched.text, changedText, "An edit still being saved as the sheet opened shows in it.")
        untouched.text += "    limit: 5\n"
        XCTAssertEqual(untouched.finish(currentText: changedText), .save(changedText + "    limit: 5\n"), "Nobody is asked about their own edit.")
        let typedText = editing.text
        editing.follow(changedText)
        XCTAssertEqual(editing.text, typedText)
        XCTAssertEqual(editing.finish(currentText: changedText), .changedElsewhere)
        XCTAssertTrue(editing.hasChanges, "The typed text stays in the sheet.")
        XCTAssertEqual(editing.finish(currentText: changedText), .save(editing.text))
    }

    func testAPropertyOverSeveralLinesGetsAFieldOfSeveralLines() {
        XCTAssertTrue(PropertyFieldLines.holdsSeveral("first\nsecond"))
        XCTAssertFalse(PropertyFieldLines.holdsSeveral("one line\n"), "A YAML block ends with a line break.")
        XCTAssertFalse(PropertyFieldLines.holdsSeveral(""))
    }

    // MARK: The pickers

    func testThePickersListTheVaultsFoldersAndNameEveryPropertyInWords() throws {
        let folders = BaseVaultChoices.folders(holdingNotesAt: try ["Books/Dune.md", "Books/Older/Ivanhoe.md", "Top.md"].map(VaultPath.init))
        XCTAssertEqual(folders, [BaseFolderChoice(path: "Books", noteCount: 2), BaseFolderChoice(path: "Books/Older", noteCount: 1)])

        let choices = BasePropertyCatalog.choices(noteNames: ["rating", "due"], declaredTypes: ["rating": .number, "due": .date], definition: nil)
        XCTAssertEqual(choices.first { choice in choice.property == .note("rating") }?.systemImage, PropertyType.number.systemImage)
        XCTAssertEqual(choices.first { choice in choice.property == .file("ctime") }?.title, "Created time")
        XCTAssertFalse(choices.contains { choice in choice.title.contains("note.") || choice.title.contains("file.") })

        let listed = BasePropertyCatalog.listed(choices, searchText: "", recent: [.note("due")], excluding: [.file("name")])
        XCTAssertEqual(listed.recent.map(\.property), [.note("due")])
        XCTAssertFalse(listed.sections.flatMap(\.1).contains { choice in choice.property == .file("name") })
        XCTAssertEqual(BasePropertyCatalog.listed(choices, searchText: "RAT", recent: []).sections.flatMap(\.1).map(\.property), [.note("rating")])
    }

    func testAPropertyWrittenWithOtherCapitalsIsOneChoiceWithItsType() throws {
        let definition = try BaseDefinition.parse("views:\n  - type: table\n    name: Table\n    order: [file.name, Rating]\n")
        let choices = BasePropertyCatalog.choices(noteNames: ["RATING", "rating", "due"], declaredTypes: ["rating": .number, "due": .date], definition: definition)
        XCTAssertEqual(choices.filter { choice in choice.section == .note }.map(\.property), [.note("due"), .note("Rating")], "As the base spells it.")
        XCTAssertEqual(choices.choice(of: .note("rating"))?.kind, .number, "A condition in other capitals keeps the property's type.")
        let listed = BasePropertyCatalog.listed(choices, searchText: "", recent: [.note("rating")], excluding: [.note("DUE")])
        XCTAssertEqual(listed.recent.map(\.property), [.note("Rating")])
        XCTAssertFalse(listed.sections.flatMap(\.1).contains { choice in choice.property == .note("due") })
    }

    func testAPickerOfTheViewEditorListsThePropertyItShowsThoughNoNoteHasIt() throws {
        let definition = try BaseDefinition.parse("views:\n  - type: calendar\n    name: Dates\n    startDate: note.Due\n    order: [file.name]\n")
        let chosen = BasePropertyIdentifier.note("Due")
        XCTAssertTrue(BaseViewEditorSheet.choices(availablePropertyKeys: [], definition: definition, including: chosen).contains(chosen))
        let spelledOtherwise = BaseViewEditorSheet.choices(availablePropertyKeys: ["due"], definition: definition, including: chosen)
        XCTAssertEqual(spelledOtherwise.filter { property in property.ignoringCapitals == chosen.ignoringCapitals }, [chosen])
    }
}
