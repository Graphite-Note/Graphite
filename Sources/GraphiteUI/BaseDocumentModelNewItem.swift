/**
 * File: BaseDocumentModelNewItem.swift
 * ------------------------------------
 * Layer: UI
 * Description: New in a base view: makes a note in the base's folder with the values the view's filters imply and the
 *              body of the base's template, and opens it; on a map, New Note Here adds the place in the property the
 *              map reads.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension BaseDocumentModel {
    /// Templates are small notes; a larger file is not read as one.
    private static let maximumTemplateBytes = 1_048_576

    /// Makes the note New in the selected view makes (`Docs/Bases-relations-todo.md`, section 3): named `name` (made
    /// unique in its folder), in the folder and with the properties `BaseNewItemPlanner` and `BaseNewItemNote` decide,
    /// and in a Kanban column with that column's value. Reports a failure in `actionErrorMessage`.
    /// - Parameter groupKey: The Kanban column the note is made in, nil for New in the toolbar.
    /// - Parameter place: Where New Note Here was asked for on a map, written into the property the map reads.
    /// - Returns: The new note, or nil when none was made.
    @discardableResult
    func createNewItem(named name: String, inGroup groupKey: BaseCellValue? = nil, placedAt place: BaseCoordinate? = nil,
                       services: BaseNoteServices) async -> VaultPath? {
        guard let definition, let view = selectedView else { return nil }
        do {
            let request = try await newItemRequest(definition: definition, view: view, groupKey: groupKey, services: services)
            let path = try await store.uniquePath(directory: request.folder, stem: Self.noteStem(name), extension: "md")
            var linkTexts: [VaultPath: String] = [:]
            for linkedPath in request.plan.linkedPaths where linkTexts[linkedPath] == nil {
                linkTexts[linkedPath] = await services.linkTarget(linkedPath, path)
            }
            let namedLinks = linkTexts
            let filledTemplate = request.templateText.map { text in services.fillTemplate(text, path.stem) }
            let declaredTypes = declaredTypes
            let calendar = BaseDateFormatting.displayCalendar
            let plan = request.plan
            let groupProperty = request.groupProperty
            let placeProperty = place.map { place in Self.placeProperty(place, of: view, declaredTypes: declaredTypes) }
            let noteText = try await Task.detached(priority: .userInitiated) {
                let linkText: (VaultPath) -> String = { linked in namedLinks[linked] ?? linked.stem }
                var properties = plan.properties.map { property in
                    NoteProperty(key: property.name, value: BaseNewItemNote.propertyValue(property.value, linkText: linkText, calendar: calendar))
                }
                // The group's value, then the place, replace a property of the same name.
                for added in [groupProperty, placeProperty].compactMap({ property in property }) {
                    properties.removeAll { property in property.key.caseInsensitiveCompare(added.key) == .orderedSame }
                    properties.append(added)
                }
                return try BaseNewItemNote.text(template: filledTemplate, properties: properties, declaredTypes: declaredTypes)
            }.value
            try await store.createDirectory(path.parent)
            _ = try await store.save(Data(noteText.utf8), at: path, expecting: .absent)
            services.showNewNote(path)
            return path
        } catch {
            actionErrorMessage.report(error)
            return nil
        }
    }

    /// New Note Here on a map: makes the note New makes, with the place, and opens it.
    /// - Returns: Nil, or why the note was not made.
    func createNote(named name: String, placedAt place: BaseCoordinate, services: BaseNoteServices) async -> String? {
        actionErrorMessage = nil
        guard await createNewItem(named: name, placedAt: place, services: services) == nil else { return nil }
        return actionErrorMessage ?? "The note could not be made."
    }

    /// The place as the map view reads it: in its `coordinates` property when that is a note property, else in
    /// `coordinates`, the property the Maps plugin reads by default; a list of two numbers unless the vault types it as text.
    nonisolated static func placeProperty(_ place: BaseCoordinate, of view: BaseView, declaredTypes: [String: PropertyType]) -> NoteProperty {
        let name: String
        if case .note(let propertyName)? = view.map.coordinatesProperty { name = propertyName } else { name = PlacedNote.defaultPropertyNames[0] }
        let declaredType = declaredTypes.first { entry in entry.key.caseInsensitiveCompare(name) == .orderedSame }?.value
        return NoteProperty(key: name, value: NotePlaceEditing.value(for: place, replacing: nil, declaredType: declaredType))
    }

    /// Whether New can make a note here: a view is shown and the vault offers the services New needs.
    func canCreateNewItem(services: BaseNoteServices?) -> Bool {
        services != nil && selectedView != nil && definition != nil
    }

    /// A name as a file's stem: the typed name without characters a file name cannot hold, "Untitled" when empty.
    nonisolated static func noteStem(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = cleaned.hasSuffix(".md") ? String(cleaned.dropLast(3)) : cleaned
        return stem.isEmpty ? BaseNewItemNote.untitledName : stem
    }

    /// What the note New makes needs before it is named: the plan, the folder, the template and a column's value.
    struct NewItemRequest: Sendable {
        let plan: BaseNewItemPlan
        let folder: VaultPath
        let templateText: String?
        let groupProperty: NoteProperty?
    }

    func newItemRequest(definition: BaseDefinition, view: BaseView, groupKey: BaseCellValue?,
                                services: BaseNoteServices) async throws -> NewItemRequest {
        let templatePath = try await newItemTemplatePath(definition)
        let newItemFolder = try await resolvedNewItemFolder(definition)
        var templateText: String?
        if let templatePath { templateText = try await readTemplate(templatePath) }
        let vaultTypes = await services.vaultPropertyTypes()
        let declaredTypes = declaredTypes
        let listNames = Set(vaultTypes.merging(declaredTypes) { _, declared in declared }.filter { entry in BaseNoteServices.isList(entry.value) }
            .map { entry in entry.key.lowercased() })
        let contextPath = contextPath
        let viewIndex = selectedViewIndex
        let environment = BaseEvaluationEnvironment(now: .now, calendar: BaseDateFormatting.displayCalendar, declaredTypes: declaredTypes)
        let provisionalFolder = BaseNewItemNote.folder(newItemFolder: newItemFolder, filterFolder: nil, templatePath: nil,
                                                       newNoteLocation: services.newNoteLocation, currentFile: contextPath)
        let plan = try await evaluatingWithIndexRecords { indexedRecord, provider in
            let thisRecord = indexedRecord ?? BaseFileRecord(path: contextPath, size: 0, createdDate: environment.now, modifiedDate: environment.now)
            let newNote = BaseFileRecord(path: try provisionalFolder.appending(BaseNewItemNote.untitledName + ".md"), size: 0,
                                         createdDate: environment.now, modifiedDate: environment.now)
            let evaluator = BaseEvaluator(formulas: definition.formulas, environment: environment, thisRecord: thisRecord, knownRecords: [newNote],
                                          provider: provider)
            return BaseNewItemPlanner.plan(definition: definition, viewIndex: viewIndex, evaluator: evaluator, newNote: newNote,
                                           isListProperty: { name in listNames.contains(name.lowercased()) })
        }
        let folder = BaseNewItemNote.folder(newItemFolder: newItemFolder, filterFolder: plan.filterFolder, templatePath: templatePath,
                                            newNoteLocation: services.newNoteLocation, currentFile: contextPath)
        let column = Self.column(groupKey, groupedBy: view.groupBy)
        return NewItemRequest(plan: plan, folder: column.folder ?? folder, templateText: templateText, groupProperty: column.property)
    }

    /// What a Kanban column gives its new note, as Obsidian's New in a column: the grouped property's value, or for a
    /// board grouped by folder, the column's folder.
    private nonisolated static func column(_ groupKey: BaseCellValue?, groupedBy groupBy: BaseSortKey?) -> (property: NoteProperty?, folder: VaultPath?) {
        guard let groupKey, let groupBy else { return (nil, nil) }
        switch groupBy.property {
        case .note(let name):
            return (propertyValue(forGroupKey: groupKey).map { value in
                NoteProperty(key: name, value: value, typedItemPositions: typedItemPositions(ofGroupKey: groupKey))
            }, nil)
        case .file("folder"):
            guard case .value(.string(let folderText)) = groupKey else { return (nil, nil) }
            return (nil, try? VaultPath(folderText)) // A key no folder path can be: the base's folder.
        case .file, .formula:
            return (nil, nil)
        }
    }

    /// Where the numbers and checkboxes of a list's column are, which would be written as text: the card then left the
    /// column it was dropped on for one of its own. Nil for a column without any, and without a text that looks like one.
    nonisolated static func typedItemPositions(ofGroupKey groupKey: BaseCellValue) -> Set<Int>? {
        guard case .value(.list(let elements)) = groupKey else { return nil }
        var positions: Set<Int> = [], hasTextLikeOne = false
        for (position, element) in elements.enumerated() {
            if case .number(let number) = element, number.isFinite { positions.insert(position) }
            if case .boolean = element { positions.insert(position) }
            if case .string(let text) = element, NoteProperties.isNumberOrCheckbox(text) { hasTextLikeOne = true }
        }
        return positions.isEmpty && !hasTextLikeOne ? nil : positions
    }

    /// The template the base names: by its vault path as Obsidian finds it, else from the vault root the base was
    /// written from (`BaseNewItemPathCandidates`); each path without `.md` is also tried with it.
    private func newItemTemplatePath(_ definition: BaseDefinition) async throws -> VaultPath? {
        guard let written = definition.newItemTemplate else { return nil }
        for candidate in try await pathCandidates(written: written) {
            let withExtension = try? VaultPath(candidate.rawValue + ".md") // Always valid: a vault path with a suffix.
            for path in [candidate, withExtension].compactMap({ path in path }) where try await store.regularFileExists(path) { return path }
        }
        throw BaseNewItemError.missingTemplate(written)
    }

    /// The folder the base names for new notes: its vault path when a folder is there, else the first folder found
    /// from the vault root the base was written from (`BaseNewItemPathCandidates`), else the path as written, which
    /// New then makes.
    private func resolvedNewItemFolder(_ definition: BaseDefinition) async throws -> String? {
        guard let written = definition.newItemFolder else { return nil }
        for candidate in try await pathCandidates(written: written) {
            guard try await store.fileExists(candidate) else { continue }
            if try await !store.regularFileExists(candidate) { return candidate.rawValue }
        }
        return written
    }

    /// The paths `written` can mean here. When its first folder is in this vault it was written from this root, so what is
    /// missing is missing: a folder with the same last name elsewhere does not take the new notes.
    private func pathCandidates(written: String) async throws -> [VaultPath] {
        let folderNames = BaseEvaluator.normalizedFolderPath(written).split(separator: "/")
        var isWrittenFromThisRoot = false
        if folderNames.count > 1, let firstFolder = try? VaultPath(String(folderNames[0])) { // A name no file can have: not in this vault.
            isWrittenFromThisRoot = try await store.fileExists(firstFolder)
        }
        return BaseNewItemPathCandidates.candidates(written: written, baseFile: baseFilePath, isWrittenFromThisRoot: isWrittenFromThisRoot,
                                                     foldersAboveRoot: store.root.pathComponents)
    }

    /// The `.base` file, or the note whose code block holds the base: where the base's own paths were written from.
    private var baseFilePath: VaultPath {
        if case .file(let path) = source { return path }
        return contextPath
    }

    private func readTemplate(_ path: VaultPath) async throws -> String {
        let snapshot = try await store.read(path, maximumBytes: Self.maximumTemplateBytes)
        guard let text = UTF8FileText(snapshot.data)?.text else { throw BaseNewItemError.templateIsNotText(path.rawValue) }
        return text
    }
}
