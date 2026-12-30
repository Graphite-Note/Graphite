/**
 * File: MoveSheet.swift
 * ---------------------
 * Layer: UI
 * Description: Move to…: the vault's folders as a tree of names, opened at the items' own folder, the folders moved into
 *              lately first under Recent, a search over every folder's path, and New Folder that moves the items into the
 *              folder it makes. A tap on a folder moves at once.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// Obsidian's "Move file to…", drawn as the file list draws folders. Asked for on 2026-12-11: "moving files around to other
/// folders in the vault is not easy nor is smooth", when the sheet listed every folder by its whole path and gave no sign
/// of where the item was.
struct MoveSheet: View {
    @Bindable var workspace: WorkspaceModel
    /// The items to move; one from a menu, several from the library's or the list's selection.
    let paths: [VaultPath]
    @Environment(\.dismiss) private var dismiss
    @State private var tree: MoveDestinationTree?
    @State private var opened: Set<VaultPath> = []
    @State private var recentFolders: [VaultPath] = []
    @State private var query = ""
    /// The folder a new folder is made in while its name field shows, in the tree under that folder (inline, as the file
    /// list names a new item, not in a dialog over the sheet).
    @State private var newFolderParent: VaultPath?
    @State private var newFolderName = ""
    /// Search results listed at most; more words find the others.
    private static let maximumListedMatchCount = 500
    private static let newFolderFieldIdentifier = "new-folder-field"

    private var title: String {
        paths.count == 1 ? "Move “\(workspace.preferences.displayName(for: paths[0]))”" : "Move \(paths.count) Items"
    }

    var body: some View {
        let matches = query.isEmpty ? [] : tree?.matches(query, limit: Self.maximumListedMatchCount) ?? []
        NavigationStack {
            ScrollViewReader { scrollProxy in
                List {
                    if let tree {
                        if query.isEmpty { folders(of: tree) } else { ForEach(matches, id: \.rawValue) { folder in matchRow(folder, in: tree) } }
                    }
                }
                .onChange(of: newFolderParent) {
                    guard newFolderParent != nil else { return }
                    scrollProxy.scrollTo(Self.newFolderFieldIdentifier, anchor: .center)
                }
                // The keyboard rises after the field was scrolled to and covers the lower part of the tree: the field is put
                // above it again, as the file list does when it names an item.
                #if canImport(UIKit)
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    guard newFolderParent != nil else { return }
                    withAnimation(GraphiteMotion.animation(for: .control)) { scrollProxy.scrollTo(Self.newFolderFieldIdentifier, anchor: .center) }
                }
                #endif
                .onChange(of: tree) {
                    // The items' own folder in sight, in a vault with more folders than the sheet shows at once.
                    guard let currentFolder = tree?.currentFolder, currentFolder != .root else { return }
                    scrollProxy.scrollTo(currentFolder.rawValue, anchor: .center)
                }
            }
            .overlay { placeholder(showingMatches: matches) }
            .sheetSearchable(text: $query, prompt: "Find a folder")
            .navigationTitle(title)
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { bar }
        }
        .sheetMinimumSize(width: 380, height: 480)
        .task { await loadFolders() }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
            Button("New Folder", systemImage: "folder.badge.plus") { askForNewFolder(in: .root) }
        }
    }

    /// The spinner while the folders are read, and the note that a search found nothing.
    @ViewBuilder private func placeholder(showingMatches matches: [VaultPath]) -> some View {
        if tree == nil {
            ProgressView().appearsAfterDelay()
        } else if !query.isEmpty, matches.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }

    // MARK: Rows

    @ViewBuilder private func folders(of tree: MoveDestinationTree) -> some View {
        if !recentFolders.isEmpty {
            Section("Recent") {
                ForEach(recentFolders, id: \.rawValue) { folder in
                    MoveDestinationRow(name: folder.name, detail: location(of: folder), isCurrent: false) { move(into: folder) }
                }
            }
        }
        Section {
            MoveDestinationRow(name: workspace.title, symbol: "building.columns", isCurrent: tree.isCurrent(.root)) { move(into: .root) }
            if newFolderParent == .root { newFolderField(depth: 0) }
            ForEach(tree.rows(opened: opened)) { row in
                MoveDestinationRow(name: row.folder.name, depth: row.depth, disclosure: disclosure(of: row),
                                   isCurrent: tree.isCurrent(row.folder)) { move(into: row.folder) }
                    .contextMenu {
                        Button("New Folder in “\(row.folder.name)”", systemImage: "folder.badge.plus") { askForNewFolder(in: row.folder) }
                    }
                if newFolderParent == row.folder { newFolderField(depth: row.depth + 1) }
            }
        } header: {
            if !recentFolders.isEmpty { Text("Folders") }
        }
    }

    private func matchRow(_ folder: VaultPath, in tree: MoveDestinationTree) -> some View {
        MoveDestinationRow(name: folder.name, detail: location(of: folder), isCurrent: tree.isCurrent(folder)) { move(into: folder) }
    }

    /// The chevron of a folder with folders inside it.
    private func disclosure(of row: MoveDestinationTree.Row) -> MoveDestinationRow.Disclosure? {
        guard row.hasFolderInside else { return nil }
        let folder = row.folder
        return MoveDestinationRow.Disclosure(isOpen: opened.contains(folder)) {
            withAnimation(GraphiteMotion.animation(for: .control)) {
                if opened.contains(folder) { opened.remove(folder) } else { opened.insert(folder) }
            }
        }
    }

    /// Where a folder is, under its name: its parent's path, or the vault's name for a top-level folder.
    private func location(of folder: VaultPath) -> String {
        folder.parent == .root ? workspace.title : folder.parent.rawValue
    }

    // MARK: Moving

    private func move(into folder: VaultPath) {
        dismiss()
        if folder != .root { workspace.recordMoveDestination(folder) }
        // One Undo for all of them, and the sidebar's Select, if it picked them, is over.
        Task {
            await workspace.move(paths, into: folder)
            workspace.endPickingFiles()
        }
    }

    private func newFolderField(depth: Int) -> some View {
        let movedName = paths.count == 1 ? "“\(workspace.preferences.displayName(for: paths[0]))”" : "the \(paths.count) items"
        return NewFolderFieldRow(name: $newFolderName, depth: depth, explanation: "Return makes the folder and moves \(movedName) into it.",
                                 create: createFolderAndMove, cancel: closeNewFolderField)
            .id(Self.newFolderFieldIdentifier)
    }

    private func askForNewFolder(in folder: VaultPath) {
        newFolderName = ""
        query = ""
        // The rows part and the field slides out from under its folder, as the chevron opens one.
        withAnimation(GraphiteMotion.animation(for: .control)) {
            if folder != .root { opened.insert(folder) }
            newFolderParent = folder
        }
    }

    private func closeNewFolderField() {
        withAnimation(GraphiteMotion.animation(for: .control)) { newFolderParent = nil }
    }

    private func createFolderAndMove() {
        guard !newFolderName.trimmingCharacters(in: .whitespaces).isEmpty else { closeNewFolderField(); return }
        guard let parent = newFolderParent, FileNameRules.problem(with: newFolderName, isNote: false) == nil else { return }
        let name = newFolderName
        dismiss()
        Task {
            await workspace.move(paths, intoNewFolderNamed: name, in: parent)
            workspace.endPickingFiles()
        }
    }

    // MARK: Loading

    private func loadFolders() async {
        var walkedFolders: [VaultPath] = []
        if let root = workspace.folderAccess?.root {
            // A detached task does not follow this one's cancellation, so it is told when the sheet goes.
            let folderWalk = Task.detached(priority: .userInitiated) { try VaultFolderListing.folders(in: root) }
            let walk = { try await folderWalk.value }
            guard let folders = try? await withTaskCancellationHandler(operation: walk, onCancel: { folderWalk.cancel() }) else { return } // Sheet gone.
            walkedFolders = folders
        }
        let loadedTree = MoveDestinationTree(folders: walkedFolders, moving: paths)
        opened = loadedTree.initiallyOpened
        recentFolders = loadedTree.recent(from: workspace.rankedMoveDestinations(among: loadedTree.destinations, at: .now))
        tree = loadedTree
    }
}

/// The name field of a new folder, in the tree where the folder will be: Return makes it and moves the items into it, an
/// empty name or the cross puts the tree back as it was.
private struct NewFolderFieldRow: View {
    @Binding var name: String
    let depth: Int
    let explanation: String
    let create: () -> Void
    let cancel: () -> Void
    @Environment(\.accent) private var accent
    @FocusState private var isFocused: Bool

    var body: some View {
        let problem = name.isEmpty ? nil : FileNameRules.problem(with: name, isNote: false)
        HStack(spacing: 10) {
            Image(systemName: "folder.badge.plus").foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 2) {
                TextField("New Folder", text: $name).literalTextEntry().focused($isFocused).submitLabel(.done).onSubmit(create)
                Text(problem ?? explanation).font(.caption).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            Button("Cancel New Folder", systemImage: "xmark.circle.fill", action: cancel)
                .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain)
                .frame(width: PhoneTapTargets.minimumSide, height: PhoneTapTargets.minimumSide)
        }
        .padding(.leading, CGFloat(depth) * MoveDestinationRow.indentPerLevel + MoveDestinationRow.chevronWidth + 2)
        .frame(minHeight: PhoneTapTargets.minimumSide)
        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
        .onAppear { isFocused = true }
    }
}

/// A folder of Move to…: its chevron when it has folders inside, its name (with where it is, under Recent and in search),
/// and "Current" for the folder the items are in, where moving changes nothing.
private struct MoveDestinationRow: View {
    struct Disclosure {
        let isOpen: Bool
        let toggle: () -> Void
    }

    let name: String
    var detail: String?
    var symbol = "folder"
    var depth = 0
    var disclosure: Disclosure?
    let isCurrent: Bool
    let move: () -> Void
    @Environment(\.accent) private var accent
    /// The indent of one level, as the file list's.
    static let indentPerLevel: CGFloat = 18
    static let chevronWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: 2) {
            if depth > 0 { Color.clear.frame(width: CGFloat(depth) * Self.indentPerLevel) }
            if let disclosure {
                Button(action: disclosure.toggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GraphiteChrome.explanatoryText)
                        .rotationEffect(.degrees(disclosure.isOpen ? 90 : 0))
                        .frame(width: Self.chevronWidth, height: PhoneTapTargets.minimumSide)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(disclosure.isOpen ? "Hide Folders in “\(name)”" : "Show Folders in “\(name)”")
            } else {
                Color.clear.frame(width: Self.chevronWidth)
            }
            Button(action: move) {
                HStack(spacing: 10) {
                    Image(systemName: symbol).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).foregroundStyle(isCurrent ? Color.secondary : Color.primary).lineLimit(2)
                        if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                    }
                    Spacer(minLength: 8)
                    if isCurrent { Text("Current").font(.subheadline).foregroundStyle(.secondary) }
                }
                .frame(minHeight: PhoneTapTargets.minimumSide)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isCurrent)
            .accessibilityHint(isCurrent ? "The folder it is in now" : "Moves it here")
        }
        // The rows' own 44 points are the row: the list's default insets made each one 74 points, twice the file list's.
        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 16))
    }
}
