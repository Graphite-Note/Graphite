/**
 * File: SidebarAtFold.swift
 * -------------------------
 * Layer: UI
 * Description: The sidebar while iPhone Duo is held half open like a book with two documents side by side: it makes way,
 *              so each document has a half of the display, and comes back once one is left. Closing the device changes nothing.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import GraphiteCore
import SwiftUI

/// Whether the fold put the sidebar away, and what the window shows when the fold comes and goes.
struct SidebarAtFold: Equatable {
    /// The sidebar left for the fold and nobody has asked for it since.
    private(set) var isPutAway = false

    /// Two documents came to share a display folded down its middle: beside the sidebar, which takes one half, each had
    /// about 190 points. The visibility to show; nil keeps the window's.
    mutating func documentsTookBothHalves(isSidebarBesideDocuments: Bool) -> NavigationSplitViewVisibility? {
        guard isSidebarBesideDocuments else { return nil }
        isPutAway = true
        return .detailOnly
    }

    /// The display is flat or turned, or one document is left: the sidebar comes back if it left for the fold, unless
    /// the window has since become one without it (`isSidebarUnwanted`): Focus, the library as the home, or Links and Outline,
    /// which the sidebar would close.
    mutating func documentsLeftTheHalves(isSidebarUnwanted: Bool = false) -> NavigationSplitViewVisibility? {
        guard isPutAway else { return nil }
        isPutAway = false
        return isSidebarUnwanted ? nil : .all
    }

    /// The person showed the sidebar on the folded display: it is theirs to put away again.
    mutating func visibilityChanged(to visibility: NavigationSplitViewVisibility) {
        if visibility != .detailOnly { isPutAway = false }
    }
}

/// Follows the fold for `SidebarAtFold`.
struct SidebarMakesWayAtFold: ViewModifier {
    /// Closed, the device shows one document whatever is open: neither a document that left its half nor one that took it.
    let isCompactWidth: Bool
    /// Whether two documents are shown side by side.
    let showsSidesBesideEachOther: Bool
    let isSidebarBesideDocuments: Bool
    /// Whether the window is one the sidebar should not come back to by itself.
    let isSidebarUnwanted: Bool
    let isWindowTallerThanWide: Bool
    @Binding var columnVisibility: NavigationSplitViewVisibility
    /// The sidebar the window goes back to when it turns sideways.
    @Binding var sidewaysColumnVisibility: NavigationSplitViewVisibility?
    @State private var hasFoldDownTheMiddle = false
    @State private var sidebar = SidebarAtFold()

    func body(content: Content) -> some View {
        #if os(macOS)
        content // No Mac folds.
        #else
        content
            .onGeometryChange(for: Bool.self) { geometry in
                DisplayFoldLayout.hasFoldDownTheMiddle(DisplayFolds.activeDivisions(in: geometry), widthPoints: geometry.size.width)
            } action: { hasFold in hasFoldDownTheMiddle = hasFold }
            .onChange(of: isCompactWidth ? nil : haveDocumentsHalves) { hadHalves, documentsHaveHalves in
                guard let documentsHaveHalves else { return }
                if documentsHaveHalves, hadHalves == nil {
                    deviceOpenedOnBothHalves()
                } else if documentsHaveHalves {
                    if let visibility = sidebar.documentsTookBothHalves(isSidebarBesideDocuments: isSidebarBesideDocuments) { show(visibility) }
                } else if let visibility = sidebar.documentsLeftTheHalves(isSidebarUnwanted: isSidebarUnwanted) {
                    // Turned upright meanwhile, the sidebar would lie over the documents: it waits for the turn back.
                    sidewaysColumnVisibility = visibility
                    if !isWindowTallerThanWide { show(visibility) }
                }
            }
            .onChange(of: columnVisibility) { _, visibility in if !isCompactWidth { sidebar.visibilityChanged(to: visibility) } }
        #endif
    }

    /// On iPhone Duo open and flat too: beside the files each of the two documents was a column of 280 points.
    private var haveDocumentsHalves: Bool { (hasFoldDownTheMiddle || PencilToolbarStyle.isPhone) && showsSidesBesideEachOther }

    /// The root view keeps the sidebar as it was when the device was closed. Launched on the closed display, the window would
    /// show its sidebar for the first time.
    private func deviceOpenedOnBothHalves() {
        if sidewaysColumnVisibility == nil { sidewaysColumnVisibility = sidebar.documentsTookBothHalves(isSidebarBesideDocuments: true) }
        // The split view shows its sidebar by itself as it gets its columns back, which is not the person's choice.
        let sidebarBeforeOpening = sidebar
        DispatchQueue.main.async { sidebar = sidebarBeforeOpening }
    }

    private func show(_ visibility: NavigationSplitViewVisibility) {
        withAnimation(GraphiteMotion.animation(for: .control)) { columnVisibility = visibility }
    }
}
