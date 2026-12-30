/**
 * File: BaseDocumentModelLiveEditing.swift
 * ----------------------------------------
 * Layer: UI
 * Description: Edits a base saves at once, as the phone's Filter, Sort, Group and Columns sheets make them: the view's
 *              filters, columns and sorts, what a new base shows, the file as text, and Undo.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 30/12/2026
 */

import Foundation
import GraphiteCore

extension BaseDocumentModel {
    // MARK: Undo

    /// Puts back the file the newest edit changed, as it was before. Refused, with the reason in `actionErrorMessage`,
    /// when the file changed since in another app: undoing then would lose that change.
    /// - Returns: Whether the edit was undone.
    @discardableResult
    func undoNewestEdit() async -> Bool {
        guard let step = editHistory.takeNewest() else { return false }
        do {
            switch step.file {
            case .definition:
                guard case .file(let basePath) = source else { return false }
                try await writeBack(step, to: basePath)
                await reload()
            case .note(let notePath):
                await saveOpenNote?(notePath)
                try await writeBack(step, to: notePath)
                try? await index.refresh(paths: [notePath], root: store.root) // The note is back; a late index only delays the row.
                await runQuery()
            }
            return true
        } catch {
            actionErrorMessage.report(error)
            return false
        }
    }

    private func writeBack(_ step: BaseEditStep, to path: VaultPath) async throws {
        let snapshot = try await store.read(path, maximumBytes: BaseEditHistory.maximumHeldBytes * 2)
        guard snapshot.revision == step.savedRevision, let fileText = UTF8FileText(snapshot.data) else {
            throw BaseUndoRefusal.fileChangedSinceEdit(fileName: path.name)
        }
        _ = try await store.save(fileText.encoded(step.previousText), at: path, expecting: .revision(snapshot.revision))
        didSaveFile(path)
    }

    // MARK: The selected view

    /// Applies `change` to the selected view, as the file has it at `viewPosition`, and saves at once.
    /// - Returns: Whether the base was saved.
    @discardableResult
    func editSelectedView(_ change: @escaping @Sendable (inout BaseDefinitionEditor, _ viewPosition: Int) throws -> Void) async -> Bool {
        guard let view = selectedView else { return false }
        return await editView(BaseViewTarget(view), change)
    }

    /// The same for the view a sheet was opened on, which may no longer be the one shown when the sheet's last text is saved.
    func editView(_ target: BaseViewTarget, _ change: @escaping @Sendable (inout BaseDefinitionEditor, _ viewPosition: Int) throws -> Void) async -> Bool {
        let viewPosition = target.position
        return await editDefinition(target: target) { editor in try change(&editor, viewPosition) } != nil
    }

    /// The view `target` names, nil once it is gone; the view shown when no target is given.
    func targetedView(_ target: BaseViewTarget?) -> BaseView? {
        guard let target else { return selectedView }
        return views.first(where: target.matches)
    }

    /// The filters of `scope` as the builder shows them, of the view shown or of `target`; nil when the file holds filters
    /// the builder cannot read whole.
    func filterGroup(scope: BaseFilterScopeChoice, of target: BaseViewTarget? = nil) -> BaseFilterGroup? {
        switch scope {
        case .thisView:
            guard let view = targetedView(target), !view.hasUnreadableFilters else { return nil }
            return BaseFilterGroup(view.filters)
        case .everyView:
            guard let definition, !definition.hasUnreadableFilters else { return nil }
            return BaseFilterGroup(definition.filters)
        }
    }

    /// Whether the builder's filters mean something other than the file's filters for `scope`, so the Filter sheet saves
    /// them; filters read from the file and not changed never are.
    func filtersDiffer(_ group: BaseFilterGroup, scope: BaseFilterScopeChoice, of target: BaseViewTarget? = nil) -> Bool {
        group.withoutUnfinishedConditions.filterOrNil != filterGroup(scope: scope, of: target)?.filterOrNil
    }

    /// Writes the builder's filters for `scope`, leaving out conditions still waiting for a value.
    @discardableResult
    func setFilters(_ group: BaseFilterGroup, scope: BaseFilterScopeChoice, of target: BaseViewTarget? = nil) async -> Bool {
        let filter = group.withoutUnfinishedConditions.filterOrNil
        switch scope {
        case .thisView:
            guard let view = targetedView(target) else { return false }
            return await editView(BaseViewTarget(view)) { editor, viewPosition in try editor.setFilter(filter, scope: .view(viewPosition)) }
        case .everyView:
            return await editDefinition { editor in try editor.setFilter(filter, scope: .everyView) } != nil
        }
    }

