/**
 * File: BaseSharedControlsTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The base controls the iPhone, the iPad and the Mac share: the starter's words for each step, a new
 *              view shown at once, a base that never lists its own file, the view menu's rename, the filter that
 *              left nothing, the New Note popover's words and the cards' pictures and properties.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseSharedControlsTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!
    /// The reloads the vault's own change ran after a save, as the app's content version runs them.
    private var vaultReloads: [Task<Void, Never>] = []

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "BaseSharedControls", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        vaultReloads = []
        try write("---\nauthor: Ann\nrating: 4\nstatus: reading\n---\nText", to: "Books/Dune.md")
        try write("---\nauthor: Bob\nrating: 5\n---\nText", to: "Books/Emma.md")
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

    /// A model whose saves reload it again from outside, as the app's vault change does after every save.
    private func loadedModel(base: String = "Library.base") async throws -> BaseDocumentModel {
        _ = try await index.reconcile(root: vault)
        let path = try VaultPath(base)
        var reloadAfterSave: (VaultPath) -> Void = { _ in }
        let model = BaseDocumentModel(source: .file(path), contextPath: path, store: store, index: index, didSaveFile: { savedPath in
            reloadAfterSave(savedPath)
        })
        reloadAfterSave = { [weak model, weak self] _ in
            self?.vaultReloads.append(Task { @MainActor in await model?.reload() })
        }
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        return model
    }

    private func finishVaultReloads() async {
        for reload in vaultReloads { await reload.value }
    }

    private func rowNames(_ model: BaseDocumentModel) -> [String] {
        (model.result?.rows.map(\.path.name) ?? []).sorted()
    }

    // MARK: The starter

    func testEachStarterStepSaysWhatItsChoiceShows() {
        let steps: [BaseStarterStep?] = [nil, .folder, .tag, .property]
        let subheadings = steps.map(BaseStarterStep.subheading(of:))
        XCTAssertEqual(Set(subheadings).count, steps.count, "Each step has its own line.")
        XCTAssertTrue(BaseStarterStep.subheading(of: .folder).contains("subfolders"))
        XCTAssertFalse(BaseStarterStep.subheading(of: .tag).contains("subfolders"))
        XCTAssertFalse(BaseStarterStep.subheading(of: .property).contains("subfolders"))
        XCTAssertEqual(BaseStarterStep.heading(of: .tag), "Which tag?")
    }

    // MARK: Views

    func testANewViewIsShownAtOnceThoughTheVaultReloadsTheBaseAfterTheSave() async throws {
        let model = try await loadedModel()
        await model.addView(type: .cards)
        await finishVaultReloads()
        XCTAssertEqual(model.views.map(\.name), ["Table", "Cards"])
        XCTAssertEqual(model.selectedView?.name, "Cards")
        XCTAssertEqual(model.result?.view.type, .cards)

        await model.duplicateSelectedView()
        await finishVaultReloads()
        XCTAssertEqual(model.selectedView?.name, "Cards copy")
    }

    func testRenamingTheShownViewKeepsItShownAndRefusesANameAnotherViewHas() async throws {
        let model = try await loadedModel()
        await model.addView(type: .list)
        await finishVaultReloads()
        let renameOutcome = await model.renameSelectedView(to: "  Reading list ")
        await finishVaultReloads()
        XCTAssertNil(renameOutcome)
        XCTAssertEqual(model.views.map(\.name), ["Table", "Reading list"])
        XCTAssertEqual(model.selectedView?.name, "Reading list")

        let refusal = await model.renameSelectedView(to: "Table")
        XCTAssertEqual(refusal, "Another view is called “Table”.")
        XCTAssertEqual(model.views.map(\.name), ["Table", "Reading list"])
    }

    func testEditingTheSecondOfTwoViewsWithOneNameKeepsItShown() async throws {
        try write("views:\n  - type: table\n    name: Books\n  - type: cards\n    name: Books\n    unknownKey: kept\n", to: "Library.base")
        let model = try await loadedModel()
        await model.selectView(1)
        let shownView = try XCTUnwrap(model.selectedView)
        let original = BaseViewDraft(view: shownView)
        var draft = original
        draft.hasLimit = true
        draft.limit = 2
        let refusal = await model.saveViewDraft(draft, original: original, viewPosition: shownView.id)
        await finishVaultReloads()
        XCTAssertNil(refusal)
        XCTAssertEqual(model.selectedView?.type, .cards, "The view that was edited stays shown, not the first of its name.")
        XCTAssertEqual(model.result?.view.type, .cards)
        XCTAssertEqual(model.views.map(\.limit), [nil, 2])
        XCTAssertTrue(try String(contentsOf: vault.appendingPathComponent("Library.base"), encoding: .utf8).contains("unknownKey: kept"))
    }

    func testANewViewDoesNotTakeTheColumnSortOfTheViewShownBefore() async throws {
        let model = try await loadedModel()
        await model.setSort(on: .note("author"), direction: .descending)
        await model.duplicateSelectedView()
        await finishVaultReloads()
        XCTAssertEqual(model.selectedView?.name, "Table copy")
        XCTAssertNil(model.sortOverride, "The sort by a column title belongs to the view it was made in.")
    }

    // MARK: A new base

    func testABaseNeverListsItsOwnFileAndTheStarterLeavesPicturesOut() async throws {
        let model = try await loadedModel()
        XCTAssertTrue(model.isUnconfiguredNewBase)
        XCTAssertEqual(rowNames(model), ["Dune.md", "Emma.md", "Soup.md", "cover.png"])
        let applied = await model.applyStarterChoice(.everyNote)
        await finishVaultReloads()
        XCTAssertTrue(applied)
        XCTAssertEqual(rowNames(model), ["Dune.md", "Emma.md", "Soup.md"])
    }

    // MARK: Filters

    func testAViewThatShowsNothingNamesTheFilterThatLeftNothing() async throws {
        try write("filters:\n  and:\n    - file.ext == \"md\"\nviews:\n  - type: table\n    name: Signals\n    filters:\n      and:\n"
                  + "        - author != \"\"\n        - author == \"Signals\"\n", to: "Courses.base")
        let model = try await loadedModel(base: "Courses.base")
        XCTAssertEqual(model.result?.rows.count, 0)
        let emptyingFilter = await model.filterLeavingNothing()
        XCTAssertEqual(emptyingFilter?.text, #"author == "Signals""#)
        XCTAssertEqual(emptyingFilter?.scope, .thisView)
        XCTAssertEqual(BaseFilterStep.steps(everyView: .and([.expression("a"), .expression("b")]), thisView: .or([.expression("c")])).map(\.text),
                       ["a", "b", "any of 1 filters"])
    }

    func testATypedFilterIsCompletedWithPropertyNamesThenTheirValues() {
        XCTAssertEqual(BaseFilterExpressionCompletion.completion(for: "sta"), .propertyName(typedPrefix: "sta"))
        XCTAssertEqual(BaseFilterExpressionCompletion.completion(for: "rating > 3 && aut"), .propertyName(typedPrefix: "aut"))
        XCTAssertEqual(BaseFilterExpressionCompletion.completion(for: "course == "), .value(propertyName: "course", typedPrefix: ""))
        XCTAssertEqual(BaseFilterExpressionCompletion.completion(for: #"note.course == "Sig"#), .value(propertyName: "course", typedPrefix: "Sig"))
        XCTAssertNil(BaseFilterExpressionCompletion.completion(for: #"status == "done""#))

        let names = BaseFilterExpressionCompletion.propertyName(typedPrefix: "s")
        XCTAssertEqual(names.suggestions(from: ["status", "author", "series"]), ["status", "series"])
        XCTAssertEqual(names.applying(names.insertedText(for: "due date"), to: "rating > 3 && s"), #"rating > 3 && note["due date"]"#)

        let values = BaseFilterExpressionCompletion.value(propertyName: "course", typedPrefix: "sig")
        XCTAssertEqual(values.suggestions(from: ["Signals and Systems", "Algebra"]), ["Signals and Systems"])
        XCTAssertEqual(values.applying("Signals and Systems", to: #"course == "sig"#), #"course == "Signals and Systems""#)
        XCTAssertEqual(BaseFilterExpressionCompletion.value(propertyName: "course", typedPrefix: "").applying("A \"B\"", to: "course =="),
                       #"course == "A \"B\"""#)
    }

    // MARK: New and cards

    func testNewNamesTheFolderAndEachValueTheNoteGets() async throws {
        try write("filters:\n  and:\n    - file.inFolder(\"Books\")\n    - status == \"reading\"\nviews:\n  - type: table\n    name: Reading\n",
                  to: "Reading.base")
        let model = try await loadedModel(base: "Reading.base")
        let services = BaseNoteServices(linkTarget: { path, _ in path.stem }, searchNotes: { _, _ in [] }, fillTemplate: { text, _ in text },
                                        newNoteLocation: .vaultFolder, vaultPropertyTypes: { [:] }, showNewNote: { _ in })
        let preview = await model.newItemPreview(services: services)
        XCTAssertEqual(preview, ["In Books", "status: reading"])
    }

    func testACardsViewShowsAPicturesFileAndTheShownViewsProperties() async throws {
        let model = try await loadedModel()
        let applied = await model.applyStarterChoice(.folder("Books"))
        await finishVaultReloads()
        XCTAssertTrue(applied)
        // The picture is not a note, so every file of the folder is shown again to see its card.
        try write("filters:\n  and:\n    - file.inFolder(\"Books\")\nviews:\n  - type: table\n    name: Table\n    order:\n      - file.name\n"
                  + "      - author\n", to: "Library.base")
        await model.reload()
        await model.addView(type: .cards)
        await finishVaultReloads()
        XCTAssertEqual(model.selectedView?.type, .cards)
        XCTAssertEqual(model.selectedView?.order, [.file("name"), .note("author")])
        let rows = model.result?.rows ?? []
        let pictureRow = try XCTUnwrap(rows.first { row in row.path.name == "cover.png" })
        XCTAssertEqual(pictureRow.presentation.coverImage, .vaultFile(try VaultPath("Books/cover.png")))
        XCTAssertNil(rows.first { row in row.path.name == "Dune.md" }?.presentation.coverImage)
        XCTAssertEqual(model.result?.columns.map(\.property), [.file("name"), .note("author")])
    }
}
