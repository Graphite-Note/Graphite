/**
 * File: FolderRowDrops.swift
 * --------------------------
 * Layer: UI
 * Description: What a row of the file list does with a drag. A file's row stands for its folder. A folder's row takes a
 *              drop of files and folders (moved in) and of files from other apps (copied in), is marked while the drag is
 *              over it, and opens when the drag rests on it while it is folded, as a spring-loaded folder in Files and
 *              Finder does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import SwiftUI
import GraphiteCore

/// How long a drag rests on a folded folder of the file list before the folder opens: long enough that a drag passing over
/// on its way elsewhere leaves it folded.
enum FolderSpringLoading {
    static let delay = Duration.milliseconds(700)
}

/// The drops of a folder's row in the file list. Asked for on 2026-12-11, "moving files around to other folders in the vault
/// is not easy nor is smooth", when a drag over a folded folder could not reach the folders inside it.
struct FolderRowDrops: ViewModifier {
    let folder: VaultPath
    /// Takes what is dropped on the folder (`WorkspaceModel.receiveDrop(_:into:)`); false when nothing in it can be used.
    let receive: ([NSItemProvider], VaultPath) -> Bool
    /// The workspace's clock, which times the rest before the folder opens.
    let clock: any ApplicationClock
    let contents: FileTreeContents
    @Binding var isExpanded: Bool

    private var isTargeted: Bool { contents.dropTargetFolder == folder }

    private func setTargeted(_ targeted: Bool) { contents.setDragged(over: folder, droppingInto: folder, isOver: targeted) }

    func body(content: Content) -> some View {
        content
            // Items of the tree move into the folder; files from other apps are copied into it.
            .modifier(LibraryDropDestination(folder: folder, actions: LibraryDropActions(receive: receive),
                                             isTargeted: Binding { isTargeted } set: { targeted in setTargeted(targeted) }))
            #if canImport(UIKit)
            // The list's own drop delegate never asks a row's onDrop on iOS: the row says which folder it is.
            .background { FileListFolderDropTarget(folder: folder, receive: receive, setTargeted: setTargeted) }
            #endif
            .task(id: isTargeted) {
                guard isTargeted, !isExpanded else { return }
                try? await clock.sleep(for: FolderSpringLoading.delay) // Cancelled when the drag leaves: the folder stays folded.
                guard !Task.isCancelled, isTargeted else { return }
                withAnimation(GraphiteMotion.animation(for: .control)) { isExpanded = true }
            }
    }
}

/// The drops of a file's row in the file list: they land in the file's folder, as in Obsidian, which is marked meanwhile.
/// Without this the list's own destination has them, which is the vault's root.
struct FileRowDrops: ViewModifier {
    let file: VaultPath
    /// Takes what is dropped on the row (`WorkspaceModel.receiveDrop(_:into:)`); false when nothing in it can be used.
    let receive: ([NSItemProvider], VaultPath) -> Bool
    let contents: FileTreeContents

    private func setTargeted(_ targeted: Bool) { contents.setDragged(over: file, droppingInto: file.parent, isOver: targeted) }

    func body(content: Content) -> some View {
        content
            .modifier(LibraryDropDestination(folder: file.parent, actions: LibraryDropActions(receive: receive),
                                             isTargeted: Binding { contents.dropTargetRow == file } set: { targeted in setTargeted(targeted) }))
            #if canImport(UIKit)
            // As for a folder's row: the list never asks the row's onDrop on iOS.
            .background { FileListFolderDropTarget(folder: file.parent, receive: receive, setTargeted: setTargeted) }
            #endif
    }
}

/// The ring round the whole file list while a drop would land in the vault's root: over the list's empty part, or over a
/// file in no folder. A view of its own, so a drag over the rows updates it and not the sidebar.
struct FileListRootDropRing: View {
    let isListTargeted: Bool
    let contents: FileTreeContents
    @Environment(\.accent) private var accent

    var body: some View {
        if isListTargeted || contents.dropTargetFolder == .root {
            RoundedRectangle(cornerRadius: 10).strokeBorder(accent, lineWidth: 2).padding(4).allowsHitTesting(false)
        }
    }
}
