/**
 * File: OwnLinkOpening.swift
 * --------------------------
 * Layer: UI
 * Description: Opens Graphite's own `graphite://` links in the copy of Graphite that shows the button or the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.02
 * Date: 30/12/2026
 */

import SwiftUI
import GraphiteCore
#if os(macOS)
import AppKit
#endif

/// Which links are Graphite's own, and how the reading view follows one.
enum OwnLinkOpening {
    /// Whether `location` is a `graphite://` link that asks the app for something (`VaultURI`). The links the reading view
    /// makes for itself have the same scheme (`GraphiteOpenLink`): they are an `open` that names no vault, file or path.
    static func isLinkForTheApp(_ location: URL) -> Bool {
        guard location.scheme?.lowercased() == VaultURI.scheme, let link = VaultURI(url: location) else { return false }
        return link.vault != nil || link.action != .open(file: nil, path: nil)
    }

    /// Whether the reading view follows the app's link: one that opens or shows something. A note can come from anyone, and one
    /// tap on a link that writes (`new?…&overwrite=true`) would replace a note, so those do nothing there, as before.
    static func isFollowedInReading(_ location: URL) -> Bool {
        guard isLinkForTheApp(location), let link = VaultURI(url: location) else { return false }
        switch link.action {
        case .open, .search, .daily: return true
        case .guide(_, let freshCopy, _): return !freshCopy
        case .new, .dailyText, .plugin: return false
        }
    }

    /// Follows a link of the app from a text whose links SwiftUI opens.
    @MainActor
    static func follow(_ link: URL) -> OpenURLAction.Result {
        #if os(macOS)
        NSWorkspace.shared.openInThisApplication(link)
        return .handled
        #else
        return .systemAction
        #endif
    }
}

extension OpenURLAction {
    /// Opens `link`, one of Graphite's own, in this copy of Graphite. An iPad or iPhone holds one Graphite; on the Mac see
    /// `NSWorkspace.openInThisApplication`.
    @MainActor
    func openInThisApplication(_ link: URL) {
        #if os(macOS)
        NSWorkspace.shared.openInThisApplication(link)
        #else
        self(link)
        #endif
    }

    /// Follows a web address or a link of the app written in a note.
    @MainActor
    func followLink(_ location: URL) {
        if OwnLinkOpening.isLinkForTheApp(location) { openInThisApplication(location) } else { self(location) }
    }
}

#if os(macOS)
extension NSWorkspace {
    /// Opens `link`, one of Graphite's own, in this copy of Graphite. A Mac can hold two copies (the App Store's and
    /// Homebrew's), and macOS gives a `graphite://` link to whichever it prefers: the Guide opened in the other one. So the
    /// link names this application as its receiver; it still arrives as any link does, which opens a window of notes when
    /// there is none.
    func openInThisApplication(_ link: URL) {
        open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Task { @MainActor in NSApplication.shared.presentError(error) }
        }
    }

    /// Follows a web address or a link of the app written in a note.
    func followLink(_ location: URL) {
        if OwnLinkOpening.isLinkForTheApp(location) { openInThisApplication(location) } else { open(location) }
    }
}
#endif
