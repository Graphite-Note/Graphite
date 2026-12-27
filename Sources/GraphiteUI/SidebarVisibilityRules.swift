/**
 * File: SidebarVisibilityRules.swift
 * ----------------------------------
 * Layer: UI
 * Description: When the window shows its sidebar: for its first shape, after it turns, on the sidebar button and in Library
 *              mode. Pure values, apart from the window's root view that keeps them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

import SwiftUI

extension GraphiteRootView {
    /// The sidebar as the window showed it before the iPad turned. The system's automatic choice shows it beside the
    /// documents sideways and hides it upright, so turning the iPad changed the whole view, the page's width and zoom
    /// with it (reported 2026-11-04). What the window showed is kept as an explicit choice instead; a choice the
    /// person made stays as it is, and the sidebar button still shows or hides it.
    static func sidebarVisibility(keptAcrossTurnOf visibility: NavigationSplitViewVisibility, wasTallerThanWide: Bool) -> NavigationSplitViewVisibility {
        guard visibility == .automatic else { return visibility }
        return isSidebarHidden(visibility, automaticHidesSidebar: wasTallerThanWide) ? .detailOnly : .all
    }

    /// The sidebar for the window's first shape: hidden upright, beside the documents sideways, and in Library mode folded
    /// away in either. What the window shows by then is no choice of the person's there: SwiftUI's split view shows the
    /// sidebar Library mode had folded away again while a window opens sideways, and it stayed beside the library, with
    /// no button to hide it (seen 2026-12-22).
    static func sidebarVisibility(forFirstShapeTallerThanWide isTallerThanWide: Bool, from visibility: NavigationSplitViewVisibility,
                                  presentation: LibraryPresentation) -> NavigationSplitViewVisibility {
        presentation == .library ? .detailOnly : sidebarVisibility(keptAcrossTurnOf: visibility, wasTallerThanWide: isTallerThanWide)
    }

    /// The sidebar the window is built with, before its shape is known. A window in Library mode never shows one: built with
    /// the system's own choice, an iPad held sideways showed it beside the library for a moment at every launch.
    static func sidebarVisibility(beforeFirstShapeIn presentation: LibraryPresentation) -> NavigationSplitViewVisibility {
        presentation == .library ? .detailOnly : .automatic
    }

    static func sidebarVisibility(toggling visibility: NavigationSplitViewVisibility, automaticHidesSidebar: Bool) -> NavigationSplitViewVisibility {
        isSidebarHidden(visibility, automaticHidesSidebar: automaticHidesSidebar) ? .all : .detailOnly
    }

    /// The visibility that shows the sidebar, which holds the search field; a sidebar
    /// already on screen stays as it is.
    static func sidebarVisibility(revealing visibility: NavigationSplitViewVisibility, automaticHidesSidebar: Bool) -> NavigationSplitViewVisibility {
        isSidebarHidden(visibility, automaticHidesSidebar: automaticHidesSidebar) ? .all : visibility
    }

    static func isSidebarHidden(_ visibility: NavigationSplitViewVisibility, automaticHidesSidebar: Bool) -> Bool {
        visibility == .detailOnly || (visibility == .automatic && automaticHidesSidebar)
    }

    /// The sidebar after the iPad turned: upright it is put away, as Notes and Files put theirs away, so the documents
    /// keep the window's width; sideways it is shown as it was the last time the window was sideways, or beside the
    /// documents when the sidebar was shown upright. A window that was never sideways shows it beside the documents in
    /// List mode, and in Library mode not at all: the library is the file browser there, and no button would hide it.
    /// Returns the visibility to show and the one to keep for the next turn sideways.
    static func sidebarVisibility(afterTurningUpright isUpright: Bool, from visibility: NavigationSplitViewVisibility,
                                  keptSideways: NavigationSplitViewVisibility?,
                                  presentation: LibraryPresentation) -> (shown: NavigationSplitViewVisibility, keptSideways: NavigationSplitViewVisibility?) {
        if isUpright {
            return (.detailOnly, sidebarVisibility(keptAcrossTurnOf: visibility, wasTallerThanWide: false))
        }
        let isShownUpright = !isSidebarHidden(visibility, automaticHidesSidebar: true)
        let firstTimeSideways: NavigationSplitViewVisibility = presentation == .library ? .detailOnly : .all
        return (isShownUpright ? .all : keptSideways ?? firstTimeSideways, keptSideways)
    }

    /// Whether nobody can see the file list: a document covers it in a compact width, or it is folded away. So too until the
    /// window's shape is known, which folds it away on an iPad held upright. On the Mac it counts as in sight.
    static func isFileListOutOfSight(compactColumn: NavigationSplitViewColumn?, visibility: NavigationSplitViewVisibility,
                                     hasMeasuredWindowShape: Bool, automaticHidesSidebar: Bool) -> Bool {
        #if os(iOS)
        if let compactColumn { return compactColumn == .detail }
        return !hasMeasuredWindowShape || isSidebarHidden(visibility, automaticHidesSidebar: automaticHidesSidebar)
        #else
        return false
        #endif
    }

    /// What the sidebar follows: the vault's List or Library mode. A phone with no vault open folds the sidebar away as
    /// Library mode does, so iPhone Duo's inner display shows the welcome screen alone, not beside an empty file list; the
    /// list comes with the vault.
    static func sidebarPresentation(chosen: LibraryPresentation, device: SettingsDevice, showsWelcomeScreen: Bool) -> LibraryPresentation {
        device == .phone && showsWelcomeScreen ? .library : chosen
    }
}
