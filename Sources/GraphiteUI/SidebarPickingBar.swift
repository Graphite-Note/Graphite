/**
 * File: SidebarPickingBar.swift
 * -----------------------------
 * Layer: UI
 * Description: The bar under the sidebar's file list while several files are picked (Select): how many are picked, Move and
 *              Delete for all of them on the iPad, and plugins' actions on them; Done ends picking.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore

/// How many files are picked in the sidebar's list, and what can be done with them: Move and Delete (the iPad's Select, one
/// Undo for all of them, `WorkspaceModel.delete(_:)`), plugins' actions (`files-menu`), and Done.
struct SidebarPickingBar: View {
    let pickedFiles: Set<VaultPath>
    /// Whether Move and Delete are offered: the iPad's Select. Plugin-only picking has just its action.
    let offersFileActions: Bool
    let offersPluginActions: Bool
    let deletionMethod: DeletionMethod
    /// Whether deleting asks first (`WorkspaceModel.deletionAsksFirst(undoIsVisible:)`).
    let deletionAsksFirst: Bool
    let done: () -> Void
    let move: ([VaultPath]) -> Void
    let delete: ([VaultPath]) -> Void
    let showPluginActions: ([VaultPath]) -> Void
    @State private var isConfirmingDeletion = false

    private var sortedFiles: [VaultPath] { pickedFiles.sorted { leftPath, rightPath in leftPath.rawValue < rightPath.rawValue } }

    var body: some View {
        HStack(spacing: 4) {
            Button("Done", action: done)
                .fontWeight(.semibold)
                .frame(minHeight: PhoneTapTargets.minimumSide)
            Spacer(minLength: 8)
            Text(Self.countText(pickedFiles.count))
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(1)
                .contentTransition(.numericText(value: Double(pickedFiles.count)))
                .animation(GraphiteMotion.animation(for: .control), value: pickedFiles.count)
                .accessibilityIdentifier("sidebarPickedCount")
            Spacer(minLength: 8)
            if offersFileActions { fileActions }
            if offersPluginActions { pluginActions }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .confirmationDialog(Self.deletionTitle(pickedFiles.count), isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete(sortedFiles) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deletionMethod.confirmationExplanation(itemCount: pickedFiles.count))
        }
    }

    @ViewBuilder private var fileActions: some View {
        // Apart by the width of a fingertip's edge, so neither is pressed for the other.
        Button("Move", systemImage: "folder") { move(sortedFiles) }
            .labelStyle(.titleOnly)
            .disabled(pickedFiles.isEmpty)
            .frame(minHeight: PhoneTapTargets.minimumSide)
            .padding(.trailing, 12)
        Button("Delete", systemImage: "trash", role: .destructive) {
            if deletionAsksFirst { isConfirmingDeletion = true } else { delete(sortedFiles) }
        }
        .labelStyle(.titleOnly)
        .disabled(pickedFiles.isEmpty)
        .frame(minHeight: PhoneTapTargets.minimumSide)
    }

    /// Plugins' actions: a button of its own, or, beside Move and Delete, a small one with the symbol only.
    @ViewBuilder private var pluginActions: some View {
        if offersFileActions {
            Button("Plugin Actions…", systemImage: "puzzlepiece.extension") { showPluginActions(sortedFiles) }
                .help("Plugin Actions…")
                .labelStyle(.iconOnly)
                .disabled(pickedFiles.isEmpty)
                .frame(minWidth: PhoneTapTargets.minimumSide, minHeight: PhoneTapTargets.minimumSide)
        } else {
            Button("Plugin Actions…", systemImage: "puzzlepiece.extension") { showPluginActions(sortedFiles) }
                .labelStyle(.titleOnly)
                .disabled(pickedFiles.isEmpty)
                .frame(minHeight: PhoneTapTargets.minimumSide)
        }
    }

    /// "Pick Files", "1 File", "3 Files".
    static func countText(_ count: Int) -> String {
        count == 0 ? "Pick Files" : count == 1 ? "1 File" : "\(count.formatted()) Files"
    }

    /// The question before deleting several files, as the library asks it.
    static func deletionTitle(_ count: Int) -> String {
        "Delete \(count.formatted()) \(count == 1 ? "Item" : "Items")?"
    }
}

/// The picking bar under the sidebar's list, risen from the bottom edge while files are picked and gone otherwise. A
/// modifier that is always there, so the list above it is the same list either way.
struct SidebarPickingBarPlacement: ViewModifier {
    let bar: SidebarPickingBar?

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            .safeAreaBar(edge: .bottom, spacing: 0) { placedBar }
            #else
            .safeAreaInset(edge: .bottom, spacing: 0) { placedBar }
            #endif
            .animation(GraphiteMotion.commandAnimation(for: .control), value: bar != nil)
    }

    @ViewBuilder private var placedBar: some View {
        if let bar {
            bar
                #if !os(macOS)
                .background(.bar)
                #endif
                .transition(GraphiteMotion.slide(from: .bottom).combined(with: .opacity))
        }
    }
}

extension VaultSidebar {
    /// The bar of the sidebar's list: Done ends picking, Move asks for a folder, Delete goes through the policy and gives one
    /// Undo (`WorkspaceModel.delete(_:)`), plugins' actions show when asked for or, with Select, when there are some.
    func pickingBar(pickedFiles: Set<VaultPath>, offersFileActions: Bool) -> SidebarPickingBar {
        SidebarPickingBar(pickedFiles: pickedFiles, offersFileActions: offersFileActions,
                          offersPluginActions: !offersFileActions || workspace.communityPlugins.offersFileActions,
                          deletionMethod: workspace.vaultSettings.deletionMethod, deletionAsksFirst: workspace.deletionAsksFirst(undoIsVisible: true),
                          done: { [workspace] in workspace.endPickingFiles() }, move: { [workspace] paths in workspace.fileSheet = .moveItems(paths) },
                          delete: { [workspace] paths in
                              Task {
                                  await workspace.delete(paths)
                                  workspace.endPickingFiles()
                              }
                          },
                          showPluginActions: { [workspace] paths in Task { await workspace.pluginsActingHere().showFileActions(for: paths) } })
    }
}

private extension CommunityPluginHost {
    /// Whether any plugin has an action on files.
    var offersFileActions: Bool { isRuntimeRunning && hasFileMenuItems }
}

extension WorkspaceModel {
    /// Begins picking several files in the sidebar's list, which search results give way to.
    func beginPickingFiles() {
        sidebarSearch.query = ""
        withAnimation(GraphiteMotion.commandAnimation(for: .control)) { pickedSidebarFiles = [] }
    }

    func endPickingFiles() {
        guard pickedSidebarFiles != nil else { return }
        withAnimation(GraphiteMotion.commandAnimation(for: .control)) { pickedSidebarFiles = nil }
    }
}
