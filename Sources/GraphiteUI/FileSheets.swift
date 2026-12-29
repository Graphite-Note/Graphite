/**
 * File: FileSheets.swift
 * ----------------------
 * Layer: UI
 * Description: The Rename and New Folder sheets of the file tree, where Move to… is presented (MoveSheet.swift), and the
 *              file chooser of Import….
 *
 * Authors: felixchvl, Bahey Shalash
 * Version: 0.15
 * Date: 29/12/2026
 */

import SwiftUI
import GraphiteCore

/// A file sheet the sidebar or a document asks for.
enum FileSheet: Identifiable {
    case rename(VaultPath)
    case move(VaultPath)
    /// Several items chosen in the library, moved into one folder.
    case moveItems([VaultPath])
    case newFolder(in: VaultPath)

    var id: String {
        switch self {
        case .rename(let path): "rename|" + path.rawValue
        case .move(let path): "move|" + path.rawValue
        case .moveItems(let paths): "moveItems|" + paths.map(\.rawValue).joined(separator: "|")
        case .newFolder(let directory): "folder|" + directory.rawValue
        }
    }
}

/// The sheets and questions of file management, attached once at the root.
struct FileManagementPresentation: ViewModifier {
    @Bindable var workspace: WorkspaceModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $workspace.fileSheet) { sheet in
                Group {
                    switch sheet {
                    case .rename(let path): RenameSheet(workspace: workspace, path: path)
                    case .move(let path): MoveSheet(workspace: workspace, paths: [path])
                    case .moveItems(let paths): MoveSheet(workspace: workspace, paths: paths)
                    case .newFolder(let directory): NewFolderSheet(workspace: workspace, directory: directory)
                    }
                }
                .tint(workspace.accentColor)
            }
            .fileImporter(isPresented: $workspace.isChoosingFilesToImport, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                // A cancelled chooser imports nothing; there is nothing to report. Notebooks and folders are converted
                // or copied whole by the importers by file type (`importFiles(from:into:)`).
                guard case .success(let sources) = result, !sources.isEmpty else { return }
                Task { await workspace.importFiles(from: sources, into: workspace.newFileDirectory(nil)) }
            }
            .sheet(item: Bindable(workspace.conflictVersions).request) { request in
                ConflictVersionsSheet(workspace: workspace, request: request)
                    .tint(workspace.accentColor)
                    .closesSheetWithCommandW()
            }
            .modifier(LinkUpdateQuestion(question: Bindable(workspace.linkUpdateQuestions).current, vaultName: workspace.title) { pendingMove, answer in
                Task { await workspace.resolve(pendingMove, updatesLinks: answer != .leavesLinks, alwaysUpdates: answer == .alwaysUpdatesLinks) }
            })
            .confirmationDialog("Delete “\(workspace.deletionQuestions.item?.name ?? "")”?", isPresented: Binding(get: { workspace.deletionQuestions.item != nil }, set: { isPresented in
                if !isPresented { workspace.deletionQuestions.item = nil }
            }), titleVisibility: .visible, presenting: workspace.deletionQuestions.item) { path in
                Button("Delete", role: .destructive) { Task { await workspace.delete(path) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(workspace.vaultSettings.deletionMethod.confirmationExplanation(itemCount: 1))
            }
            .modifier(PictureDeletionConfirmation(question: Bindable(workspace.deletionQuestions).picture,
                                                  deletionMethod: workspace.vaultSettings.deletionMethod) { question in
                Task { await workspace.deletePicture(question) }
            })
            .modifier(ItemsDeletionConfirmation(pendingPaths: Bindable(workspace.deletionQuestions).chosenItems,
                                                deletionMethod: workspace.vaultSettings.deletionMethod) { paths in
                Task { await workspace.delete(paths) }
            })
            .modifier(NoteAndFileSharePresentation(noteRequest: $workspace.noteShareRequest, fileRequest: $workspace.fileShareRequest,
                                                   accentColor: workspace.accentColor, noteSource: workspace.noteShareSource(for:)))
    }
}

/// "Update links?" before a move that changes links, asked by the window or by a sheet that covers it.
struct LinkUpdateQuestion: ViewModifier {
    enum Answer {
        case updatesLinks, alwaysUpdatesLinks, leavesLinks
    }

    @Binding var question: PendingMove?
    /// The top folder is named as the vault is.
    let vaultName: String
    let answer: (PendingMove, Answer) -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Update links?", isPresented: Binding(get: { question != nil }, set: { isPresented in
                if !isPresented { question = nil }
            }), titleVisibility: .visible, presenting: question) { pendingMove in
                Button("Update Links") { answer(pendingMove, .updatesLinks) }
                Button("Always Update Links") { answer(pendingMove, .alwaysUpdatesLinks) }
                Button("Don't Update") { answer(pendingMove, .leavesLinks) }
                Button("Cancel", role: .cancel) {}
            } message: { pendingMove in
                Text(message(about: pendingMove))
            }
    }

    private func message(about pendingMove: PendingMove) -> String {
        let linkCount = pendingMove.plan.changedLinkCount, noteCount = pendingMove.plan.updates.count
        let destinationFolder = pendingMove.destination.parent
        let change = pendingMove.path.parent == destinationFolder
            ? "Renaming “\(pendingMove.path.name)” to “\(pendingMove.destination.name)”"
            : "Moving “\(pendingMove.path.name)” to “\(destinationFolder.rawValue.isEmpty ? vaultName : destinationFolder.rawValue)”"
        let links = linkCount == 1 ? "1 link" : "\(linkCount.formatted()) links"
        let notes = noteCount == 1 ? "1 note" : "\(noteCount.formatted()) notes"
        return "\(change) changes \(links) in \(notes). Without the update, those links stop working."
    }
}

