/**
 * File: OwnLinkOpening.swift
 * --------------------------
 * Layer: UI
 * Description: Opens one of Graphite's own `graphite://` links in the copy of Graphite that shows the button.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 22/12/2026
 */

import SwiftUI
#if os(macOS)
import AppKit
#endif

extension OpenURLAction {
    /// Opens `link`, one of Graphite's own, in this copy of Graphite. A Mac can hold two copies (the App Store's and
    /// Homebrew's), and macOS gives a `graphite://` link to whichever it prefers: the Guide opened in the other one. So on
    /// the Mac the link names this application as its receiver; it still arrives as any link does, which opens a window of
    /// notes when there is none. An iPad or iPhone holds one Graphite.
    @MainActor
    func openInThisApplication(_ link: URL) {
        #if os(macOS)
        NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Task { @MainActor in NSApplication.shared.presentError(error) }
        }
        #else
        self(link)
        #endif
    }
}
