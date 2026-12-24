/**
 * File: PhoneCommandWording.swift
 * -------------------------------
 * Layer: UI
 * Description: The names the iPhone's palette gives its commands: plain words in Title Case, with no Obsidian prefixes
 *              ("Files:", "Quick switcher:"), no sidebars and no "current file", which the Keyboard Shortcuts page and the
 *              iPad and the Mac keep as Obsidian names them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import Foundation

enum PhoneCommandWording {
    /// The phone's name for each command that has one, by the command's identifier in the palette. A command not listed
    /// (a community plugin's, a table cell's) keeps its own name.
    private static let titles: [String: String] = [
        "search": "Search Inside Notes", "new-note": "New Note", "new-notebook": "New Notebook", "new-folder": "New Folder",
        "settings": "Settings", "vaults": "Switch Vault", "collapse-folders": "Collapse All Folders", "filter-files": "Filter Files by Name",
        "new-base": "New Base", "insert-base": "Insert Base", "new-canvas": "New Canvas",
        "back": "Back", "forward": "Forward",
        "new-tab": "New Tab", "close-tab": "Close Tab", "close-other-tabs": "Close Other Tabs", "next-tab": "Next Tab",
        "previous-tab": "Previous Tab", "show-tab-overview": "Show All Tabs", "reopen-tab": "Reopen Closed Tab",
        "file-recovery-all": "Browse All Snapshots", "file-recovery-note": "Version History of This Note", "copy-url": "Copy Graphite URL",
        "graph-open": "Graph View", "graph-local": "Local Graph", "map-open": "Map View", "map-local": "Local Map",
        "bookmarks-show": "Show Bookmarks", "bookmarks-search": "Bookmark This Search", "daily-today": "Today’s Daily Note",
        "daily-previous": "Previous Daily Note", "daily-next": "Next Daily Note", "calendar-show": "Show Calendar",
        "tags-show": "Show Tags", "properties-show": "Show Properties",
        "calendar-event-note": "Note for the Current Event", "rename": "Rename Note", "move": "Move Note", "copy": "Duplicate Note",
        "delete": "Delete Note", "reveal": "Show in File List", "review-versions": "Review Other Versions",
        "toggle-reading": "Toggle Reading View", "toggle-source": "Switch Between Live Preview and Source",
        "toggle-right-sidebar": "Links and Outline", "find-in-note": "Find in Note", "replace-in-note": "Find and Replace in Note",
        "toggle-fold": "Fold or Unfold Line", "fold-all": "Fold All Headings and Lists", "unfold-all": "Unfold All Headings and Lists",
        "insert-template": "Insert Template", "task": "Insert Checklist", "table": "Insert Table", "math": "Insert Math Block",
        "callout": "Insert Callout", "new-notebook-in-note": "Insert Notebook", "draw": "Insert Drawing", "record": "Start Recording",
        "record-video": "Start Video Recording", "stop-recording": "Stop Recording", "calendar-insert-events": "Insert Today’s Events",
        "reminders-send-task": "Send Task to Reminders", "reminders-insert": "Insert Open Reminders", "export-pdf": "Export as PDF",
        "print-file": "Print", "save-images-to-photos": SaveNoteImagesCommand.title, "start-presentation": "Start Presentation",
    ]

    /// What the phone calls a command, or nil where its own name stands. `title` is the command's name as it is now, which
    /// tells the two that change with the note's state (a tab pinned or not, a note bookmarked or not) which way they go.
    static func title(forCommand identifier: String, currently title: String) -> String? {
        if let level = headingLevel(of: identifier) { return "Heading \(level)" }
        switch identifier {
        case "pin-tab": return title.hasPrefix("Unpin") ? "Unpin Tab" : "Pin Tab"
        case "bookmarks-file": return title.localizedCaseInsensitiveContains("remove") ? "Remove Bookmark" : "Bookmark This Note"
        default: return titles[identifier]
        }
    }

    /// The commands under their phone names.
    static func apply(to commands: [PaletteCommand]) -> [PaletteCommand] {
        commands.map { command in
            guard let phoneTitle = title(forCommand: command.id, currently: command.title) else { return command }
            return command.titled(phoneTitle)
        }
    }

    private static func headingLevel(of identifier: String) -> Int? {
        guard identifier.hasPrefix("heading-"), let level = Int(identifier.dropFirst("heading-".count)), (1...6).contains(level) else { return nil }
        return level
    }
}