/// The question before a picture's file is deleted from the note that shows it (`DeletionQuestions.picture`).
private struct PictureDeletionConfirmation: ViewModifier {
    @Binding var question: PictureDeletionQuestion?
    let deletionMethod: DeletionMethod
    let delete: (PictureDeletionQuestion) -> Void

    private var isPresented: Binding<Bool> {
        Binding(get: { question != nil }, set: { isPresented in if !isPresented { question = nil } })
    }

    func body(content: Content) -> some View {
        content
            // An alert, not a confirmation dialog: iOS leaves the dialog's Cancel out, and Delete would be its only button.
            .alert("Delete “\(question?.picture.name ?? "")”?", isPresented: isPresented, presenting: question) { question in
                Button("Delete Picture", role: .destructive) { delete(question) }
                Button("Cancel", role: .cancel) {}
            } message: { question in
                Text(question.message(for: deletionMethod))
            }
    }
}

/// The one question before deleting several items chosen together (`DeletionQuestions.chosenItems`).
private struct ItemsDeletionConfirmation: ViewModifier {
    @Binding var pendingPaths: [VaultPath]?
    let deletionMethod: DeletionMethod
    let delete: ([VaultPath]) -> Void

    private var isPresented: Binding<Bool> {
        Binding(get: { pendingPaths != nil }, set: { isPresented in if !isPresented { pendingPaths = nil } })
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Delete \(pendingPaths?.count ?? 0) Items?", isPresented: isPresented, titleVisibility: .visible,
                                presenting: pendingPaths) { paths in
                Button("Delete", role: .destructive) { delete(paths) }
                Button("Cancel", role: .cancel) {}
            } message: { paths in
                Text(deletionMethod.confirmationExplanation(itemCount: paths.count))
            }
    }
}

private struct RenameSheet: View {
    @Bindable var workspace: WorkspaceModel
    let path: VaultPath
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// The whole name starts selected, so typing replaces it.
    @State private var nameSelection: TextSelection?
    @FocusState private var isNameFocused: Bool

    private var isFolder: Bool { workspace.isDirectory(path) }
    private var fileExtension: String { isFolder ? "" : (path.name as NSString).pathExtension }
    private var newName: String { RenamedFileName.withoutTypedExtension(name, fileExtension: fileExtension) }
    private var problem: String? { FileNameRules.problem(with: newName, isNote: !isFolder && DocumentKind(path: path) == .markdown) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 4) {
                        TextField("Name", text: $name, selection: $nameSelection)
                            .literalTextEntry()
                            .focused($isNameFocused)
                            .submitLabel(.done)
                            .onSubmit(rename)
                        if !fileExtension.isEmpty { Text("." + fileExtension).foregroundStyle(.secondary) }
                    }
                } footer: {
                    Group {
                        if let problem, !name.isEmpty { Text(problem).foregroundStyle(.red) }
                        else if !isFolder && DocumentKind(path: path) == .markdown { Text("Links to this note are updated as the vault's settings say.") }
                    }
                    .explanatoryFooterText()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isFolder ? "Rename Folder" : "Rename File")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Rename", action: rename).disabled(problem != nil) }
            }
        }
        .sheetMinimumSize(width: 380, height: 220)
        .onAppear {
            name = originalName
            isNameFocused = true
            #if !canImport(UIKit)
            selectWholeName()
            #endif
        }
        #if canImport(UIKit)
        // When the field takes the keyboard, whenever the sheet lets it: it puts the cursor at the end then.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in selectWholeName() }
        #endif
    }

    /// Selects the whole name on the next turn, after the field has placed its cursor, unless typing has already begun.
    private func selectWholeName() {
        Task { @MainActor in
            guard name == originalName else { return }
            nameSelection = TextSelection(range: name.startIndex..<name.endIndex)
        }
    }

    private var originalName: String { isFolder ? path.name : path.stem }

    private func rename() {
        guard problem == nil else { return }
        let chosenName = newName
        dismiss()
        Task { await workspace.rename(path, to: chosenName) }
    }
}

/// The name a file is renamed to from what was typed.
enum RenamedFileName {
    /// Renaming keeps the file's extension, so a typed copy of it (as in a pasted
    /// "Lecture.md") is dropped rather than doubled, as the title bar's rename does.
    static func withoutTypedExtension(_ typedName: String, fileExtension: String) -> String {
        let trimmedName = typedName.trimmingCharacters(in: .whitespaces)
        guard !fileExtension.isEmpty, trimmedName.lowercased().hasSuffix("." + fileExtension.lowercased()) else { return trimmedName }
        return String(trimmedName.dropLast(fileExtension.count + 1))
    }
}

private struct NewFolderSheet: View {
    @Bindable var workspace: WorkspaceModel
    let directory: VaultPath
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var isNameFocused: Bool
    private var problem: String? { FileNameRules.problem(with: name, isNote: false) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Folder name", text: $name).literalTextEntry().focused($isNameFocused).submitLabel(.done).onSubmit(create)
                } footer: {
                    Group {
                        if let problem, !name.isEmpty { Text(problem).foregroundStyle(.red) }
                        else { Text("In “\(directory.rawValue.isEmpty ? workspace.title : directory.rawValue)”") }
                    }
                    .explanatoryFooterText()
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Folder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create", action: create).disabled(problem != nil) }
            }
        }
        .sheetMinimumSize(width: 380, height: 220)
        .onAppear { isNameFocused = true }
    }

    private func create() {
        guard problem == nil else { return }
        let folderName = name
        dismiss()
        Task { await workspace.createFolder(named: folderName, in: directory) }
    }
}
