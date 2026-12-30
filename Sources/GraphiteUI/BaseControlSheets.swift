/**
 * File: BaseControlSheets.swift
 * -----------------------------
 * Layer: UI
 * Description: Shows the sheet the base bar opened (on the phone Filter, Sort, Group and Columns at half the screen, so
 *              the base behind it shows each change; everywhere View Settings and the base as text), and the phone's
 *              in-place editing.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

struct BaseControlSheets: ViewModifier {
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    let pluginViews: [String: CommunityPluginBasesViewRegistration]
    /// The iPad and the Mac show Filter, Sort, Group and Columns in popovers under their buttons (`BaseControlRow`), so
    /// only the base as text and View Settings come here as sheets.
    let showsBarPiecesInPopovers: Bool
    @Environment(\.accent) private var accent

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { controls.openSheet.flatMap { sheet in showsBarPiecesInPopovers && sheet.isPieceOfTheBar ? nil : sheet } },
                                    set: { sheet in controls.openSheet = sheet })) { sheet in
            BaseControlPanel(sheet: sheet, model: model, controls: controls, vaultChoices: vaultChoices, pluginViews: pluginViews)
            #if os(iOS)
                .presentationDetents(sheet == .text || sheet == .viewSettings ? [.large] : [.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            #endif
                .tint(accent)
                .laidOutAsAPanel()
        }
    }
}

/// The contents of one piece of the base bar, in a sheet or a popover.
struct BaseControlPanel: View {
    let sheet: BaseControlSheet
    let model: BaseDocumentModel
    let controls: BaseControls
    let vaultChoices: BaseVaultChoices
    let pluginViews: [String: CommunityPluginBasesViewRegistration]

    var body: some View {
        switch sheet {
        case .filter: BaseFilterSheet(model: model, controls: controls, vaultChoices: vaultChoices)
        case .sort: BaseSortSheet(model: model, controls: controls, vaultChoices: vaultChoices)
        case .group: BaseGroupSheet(model: model, controls: controls, vaultChoices: vaultChoices)
        case .columns: BaseColumnsSheet(model: model, controls: controls, vaultChoices: vaultChoices)
        case .text: BaseSourceTextSheet(model: model, controls: controls)
        case .viewSettings:
            if let definition = model.definition, let view = model.selectedView, let viewIndex = model.views.firstIndex(of: view) {
                BaseViewEditorSheet(definition: definition, viewIndex: viewIndex, availablePropertyKeys: model.availablePropertyKeys,
                                    pluginViews: pluginViews, saveEdit: { [model] draft, original, viewPosition in
                                        await model.saveViewDraft(draft, original: original, viewPosition: viewPosition)
                                    }, showsOnlyLayout: true)
            }
        }
    }
}

extension BaseDocumentModel {
    /// Saves the view editor's draft into the view at `viewPosition` of the file's `views` list, refused when the file no
    /// longer has that view there, so the draft never lands on another view.
    /// - Returns: Nil when saved, or why the base was not.
    func saveViewDraft(_ draft: BaseViewDraft, original: BaseViewDraft, viewPosition: Int) async -> String? {
        let target = BaseViewTarget(position: viewPosition, name: original.name)
        let newViewName = draft.name.trimmingCharacters(in: .whitespaces)
        let isSaved = await editDefinition(target: target, selectingViewNamed: newViewName) { editor in
            try draft.apply(to: &editor, original: original, viewPosition: viewPosition)
            return true
        } ?? false
        return isSaved ? nil : takeActionErrorMessage(otherwise: "The base was not saved.")
    }

    /// What the phone's base edits in place: the save (with its haptic once saved), the value as the note writes it, and
    /// the vault's values for the property.
    func inPlaceEditing(controls: BaseControls, vaultChoices: BaseVaultChoices) -> BaseInPlaceEditing {
        BaseInPlaceEditing(
            save: { [weak self] request, value in
                guard let self else { return false }
                controls.perform { await self.setProperty(request.property, of: request.path, to: value, editedFrom: request.editedFrom) }
                await controls.finishPendingEdits()
                return true
            },
            writtenNode: { [weak self] request in await self?.writtenPropertyNode(request.property, of: request.path) },
            valueChoices: vaultChoices.values)
    }

    /// The properties and the folder the note New makes would get, in words, for the New sheet; empty when unknown.
    func newItemPreview(services: BaseNoteServices) async -> [String] {
        guard let definition, let view = selectedView,
              let request = try? await newItemRequest(definition: definition, view: view, groupKey: nil, services: services) // Create says why.
        else { return [] }
        let folder = request.folder.rawValue.isEmpty ? "In the vault's top folder" : "In " + request.folder.rawValue
        let properties = request.plan.properties.map { property in
            let value = BaseNewItemNote.propertyValue(property.value, linkText: { path in path.stem }, calendar: BaseDateFormatting.displayCalendar)
            let valueText = value.displayText
            return property.name + ": " + (valueText.isEmpty ? "empty" : valueText)
        }
        return [folder] + properties
    }
}
