/**
 * File: NotebookTemplateLibrarySection.swift
 * ------------------------------------------
 * Layer: UI
 * Description: The covers or the paper of the vault's Templates folder in the New Notebook sheet, a picture per template
 *              in the folder's groups: a tap chooses one, Add saves a PDF page or a picture there, Edit renames, moves and
 *              deletes them.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 22/12/2026
 */

import SwiftUI
import PhotosUI
import GraphiteCore
import GraphiteApple

/// The covers or the paper of the vault's Templates folder in the New Notebook sheet, beside the built-in ones: a
/// picture per template under its group's name. A tap chooses one; Add keeps a page of a PDF or a picture there; Edit
/// renames, moves to another group and deletes them.
struct NotebookTemplateLibrarySection: View {
    let kind: TemplateKind
    let model: TemplateLibraryModel
    /// The template chosen in the sheet, when it is one of this kind.
    let chosenPath: VaultPath?
    let choose: (TemplateLibraryEntry) -> Void
    /// A chosen template that is gone from the folder (moved, renamed or deleted): the sheet goes back to a built-in choice.
    let chosenTemplateLeft: () -> Void
    @Environment(\.displayScale) private var displayScale
    @State private var draft: MyTemplateDraft?
    @State private var showsEditor = false
    @State private var showsFileImporter = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var problem: MyTemplateDraftError?

    private static let pictureWidthPoints: CGFloat = 112
    /// The shape of a tile whose picture is not drawn yet: A4.
    static let defaultPageSize = CGSize(width: 595, height: 842)
    private let columns = [GridItem(.adaptive(minimum: pictureWidthPoints, maximum: 160), spacing: 20, alignment: .top)]

    private var groups: [TemplateGroup] { model.groups(of: kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(heading).font(.headline)
                Spacer()
                if !groups.isEmpty { Button("Edit") { showsEditor = true } }
                addMenu
            }
            if groups.isEmpty {
                Text(emptyExplanation).font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(groups) { group in
                    if let title = group.title {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                        ForEach(group.templates) { template in tile(for: template) }
                    }
                }
            }
        }
        .sheet(item: $draft) { draft in MyTemplateDraftSheet(draft: draft, kind: kind, model: model) }
        .sheet(isPresented: $showsEditor) { TemplateLibraryEditSheet(kind: kind, model: model) }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: false) { result in
            guard case .success(let locations) = result, let location = locations.first else { return } // A cancelled chooser adds nothing.
            Task { await open(location) }
        }
        .onChange(of: pickedPhoto) { _, photo in
            guard let photo else { return }
            pickedPhoto = nil
            Task { await open(photo) }
        }
        .onChange(of: model.contents) { keepChosenTemplateListed() }
        .modifier(LinkUpdateQuestion(question: questionLeftByEditor, vaultName: "the vault") { question, answer in model.answer(question, answer) })
        .modifier(TemplateLibraryAlerts(model: model, problem: $problem))
    }

    /// "Update links?" about a template of this kind whose rename or move was still being prepared when Edit was closed.
    private var questionLeftByEditor: Binding<PendingMove?> {
        Binding {
            guard !showsEditor, let question = model.linkQuestion, model.contents?.template(at: question.path)?.kind == kind else { return nil }
            return question
        } set: { question in
            if question == nil { model.linkQuestion = nil }
        }
    }

    /// "Covers" and "Paper", named as the folders they come from, so the folder is found in Files.
    private var heading: String {
        "\(kind.title) in “\(model.contents?.folder.rawValue ?? TemplateLibraryLayout.defaultFolderName)”"
    }

    private var emptyExplanation: String {
        switch kind {
        case .cover:
            "Add a PDF page or a picture as a cover, or put them in the Templates folder's Covers folder. A folder in it is a group."
        case .paper, .note:
            "Add a PDF page or a picture as paper, or put them in the Templates folder's Paper folder. A folder in it is a group."
        }
    }

    private var addMenu: some View {
        Menu {
            Button("PDF Page or Picture…", systemImage: "doc") { showsFileImporter = true }
            PhotosPicker(selection: $pickedPhoto, matching: .images) { Label("Photo…", systemImage: "photo") }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .accessibilityLabel("Add \(kind.singularTitle)")
    }

    private func tile(for template: TemplateLibraryEntry) -> some View {
        let isChosen = chosenPath == template.path
        let preview = model.previews[template.path]
        return VStack(spacing: 8) {
            Button {
                choose(template)
            } label: {
                NotebookPaperPicture(picture: preview?.image, pageSize: preview?.pageSize ?? Self.defaultPageSize, displayScale: displayScale)
                    .frame(height: Self.pictureWidthPoints * 1.15)
                    .overlay(alignment: .bottom) {
                        if isChosen {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .padding(.bottom, 8)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(template.name)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            Text(template.name)
                .font(.subheadline)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .task { model.requestPreview(of: template) }
    }

    private func keepChosenTemplateListed() {
        guard let chosenPath, model.isListed, model.contents?.template(at: chosenPath) == nil else { return }
        chosenTemplateLeft()
    }

    private func open(_ location: URL) async {
        do { draft = try await MyTemplateDraft.read(from: location) } catch { problem = error as? MyTemplateDraftError ?? .unreadable }
    }

    private func open(_ photo: PhotosPickerItem) async {
        do {
            guard let photoData = try await photo.loadTransferable(type: Data.self) else { throw MyTemplateDraftError.unreadable }
            draft = try await MyTemplateDraft.make(from: photoData, sourceName: "Picture")
        } catch {
            problem = error as? MyTemplateDraftError ?? .unreadable
        }
    }
}

/// What the Templates folder and a chosen file report once: a problem with the folder, or a file that cannot be used.
struct TemplateLibraryAlerts: ViewModifier {
    let model: TemplateLibraryModel
    @Binding var problem: MyTemplateDraftError?

    func body(content: Content) -> some View {
        content
            .alert(model.failure?.title ?? "", isPresented: Binding(get: { model.failure != nil }, set: { isShown in
                if !isShown { model.dismissFailure() }
            })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.failure?.message ?? "")
            }
            .alert("Can't Use This File", isPresented: Binding(get: { problem != nil }, set: { isShown in if !isShown { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem?.message ?? "")
            }
    }
}
