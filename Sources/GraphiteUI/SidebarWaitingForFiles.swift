/**
 * File: SidebarWaitingForFiles.swift
 * ----------------------------------
 * Layer: UI
 * Description: The Mac's sidebar while its vault reopens or its root is being listed: the wheel alone, where the first row
 *              of a list would have it, with no list around it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(macOS)
import SwiftUI

/// SwiftUI prepares everything a list can hold, the results, the tags and the calendar too, before it shows its first row,
/// and each start did that for this wheel only (Docs/Snappiness-Mac-todo.md section 13).
struct SidebarWaitingForFiles: View {
    /// Whether the vault is there and only its root is still being listed.
    let isVaultOpen: Bool
    /// What a list of the sidebar leaves above its first row.
    private static let roomAbove: CGFloat = 4

    var body: some View {
        Group {
            if isVaultOpen {
                ProgressView()
            } else {
                // Only for a vault that takes a while: the panels' buttons come above with the vault and moved the wheel down
                // 48 points a moment after it had shown (filmed 2026-12-29).
                ProgressView().appearsAfterDelay()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Self.roomAbove)
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
    }
}

extension WorkspaceModel {
    /// Whether the sidebar waits for the file tree and has nothing else to list: the window's vault is reopening, or its
    /// root is being listed.
    func isFileTreeOnItsWay(in panel: SidebarPanel, isReopening: Bool) -> Bool {
        guard store != nil else { return isReopening }
        return sidebarSearch.query.isEmpty && panel == .files && pickedSidebarFiles == nil && !listings.hasListedRoot
    }
}
#endif
