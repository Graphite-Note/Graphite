/**
 * File: EscapeKeyButton.swift
 * ---------------------------
 * Layer: UI
 * Description: Escape on a hardware keyboard, for a surface on a touch screen whose way out takes no shortcut.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if canImport(UIKit)
import SwiftUI

/// Takes Escape while it is in the window. Nothing is drawn, touched or read by VoiceOver: the surface shows its own way out.
struct EscapeKeyButton: View {
    /// Listed with the shortcut while ⌘ is held.
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Escape puts away a sidebar shown over the documents, as a tap beside it does; under the tab overview, Escape is the
/// overview's. Only this view reads the overview's model, so presenting it does not draw the root view again.
struct SidebarOverDocumentsEscapeKey: View {
    let tabOverview: TabOverviewModel
    let hideSidebar: () -> Void

    var body: some View {
        if !tabOverview.isPresented { EscapeKeyButton(title: "Hide Sidebar", action: hideSidebar) }
    }
}
#endif
