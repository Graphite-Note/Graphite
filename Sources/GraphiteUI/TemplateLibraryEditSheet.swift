/**
 * File: TemplateLibraryEditSheet.swift
 * ------------------------------------
 * Layer: UI
 * Description: Edit for the covers or the paper of the Templates folder: rename in the template's row, move to another
 *              group, delete, and make a group; and the group chooser the save sheets share.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Edit for the covers or the paper of the Templates folder, in their groups: rename in the row, move to another group,
/// delete (as the vault's "Deleted files" setting says), and New Group. Templates are listed by name, as Files lists them.
struct TemplateLibraryEditSheet: View {
    let kind: TemplateKind
    @Bindable var model: TemplateLibraryModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    /// The template whose name is a field in its row.
    @State private var renamingPath: VaultPath?
    @State private var deleting: TemplateLibraryEntry?
    @State private var problem: MyTemplateDraftError?

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.groups(of: kind)) { group in
                    Section(group.title ?? kind.title) {
                        ForEach(group.templates) { template in row(template) }
                    }
                }
            }
            .navigationTitle(kind.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { NewTemplateGroupButton(kind: kind, model: model) { _ in } }
            }
            .overlay {
                if model.templates(of: kind).isEmpty {
                    ContentUnavailableView("No \(kind.title)", systemImage: kind.systemImage,
                                           description: Text("Add one with Add in the New Notebook sheet, or put a PDF or a picture in the Templates folder."))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleting) { template in
            Button("Delete", role: .destructive) { model.delete(template) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The file is deleted from the Templates folder as Settings › Files and Links › Deleted Files says. Notebooks made from it are not changed.")
        }
        .modifier(LinkUpdateQuestion(question: $model.linkQuestion, vaultName: "the vault") { question, answer in model.answer(question, answer) })
        .modifier(TemplateLibraryAlerts(model: model, problem: $problem))
    }

    private func row(_ template: TemplateLibraryEntry) -> some View {
        let preview = model.previews[template.path]
        return HStack(spacing: 12) {
            NotebookPaperPicture(picture: preview?.image, pageSize: preview?.pageSize ?? NotebookTemplateLibrarySection.defaultPageSize,
                                 displayScale: displayScale)
                .frame(width: 44, height: 62)
            nameField(template)
            Spacer(minLength: 8)
            Menu {
                Button("Rename…", systemImage: "pencil") { renamingPath = template.path }
                moveMenu(template)
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = template }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .labelStyle(.iconOnly)
            .help("More")
        }
        .task { model.requestPreview(of: template) }
        // While renamed, the field is reached on its own.
        .accessibilityElement(children: renamingPath == template.path ? .contain : .combine)
        .accessibilityActions {
            Button("Rename") { renamingPath = template.path }
            Button("Delete") { deleting = template }
        }
    }

    private func moveMenu(_ template: TemplateLibraryEntry) -> some View {
        Menu("Move to Group", systemImage: "folder") {
            ForEach(model.groupNames(of: kind), id: \.self) { group in
                Button(TemplateGroup.title(ofGroupNamed: group) ?? kind.title) { model.move(template, toGroup: group) }
                    .disabled(group == template.group)
            }
        }
    }

    @ViewBuilder private func nameField(_ template: TemplateLibraryEntry) -> some View {
        if renamingPath == template.path {
            InPlaceNameField(initialText: template.name, problem: { typed in
                FileNameRules.problem(with: typed.trimmingCharacters(in: .whitespacesAndNewlines), isNote: false)
            }, rename: { typed in
                if renamingPath == template.path { renamingPath = nil }
                model.rename(template, to: typed.trimmingCharacters(in: .whitespacesAndNewlines))
            }, cancel: { if renamingPath == template.path { renamingPath = nil } })
        } else {
            Text(template.name).lineLimit(2)
        }
    }

    private var isDeleting: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { isShown in if !isShown { deleting = nil } })
    }
}

/// The group a template is saved into: the top of its kind's folder or one of its folders, and New Group… to make one.
struct TemplateGroupPicker: View {
    let kind: TemplateKind
    let model: TemplateLibraryModel
    @Binding var group: String

    var body: some View {
        HStack {
            Picker("Group", selection: $group) {
                ForEach(model.groupNames(of: kind), id: \.self) { name in
                    Text(TemplateGroup.title(ofGroupNamed: name) ?? "None").tag(name)
                }
            }
            NewTemplateGroupButton(kind: kind, model: model) { madeGroup in group = madeGroup }
                .labelStyle(.iconOnly)
        }
    }
}

/// New Group…: asks for a name and makes the folder in the kind's folder of the Templates folder.
struct NewTemplateGroupButton: View {
    let kind: TemplateKind
    let model: TemplateLibraryModel
    let made: (String) -> Void
    @State private var isAsking = false
    @State private var name = ""

    var body: some View {
        Button("New Group…", systemImage: "folder.badge.plus") {
            name = ""
            isAsking = true
        }
        .alert("New Group", isPresented: $isAsking) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { if let madeGroup = await model.createGroup(named: typed, for: kind) { made(madeGroup) } }
            }
            .disabled(FileNameRules.problem(with: name.trimmingCharacters(in: .whitespacesAndNewlines), isNote: false) != nil)
        } message: {
            Text(kind == .note ? "A group is a folder in the Templates folder." : "A group is a folder in the Templates folder's \(kind.title) folder.")
        }
    }
}
