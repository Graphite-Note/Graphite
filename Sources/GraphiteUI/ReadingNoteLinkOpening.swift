/**
 * File: ReadingNoteLinkOpening.swift
 * ----------------------------------
 * Layer: UI
 * Description: The reading view's links to notes open elsewhere than the current tab, as Live Preview's and Obsidian's do:
 *              ⌘-click opens a new tab (⌥⌘ the other side, ⇧⌥⌘ a new window), and on the Mac a secondary click offers Open Link,
 *              Open in New Tab, Open to the Right and Open in New Window, and Open Link and Copy Link for a web address.
 *              The text's part is in `MarkdownPreview.swift`.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import SwiftUI

/// Opens a link to a note of the reading view at a place; set by the pane that shows the note.
struct ReadingNoteLinkOpening {
    /// The window's wording for the side of its split the note is not on, asked for as the menu opens.
    let otherSideTitle: @MainActor () -> String
    let open: @MainActor (_ target: String, _ isWiki: Bool, _ placement: TabPlacement) -> Void

    /// Whether the text offers a link's own menu: on the Mac, whose secondary click shows the text's menu with the link's
    /// entries first. A long press on the iPad keeps what it did (a selection, or the link's preview card).
    static var offersMenu: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// The note a link names, and whether it is a Wikilink; nil for any other link (a picture, a tag, a footnote, a web
    /// address) and for a heading of the note itself, which the reading view scrolls to, as a note opens in one tab.
    static func noteTarget(of location: URL) -> (target: String, isWiki: Bool)? {
        guard let link = GraphiteOpenLink.target(of: location), !link.target.hasPrefix("#") else { return nil }
        return link
    }

    /// The link's menu entries, each opening the note where its title says.
    @MainActor func menuEntries(for location: URL) -> [(entry: LinkMenuEntry, title: String, open: @MainActor () -> Void)] {
        guard Self.offersMenu, let link = Self.noteTarget(of: location) else { return [] }
        return LinkMenuEntry.entries(offersOtherSide: true, offersNewWindow: true).map { entry in
            (entry, entry.title(otherSideTitle: otherSideTitle()), { @MainActor [open] in open(link.target, link.isWiki, entry.placement) })
        }
    }

    /// The entries of a link's menu: those of a link to a note, or to open a web address and copy it, as a link's menu in the
    /// editor offers (`EditorContextMenuContent.linkEntries`). None for a tag, a picture or a heading of the note.
    @MainActor func menuItems(for location: URL) -> [(title: String, systemImage: String, perform: @MainActor () -> Void)] {
        #if os(macOS)
        if let scheme = location.scheme?.lowercased(), Self.webSchemes.contains(scheme) {
            return [("Open Link", "safari", { NSWorkspace.shared.open(location) }), ("Copy Link", "doc.on.doc", { Pasteboard.copy(location.absoluteString) })]
        }
        #endif
        return menuEntries(for: location).map { item in (item.title, item.entry.systemImage, item.open) }
    }

    private static let webSchemes: Set<String> = ["http", "https", "mailto"]

    /// Opens a link clicked with modifier keys where they say (`TabPlacement.forLink`); false for a link that is not to a
    /// note or keys that ask for nothing else, which the text then follows as a plain click.
    @MainActor func open(_ location: URL, clickedWith modifiers: EventModifiers) -> Bool {
        guard let link = Self.noteTarget(of: location) else { return false }
        let placement = TabPlacement.forLink(command: modifiers.contains(.command), option: modifiers.contains(.option), shift: modifiers.contains(.shift))
        guard placement != .currentTab else { return false }
        open(link.target, link.isWiki, placement)
        return true
    }
}

extension EnvironmentValues {
    @Entry var readingNoteLinkOpening: ReadingNoteLinkOpening? = nil
}
