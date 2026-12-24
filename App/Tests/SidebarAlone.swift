/**
 * File: SidebarAlone.swift
 * ------------------------
 * Layer: Tests
 * Description: The sidebar in a navigation stack of its own, for hosted tests that need no document beside it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(iOS)
import SwiftUI
@testable import GraphiteUI

/// The sidebar without the window around it. Its bindings are those of stored states, as the root view's are: bindings
/// made in the stack's content (`.constant`) are new each time the stack asks for that content, which updates the sidebar,
/// whose toolbar updates the stack again. In about half the runs that went on without end, 60 to 80 times a second, and
/// the folders were never listed (found 2026-12-22 as `FileListFolderDropHostedTests` failing now and then).
struct SidebarAlone: View {
    let workspace: WorkspaceModel
    @State private var creation: CreationRequest?
    @State private var showsSettings = false
    @State private var showsVaultManager = false

    init(workspace: WorkspaceModel) { self.workspace = workspace }

    var body: some View {
        NavigationStack {
            VaultSidebar(workspace: workspace, creation: $creation, showsSettings: $showsSettings, showsVaultManager: $showsVaultManager)
        }
    }
}
#endif
