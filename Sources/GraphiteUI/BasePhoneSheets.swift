/**
 * File: BasePhoneSheets.swift
 * ---------------------------
 * Layer: UI
 * Description: Shows the sheet the phone's base bar opened (Filter, Sort, Group, Columns, View Settings, the base as
 *              text) at half the screen, so the base behind it shows each change, and the phone's in-place editing.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import SwiftUI
import GraphiteCore

struct BasePhoneSheets: ViewModifier {
    let model: BaseDocumentModel
    let controls: BasePhoneControls
    let vaultChoices: BaseVaultChoices
    let pluginViews: [String: CommunityPluginBasesViewRegistration]
    @Environment(\.accent) private var accent

    func body(content: Content) -> some View {
        #if os(iOS)
        content.sheet(item: Binding(get: { controls.openSheet }, set: { sheet in controls.openSheet = sheet })) { sheet in
            sheetContent(sheet)
                .presentationDetents(sheet == .text || sheet == .viewSettings ? [.large] : [.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .tint(accent)
        }
        #else
        content
        #endif
    }

    #if os(iOS)
    @ViewBuilder private func sheetContent(_ sheet: BaseControlSheet) -> some View {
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
    #endif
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
    func inPlaceEditing(controls: BasePhoneControls, vaultChoices: BaseVaultChoices) -> BaseInPlaceEditing {
        BaseInPlaceEditing(
            save: { [weak self] request, value in
                guard let self else { return false }
                controls.perform { await self.setProperty(request.property, of: request.path, to: value) }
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
