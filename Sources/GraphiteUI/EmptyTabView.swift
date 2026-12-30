/**
 * File: EmptyTabView.swift
 * ------------------------
 * Layer: UI
 * Description: The page of a tab with nothing open: links to create or find a file, and the recent files.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.01
 * Date: 24/12/2026
 */

import SwiftUI
import GraphiteCore

/// A new tab, as Obsidian shows it: a short column of quiet links to create or find a
/// file, then recent files. It fits a phone's width, where a row of buttons did not.
struct EmptyTabView: View {
    @Bindable var workspace: WorkspaceModel
    let tabID: UUID
    @UnchangingAction var create: (CreationRequest) -> Void
    @UnchangingAction var showQuickSwitcher: () -> Void
    @Environment(\.accent) private var accent
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private static let recentFileCount = 6

    /// None on a phone at compact width, which never shows an empty tab: with nothing open its file list is in front
    /// (`GraphiteRootView.showFileListWhenNothingIsOpen`). Each recent file is looked for on disk at every update, and
    /// Back from a note, which leaves this tab behind the list, spent 6 to 9 ms of the main thread on it in the
    /// simulator (2026-12-03).
    private var recentFiles: [VaultPath] {
        guard !(horizontalSizeClass == .compact && PencilToolbarStyle.isPhone) else { return [] }
        return workspace.existingRecentFiles(limit: Self.recentFileCount, excluding: Set(workspace.layout.allTabs.compactMap(\.path)))
    }

    private var canClose: Bool { workspace.layout.isSplit || workspace.layout.focusedGroup.tabs.count > 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("No file is open")
                        .font(.title3.weight(.semibold))
                        .padding(.bottom, 4)
                    action("New Note", shortcut: shownShortcut(.newNote)) { focusThen { create(CreationRequest(kind: .note)) } }
                    // The Mac shows a notebook but cannot write in it, so it does not offer to make one (`canBeEditedOnThisDevice`).
                    if CreationKind.notebook.canBeEditedOnThisDevice {
                        action("New Notebook") { focusThen { create(CreationRequest(kind: .notebook)) } }
                    }
                    if workspace.preferences.isEnabled(.bases) {
                        action("New Base") { focusThen { create(CreationRequest(kind: .base)) } }
                    }
                    if workspace.preferences.isEnabled(.canvas) {
                        action("New Canvas") { focusThen { create(CreationRequest(kind: .canvas)) } }
                    }
                    action("Open Quick Switcher…", shortcut: shownShortcut(.quickSwitcher)) { focusThen(showQuickSwitcher) }
                    if canClose {
                        action("Close Tab", shortcut: shownShortcut(.closeTab)) { Task { await workspace.closeTab(tabID) } }
                    }
                }
                // Looked up once per update: each looks for every recent file on disk.
                let shownRecentFiles = recentFiles
                if !shownRecentFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recent files")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)
                        ForEach(shownRecentFiles, id: \.self) { path in
                            Button {
                                focusThen { Task { await workspace.open(path) } }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(workspace.preferences.displayName(for: path))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                    if !path.parent.rawValue.isEmpty {
                                        Text(path.parent.rawValue)
                                            .font(.footnote)
                                            .foregroundStyle(Color.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.head)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: 360, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 56)
            .frame(maxWidth: .infinity)
        }
    }

    /// The vault's own shortcut for a command, so a rebinding shows here.
    private func shownShortcut(_ command: GraphiteCommand) -> String? {
        workspace.keyboardShortcuts.shownShortcut(for: command)
    }

    /// A link in the accent, with its keyboard shortcut muted beside it where it has one.
    private func action(_ title: String, shortcut: String? = nil, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(accent)
                // A phone has no keyboard to press them on.
                if let shortcut, horizontalSizeClass != .compact {
                    Text(shortcut)
                        .font(.footnote.monospaced())
                        .foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHoverHighlight()
        #if os(iOS)
        .hoverEffect(.highlight)
        #endif
    }

    /// Focuses this tab first, so what is created or chosen opens here.
    private func focusThen(_ action: () -> Void) {
        workspace.activateTab(tabID)
        action()
    }
}
