/**
 * File: MyTemplatesEditSheet.swift
 * --------------------------------
 * Layer: UI
 * Description: Edit for My Templates: reorder, rename in the template's row, hide from or show in the New Notebook
 *              sheet, and delete.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 09/12/2026
 */

import SwiftUI
import GraphiteCore
import GraphiteApple

/// Edit for My Templates: drag to reorder, rename in the row, hide from or show in the New Notebook sheet,
/// and delete. Hiding keeps the template's file; Delete removes it after a question.
struct MyTemplatesEditSheet: View {
    let model: MyTemplatesModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    /// The template whose name is a field in its row.
    @State private var renamingIdentifier: MyPaperTemplateList.Template.ID?
    @State private var deleting: MyPaperTemplateList.Template?

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.templates) { template in row(template) }
                    .onMove { offsets, destination in model.move(fromOffsets: offsets, toOffset: destination) }
            }
            .navigationTitle("My Templates")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .environment(\.editMode, .constant(.active))
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .overlay {
                if model.templates.isEmpty {
                    ContentUnavailableView("No Templates", systemImage: "doc.on.doc", description: Text("Add one with Add in the New Notebook sheet."))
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
            Text("The template is deleted for good. Notebooks made from it are not changed, and neither is the file it was made from.")
        }
    }

    private func row(_ template: MyPaperTemplateList.Template) -> some View {
        let preview = model.previews[template.fileName]
        return HStack(spacing: 12) {
            NotebookPaperPicture(picture: preview?.image, pageSize: preview?.pageSize ?? CGSize(width: 595, height: 842), displayScale: displayScale)
                .frame(width: 44, height: 62)
            nameColumn(template)
            Spacer(minLength: 8)
            Button(template.isHidden ? "Show" : "Hide", systemImage: template.isHidden ? "eye" : "eye.slash") {
                model.setHidden(!template.isHidden, template: template)
            }
            .labelStyle(.iconOnly)
            .help(template.isHidden ? "Show" : "Hide")
            .buttonStyle(.borderless)
            Menu {
                Button("Rename…", systemImage: "pencil") { renamingIdentifier = template.id }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = template }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .labelStyle(.iconOnly)
            .help("More")
        }
        .task { model.requestPreview(of: template.fileName) }
        // While renamed, the field is reached on its own.
        .accessibilityElement(children: renamingIdentifier == template.id ? .contain : .combine)
        .accessibilityActions {
            Button("Rename") { renamingIdentifier = template.id }
            Button(template.isHidden ? "Show" : "Hide") { model.setHidden(!template.isHidden, template: template) }
            Button("Delete") { deleting = template }
        }
    }

    /// The template's name, a field while it is renamed, and whether it is hidden.
    private func nameColumn(_ template: MyPaperTemplateList.Template) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if renamingIdentifier == template.id {
                InPlaceNameField(initialText: template.name, problem: { typed in
                    FileNameRules.problem(with: typed.trimmingCharacters(in: .whitespacesAndNewlines), isNote: false)
                }, rename: { typed in
                    renamingIdentifier = nil
                    model.rename(template, to: typed.trimmingCharacters(in: .whitespacesAndNewlines))
                }, cancel: { renamingIdentifier = nil })
            } else {
                Text(template.name).lineLimit(2)
            }
            if template.isHidden { Text("Hidden").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var isDeleting: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { isShown in if !isShown { deleting = nil } })
    }
}