    /// Saves text typed as the whole `.base` file, once it reads as a base.
    /// - Returns: Nil when saved, or why it was not.
    func replaceSourceText(_ newText: String) async -> String? {
        do { _ = try BaseDefinition.parse(newText) } catch {
            var problem: String?
            problem.report(error)
            return problem
        }
        let isSaved = await editDefinition { editor in
            editor = try BaseDefinitionEditor(yaml: newText)
            return true
        } ?? false
        return !isSaved ? takeActionErrorMessage(otherwise: "The base was not saved.") : nil
    }

    // MARK: The view menu

    /// Renames the shown view and keeps it shown under its new name. A name another view of the base has is refused,
    /// as a link to a view (`Books.base#Gallery`) names one view.
    /// - Returns: Nil when renamed or unchanged, or why the base was not saved.
    func renameSelectedView(to newName: String) async -> String? {
        let trimmedName = newName.trimmingCharacters(in: .whitespaces)
        guard let view = selectedView, !trimmedName.isEmpty, trimmedName != view.name else { return nil }
        guard !views.contains(where: { otherView in otherView.name == trimmedName }) else { return "Another view is called “\(trimmedName)”." }
        let viewPosition = view.id
        let isSaved = await editDefinition(target: BaseViewTarget(view), selectingViewNamed: trimmedName) { editor in
            try editor.setName(trimmedName, forViewAt: viewPosition)
            return true
        } ?? false
        return isSaved ? nil : takeActionErrorMessage(otherwise: "The base was not saved.")
    }

    // MARK: A new base

    /// Whether the base still shows every file of the vault as a new base does, and can be set up from here.
    var isUnconfiguredNewBase: Bool {
        guard canEditDefinition, let definition else { return false }
        return BaseStarterChoice.isUnconfigured(definition)
    }

    /// Writes what a new base shows (the filter for every view) and a first table of the properties those notes share.
    @discardableResult
    func applyStarterChoice(_ choice: BaseStarterChoice) async -> Bool {
        let columns: [BasePropertyIdentifier]
        do {
            columns = choice.firstColumns(records: try await recordsMatching(choice.filter))
        } catch {
            columns = [.file("name")] // Without the notes' properties the table still shows their names.
        }
        let filter = choice.filter
        return await editDefinition { editor in
            try editor.setFilter(filter, scope: .everyView)
            try editor.setOrder(columns, forViewAt: 0)
            return true
        } ?? false
    }

    /// At most this many matching notes are read to choose the first table's columns.
    private static let maximumRecordsReadForFirstColumns = 2_000

    private func recordsMatching(_ filter: BaseFilter) async throws -> [BaseFileRecord] {
        let environment = BaseEvaluationEnvironment(now: .now, calendar: BaseDateFormatting.displayCalendar, declaredTypes: declaredTypes)
        return try await vaultLookup.records(passing: filter, environment: environment, contextPath: contextPath,
                                             limit: Self.maximumRecordsReadForFirstColumns)
    }
}

/// Why Undo left a file as it is.
enum BaseUndoRefusal: Error, LocalizedError {
    case fileChangedSinceEdit(fileName: String)

    var errorDescription: String? {
        switch self {
        case .fileChangedSinceEdit(let fileName): "“\(fileName)” changed in another window or app since this edit, so it was left as it is."
        }
    }
}

/// Which filters the Filter sheet edits.
enum BaseFilterScopeChoice: String, CaseIterable, Hashable {
    case thisView, everyView

    var title: String {
        switch self {
        case .thisView: "This View"
        case .everyView: "Every View"
        }
    }
}

extension BaseFilterGroup {
    /// The group without conditions that still need a value, so adding a condition does not filter everything out
    /// before its value is chosen.
    var withoutUnfinishedConditions: BaseFilterGroup {
        BaseFilterGroup(mode: mode, items: items.compactMap { item in
            switch item {
            case .condition(let condition): condition.isFinished ? item : nil
            case .expression: item
            case .group(let group): .group(group.withoutUnfinishedConditions)
            }
        })
    }
}

extension BaseFilterCondition {
    /// Whether the condition has what it compares with. Only a condition added in the builder and given no value yet
    /// has none: one read from the file always has its value, even empty text (`status == ""`), and is written back.
    var isFinished: Bool {
        !filterOperator.needsValue || value != .none
    }
}
