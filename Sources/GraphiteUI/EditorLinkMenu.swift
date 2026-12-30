/**
 * File: EditorLinkMenu.swift
 * --------------------------
 * Layer: UI
 * Description: The link at the cursor of a Mac note: what its right-click menu opens it with (Open Link, Open in New Tab,
 *              Open to the Right, Open in New Window, Copy Link), and what ⌥↩, ⌘↩ and ⌥⌘↩ follow, as in Obsidian.
 *
 * Authors: Bahey Shalash
 * Version: 0.31
 * Date: 30/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

/// The link the cursor is in, or right after, with where it is written in the note.
enum EditorLinkAtCursor {
    /// The link around `location` of `text`, the position right after it included; nil in code, where a link is text.
    static func link(around location: Int, in text: NSString) -> (link: LinkInText, range: NSRange)? {
        guard location >= 0, location <= text.length, text.length > 0 else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        guard let located = LinkLocator.locatedLink(in: text.substring(with: lineRange), at: location - lineRange.location, includesEnd: true),
              !LivePreviewTapTargets.isInsideCode(location, in: text) else { return nil }
        return (located.link, NSRange(location: lineRange.location + located.range.location, length: located.range.length))
    }
}

extension EditorContextMenuContent {
    /// On a link, as Obsidian's menu: where to open it, then Copy Link, which copies a note link as written and a web
    /// link's address. The right click put the cursor where it was clicked (`MarkdownMacTextView.rightMouseDown`).
    static func linkEntries(actions: EditorContextMenuActions, editorActions: EditorActions) -> [EditorContextMenuEntry] {
        let noteState = actions.noteState()
        guard let (link, range) = EditorLinkAtCursor.link(around: noteState.selection.location, in: noteState.text) else { return [] }
        switch link {
        case .note(let target, let isWiki):
            guard let open = editorActions.followLinkElsewhere else { return [] }
            let written = noteState.text.substring(with: range)
            // The reading view's right-click menu offers the same entries (`ReadingNoteLinkOpening`).
            let places = LinkMenuEntry.entries(offersOtherSide: true, offersNewWindow: true)
            return places.map { place in
                .action(place.title(otherSideTitle: editorActions.otherSideTitle()), place.systemImage) { open(target, isWiki, place.placement) }
            }
                + [.action("Copy Link", "doc.on.doc") { Pasteboard.copy(written) }]
        case .web(let location):
            return [.action("Open Link", "safari") { NSWorkspace.shared.followLink(location) },
                    .action("Copy Link", "doc.on.doc") { Pasteboard.copy(location.absoluteString) }]
        }
    }
}

extension NativeMarkdownEditor.Coordinator {
    /// Follows the link at the cursor, as Obsidian's ⌥↩ (⌘↩ in a new tab, ⌥⌘↩ to the right); false off a link, so the
    /// key does what it does elsewhere.
    func followLinkAtCursor(placement: TabPlacement, in textView: NSTextView) -> Bool {
        guard let (link, _) = EditorLinkAtCursor.link(around: textView.selectedRange().location, in: currentSource(of: textView)) else { return false }
        switch link {
        case .note(let target, let isWiki):
            if placement == .currentTab { follow(target, isWiki) } else { actions.followLinkElsewhere?(target, isWiki, placement) }
        case .web(let location):
            NSWorkspace.shared.followLink(location)
        }
        return true
    }
}
#endif
