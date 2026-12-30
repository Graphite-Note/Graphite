/**
 * File: MacFileTreeKept.swift
 * ---------------------------
 * Layer: UI
 * Description: The Mac sidebar's file tree while Tags, Properties, a search or another panel takes its place: kept with its rows
 *              and its place, so it comes back as it was instead of being made and listed again.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit

/// One sidebar's file tree. The sidebar owns it, so it goes with its window.
@MainActor
final class KeptFileTree {
    private var controller: FileTreeController?

    /// The tree the sidebar showed last, or a new one: for another vault, while the one before is still in the sidebar, or
    /// when a name was being typed as it left, whose field is gone.
    func controller(forVault vaultIdentifier: UUID?, orElse makeController: () -> FileTreeController) -> FileTreeController {
        if let controller, controller.vaultIdentifier == vaultIdentifier, controller.canReturn { return controller }
        let newController = makeController()
        controller = newController
        return newController
    }
}

extension FileTreeController {
    fileprivate var canReturn: Bool {
        if case .idle = namingPhase { !isInSidebar } else { false }
    }

    /// The tree's view for the sidebar, made the first time. The folders and files changed meanwhile show with the next `update`.
    func enterSidebar() -> NSScrollView {
        isInSidebar = true
        workspace.registerFileTreeNaming(self)
        return scrollView ?? makeScrollView()
    }

    func leaveSidebar() {
        isInSidebar = false
        workspace.unregisterFileTreeNaming(self)
        workspace.fileTreeKeyboardSelection = []
    }
}
#endif
