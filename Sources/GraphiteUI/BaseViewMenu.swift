/**
 * File: BaseViewMenu.swift
 * ------------------------
 * Layer: UI
 * Description: The entries of a base's view menu, shared by the iPhone's bar and the iPad's and the Mac's toolbar:
 *              the views with the shown one checked, New View's layouts with their symbols, and Rename View in place.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// The base's views as a menu's choices, the one shown checked.
struct BaseViewChoices: View {
    let model: BaseDocumentModel
    /// The symbol of a view's type: a plugin's view shows the one it registered.
    var symbol: (BaseViewType) -> String = { type in type.systemImage }

    var body: some View {
        Picker("View", selection: Binding(get: { model.selectedViewIndex }, set: { viewIndex in
            Task { await model.selectView(viewIndex) }
        })) {
            ForEach(Array(model.views.enumerated()), id: \.element.id) { viewIndex, view in
                MenuItemLabel(title: view.name, systemImage: symbol(view.type)).tag(viewIndex)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// The layouts New View offers, each with its symbol, then the views community plugins that are on registered.
struct BaseNewViewEntries: View {
    let model: BaseDocumentModel
    let pluginViews: [CommunityPluginBasesViewRegistration]
    /// Runs an edit of the base; the phone queues it behind its other edits.
    let perform: (@escaping @MainActor () async -> Void) -> Void

    static let builtInTypes: [BaseViewType] = [.table, .cards, .list, .kanban, .map, .calendar]

    var body: some View {
        ForEach(Self.builtInTypes, id: \.rawValue) { type in
            Button(type.defaultViewName, menuSymbol: type.systemImage) { perform { [model] in await model.addView(type: type) } }
        }
        ForEach(pluginViews, id: \.viewType) { registration in
            Button(registration.name, menuSymbol: registration.systemImage) {
                perform { [model] in await model.addView(type: BaseViewType(rawValue: registration.viewType), named: registration.name) }
            }
        }
    }
}

/// The view menu of the iPad's and the Mac's toolbar: the views, the shown one checked, then Rename View…, New View ›,
/// Duplicate View and Delete View….
struct BaseViewMenuEntries: View {
    let model: BaseDocumentModel
    let canEdit: Bool
    let pluginViews: [CommunityPluginBasesViewRegistration]
    let symbol: (BaseViewType) -> String
    let renameView: () -> Void
    let deleteView: () -> Void

    var body: some View {
        BaseViewChoices(model: model, symbol: symbol)
        if canEdit {
            Divider()
            Button("Rename View…", menuSymbol: "pencil", action: renameView)
            Menu("New View", menuSymbol: "plus") {
                BaseNewViewEntries(model: model, pluginViews: pluginViews) { edit in Task { await edit() } }
            }
            Button("Duplicate View", menuSymbol: "plus.square.on.square") { Task { await model.duplicateSelectedView() } }
            Button("Delete View…", menuSymbol: "trash", role: .destructive, action: deleteView)
                .disabled(model.views.count < 2)
        }
    }
}

/// Renames the shown view in a small popover under the view's name, rather than in the view editor.
struct BaseViewRenamePopover: View {
    let model: BaseDocumentModel
    @Binding var isPresented: Bool
    @State private var name = ""
    @State private var failureMessage: String?
    @FocusState private var isNameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rename View").font(.headline)
            TextField("Name", text: $name, prompt: Text(model.selectedView?.name ?? "Name"))
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
                .onSubmit(rename)
                .frame(minWidth: 240)
            if let failureMessage { Text(failureMessage).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Rename", action: rename)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty)
            }
        }
        .laidOutAsAPanel()
        .padding()
        .presentationCompactAdaptation(.popover)
        .onAppear {
            name = model.selectedView?.name ?? ""
            isNameFocused = true
        }
    }

    private func rename() {
        guard !trimmedName.isEmpty else { return }
        let newName = trimmedName
        Task {
            if let message = await model.renameSelectedView(to: newName) { failureMessage = message } else { isPresented = false }
        }
    }
}
